//
//  Shajra.swift
//  NAME
//
//  The family tree: what it looks like on disk, how it is read, how it is
//  written back, and the derived form the views work with.
//

import Foundation

// MARK: - What the views work with

/// A man, as the app displays him. Built from a Node; never edited directly.
struct Person: Identifiable, Hashable {
    let id: String
    let name: String
    let children: [Person]

    /// Generations below the root. Worked out while loading, never written down.
    let depth: Int

    /// This man's slice of the pot: his father's share split between the
    /// brothers. Worked out while loading, never written down.
    let share: Double
}

// MARK: - What lives in shajra.json

/// A man as stored. This is the editable form.
struct Node {
    var id: String
    var name: String
    var children: [Node]

    init(id: String, name: String, children: [Node] = []) {
        self.id = id
        self.name = name
        self.children = children
    }
}

extension Node: Codable {
    private enum CodingKeys: String, CodingKey { case id, name, children }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // A hand-added man may have no id yet; ShajraDocument mints one on load.
        id       = try container.decodeIfPresent(String.self, forKey: .id) ?? ""
        name     = try container.decode(String.self, forKey: .name)
        // A man with no sons simply leaves "children" out.
        children = try container.decodeIfPresent([Node].self, forKey: .children) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        if !children.isEmpty { try container.encode(children, forKey: .children) }
    }
}

/// The whole file.
struct ShajraDocument {
    var version: Int
    var pot: Double
    var root: Node

    /// The number the next minted id will use. Persisted so that a deleted
    /// man's id is never handed to somebody else.
    var nextNumber: Int

    /// Which shipped version this tree was forked from. Only the edited copy
    /// carries it; the tree in the app bundle has none. When a later release
    /// ships a higher `version`, this is what says the reader has not seen it.
    var basedOn: Int?

    mutating func mintID() -> String {
        let id = String(format: "p%03d", nextNumber)
        nextNumber += 1
        return id
    }
}

extension ShajraDocument: Codable {
    private enum CodingKeys: String, CodingKey { case version, pot, nextID, basedOn, root }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 1
        pot     = try container.decodeIfPresent(Double.self, forKey: .pot) ?? 1800
        basedOn = try container.decodeIfPresent(Int.self, forKey: .basedOn)
        root    = try container.decode(Node.self, forKey: .root)

        // An older file has no nextID, and a hand-edited one may have gaps.
        // Starting above the highest number in use is always safe.
        let stated = try container.decodeIfPresent(Int.self, forKey: .nextID)
        nextNumber = max(stated ?? 1, Self.highestNumber(in: root) + 1)

        mintMissingIDs()
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(version, forKey: .version)
        try container.encode(pot, forKey: .pot)
        try container.encode(nextNumber, forKey: .nextID)
        try container.encodeIfPresent(basedOn, forKey: .basedOn)
        try container.encode(root, forKey: .root)
    }

    private static func highestNumber(in node: Node) -> Int {
        let mine = node.id.hasPrefix("p") ? Int(node.id.dropFirst()) ?? 0 : 0
        return node.children.reduce(mine) { max($0, highestNumber(in: $1)) }
    }

    /// Gives an id to anyone added to the file by hand without one.
    ///
    /// Walks a copy: minting mutates self, and self already holds the tree,
    /// so walking `root` in place would be two overlapping writes.
    private mutating func mintMissingIDs() {
        func walk(_ node: inout Node) {
            if node.id.isEmpty { node.id = mintID() }
            for index in node.children.indices { walk(&node.children[index]) }
        }
        var copy = root
        walk(&copy)
        root = copy
    }
}

// MARK: - Reading

enum ShajraError: LocalizedError {
    case fileMissing(String)
    case unreadable(String, Error)
    case malformed(file: String, at: String, detail: String)
    case unwritable(String, Error)

    var errorDescription: String? {
        switch self {
        case .fileMissing(let file):
            return "\(file) is not in the app bundle. Check it is in the target's Copy Bundle Resources phase."
        case .unreadable(let file, let error):
            return "\(file) could not be read: \(error.localizedDescription)"
        case .malformed(let file, let path, let detail):
            return "\(file) is malformed at \(path): \(detail)"
        case .unwritable(let file, let error):
            return "\(file) could not be saved: \(error.localizedDescription)"
        }
    }
}

