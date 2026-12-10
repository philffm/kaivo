import XCTest

/// How long the tab bar takes to answer while the library is being read: `node mobile/ios/scripts/sync-test-server.mjs
/// --articles=600 --out=<file>`, then TEST_RUNNER_KAIVO_TABS_UI=<file> and TEST_RUNNER_KAIVO_SHOTS_TO=<folder>. The
/// numbers go to <folder>/tabs.txt.
final class TabSwitchTests: XCTestCase {
    @MainActor
    func testTheTabBarAnswersWhileTheLibraryLoads() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let file = environment["KAIVO_TABS_UI"], let folder = environment["KAIVO_SHOTS_TO"] else { throw XCTSkip("only on request") }
        let info = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: file))) as? [String: Any])
        let code = try XCTUnwrap(URL(string: try XCTUnwrap(info["code"] as? String)))
        let passphrase = try XCTUnwrap(info["passphrase"] as? String)
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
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

        var lines: [String] = []
        func run(_ name: String) {
            let bar = app.tabBars.firstMatch
            XCTAssertTrue(bar.waitForExistence(timeout: 30))
            var times: [Double] = []
            for round in 0..<6 {
                for index in [1, 2, 3, 0] {
                    let button = bar.buttons.element(boundBy: index)
                    let start = Date()
                    button.tap()
                    let selected = NSPredicate(format: "isSelected == true")
                    wait(for: [XCTNSPredicateExpectation(predicate: selected, object: button)], timeout: 30)
                    let took = Date().timeIntervalSince(start)
                    times.append(took)
                    lines.append(String(format: "%@ round %d tab %d: %.2f s", name, round, index, took))
                }
            }
            lines.append(String(format: "%@: slowest %.2f s, mean %.2f s", name, times.max() ?? 0, times.reduce(0, +) / Double(max(times.count, 1))))
        }
        // right after the start, while the library is read, and again once it is quiet
        app.terminate()
        app.launch()
        run("start")
        Thread.sleep(forTimeInterval: 20)
        run("quiet")
        try lines.joined(separator: "\n").write(toFile: "\(folder)/tabs.txt", atomically: true, encoding: .utf8)
    }
}
