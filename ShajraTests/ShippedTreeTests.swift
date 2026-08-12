//
//  ShippedTreeTests.swift
//  ShajraTests
//
//  Guards on shajra.json itself, and on the two fields the app works out rather
//  than stores. Both of those were wrong in the classes this file replaced:
//  163 men claimed level 3 wherever they sat, and Mian Abdur-Raheem's five sons
//  were given X/2 each, so between them they held 4500 out of a pot of 1800.
//

import XCTest
@testable import Family

final class ShippedTreeTests: XCTestCase {

    private var document: ShajraDocument!
    private var tree: FamilyTree!

    override func setUpWithError() throws {
        document = try Shajra.loadShipped()
        tree = FamilyTree(root: Shajra.people(from: document))
    }

    // MARK: - The file as shipped

    func testEveryManHasAnID() {
        for node in allNodes(document.root) {
            XCTAssertFalse(node.id.isEmpty, "\(node.name) has no id")
        }
    }

    func testNoIDIsUsedTwice() {
        var seen = Set<String>()
        for node in allNodes(document.root) {
            XCTAssertTrue(seen.insert(node.id).inserted, "\(node.id) is used more than once")
        }
    }

    func testNextIDIsAboveEveryIDInUse() {
        let highest = allNodes(document.root)
            .compactMap { Int($0.id.dropFirst()) }
            .max() ?? 0
        XCTAssertGreaterThan(document.nextNumber, highest,
                             "otherwise the next man added takes somebody's id")
    }

    func testTheShippedTreeIsNotForkedFromAnything() {
        XCTAssertNil(document.basedOn,
                     "basedOn belongs to a reader's copy; in the bundle it would suppress updates")
    }

    func testNobodyHasAnEmptyName() {
        for node in allNodes(document.root) {
            XCTAssertFalse(node.name.trimmingCharacters(in: .whitespaces).isEmpty,
                           "\(node.id) has no name")
        }
    }

    // MARK: - Depth and share are worked out, not stored

    func testDepthMatchesPosition() {
        func check(_ person: Person, expected: Int) {
            XCTAssertEqual(person.depth, expected, "\(person.name) sits at the wrong depth")
            for son in person.children { check(son, expected: expected + 1) }
        }
        check(tree.root, expected: 0)
    }

    func testTheRootHoldsTheWholePot() {
        XCTAssertEqual(tree.root.share, document.pot, accuracy: 0.0001)
    }

    func testBrothersSharesAddUpToTheirFathers() {
        func check(_ person: Person) {
            if !person.children.isEmpty {
                let total = person.children.reduce(0) { $0 + $1.share }
                XCTAssertEqual(total, person.share, accuracy: 0.0001,
                               "\(person.name)'s sons hold \(total) of his \(person.share)")
            }
            person.children.forEach(check)
        }
        check(tree.root)
    }

    // MARK: - The index

    func testEveryManCanBeFoundByID() {
        for node in allNodes(document.root) {
            XCTAssertNotNil(tree.person(node.id), "\(node.name) is not in the index")
        }
    }

    func testALineRunsBackToTheRoot() throws {
        let deepest = try XCTUnwrap(allPeople(tree.root).max(by: { $0.depth < $1.depth }))
        let line = tree.ancestors(of: deepest.id)

        XCTAssertEqual(line.count, deepest.depth, "one forebear per generation above him")
        XCTAssertEqual(line.last?.id, tree.root.id, "and the last of them is the root")
    }

    func testTheRootHasNoLineAndNoBrothers() {
        XCTAssertTrue(tree.ancestors(of: tree.root.id).isEmpty)
        XCTAssertTrue(tree.brothers(of: tree.root.id).isEmpty)
    }

    func testBrothersExcludeTheManHimself() {
        let sons = tree.root.children
        guard let first = sons.first else { return XCTFail("the root has no sons") }

        let brothers = tree.brothers(of: first.id)
        XCTAssertEqual(brothers.count, sons.count - 1)
        XCTAssertFalse(brothers.contains { $0.id == first.id })
    }

    func testDescendantCountAgreesWithWalkingTheSubtree() {
        for person in allPeople(tree.root).prefix(40) {
            XCTAssertEqual(tree.descendantCount(of: person.id),
                           allPeople(person).count - 1,
                           "\(person.name)")
        }
    }

    // MARK: - Search

    func testSearchIsCaseAndAccentInsensitive() {
        let plain = tree.search("abdur-raheem")
        XCTAssertFalse(plain.isEmpty, "searching should not require matching capitals")
        XCTAssertEqual(tree.search("ABDUR-RAHEEM").map { $0.id }, plain.map { $0.id })
    }

    func testAnEmptyQueryFindsNobody() {
        XCTAssertTrue(tree.search("").isEmpty)
        XCTAssertTrue(tree.search("   ").isEmpty)
    }

    /// Duplicated names are why a search result carries its line, and why ids
    /// are minted rather than derived from names.
    func testDuplicateNamesAreFoundTogether() {
        let noorMuhammads = tree.search("Noor Muhammad")
        XCTAssertGreaterThan(noorMuhammads.count, 1)
        XCTAssertEqual(Set(noorMuhammads.map { $0.id }).count, noorMuhammads.count,
                       "each must be a different man")
    }

    // MARK: - Helpers

    private func allNodes(_ node: Node) -> [Node] {
        [node] + node.children.flatMap { allNodes($0) }
    }

    private func allPeople(_ person: Person) -> [Person] {
        [person] + person.children.flatMap { allPeople($0) }
    }
}
