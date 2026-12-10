import XCTest

/// Scrolls an article while the profiler runs: `node mobile/ios/scripts/sync-test-server.mjs --articles=60 --out=<file>`, then
/// TEST_RUNNER_KAIVO_READ_UI=<file>.
final class ReaderScrollTests: XCTestCase {
    @MainActor
    func testScrollingAnArticle() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let file = environment["KAIVO_READ_UI"] else { throw XCTSkip("only on request") }
        let info = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: file))) as? [String: Any])
        let code = try XCTUnwrap(URL(string: try XCTUnwrap(info["code"] as? String)))
        let passphrase = try XCTUnwrap(info["passphrase"] as? String)
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE", "-KaivoStartTab", "library"]
        app.launch()
        app.open(code)
        let field = app.secureTextFields["passphrase"]
        XCTAssertTrue(field.waitForExistence(timeout: 20))
        field.tap()
        field.typeText(passphrase)
        app.buttons["Verbinden"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Alles aktuell"].waitForExistence(timeout: 120))
        app.terminate()
        app.launch()
        let row = app.cells.firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 30), "no article row")
        row.tap()
        Thread.sleep(forTimeInterval: 8)   // the profiler attaches
        let start = Date()
        for _ in 0..<12 { app.swipeUp(velocity: .fast) }
        for _ in 0..<12 { app.swipeDown(velocity: .fast) }
        for _ in 0..<12 { app.swipeUp(velocity: .slow) }
        Thread.sleep(forTimeInterval: 3)
        print("SCROLL took \(Date().timeIntervalSince(start)) s")
    }
}
