import XCTest
@testable import Kaivo

@MainActor
final class BookLookTests: XCTestCase {
    /// The books' reading view reads and writes the look of the articles.
    func testTheBooksUseTheLookOfTheArticles() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "BookLookTests"))
        defaults.removePersistentDomain(forName: "BookLookTests")
        defaults.set(2, forKey: StoredReaderLook.stepKey)
        defaults.set("easy", forKey: "readerFace")
        defaults.set(["_view": ["mode": "scroll"]], forKey: "bookPlaces")
        var look = BookLook.read(defaults)
        XCTAssertEqual(look["size"] as? Int, 2 - ReaderLook.steps.lowerBound)
        XCTAssertEqual(look["face"] as? String, "easy")
        XCTAssertEqual(look["mode"] as? String, "scroll")
        XCTAssertEqual(BookLook.sizes().count, ReaderLook.steps.count)

        BookLook.keep(["size": 0, "face": "sans", "spacing": "airy", "ground": "paper", "mode": "pages"], defaults)
        XCTAssertEqual(defaults.integer(forKey: StoredReaderLook.stepKey), ReaderLook.steps.lowerBound)
        BookLook.keep(["size": 99, "face": "comic"], defaults)
        look = BookLook.read(defaults)
        XCTAssertEqual(look["size"] as? Int, ReaderLook.steps.count - 1)
        XCTAssertEqual(look["face"] as? String, "sans")
        XCTAssertEqual(look["ground"] as? String, "paper")
        XCTAssertEqual(look["mode"] as? String, "pages")
    }

    /// A book carries the topics of its briefing; the chosen topics and the search narrow the books as they do the articles.
    func testTopicsNarrowTheBooks() throws {
        let cards = try JSONDecoder().decode([BookCard].self, from: Data("""
        [{"id":"a","title":"Wells","authors":["Quell"],"size":1,"briefing":{"known":true,"tags":["Science","Water","🌐 en"]}},
         {"id":"b","title":"Ropes","size":1}]
        """.utf8))
        XCTAssertEqual(cards[0].topics, ["Science", "Water"])
        func left(_ chosen: [String], either: Bool = false, search: String = "") -> [String] {
            BookCard.narrowed(cards, to: chosen, either: either, search: search).map(\.id)
        }
        XCTAssertEqual(left([]), ["a", "b"])
        XCTAssertEqual(left(["Water"]), ["a"])
        XCTAssertEqual(left(["Water", "Sand"]), [])
        XCTAssertEqual(left(["Water", "Sand"], either: true), ["a"])
        XCTAssertEqual(left([], search: "water"), ["a"])
        XCTAssertEqual(left([], search: "rope"), ["b"])
    }
}
