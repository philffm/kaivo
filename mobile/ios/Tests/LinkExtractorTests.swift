import XCTest
@testable import Kaivo

final class LinkExtractorTests: XCTestCase {
    private let base = "https://news.example/story/1"

    func testASourceIsWhatASentenceCitesOrAPaper() {
        let html = """
        <p>The city grew fast. According to <a href="https://stats.example/report/2026">the census report</a>, it doubled.</p>
        <p>A longer paragraph about a thing that mentions <a href="https://blog.example/post">a blog post</a> in passing, with more words after it.</p>
        <p>See the <a href="https://doi.org/10.1000/xyz">paper</a>.</p>
        <ul><li><a href="https://lists.example/page">Another page</a></li></ul>
        """
        let links = LinkExtractor.links(in: html, base: base)
        XCTAssertEqual(links.map(\.url), ["https://stats.example/report/2026", "https://doi.org/10.1000/xyz", "https://blog.example/post", "https://lists.example/page"])
        XCTAssertEqual(links.map(\.kind), [.source, .source, .mention, .other], "sources first, then the running text, then the rest")
        XCTAssertEqual(links[0].context, "According to the census report, it doubled.")
        XCTAssertEqual(links[0].title, "the census report")
    }

    func testWhatIsNoSourceIsLeftOut() {
        let html = """
        <a href="#top">top</a><a href="mailto:a@b.c">mail</a><a href="https://facebook.com/share">share</a>
        <a href="https://site.example/">home</a><a href="https://site.example/login">login</a><a href="https://site.example/pic.png">pic</a>
        <a href="/story/1?utm_source=x">itself</a><a href="https://site.example/tag/news">tag</a>
        <a href="https://good.example/a/b">good</a>
        """
        XCTAssertEqual(LinkExtractor.links(in: html, base: base).map(\.url), ["https://good.example/a/b"])
    }

    func testTheSameLinkTwiceIsOneAndTheStrongerReadingStays() {
        let html = """
        <p>Somewhere a long paragraph mentions <a href="https://x.example/p?utm_campaign=a">this page</a> with enough words around it to count as prose.</p>
        <p>Research shows <a href="https://x.example/p">this page</a> is cited as evidence in the second paragraph here.</p>
        """
        let links = LinkExtractor.links(in: html, base: base)
        XCTAssertEqual(links.count, 1)
        XCTAssertEqual(links[0].kind, .source)
    }

    func testRelativeLinksAreResolvedAndTheListIsCut() {
        let many = (0..<50).map { "<p>Item number \($0) is a link to <a href=\"/p/\($0)\">page \($0)</a> inside a paragraph of some length.</p>" }.joined()
        let links = LinkExtractor.links(in: many, base: "https://news.example/story/1", max: 5)
        XCTAssertEqual(links.map(\.url).first, "https://news.example/p/0")
        XCTAssertEqual(links.count, 5)
        XCTAssertTrue(LinkExtractor.links(in: "", base: base).isEmpty)
    }
}
