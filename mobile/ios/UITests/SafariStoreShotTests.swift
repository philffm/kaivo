import XCTest

/// The Kaivou extension in Safari for the App Store pictures: switches the extension on in Settings (a fresh store simulator
/// has it off), opens the page named by TEST_RUNNER_KAIVO_PAGE and then the extension's own panel. Skipped unless
/// TEST_RUNNER_KAIVO_SHOTS names a folder and TEST_RUNNER_KAIVO_PAGE a page.
final class SafariStoreShotTests: XCTestCase {
    @MainActor
    func testSafariShot() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let folder = environment["KAIVO_SHOTS"], let page = environment["KAIVO_PAGE"].flatMap(URL.init(string:)) else {
            throw XCTSkip("only for the store pictures")
        }
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        func shot(_ name: String, after seconds: Double = 2) {
            Thread.sleep(forTimeInterval: seconds)
            try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))
        }

        // Settings › Apps › Safari › Extensions › Kaivou: on, and allowed on every website
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        settings.terminate()
        settings.activate()
        func open(_ label: String, in app: XCUIApplication = settings) -> Bool {
            let cell = app.cells.containing(.staticText, identifier: label).firstMatch
            // a cell off screen reports an endless frame, and asking it whether it can be tapped fails the test
            func shown() -> Bool { cell.exists && cell.frame.minY.isFinite && cell.frame.height > 0 && app.frame.contains(cell.frame) }
            for _ in 0..<8 where !shown() { app.swipeUp() }
            guard shown() else { return false }
            cell.tap()
            return true
        }
        // best effort: a simulator that had the extension on before keeps it (the Duo does)
        if open("Apps") {
            let search = settings.searchFields.firstMatch
            if search.waitForExistence(timeout: 3) { search.tap(); search.typeText("Safari") }
        }
        if open("Safari"), open("Extensions"), open("Kaivou") {
        let toggle = settings.switches.firstMatch
        if toggle.waitForExistence(timeout: 5), (toggle.value as? String) == "0" { toggle.tap() }
        Thread.sleep(forTimeInterval: 1)
        if open("All Websites") || open("Other Websites") {
            let allow = settings.cells.containing(.staticText, identifier: "Allow").firstMatch
            if allow.waitForExistence(timeout: 5) { allow.tap() }
        }
        }
        shot("safari-settings", after: 1)

        // the page in Safari, then the extension's panel from the page menu
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        // Safari (and the extension in it) in the picture's language, without changing the whole device
        if let language = environment["KAIVO_LANG"] {
            safari.terminate()
            safari.launchArguments = ["-AppleLanguages", "(\(language))", "-AppleLocale", environment["KAIVO_REGION"] ?? language]
            safari.launch()
        }
        safari.open(page)
        XCTAssertTrue(safari.webViews.firstMatch.waitForExistence(timeout: 30))
        shot("safari-page", after: 4)
        // mark the first sentence on the page with Kaivou, then select the next one: Kaivou's bar stands over it
        func at(_ x: Double, _ y: Double) -> XCUICoordinate { safari.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }
        func select(from a: (Double, Double), to b: (Double, Double)) {
            at(a.0, a.1).press(forDuration: 1.0)
            Thread.sleep(forTimeInterval: 1.2)
            at(a.0 + 0.02, a.1).press(forDuration: 0.15, thenDragTo: at(b.0, b.1), withVelocity: .slow, thenHoldForDuration: 0.3)
            Thread.sleep(forTimeInterval: 1.4)
        }
        let first = (Double(environment["KAIVO_MARK_X"] ?? "0.05")!, Double(environment["KAIVO_MARK_Y"] ?? "0.31")!)
        select(from: first, to: (0.66, first.1 + 0.127))
        let highlight = safari.buttons["Highlight"].firstMatch
        if highlight.waitForExistence(timeout: 8) {
            highlight.tap()
            shot("safari-marked", after: 2)
        }
        select(from: (0.05, first.1 + 0.28), to: (0.7, first.1 + 0.324))
        shot("safari", after: 1.5)
    }
}
