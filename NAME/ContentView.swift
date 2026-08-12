//
//  ContentView.swift
//  NAME
//
//  Created by Home on 1/18/20.
//  Copyright © 2020 Home. All rights reserved.
//

import SwiftUI

// MARK: - Wording

/// A count with its noun in agreement: "1 son", "3 sons".
///
/// One of a thing is the ordinary case here, not a rare one -- most men at
/// the foot of the tree have a single son -- so a count that reads "1 sons"
/// is the wording most readers meet. It is shared rather than fixed at each
/// use because the same slip was written three times over.
func counted(_ n: Int, _ one: String, _ many: String) -> String {
    "\(n) \(n == 1 ? one : many)"
}

struct ContentView: View {
    @EnvironmentObject var store: ShajraStore

    var body: some View {
        NavigationView {
            if store.tree == nil {
                Text(store.problem ?? "shajra.json could not be loaded.")
                    .foregroundColor(.red)
                    .padding()
                    .navigationBarTitle(Text("Shajra"), displayMode: .inline)
            } else {
                PersonList(fatherID: nil)
            }
        }
        // A newer tree arriving is put to the reader before anything else, and
        // the report on what a merge did follows it.
        .sheet(item: arrival) { arrival in
            switch arrival {
            case .update(let update):
                UpdateView(update: update).environmentObject(store)
            case .report(let report):
                MergeReportView(report: report)
            }
        }
    }

    /// Bound through a single binding because one view may carry one sheet.
    private var arrival: Binding<Arrival?> {
        Binding(
            get: {
                if let report = store.lastMerge { return .report(report) }
                if let update = store.pendingUpdate { return .update(update) }
                return nil
            },
            set: { value in
                if value == nil { store.lastMerge = nil }
            }
        )
    }

    private enum Arrival: Identifiable {
        case update(Shajra.ShippedUpdate)
        case report(MergeReport)

        var id: String {
            switch self {
            case .update(let update): return "update-\(update.shipped.version)"
            case .report: return "report"
            }
        }
    }
}

/// One screen of brothers. Tapping a man shows his sons on the next screen,
/// so this single view covers every generation.
///
/// The men shown are read from the store on every redraw rather than passed
/// in, so a screen already on the navigation stack shows an edit straight away.
struct PersonList: View {
    @EnvironmentObject var store: ShajraStore

    /// Whose sons are on screen. nil on the first screen, which shows the
    /// root himself rather than his sons.
    let fatherID: String?

    @State private var prompt: Prompt?

    var body: some View {
        List {
            if let problem = store.problem {
                Text(problem)
                    .foregroundColor(.red)
                    .font(.system(size: 14.0))
            }

            if people.isEmpty {
                Text("No sons recorded.")
                    .foregroundColor(.secondary)
                    .font(.system(size: 16.0))
            }

            ForEach(people) { person in
                swipeableRow(for: person)
            }
        }
        .font(.system(size: 20.0))
        .foregroundColor(Color(red: 0, green: 0.5, blue: 0.25))
        .navigationBarTitle(Text(title), displayMode: .inline)
        .navigationBarItems(trailing: HStack(spacing: 20) {
            searchButton
            addButton
        })
        .sheet(item: $prompt) { prompt in
            // One sheet for both kinds of prompt: on iOS 13 a view may only
            // carry a single .sheet, and a second one is silently ignored.
            switch prompt {
            case .name(let entry):
                NameSheet(entry: entry)
            case .removal(let removal):
                RemovalSheet(removal: removal) { policy in
                    store.remove(removal.id, sons: policy)
                }
            case .search:
                SearchView().environmentObject(store)
            }
        }
    }

    // MARK: - What is on screen

    private var people: [Person] {
        guard let tree = store.tree else { return [] }
        guard let fatherID = fatherID else { return [tree.root] }
        return tree.person(fatherID)?.children ?? []
    }

    private var title: String {
        guard let fatherID = fatherID, let father = store.tree?.person(fatherID) else {
            return "Shajra"
        }
        return father.name
    }

    private func row(for person: Person) -> some View {
        HStack {
            Text(person.name)
            Spacer()
            Image(systemName: "star.fill")
                .foregroundColor(.yellow)
            Text(String(format: "%.1f", person.share))
                .foregroundColor(.red)
                .font(.system(size: 14.0))
        }
    }

