import XCTest
@testable import Kaivo

final class MonthGroupsTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func article(_ id: String, _ saved: String?) -> Article {
        let date = saved.flatMap { ISO8601DateFormatter().date(from: $0) } ?? .distantPast
        return Article(id: id, title: id, host: "h", tags: [], words: 1, savedAt: date)
    }

    func testMonthsComeNewestFirstAndEachHoldsItsOwn() {
        let groups = Months.group([article("a", "2026-10-03T10:00:00Z"), article("b", "2026-11-20T10:00:00Z"),
                                   article("c", "2026-11-02T10:00:00Z"), article("d", "2025-12-31T23:00:00Z")], calendar: calendar)
        XCTAssertEqual(groups.map(\.id), ["2026-11", "2026-10", "2025-12"])
        XCTAssertEqual(groups[0].articles.map(\.id), ["b", "c"], "newest first inside a month")
        XCTAssertEqual(groups.map(\.articles.count), [2, 1, 1])
    }

    func testArticlesWithoutADateStandLastInAGroupOfTheirOwn() {
        let groups = Months.group([article("x", nil), article("a", "2026-11-02T10:00:00Z"), article("y", nil)], calendar: calendar)
        XCTAssertEqual(groups.map(\.id), ["2026-11", Months.undated])
        XCTAssertNil(groups.last?.start)
        XCTAssertEqual(groups.last?.articles.map(\.id), ["x", "y"], "in the order they came")
    }

    func testNothingGivesNoGroups() {
        XCTAssertTrue(Months.group([], calendar: calendar).isEmpty)
    }

    func testTheStartOfAMonthIsItsFirstDay() {
        let group = Months.group([article("a", "2026-11-20T10:00:00Z")], calendar: calendar)[0]
        XCTAssertEqual(calendar.dateComponents([.year, .month, .day], from: group.start!), DateComponents(year: 2026, month: 11, day: 1))
    }

    func testTheFingerMovesThroughAMonthArticleByArticle() {
        let groups = Months.group([article("a", "2026-11-20T10:00:00Z"), article("b", "2026-11-10T10:00:00Z"),
                                   article("c", "2026-10-03T10:00:00Z")], calendar: calendar)
        // three lines: the year, November, October
        XCTAssertEqual(TimelineScrubber.spot(at: 0, in: groups).article, 0)
        let early = TimelineScrubber.spot(at: 0.40, in: groups), late = TimelineScrubber.spot(at: 0.60, in: groups)
        XCTAssertEqual([early.group, early.article, late.group, late.article], [0, 0, 0, 1])
        XCTAssertEqual(early.within, 0.4, accuracy: 0.001)
        XCTAssertEqual(TimelineScrubber.spot(at: 1.2, in: groups).group, 1)
    }
}
