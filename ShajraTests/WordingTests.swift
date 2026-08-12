//
//  WordingTests.swift
//  ShajraTests
//
//  Guards on counted(), which puts a number next to its noun. The rule is one
//  line, but it is read on the delete confirmation -- the one screen where a
//  reader is asked to destroy something and most needs to trust what it says --
//  and it was got wrong in three places before it was written down once.
//

import XCTest
@testable import Family

final class WordingTests: XCTestCase {

    // MARK: - The case that was wrong

    /// A man with a single son is the ordinary shape at the foot of this tree,
    /// so "1 sons" was the wording most readers met.
    func testOneTakesTheSingular() {
        XCTAssertEqual(counted(1, "son", "sons"), "1 son")
        XCTAssertEqual(counted(1, "man", "men"), "1 man")
        XCTAssertEqual(counted(1, "match", "matches"), "1 match")
    }

    /// An only son who is himself childless makes both counts on the delete
    /// confirmation 1, so the sentence has to hold two singulars at once.
    func testBothCountsCanBeOneAtOnce() {
        let sons = counted(1, "son", "sons")
        let below = counted(1, "man", "men")
        XCTAssertEqual("He has \(sons), and \(below) below him altogether.",
                       "He has 1 son, and 1 man below him altogether.")
    }

    // MARK: - Everything else

    func testEveryOtherCountTakesThePlural() {
        XCTAssertEqual(counted(2, "son", "sons"), "2 sons")
        XCTAssertEqual(counted(5, "son", "sons"), "5 sons")
        XCTAssertEqual(counted(99, "man", "men"), "99 men")
        XCTAssertEqual(counted(266, "man", "men"), "266 men")
    }

    /// Nothing says "0 sons" today -- the confirmation says "no sons recorded"
    /// before it gets here -- but zero is plural if it ever does.
    func testNoneTakesThePlural() {
        XCTAssertEqual(counted(0, "man", "men"), "0 men")
    }
}
