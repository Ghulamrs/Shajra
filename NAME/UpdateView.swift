//
//  UpdateView.swift
//  NAME
//
//  What the reader sees when an app update brings a newer family tree and
//  they have edits of their own.
//

import SwiftUI

struct UpdateView: View {
    @EnvironmentObject var store: ShajraStore

    let update: Shajra.ShippedUpdate

    var body: some View {
        NavigationView {
            List {
                Section {
                    Text("This update brings version \(update.shipped.version) of the family tree. "
                         + "Your copy was taken from version \(update.basedOn) and has your own "
                         + "changes in it.")
                        .font(.system(size: 16.0))
                        .foregroundColor(.secondary)
                        .padding(.vertical, 4)
                }

                // None of these dismiss by hand. Each clears pendingUpdate, and
                // the binding that presented this sheet then either closes it or
                // swaps in the report. Dismissing here would set that binding to
                // nil and wipe the report before it could be shown.
                Section(header: Text("Choose")) {
                    choice(
                        "Bring them together",
                        detail: bringTogetherDetail,
                        action: { store.mergeShipped() }
                    )
                    choice(
                        "Keep mine",
                        detail: "Nothing changes. The new tree is set aside and you will not be asked again.",
                        action: { store.keepMine() }
                    )
                    choice(
                        "Take the new tree",
                        detail: "Your changes are dropped. A copy of your tree is saved first.",
                        destructive: true,
                        action: { store.revertToShipped() }
                    )
                }

                Section {
                    Text("Whichever you pick, a copy of your tree is written to the app's "
                         + "Documents folder first. Nothing is thrown away for good.")
                        .font(.system(size: 13.0))
                        .foregroundColor(.secondary)
                }
            }
            .listStyle(GroupedListStyle())
            .navigationBarTitle(Text("A newer family tree"), displayMode: .inline)
        }
    }

    private var bringTogetherDetail: String {
        update.base == nil
            ? "The new tree, with the men you added put back. Your edits pre-date the "
                + "snapshot needed to tell a rename of yours from a correction, so names "
                + "come from the new tree."
            : "The new tree, with the men you added put back and your renames kept, except "
                + "where the new tree corrected the same name."
    }

    private func choice(_ title: String,
                        detail: String,
                        destructive: Bool = false,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 18.0))
                    .foregroundColor(destructive ? .red : .accentColor)
                Text(detail)
                    .font(.system(size: 13.0))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 6)
        }
    }
}

/// Shown once after a merge, so that nothing it did goes unmentioned.
struct MergeReportView: View {
    @Environment(\.presentationMode) private var presentationMode

    let report: MergeReport

    var body: some View {
        NavigationView {
            List {
                Section {
                    Text("\(report.peopleBefore) men before, \(report.peopleAfter) after.")
                        .font(.system(size: 16.0))
                    if !report.hadBase {
                        Text("Your edits pre-dated the snapshot the app keeps, so renames "
                             + "could not be told apart from corrections. Names came from "
                             + "the new tree.")
                            .font(.system(size: 13.0))
                            .foregroundColor(.secondary)
                    }
                }

                if report.isQuiet {
                    Section {
                        Text("Nothing of yours needed carrying across.")
                            .foregroundColor(.secondary)
                    }
                }

                group("Added back", report.carried,
                      note: "Men you added, put back under their fathers.")
                group("Nowhere to put them", report.orphaned,
                      note: "You added these men under someone the new tree no longer has. "
                          + "They are in your backup.")
                group("Your names kept", report.renamesKept,
                      note: "The new tree did not touch these, so your spelling stands.")
                group("Overwritten by the new tree", report.renamesOverridden,
                      note: "You and the new tree both changed these. The new tree won.")
                group("Back again", report.restored,
                      note: "You had removed these men. The new tree still has them.")
            }
            .listStyle(GroupedListStyle())
            .navigationBarTitle(Text("What changed"), displayMode: .inline)
            .navigationBarItems(trailing: Button("Done") {
                presentationMode.wrappedValue.dismiss()
            })
        }
    }

    private func group(_ title: String, _ names: [String], note: String) -> some View {
        Group {
            if !names.isEmpty {
                Section(header: Text("\(title) (\(names.count))"),
                        footer: Text(note).font(.system(size: 12.0))) {
                    ForEach(names, id: \.self) { name in
                        Text(name).font(.system(size: 16.0))
                    }
                }
            }
        }
    }
}
