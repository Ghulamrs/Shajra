//
//  SearchView.swift
//  NAME
//
//  Finding a man by name, and showing where he sits.
//

import SwiftUI

struct SearchView: View {
    @EnvironmentObject var store: ShajraStore
    @Environment(\.presentationMode) private var presentationMode

    @State private var query: String = ""

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                TextField("Search names", text: $query)
                    .font(.system(size: 18.0))
                    .disableAutocorrection(true)
                    .padding(.horizontal)
                    .padding(.vertical, 10)

                Divider()

                List {
                    if query.trimmingCharacters(in: .whitespaces).isEmpty {
                        Text("\(counted(store.tree?.count ?? 0, "man", "men")) recorded.")
                            .foregroundColor(.secondary)
                            .font(.system(size: 15.0))
                    } else if results.isEmpty {
                        Text("Nobody matches \"\(query)\".")
                            .foregroundColor(.secondary)
                            .font(.system(size: 15.0))
                    } else {
                        ForEach(results) { person in
                            NavigationLink(destination: PersonDetail(personID: person.id)) {
                                resultRow(for: person)
                            }
                        }
                    }
                }
            }
            .navigationBarTitle(Text(heading), displayMode: .inline)
            .navigationBarItems(trailing: Button("Done") {
                presentationMode.wrappedValue.dismiss()
            })
        }
    }

    private var results: [Person] {
        store.tree?.search(query) ?? []
    }

    private var heading: String {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return "Search" }
        return counted(results.count, "match", "matches")
    }

    /// The line matters more than the name here: four different men in this
    /// tree are called "Noor Muhammad", so the name alone cannot tell them apart.
    private func resultRow(for person: Person) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(person.name)
                .foregroundColor(Color(red: 0, green: 0.5, blue: 0.25))
            Text(lineage(of: person))
                .font(.system(size: 13.0))
                .foregroundColor(.secondary)
                .lineLimit(1)
        }
        .padding(.vertical, 2)
    }

    private func lineage(of person: Person) -> String {
        guard let tree = store.tree else { return "" }
        let line = tree.ancestors(of: person.id)
        guard !line.isEmpty else { return "the root" }

        let nearest = line.prefix(3).map { $0.name }.joined(separator: " ‹ ")
        return line.count > 3 ? "son of \(nearest) ‹ …" : "son of \(nearest)"
    }
}

/// Where one man sits: his line back to the root, his sons, and his brothers.
struct PersonDetail: View {
    @EnvironmentObject var store: ShajraStore

    let personID: String

    var body: some View {
        List {
            if let person = person {
                Section(header: Text("Standing")) {
                    detailRow("Share", String(format: "%.1f", person.share))
                    detailRow("Generation", person.depth == 0 ? "the root" : "\(person.depth) below the root")
                    detailRow("Men below him", "\(store.tree?.descendantCount(of: person.id) ?? 0)")
                }

                if !ancestors.isEmpty {
                    Section(header: Text("His line, nearest first")) {
                        ForEach(ancestors) { forebear in
                            NavigationLink(destination: PersonDetail(personID: forebear.id)) {
                                Text(forebear.name)
                            }
                        }
                    }
                }

                if !person.children.isEmpty {
                    Section(header: Text("Sons (\(person.children.count))")) {
                        ForEach(person.children) { son in
                            NavigationLink(destination: PersonDetail(personID: son.id)) {
                                Text(son.name)
                            }
                        }
                    }
                }

                if !brothers.isEmpty {
                    Section(header: Text("Brothers (\(brothers.count))")) {
                        ForEach(brothers) { brother in
                            NavigationLink(destination: PersonDetail(personID: brother.id)) {
                                Text(brother.name)
                            }
                        }
                    }
                }
            } else {
                Text("He is no longer in the tree.")
                    .foregroundColor(.secondary)
            }
        }
        .listStyle(GroupedListStyle())
        .navigationBarTitle(Text(person?.name ?? "Not found"), displayMode: .inline)
    }

    private var person: Person? { store.tree?.person(personID) }
    private var ancestors: [Person] { store.tree?.ancestors(of: personID) ?? [] }
    private var brothers: [Person] { store.tree?.brothers(of: personID) ?? [] }

    private func detailRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .foregroundColor(.secondary)
            Spacer()
            Text(value)
        }
        .font(.system(size: 16.0))
    }
}
