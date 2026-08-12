//
//  ShajraMergeTests.swift
//  ShajraTests
//
//  The merge decides what happens to a reader's edits when a corrected tree
//  arrives. Getting it wrong loses people quietly, so every branch is covered.
//

import XCTest
@testable import Family

final class ShajraMergeTests: XCTestCase {

    // MARK: - The scenario

    /// The tree everyone forked from.
    private func base() -> ShajraDocument {
        ShajraDocument(
            version: 1, pot: 1800,
            root: n("p1", "Root", [
                n("p2", "Ahmad", [n("p3", "Bilal")]),
                n("p4", "Chiragh"),
                n("p5", "Daud", [n("p6", "Ejaz")]),
                n("p7", "Faiz"),
            ]),
            nextNumber: 8, basedOn: nil)
    }

    /// The reader's copy: one addition, two renames, one deletion.
    private func mine() -> ShajraDocument {
        ShajraDocument(
            version: 1, pot: 1800,
            root: n("p1", "Root", [
                n("p2", "Ahmad", [
                    n("p3", "Bilal"),
                    n("p100", "MyNewSon"),        // added
                ]),
                n("p4", "Chiragh Corrected"),     // renamed; shipped leaves alone
                n("p5", "Daud Mine", [            // renamed; shipped renames too
                    n("p6", "Ejaz"),
                ]),
                // p7 Faiz deleted by the reader
            ]),
            nextNumber: 101, basedOn: 1)
    }

    /// The maintainer's new release: an addition, a correction, a removal.
    private func shipped() -> ShajraDocument {
        ShajraDocument(
            version: 2, pot: 1800,
            root: n("p1", "Root", [
                n("p2", "Ahmad", []),             // p3 removed by the maintainer
                n("p4", "Chiragh"),               // untouched
                n("p5", "Daud Official"),         // also renamed -> conflict
                n("p7", "Faiz"),                  // the reader had deleted him
                n("p50", "MaintainerAddition"),
            ]),
            nextNumber: 51, basedOn: nil)
    }

    // MARK: - The maintainer's work arrives

    func testShippedAdditionArrives() {
        let (merged, _) = ShajraMerge.merge(mine: mine(), onto: shipped(), base: base())
        XCTAssertNotNil(find(merged.root, "p50"), "a man added by the maintainer must reach the reader")
    }

    func testShippedDeletionStands() {
        let (merged, _) = ShajraMerge.merge(mine: mine(), onto: shipped(), base: base())
        XCTAssertNil(find(merged.root, "p3"), "a man the maintainer removed must not come back")
    }

    // MARK: - The reader's additions

    func testReaderAdditionIsCarriedUnderItsOwnFather() {
        let (merged, report) = ShajraMerge.merge(mine: mine(), onto: shipped(), base: base())

        XCTAssertNotNil(find(merged.root, "p100"))
        XCTAssertEqual(find(merged.root, "p2")?.children.map { $0.id }, ["p100"],
                       "he must hang off the father the reader gave him")
        XCTAssertEqual(report.carried, ["MyNewSon"])
    }

    func testAdditionUnderARemovedFatherIsReportedNotPlaced() {
        // The reader added a man below p3, whom the maintainer then removed.
        let stranded = ShajraDocument(
            version: 1, pot: 1800,
            root: n("p1", "Root", [
                n("p2", "Ahmad", [n("p3", "Bilal", [n("p200", "Stranded")])]),
            ]),
            nextNumber: 201, basedOn: 1)

        let (merged, report) = ShajraMerge.merge(mine: stranded, onto: shipped(), base: base())

        XCTAssertNil(find(merged.root, "p200"),
                     "guessing at a new father would put him in the wrong family")
        XCTAssertEqual(report.orphaned, ["Stranded"], "but he must not vanish unmentioned")
    }

    // MARK: - Renames

    func testReaderRenameStandsWhereShippedLeftItAlone() {
        let (merged, report) = ShajraMerge.merge(mine: mine(), onto: shipped(), base: base())

        XCTAssertEqual(find(merged.root, "p4")?.name, "Chiragh Corrected")
        XCTAssertEqual(report.renamesKept.count, 1)
    }

    func testShippedWinsWhenBothRenamedTheSameMan() {
        let (merged, report) = ShajraMerge.merge(mine: mine(), onto: shipped(), base: base())

        XCTAssertEqual(find(merged.root, "p5")?.name, "Daud Official",
                       "the maintained copy settles a genuine disagreement")
        XCTAssertEqual(report.renamesOverridden.count, 1,
                       "and the reader is told, so they can put theirs back")
    }

    // MARK: - Deletions

    func testManDeletedByReaderReturnsIfShippedStillHasHim() {
        let (merged, report) = ShajraMerge.merge(mine: mine(), onto: shipped(), base: base())

        XCTAssertNotNil(find(merged.root, "p7"),
                        "undoing an unwanted restore beats never noticing a lost branch")
        XCTAssertEqual(report.restored, ["Faiz"])
    }

    // MARK: - Bookkeeping

    func testNextNumberTakesTheHigherOfTheTwo() {
        let (merged, _) = ShajraMerge.merge(mine: mine(), onto: shipped(), base: base())
        XCTAssertEqual(merged.nextNumber, 101, "neither side may reissue an id the other handed out")
    }

    func testBasedOnAdvancesToTheShippedVersion() {
        let (merged, _) = ShajraMerge.merge(mine: mine(), onto: shipped(), base: base())
        XCTAssertEqual(merged.basedOn, 2, "otherwise the reader is asked about this release again")
    }

    func testNoIDAppearsTwice() {
        let (merged, _) = ShajraMerge.merge(mine: mine(), onto: shipped(), base: base())

        var seen = Set<String>()
        for id in allIDs(merged.root) {
            XCTAssertTrue(seen.insert(id).inserted, "\(id) appears more than once")
        }
    }

    func testPeopleCountIsWhatTheReportClaims() {
        let (merged, report) = ShajraMerge.merge(mine: mine(), onto: shipped(), base: base())
        XCTAssertEqual(report.peopleAfter, allIDs(merged.root).count)
    }

    // MARK: - Without a snapshot

    func testTwoWayFallbackCarriesAdditionsButMakesNoRenameClaims() {
        let (merged, report) = ShajraMerge.merge(mine: mine(), onto: shipped(), base: nil)

        XCTAssertFalse(report.hadBase)
        XCTAssertNotNil(find(merged.root, "p100"), "additions are still carried")
        XCTAssertEqual(find(merged.root, "p4")?.name, "Chiragh",
                       "without a base a rename cannot be told from a correction")
        XCTAssertTrue(report.renamesKept.isEmpty && report.renamesOverridden.isEmpty,
                      "so no claim is made either way")
    }

    // MARK: - Helpers

    private func n(_ id: String, _ name: String, _ children: [Node] = []) -> Node {
        Node(id: id, name: name, children: children)
    }

    private func find(_ root: Node, _ id: String) -> Node? {
        if root.id == id { return root }
        for child in root.children {
            if let hit = find(child, id) { return hit }
        }
        return nil
    }

    private func allIDs(_ root: Node) -> [String] {
        [root.id] + root.children.flatMap { allIDs($0) }
    }
}
