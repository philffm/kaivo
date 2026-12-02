import XCTest
@testable import Kaivo

final class ArticleSearchTests: XCTestCase {
    private func article(_ id: String, _ paragraphs: [String]) -> Article {
        Article(id: id, title: id, host: "h", tags: [], words: 1, savedAt: .now,
                passages: paragraphs.map { Passage(kind: .text, text: $0) })
    }

    func testEveryWordMustBeInTheText_inAnyOrder_ignoringCaseAndAccents() {
        let articles = [article("a", ["Der Darm und seine Bakterien.", "Mehr über Ernährung."]),
                        article("b", ["Nur von Bakterien die Rede."]),
                        article("c", ["Nothing about it"])]
        XCTAssertEqual(ArticleSearch.inText(articles, words: "bakterien darm").map(\.id), ["a"])
        XCTAssertEqual(ArticleSearch.inText(articles, words: "BAKTERIEN").map(\.id), ["a", "b"])
        XCTAssertEqual(ArticleSearch.inText(articles, words: "ernahrung").map(\.id), ["a"], "accents do not count")
        XCTAssertTrue(ArticleSearch.inText(articles, words: "   ").isEmpty)
        XCTAssertTrue(ArticleSearch.inText(articles, words: "zebra").isEmpty)
    }

    func testPicturesAreNotSearched() {
        var a = article("a", [])
        a.passages = [Passage(kind: .image, text: "a gut bacteria diagram")]
        XCTAssertTrue(ArticleSearch.inText([a], words: "bacteria").isEmpty)
    }

    func testTheLimitStopsTheSearch() {
        let many = (0..<10).map { article("a\($0)", ["gut bacteria"]) }
        XCTAssertEqual(ArticleSearch.inText(many, words: "gut", limit: 3).count, 3)
    }

    func testTheSnippetIsCutAtWordsWithDotsWhereTheTextGoesOn() {
        let text = String(repeating: "alpha beta ", count: 20) + "the needle is here " + String(repeating: "gamma delta ", count: 20)
        let snippet = ArticleSearch.snippet(in: text, around: "needle", radius: 30)
        XCTAssertTrue(snippet.hasPrefix("…") && snippet.hasSuffix("…"))
        XCTAssertTrue(snippet.contains("needle"))
        XCTAssertLessThan(snippet.count, 90)
        XCTAssertFalse(snippet.dropFirst().hasPrefix(" "), "starts at a word")
        XCTAssertEqual(ArticleSearch.snippet(in: "short needle text", around: "needle"), "short needle text", "nothing cut, no dots")
    }

    func testSnippetWithoutTheWordIsTheStart() {
        XCTAssertEqual(ArticleSearch.snippet(in: "abc", around: "zzz"), "abc")
    }
}
