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
}
