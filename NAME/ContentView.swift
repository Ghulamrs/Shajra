//
//  ContentView.swift
//  NAME
//
//  Created by Home on 1/18/20.
//  Copyright © 2020 Home. All rights reserved.
//

import SwiftUI

struct ContentView: View {
    private let tree: FamilyTree?
    private let failure: String?

    init() {
        do {
            tree = try Shajra.load()
            failure = nil
        } catch {
            tree = nil
            failure = error.localizedDescription
        }
    }

    var body: some View {
        NavigationView {
            if let tree = tree {
                PersonList(title: "Shajra", people: [tree.root])
            } else {
                Text(failure ?? "shajra.json could not be loaded.")
                    .foregroundColor(.red)
                    .padding()
                    .navigationBarTitle(Text("Shajra"), displayMode: .inline)
            }
        }
    }
}

/// One screen of brothers. Tapping a man shows his sons on the next screen,
/// so this single view covers every generation.
struct PersonList: View {
    let title: String
    let people: [Person]

    var body: some View {
        List(people) { person in
            NavigationLink(destination: PersonList(title: person.name, people: person.children)) {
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
        }
        .font(.system(size: 20.0))
        .foregroundColor(Color(red: 0, green: 0.5, blue: 0.25))
        .navigationBarTitle(Text(title), displayMode: .inline)
    }
}

struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        ContentView()
    }
}
