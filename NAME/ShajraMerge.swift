//
//  ShajraMerge.swift
//  NAME
//
//  Bringing a newly shipped tree together with one the reader has edited.
//
//  This is only possible because every man carries a stable id. Matching on
//  names could not work: 21 names in this tree are duplicated, and four
//  different men are called "Noor Muhammad".
//

import Foundation

/// What a merge did, so that nothing about it is silent.
struct MergeReport {
    var hadBase: Bool = true

    var peopleBefore: Int = 0
    var peopleAfter: Int = 0

    /// Men the reader added, kept in the merged tree.
    var carried: [String] = []
    /// Men the reader added whose father is not in the new tree, so there was
    /// nowhere to put them.
    var orphaned: [String] = []
    /// Renames the reader made that the new tree left alone, so they stand.
    var renamesKept: [String] = []
    /// Renames the reader made that the new tree also changed. The new tree won.
    var renamesOverridden: [String] = []
    /// Men the reader deleted that the new tree still carries, so they are back.
    var restored: [String] = []

    var isQuiet: Bool {
        carried.isEmpty && orphaned.isEmpty && renamesKept.isEmpty
            && renamesOverridden.isEmpty && restored.isEmpty
    }
}

enum ShajraMerge {

    /// Merges the reader's tree onto a newly shipped one.
    ///
    /// The shipped tree is the starting point, so the maintainer's corrections
    /// and additions always arrive. The reader's own additions are then carried
    /// across, and their renames kept wherever the shipped tree did not touch
    /// the same man.
    ///
    /// Where both changed the same name the shipped tree wins, because it is
    /// the maintained copy — but the report names every such man so the reader
    /// can put their version back.
    static func merge(mine: ShajraDocument,
                      onto shipped: ShajraDocument,
                      base: ShajraDocument?) -> (ShajraDocument, MergeReport) {

        var report = MergeReport()
        report.hadBase = base != nil
        report.peopleBefore = count(mine.root)

        let mineIndex = index(mine.root)
        let shippedIndex = index(shipped.root)
        let baseIndex = base.map { index($0.root) }

        var result = shipped
        // Neither side may reissue an id the other has already handed out.
        result.nextNumber = max(mine.nextNumber, shipped.nextNumber)
        result.basedOn = shipped.version

        // Pre-order, so a father the reader added is placed before his sons.
        for entry in walk(mine.root) {
            let id = entry.node.id

            if let theirs = shippedIndex[id] {
                // In both trees. The only thing that can differ is the name.
                guard let wasNamed = baseIndex?[id]?.node.name else { continue }
                let mineName = entry.node.name

                if mineName != wasNamed {
                    if theirs.node.name == wasNamed {
                        apply(to: &result.root, id: id) { $0.name = mineName }
                        report.renamesKept.append("\(wasNamed) → \(mineName)")
                    } else {
                        report.renamesOverridden.append("\(mineName) → \(theirs.node.name)")
                    }
                }
                continue
            }

            // Not in the shipped tree. Either the reader added him, or the
            // maintainer removed him.
            if baseIndex?[id] != nil {
                // He was in the tree they forked from, so his removal is the
                // maintainer's doing and it stands.
                continue
            }

            guard let fatherID = entry.fatherID else { continue }

            if contains(result.root, id: fatherID) {
                let son = Node(id: id, name: entry.node.name)
                apply(to: &result.root, id: fatherID) { $0.children.append(son) }
                report.carried.append(entry.node.name)
            } else {
                report.orphaned.append(entry.node.name)
            }
        }

        // Men the reader deleted who are still in the shipped tree come back.
        for entry in walk(shipped.root) where mineIndex[entry.node.id] == nil {
            if baseIndex?[entry.node.id] != nil {
                report.restored.append(entry.node.name)
            }
        }

        report.peopleAfter = count(result.root)
        return (result, report)
    }

    // MARK: - Walking

    private struct Entry {
        let node: Node
        let fatherID: String?
    }

    private static func walk(_ root: Node) -> [Entry] {
        var out: [Entry] = []
        func visit(_ node: Node, father: String?) {
            out.append(Entry(node: node, fatherID: father))
            for child in node.children { visit(child, father: node.id) }
        }
        visit(root, father: nil)
        return out
    }

    private static func index(_ root: Node) -> [String: Entry] {
        var out: [String: Entry] = [:]
        for entry in walk(root) { out[entry.node.id] = entry }
        return out
    }

    private static func count(_ node: Node) -> Int {
        node.children.reduce(1) { $0 + count($1) }
    }

    private static func contains(_ node: Node, id: String) -> Bool {
        node.id == id || node.children.contains { contains($0, id: id) }
    }

    @discardableResult
    private static func apply(to node: inout Node,
                              id: String,
                              _ change: (inout Node) -> Void) -> Bool {
        if node.id == id {
            change(&node)
            return true
        }
        for index in node.children.indices where apply(to: &node.children[index], id: id, change) {
            return true
        }
        return false
    }
}