enum Shajra {

    /// Where edits are kept. The copy in the app bundle is read-only, so the
    /// first edit writes a copy here and that copy is preferred from then on.
    static var editableURL: URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return documents.appendingPathComponent("shajra.json")
    }

    /// A snapshot of the shipped tree the edited copy was forked from, kept so
    /// that a later release can tell a reader's change apart from the
    /// maintainer's. Without it only a two-way merge is possible.
    static var baseURL: URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return documents.appendingPathComponent("shajra-base.json")
    }

    static var hasEdits: Bool {
        FileManager.default.fileExists(atPath: editableURL.path)
    }

    /// What the app found on disk, and whether a newer tree arrived with the app.
    struct LoadedTree {
        let document: ShajraDocument
        let shipped: ShajraDocument
        let update: ShippedUpdate?
    }

    /// A newer tree came with an app update and the reader has not seen it.
    struct ShippedUpdate {
        let shipped: ShajraDocument
        /// The tree the reader forked from. Absent for edits made before the
        /// app started keeping a snapshot.
        let base: ShajraDocument?
        let basedOn: Int
    }

    /// Reads the edited copy if there is one, otherwise the one shipped in the
    /// app, and reports when a newer shipped tree is waiting.
    static func load(resource: String = "shajra") throws -> LoadedTree {
        let shipped = try loadShipped(resource: resource)

        guard hasEdits else {
            return LoadedTree(document: shipped, shipped: shipped, update: nil)
        }

        let mine = try decode(contentsOf: editableURL, named: editableURL.lastPathComponent)

        // An edit made before the app recorded this was forked from version 1,
        // which is the only version that had shipped by then.
        let basedOn = mine.basedOn ?? 1

        guard shipped.version > basedOn else {
            return LoadedTree(document: mine, shipped: shipped, update: nil)
        }

        let base = try? decode(contentsOf: baseURL, named: baseURL.lastPathComponent)
        return LoadedTree(
            document: mine,
            shipped: shipped,
            update: ShippedUpdate(shipped: shipped, base: base, basedOn: basedOn)
        )
    }

    static func loadShipped(resource: String = "shajra") throws -> ShajraDocument {
        guard let bundled = Bundle.main.url(forResource: resource, withExtension: "json") else {
            throw ShajraError.fileMissing("\(resource).json")
        }
        return try decode(contentsOf: bundled, named: "\(resource).json")
    }

    private static func decode(contentsOf url: URL, named filename: String) throws -> ShajraDocument {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw ShajraError.unreadable(filename, error)
        }

        do {
            return try JSONDecoder().decode(ShajraDocument.self, from: data)
        } catch let error as DecodingError {
            let (path, detail) = describe(error)
            throw ShajraError.malformed(file: filename, at: path, detail: detail)
        }
    }

    /// Throws away every edit and goes back to the tree shipped with the app.
    /// A copy is put aside first, so this is recoverable.
    @discardableResult
    static func discardEdits() throws -> URL? {
        guard hasEdits else { return nil }
        let backup = try backupEdits()
        do {
            try FileManager.default.removeItem(at: editableURL)
            try? FileManager.default.removeItem(at: baseURL)
        } catch {
            throw ShajraError.unwritable(editableURL.lastPathComponent, error)
        }
        return backup
    }

    // MARK: - Writing

    /// Writes the tree back out in the same shape it is read in: two-space
    /// indentation, "id" then "name" then "children", and "children" left out
    /// entirely for a man with no sons.
    ///
    /// Hand-rolled rather than handed to JSONEncoder because JSONEncoder does
    /// not promise key order, and a file kept in git should produce the same
    /// bytes every time so a diff shows the man who changed and nothing else.
    static func text(for document: ShajraDocument) -> String {
        var out = "{\n"
        out += "  \"version\": \(document.version),\n"
        out += "  \"pot\": \(number(document.pot)),\n"
        out += "  \"nextID\": \(document.nextNumber),\n"
        if let basedOn = document.basedOn {
            out += "  \"basedOn\": \(basedOn),\n"
        }
        out += "  \"root\": \(json(document.root, indent: 1))\n"
        out += "}\n"
        return out
    }

    /// Saves the working tree. The first save also puts down a snapshot of the
    /// shipped tree it was forked from, which is what makes a later three-way
    /// merge possible.
    static func save(_ document: ShajraDocument, forkedFrom shipped: ShajraDocument?) throws {
        var document = document

        if document.basedOn == nil, let shipped = shipped {
            document.basedOn = shipped.version
        }

        do {
            try text(for: document).write(to: editableURL, atomically: true, encoding: .utf8)
        } catch {
            throw ShajraError.unwritable(editableURL.lastPathComponent, error)
        }

        if let shipped = shipped, !FileManager.default.fileExists(atPath: baseURL.path) {
            // Best effort: losing the snapshot costs a three-way merge later,
            // not the reader's tree, so it must not fail the save.
            try? text(for: shipped).write(to: baseURL, atomically: true, encoding: .utf8)
        }
    }

    /// Copies the working tree aside before it is replaced. Returns where it went.
    @discardableResult
    static func backupEdits() throws -> URL? {
        guard hasEdits else { return nil }

        let stamp = ISO8601DateFormatter().string(from: Date())
            .replacingOccurrences(of: ":", with: "-")
        let destination = editableURL
            .deletingLastPathComponent()
            .appendingPathComponent("shajra-backup-\(stamp).json")

        do {
            try FileManager.default.copyItem(at: editableURL, to: destination)
        } catch {
            throw ShajraError.unwritable(destination.lastPathComponent, error)
        }
        return destination
    }

    /// Records that the reader has seen the shipped tree, so they stop being asked.
    static func markSeen(version: Int) throws {
        guard hasEdits else { return }
        var mine = try decode(contentsOf: editableURL, named: editableURL.lastPathComponent)
        mine.basedOn = version
        try save(mine, forkedFrom: nil)
    }

    private static func json(_ node: Node, indent level: Int) -> String {
        let pad = String(repeating: "  ", count: level)
        let inner = String(repeating: "  ", count: level + 1)

        var out = "{\n"
        out += "\(inner)\"id\": \"\(escape(node.id))\",\n"
        out += "\(inner)\"name\": \"\(escape(node.name))\""

        if !node.children.isEmpty {
            out += ",\n\(inner)\"children\": [\n"
            out += node.children
                .map { inner + "  " + json($0, indent: level + 2) }
                .joined(separator: ",\n")
            out += "\n\(inner)]"
        }

        out += "\n\(pad)}"
        return out
    }

    /// Writes a round number without a trailing ".0" so "pot" stays 1800.
    private static func number(_ value: Double) -> String {
        value == value.rounded() && abs(value) < 1e15
            ? String(Int(value))
            : String(value)
    }

    private static func escape(_ string: String) -> String {
        string
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\t", with: "\\t")
    }

    // MARK: - Deriving

    /// Turns the stored tree into the displayed one, filling in depth and
    /// share on the way down.
    static func people(from document: ShajraDocument) -> Person {
        build(document.root, depth: 0, share: document.pot)
    }

    private static func build(_ node: Node, depth: Int, share: Double) -> Person {
        let childShare = node.children.isEmpty ? 0 : share / Double(node.children.count)

        return Person(
            id: node.id,
            name: node.name,
            children: node.children.map { build($0, depth: depth + 1, share: childShare) },
            depth: depth,
            share: share
        )
    }

    /// Turns a DecodingError into the position in the file and what went wrong,
    /// so a stray comma points at a man rather than at the whole document.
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

    func father(of id: String) -> Person? { fatherID[id].flatMap { byID[$0] } }

    /// Everyone whose name contains `query`, ignoring case and accents.
    func search(_ query: String) -> [Person] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return [] }

        return byID.values
            .filter { $0.name.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
            .sorted { ($0.depth, $0.name, $0.id) < ($1.depth, $1.name, $1.id) }
    }

    /// The line from this man back to the root, nearest father first.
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

    /// How many men sit below this one, not counting himself.
    func descendantCount(of id: String) -> Int {
        guard let person = byID[id] else { return 0 }
        func count(_ p: Person) -> Int { p.children.reduce(p.children.count) { $0 + count($1) } }
        return count(person)
    }
}
