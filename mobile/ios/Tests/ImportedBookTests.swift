import XCTest
@testable import Kaivo

@MainActor
final class ImportedBookTests: XCTestCase {
    func testTheSameFileIsTheSameBook() {
        let a = Shelf.card(for: Data("one".utf8), name: "A")
        XCTAssertEqual(a.id, Shelf.card(for: Data("one".utf8), name: "B").id)
        XCTAssertNotEqual(a.id, Shelf.card(for: Data("two".utf8), name: "A").id)
        XCTAssertEqual(a.id.count, 32)
        XCTAssertNotNil(BookFiles.url(in: Shelf.ownFolder, id: a.id))
    }

    func testABookFromAnotherAppIsKeptOrOnlyRead() async throws {
        let shelf = Shelf(sync: { nil })
        let file = FileManager.default.temporaryDirectory.appending(path: "Piranesi-\(UUID().uuidString).epub")
        try Data("not really an epub \(UUID())".utf8).write(to: file)
        let once = try shelf.open(file: file, keeping: false)
        XCTAssertFalse(shelf.isImported(once.id))
        let kept = try shelf.open(file: file, keeping: true)
        XCTAssertTrue(shelf.isImported(kept.id))
        XCTAssertTrue(shelf.books.contains { $0.id == kept.id })
        XCTAssertNotNil(shelf.file(kept.id))
        // no library behind it: nothing to mark, and the reader is told so
        let marks = try JSONSerialization.jsonObject(with: try await shelf.marks(kept.id)) as? [String: Any]
        XCTAssertEqual(marks?["writes"] as? Bool, false)
        shelf.remove(kept.id)
        XCTAssertFalse(shelf.isImported(kept.id))
        XCTAssertNil(shelf.file(kept.id))
    }
}
