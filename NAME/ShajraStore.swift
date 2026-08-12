//
//  ShajraStore.swift
//  NAME
//
//  Holds the tree the app is showing and applies edits to it. Every edit
//  saves straight away, so closing the app never loses a change.
//

import Foundation
import Combine

/// What should happen to a man's sons when he is removed.
enum SonsPolicy {
    /// Remove him and everyone below him.
    case removeDescendants
    /// Remove only him; his sons move up to his father.
    case promoteToGrandfather
}

final class ShajraStore: ObservableObject {

    /// The tree as displayed. Replaced whole after every edit.
    @Published private(set) var tree: FamilyTree?

    /// Set when loading or saving failed; shown to the reader rather than swallowed.
    @Published private(set) var problem: String?

    /// True once an edit has been saved to the Documents copy.
    @Published private(set) var edited: Bool

    /// Set when a newer tree arrived with an app update and the reader has not
    /// yet decided what to do about it.
    @Published private(set) var pendingUpdate: Shajra.ShippedUpdate?

    /// What the last merge did. Shown once, then cleared.
    @Published var lastMerge: MergeReport?

    private var document: ShajraDocument?
    private var shipped: ShajraDocument?

    init() {
        edited = Shajra.hasEdits
        reload()
    }

    // MARK: - Loading

    func reload() {
        do {
            let loaded = try Shajra.load()
            self.document = loaded.document
            self.shipped = loaded.shipped
            self.pendingUpdate = loaded.update
            self.tree = FamilyTree(root: Shajra.people(from: loaded.document))
            self.problem = nil
        } catch {
            self.document = nil
            self.tree = nil
            self.problem = error.localizedDescription
        }
    }

    // MARK: - A newer tree arrived

    /// Keeps the reader's tree as it is and stops asking about this version.
    func keepMine() {
        guard let update = pendingUpdate else { return }
        do {
            try Shajra.markSeen(version: update.shipped.version)
            pendingUpdate = nil
            reload()
        } catch {
            problem = error.localizedDescription
        }
    }

    /// Takes the new tree and carries the reader's own additions and renames
    /// across. A copy of their tree is put aside first.
    func mergeShipped() {
        guard let update = pendingUpdate, let mine = document else { return }
        do {
            try Shajra.backupEdits()
            let (merged, report) = ShajraMerge.merge(mine: mine, onto: update.shipped, base: update.base)
            try Shajra.save(merged, forkedFrom: update.shipped)
            try? Shajra.text(for: update.shipped).write(to: Shajra.baseURL, atomically: true, encoding: .utf8)
            pendingUpdate = nil
            lastMerge = report
            reload()
        } catch {
            problem = error.localizedDescription
        }
    }

    /// Throws away every edit and goes back to the tree shipped with the app.
    /// A copy is put aside first, so this is recoverable.
    func revertToShipped() {
        do {
            try Shajra.discardEdits()
            edited = false
            pendingUpdate = nil
            reload()
        } catch {
            problem = error.localizedDescription
        }
    }

    // MARK: - Editing

    /// Adds a son to `fatherID`, as the youngest. Returns his new id.
    @discardableResult
    func addSon(named name: String, to fatherID: String) -> String? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, var document = document else { return nil }

        let son = Node(id: document.mintID(), name: name)
        guard apply(to: &document.root, id: fatherID, { $0.children.append(son) }) else { return nil }

        commit(document)
        return son.id
    }

    /// Changes a man's name, leaving his id and his place in the tree alone.
    func rename(_ id: String, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, var document = document else { return }
        guard apply(to: &document.root, id: id, { $0.name = name }) else { return }

        commit(document)
    }

    /// Removes a man. The root cannot be removed; there would be no tree left.
    func remove(_ id: String, sons: SonsPolicy) {
        guard var document = document, document.root.id != id else { return }
        guard remove(id, from: &document.root, sons: sons) else { return }

        commit(document)
    }

    // MARK: - Saving

    private func commit(_ updated: ShajraDocument) {
        do {
            try Shajra.save(updated, forkedFrom: shipped)
            document = updated
            tree = FamilyTree(root: Shajra.people(from: updated))
            edited = true
            problem = nil
        } catch {
            // The tree in memory is left as it was, so what is on screen still
            // matches what is on disk.
            problem = error.localizedDescription
        }
    }

    /// The file as it would be written right now.
    var fileText: String {
        document.map(Shajra.text(for:)) ?? ""
    }

    // MARK: - Walking the stored tree

    /// Finds `id` anywhere below `node` and applies `change` to him.
    @discardableResult
    private func apply(to node: inout Node, id: String, _ change: (inout Node) -> Void) -> Bool {
        if node.id == id {
            change(&node)
            return true
        }
        for index in node.children.indices where apply(to: &node.children[index], id: id, change) {
            return true
        }
        return false
    }

    /// Finds `id` among the descendants of `node` and takes him out.
    private func remove(_ id: String, from node: inout Node, sons: SonsPolicy) -> Bool {
        if let index = node.children.firstIndex(where: { $0.id == id }) {
            let doomed = node.children.remove(at: index)
            if case .promoteToGrandfather = sons {
                node.children.insert(contentsOf: doomed.children, at: index)
            }
            return true
        }
        for index in node.children.indices where remove(id, from: &node.children[index], sons: sons) {
            return true
        }
        return false
    }
}
