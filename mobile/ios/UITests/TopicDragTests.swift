import XCTest

/// Topics pulled onto each other, and the timeline's month name going away again, with pictures. Only on request:
/// TEST_RUNNER_KAIVO_TOPICS=<folder>.
final class TopicDragTests: XCTestCase {
    @MainActor
    func testPullTopicsTogetherAndScrub() throws {
        guard let folder = ProcessInfo.processInfo.environment["KAIVO_TOPICS"] else { throw XCTSkip("only on request") }
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-KaivoScreenshots", "YES", "-KaivoSpread", "YES", "-KaivoStartTab", "library"]
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 60))
        Thread.sleep(forTimeInterval: 5)
        func shot(_ name: String) throws {
            try XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))
        }
        let bubbles = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Topic '"))
        XCTAssertGreaterThan(bubbles.count, 2)
        try shot("1-top")
        let from = bubbles.element(boundBy: 1), to = bubbles.element(boundBy: 0)
        from.press(forDuration: 0.6, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.4)
        Thread.sleep(forTimeInterval: 1)
        try shot("2-choice")
        let either = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Either topic · '")).firstMatch
        XCTAssertTrue(either.waitForExistence(timeout: 3), "the choice after the pull")
        either.tap()
        Thread.sleep(forTimeInterval: 1.5)
        try shot("3-either")
        let join = app.segmentedControls["net-join"]
        XCTAssertTrue(join.exists)
        join.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Both topics'")).firstMatch.tap()
        Thread.sleep(forTimeInterval: 1.5)
        try shot("4-both")
        app.buttons["All topics"].tap()
        Thread.sleep(forTimeInterval: 1.5)
        // a tap still chooses, and a swipe that begins on a bubble still scrolls
        bubbles.element(boundBy: 0).swipeUp()
        Thread.sleep(forTimeInterval: 0.3)
        try shot("5-scrolled")
        XCTAssertFalse(app.segmentedControls["net-join"].exists, "a swipe chooses nothing")
        let timeline = app.descendants(matching: .any)["Timeline"].firstMatch
        XCTAssertTrue(timeline.exists)
        timeline.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
            .press(forDuration: 0.1, thenDragTo: timeline.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.03)), withVelocity: .slow, thenHoldForDuration: 0.2)
        Thread.sleep(forTimeInterval: 2)
        try shot("6-after-timeline")
    }
}
