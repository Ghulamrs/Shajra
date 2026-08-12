//
//  Shajra.swift
//  NAME
//
//  Reads the family tree from shajra.json.
//

import Foundation

// MARK: - What the app works with

struct Person: Identifiable, Hashable {
    let id: String
    let name: String
    let children: [Person]

    /// Generations below the root. Worked out while loading, never written down.
    let depth: Int

    /// This person's slice of the pot: his father's share split evenly between
    /// the brothers. Worked out while loading, never written down.
    let share: Double
}

// MARK: - What shajra.json looks like on disk

private struct ShajraFile: Decodable {
    let version: Int
    let pot: Double
    let root: Node
}

private struct Node: Decodable {
    let id: String?
    let name: String
    let children: [Node]

    private enum CodingKeys: String, CodingKey { case id, name, children }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id       = try container.decodeIfPresent(String.self, forKey: .id)
        name     = try container.decode(String.self, forKey: .name)
        // A man with no sons simply leaves "children" out.
        children = try container.decodeIfPresent([Node].self, forKey: .children) ?? []
    }
}

// MARK: - Loading

enum ShajraError: LocalizedError {
    case fileMissing(String)
    case unreadable(String, Error)
    case malformed(file: String, at: String, detail: String)

    var errorDescription: String? {
        switch self {
        case .fileMissing(let file):
            return "\(file) is not in the app bundle. Check it is in the target's Copy Bundle Resources phase."
        case .unreadable(let file, let error):
            return "\(file) could not be read: \(error.localizedDescription)"
        case .malformed(let file, let path, let detail):
            return "\(file) is malformed at \(path): \(detail)"
        }
    }
}

enum Shajra {
    static func load(resource: String = "shajra") throws -> FamilyTree {
        let filename = "\(resource).json"

        guard let url = Bundle.main.url(forResource: resource, withExtension: "json") else {
            throw ShajraError.fileMissing(filename)
        }

        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw ShajraError.unreadable(filename, error)
        }

        let file: ShajraFile
        do {
            file = try JSONDecoder().decode(ShajraFile.self, from: data)
        } catch let error as DecodingError {
            let (path, detail) = describe(error)
            throw ShajraError.malformed(file: filename, at: path, detail: detail)
        }

        return FamilyTree(root: build(file.root, path: "0", depth: 0, share: file.pot))
    }

    /// Turns a decoded node into a Person, filling in depth and share on the way down.
    private static func build(_ node: Node, path: String, depth: Int, share: Double) -> Person {
        let childShare = node.children.isEmpty ? 0 : share / Double(node.children.count)

        return Person(
            id: node.id ?? path,
            name: node.name,
            children: node.children.enumerated().map { index, child in
                build(child, path: "\(path).\(index)", depth: depth + 1, share: childShare)
            },
            depth: depth,
            share: share
        )
    }

    /// Turns a DecodingError into the position in the file and what went wrong,
    /// so a stray comma points at a person rather than at the whole document.
    private static func describe(_ error: DecodingError) -> (path: String, detail: String) {
        let context: DecodingError.Context
        let detail: String

        switch error {
        case .keyNotFound(let key, let ctx):
            context = ctx; detail = "\"\(key.stringValue)\" is missing"
        case .typeMismatch(let type, let ctx):
            context = ctx; detail = "expected \(type)"
        case .valueNotFound(let type, let ctx):
            context = ctx; detail = "no value for \(type)"
        case .dataCorrupted(let ctx):
            context = ctx; detail = ctx.debugDescription
        @unknown default:
            return ("(unknown position)", "\(error)")
        }

        let path = context.codingPath
            .map { key in key.intValue.map { "[\($0)]" } ?? ".\(key.stringValue)" }
            .joined()

        return (path.isEmpty ? "the top level" : path, detail)
    }
}

// MARK: - The tree, plus an index for looking sideways and upwards

struct FamilyTree {
    let root: Person

    private let byID: [String: Person]
    private let fatherID: [String: String]

    init(root: Person) {
        self.root = root

        var byID: [String: Person] = [:]
        var fatherID: [String: String] = [:]

        func walk(_ person: Person) {
            byID[person.id] = person
            for child in person.children {
                fatherID[child.id] = person.id
                walk(child)
            }
        }
        walk(root)

        self.byID = byID
        self.fatherID = fatherID
    }

    var count: Int { byID.count }

    func person(_ id: String) -> Person? { byID[id] }

    /// Everyone whose name contains `query`, ignoring case and accents.
    func search(_ query: String) -> [Person] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return [] }

        return byID.values
            .filter { $0.name.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
            .sorted { ($0.depth, $0.name, $0.id) < ($1.depth, $1.name, $1.id) }
    }

    /// The line from this person back to the root, nearest father first.
    func ancestors(of id: String) -> [Person] {
        var line: [Person] = []
        var cursor = fatherID[id]
        while let current = cursor, let person = byID[current] {
            line.append(person)
            cursor = fatherID[current]
        }
        return line
    }

    func brothers(of id: String) -> [Person] {
        guard let father = fatherID[id], let person = byID[father] else { return [] }
        return person.children.filter { $0.id != id }
    }
}