    /// Deliberately not `.onDelete`. That gesture takes the row out of the
    /// list's own state as it happens, before the handler has decided
    /// anything — and this handler only raises a confirmation. Cancelling it
    /// therefore left the man on screen deleted while he was still in the
    /// file, which reads as having lost him.
    ///
    /// `.swipeActions` runs a plain button instead and leaves the row alone,
    /// so the list only changes when the tree does. Before iOS 15 there is no
    /// swipe; the context menu still offers Delete.
    ///
    /// The confirmation is raised through `afterGesture` for the same reason a
    /// context menu's is: the swipe is still sliding shut when its button
    /// fires, and presenting into that leaves the row stuck out of the list.
    @ViewBuilder
    private func swipeableRow(for person: Person) -> some View {
        if #available(iOS 15.0, *) {
            link(to: person)
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    if person.id != store.tree?.root.id {
                        // A plain button tinted red, not `role: .destructive`.
                        // The destructive role makes the list animate the row
                        // out as though it had gone, but this button only
                        // raises a confirmation. The tree is unchanged, so
                        // SwiftUI's diff has nothing to put back and the man
                        // stays missing from the screen until the app relaunches.
                        Button {
                            afterGesture(removalPrompt(for: person))
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                        .tint(.red)
                    }
                }
        } else {
            link(to: person)
        }
    }

    private func link(to person: Person) -> some View {
        NavigationLink(destination: PersonList(fatherID: person.id)) {
            row(for: person)
        }
        .contextMenu {
            Button(action: { afterGesture(renamePrompt(for: person)) }) { Text("Rename") }
            Button(action: { afterGesture(addSonPrompt(to: person)) }) { Text("Add son") }
            if person.id != store.tree?.root.id {
                Button(action: { afterGesture(removalPrompt(for: person)) }) { Text("Delete") }
            }
        }
    }

    /// Offered on every screen: the tree runs twelve generations deep, so
    /// walking back to the top to look somebody up is no use.
    private var searchButton: some View {
        Button(action: { prompt = .search }) {
            Image(systemName: "magnifyingglass")
                .imageScale(.large)
        }
    }

    /// Only offered below the first screen: the root has no father to add him to.
    private var addButton: some View {
        Group {
            if let fatherID = fatherID, let father = store.tree?.person(fatherID) {
                Button(action: { prompt = addSonPrompt(to: father) }) {
                    Image(systemName: "plus")
                        .imageScale(.large)
                }
            }
        }
    }

    // MARK: - Starting an edit

    /// A context menu or a swipe is still closing when its button fires.
    /// Presenting into that leaves the sheet an empty husk, or the row stuck
    /// out of the list, so the prompt waits for the gesture to finish.
    private func afterGesture(_ next: Prompt) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            self.prompt = next
        }
    }

    private func addSonPrompt(to father: Person) -> Prompt {
        .name(NameEntry(title: "Son of \(father.name)", text: "") { name in
            store.addSon(named: name, to: father.id)
        })
    }

    private func renamePrompt(for person: Person) -> Prompt {
        .name(NameEntry(title: "Rename", text: person.name) { name in
            store.rename(person.id, to: name)
        })
    }

    private func removalPrompt(for person: Person) -> Prompt {
        .removal(Removal(
            id: person.id,
            name: person.name,
            descendants: store.tree?.descendantCount(of: person.id) ?? 0,
            sons: person.children.count,
            fatherName: store.tree?.father(of: person.id)?.name ?? "his father"
        ))
    }

}

// MARK: - Prompts

enum Prompt: Identifiable {
    case name(NameEntry)
    case removal(Removal)
    case search

    var id: String {
        switch self {
        case .name(let entry): return "name-\(entry.id)"
        case .removal(let removal): return "removal-\(removal.id)"
        case .search: return "search"
        }
    }
}

/// A pending rename or addition. The closure is what to do with the typed name.
struct NameEntry: Identifiable {
    let id = UUID()
    let title: String
    let text: String
    let commit: (String) -> Void
}

struct Removal: Identifiable {
    let id: String
    let name: String
    let descendants: Int
    let sons: Int
    let fatherName: String
}

// MARK: - Typing a name

struct NameSheet: View {
    @Environment(\.presentationMode) private var presentationMode

    let entry: NameEntry
    @State private var text: String = ""

    var body: some View {
        NavigationView {
            VStack {
                TextField("Name", text: $text)
                    .font(.system(size: 20.0))
                    .padding()
                Spacer()
            }
            .navigationBarTitle(Text(entry.title), displayMode: .inline)
            .navigationBarItems(
                leading: Button("Cancel") { dismiss() },
                trailing: Button("Save") {
                    entry.commit(text)
                    dismiss()
                }
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            )
        }
        .onAppear { text = entry.text }
    }

    private func dismiss() {
        presentationMode.wrappedValue.dismiss()
    }
}

// MARK: - Removing a man

/// A man with sons cannot be removed without saying what becomes of them,
/// so the choice is always put to the reader rather than assumed.
struct RemovalSheet: View {
    @Environment(\.presentationMode) private var presentationMode

    let removal: Removal
    let confirm: (SonsPolicy) -> Void

    var body: some View {
        NavigationView {
            VStack(alignment: .leading, spacing: 16) {
                Text(summary)
                    .font(.system(size: 17.0))
                    .foregroundColor(.secondary)
                    .padding(.top)

                Button(action: { choose(.removeDescendants) }) {
                    Text(removal.sons == 0
                         ? "Delete \(removal.name)"
                         : "Delete him and the \(removal.descendants) below him")
                        .foregroundColor(.red)
                }

                if removal.sons > 0 {
                    Button(action: { choose(.promoteToGrandfather) }) {
                        Text(removal.sons == 1
                             ? "Delete only him — his son moves to \(removal.fatherName)"
                             : "Delete only him — his \(removal.sons) sons move to \(removal.fatherName)")
                    }
                }

                Spacer()
            }
            .font(.system(size: 18.0))
            .padding(.horizontal)
            .navigationBarTitle(Text("Delete \(removal.name)?"), displayMode: .inline)
            .navigationBarItems(leading: Button("Cancel") { dismiss() })
        }
    }

    private var summary: String {
        removal.sons == 0
            ? "He has no sons recorded."
            : "He has \(counted(removal.sons, "son", "sons")), and \(counted(removal.descendants, "man", "men")) below him altogether."
    }

    private func choose(_ policy: SonsPolicy) {
        confirm(policy)
        dismiss()
    }

    private func dismiss() {
        presentationMode.wrappedValue.dismiss()
    }
}

struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        ContentView().environmentObject(ShajraStore())
    }
}
