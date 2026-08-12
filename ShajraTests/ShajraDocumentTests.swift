//
//  ShajraDocumentTests.swift
//  ShajraTests
//
//  Reading and writing the file. The writer's output is kept in git, so it has
//  to be the same bytes every time or a diff stops meaning anything.
//

import XCTest
@testable import Family

final class ShajraDocumentTests: XCTestCase {

    private let sample = """
    {
      "version": 1,
      "pot": 1800,
      "nextID": 4,
      "root": {
        "id": "p001",
        "name": "Root",
        "children": [
          {
            "id": "p002",
            "name": "Elder"
          },
          {
            "id": "p003",
            "name": "Younger"
          }
        ]
      }
    }
    """

    private func decode(_ text: String) throws -> ShajraDocument {
        try JSONDecoder().decode(ShajraDocument.self, from: Data(text.utf8))
    }

    // MARK: - Writing

    func testWritingTwiceGivesTheSameBytes() throws {
        let once = Shajra.text(for: try decode(sample))
        let twice = Shajra.text(for: try decode(once))

        XCTAssertEqual(once, twice, "a file kept in git must serialise identically every time")
    }

    func testWriterReproducesWhatItRead() throws {
        XCTAssertEqual(Shajra.text(for: try decode(sample)), sample + "\n")
    }

    func testAManWithNoSonsHasNoChildrenKey() throws {
        let text = Shajra.text(for: try decode(sample))
        XCTAssertFalse(text.contains("\"children\": []"),
                       "empty arrays would add noise to 150-odd leaves")
    }

    func testBasedOnIsWrittenOnlyWhenSet() throws {
        var document = try decode(sample)
        XCTAssertFalse(Shajra.text(for: document).contains("basedOn"),
                       "the shipped tree has never been forked from anything")

        document.basedOn = 3
        XCTAssertTrue(Shajra.text(for: document).contains("\"basedOn\": 3"))
    }

    func testPotIsWrittenWithoutATrailingPointZero() throws {
        XCTAssertTrue(Shajra.text(for: try decode(sample)).contains("\"pot\": 1800,"))
    }

    func testQuotesAndBackslashesInANameSurviveARoundTrip() throws {
        var document = try decode(sample)
        document.root.children[0].name = #"Some "Nick" \ Name"#

        let reread = try decode(Shajra.text(for: document))
        XCTAssertEqual(reread.root.children[0].name, #"Some "Nick" \ Name"#)
    }

    // MARK: - Reading

    func testAManAddedByHandWithNoIDIsGivenOne() throws {
        // Somebody typed a son into the file and left the id off.
        let text = sample.replacingOccurrences(of: "\"id\": \"p003\",", with: "")

        let document = try decode(text)
        let younger = document.root.children[1]

        XCTAssertEqual(younger.name, "Younger")
        XCTAssertFalse(younger.id.isEmpty, "a hand-edited file must still load")
        XCTAssertNotEqual(younger.id, document.root.children[0].id,
                          "and the minted id must not collide with his brother's")
    }

    func testNextIDStartsAboveTheHighestInUseWhenTheFileHasNone() throws {
        let text = sample.replacingOccurrences(of: "\"nextID\": 4,\n  ", with: "")
        XCTAssertEqual(try decode(text).nextNumber, 4, "reissuing p003 would collide")
    }

    func testNextIDIsRaisedIfTheFileUnderstatesIt() throws {
        let text = sample.replacingOccurrences(of: "\"nextID\": 4", with: "\"nextID\": 2")
        XCTAssertEqual(try decode(text).nextNumber, 4)
    }

    func testAMalformedFileNamesThePositionOfTheTrouble() throws {
        let broken = sample.replacingOccurrences(of: "\"name\": \"Younger\"", with: "\"name\": 7")

        do {
            _ = try decode(broken)
            XCTFail("a number where a name belongs should not decode")
        } catch let error as DecodingError {
            let path = error.pathDescription
            XCTAssertTrue(path.contains("children") && path.contains("name"),
                          "the reader needs pointing at the man, not the document: got \(path)")
        }
    }
}

private extension DecodingError {
    var pathDescription: String {
        let context: DecodingError.Context
        switch self {
        case .keyNotFound(_, let ctx), .typeMismatch(_, let ctx),
             .valueNotFound(_, let ctx), .dataCorrupted(let ctx):
            context = ctx
        @unknown default:
            return ""
        }
        return context.codingPath.map { $0.stringValue }.joined(separator: ".")
    }
}
