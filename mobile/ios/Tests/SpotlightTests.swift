import XCTest
@testable import Kaivo

@MainActor
final class SpotlightTests: XCTestCase {
    func testAResultLeadsToItsArticle() {
        XCTAssertEqual(SpotlightIndex.article(of: "article:abc123"), "abc123")
        XCTAssertEqual(SpotlightIndex.article(of: "note:abc123|n-9"), "abc123")
        XCTAssertNil(SpotlightIndex.article(of: "something else"))
    }

    func testAnArticleWindowCanBeKept() throws {
        let window = ArticleWindow(id: "abc")
        let data = try JSONEncoder().encode(window)
        XCTAssertEqual(try JSONDecoder().decode(ArticleWindow.self, from: data), window)
    }
}
