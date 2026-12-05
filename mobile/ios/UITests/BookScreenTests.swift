import XCTest

/// The books of a library, tried by hand with the test server: `node mobile/ios/scripts/sync-test-server.mjs
/// --articles=12 --book=<file.epub> --out=<file>`, then TEST_RUNNER_KAIVO_BOOKS_UI=<file> and
/// TEST_RUNNER_KAIVO_SHOTS_TO=<folder>.
final class BookScreenTests: XCTestCase {
    @MainActor
    func testShelfAndReader() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let file = environment["KAIVO_BOOKS_UI"], let folder = environment["KAIVO_SHOTS_TO"] else { throw XCTSkip("only on request") }
        let info = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: file))) as? [String: Any])
        let code = try XCTUnwrap(URL(string: try XCTUnwrap(info["code"] as? String)))
        let passphrase = try XCTUnwrap(info["passphrase"] as? String)
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE", "-KaivoStartTab", "library"]
        app.launch()
        func shot(_ name: String, after seconds: Double = 1.5) {
            Thread.sleep(forTimeInterval: seconds)
            XCTAssertNoThrow(try XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(folder)/\(name).png")))
        }
        func press(_ label: String) {
            XCTAssertTrue(app.buttons[label].firstMatch.waitForExistence(timeout: 10), "\(label) is missing")
            app.buttons[label].firstMatch.tap()
        }
        app.open(code)
        let field = app.secureTextFields["passphrase"]
        XCTAssertTrue(field.waitForExistence(timeout: 20))
        field.tap()
        field.typeText(passphrase)
        press("Verbinden")
        XCTAssertTrue(app.staticTexts["Alles aktuell"].waitForExistence(timeout: 60))
        // highlights made in a book go to the library only where the phone writes back
        let write = app.switches["write-back"].firstMatch
        for _ in 0..<3 where !write.isHittable { app.swipeUp() }
        shot("a-connected")
        // the switch sits at the trailing end of its row
        write.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        shot("a-asked", after: 2)
        let yes = app.buttons["Backup ist gemacht, einschalten"]
        XCTAssertTrue(yes.waitForExistence(timeout: 10))
        for _ in 0..<3 where !yes.isHittable { app.swipeUp() }
        yes.tap()
        shot("a-switched", after: 5)
        // back to the library the short way
        app.terminate()
        app.launch()
        let book = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'book-' AND identifier != 'book-read'")).firstMatch
        XCTAssertTrue(book.waitForExistence(timeout: 30), "no shelf")
        shot("b1-shelf", after: 2)
        book.tap()
        XCTAssertTrue(app.buttons["book-read"].waitForExistence(timeout: 10))
        shot("b2-sheet")
        app.buttons["book-read"].tap()
        let words = app.webViews.staticTexts.containing(NSPredicate(format: "label CONTAINS 'never drawn'")).firstMatch
        XCTAssertTrue(words.waitForExistence(timeout: 30), "the book does not open")
        shot("b3-reader")
        let line = app.webViews.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Paragraph 3 '")).firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 10))
        line.press(forDuration: 1.2)
        shot("b4-selected")
        // in the system's own menu at the words. Here a long press only selects them; a tap on the selection opens the menu.
        let mark = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Markieren")).firstMatch
        if !mark.waitForExistence(timeout: 3) { line.tap() }
        XCTAssertTrue(mark.waitForExistence(timeout: 10), "no way to highlight")
        mark.tap()
        shot("b5-marked", after: 2)
        // pages: a swipe turns one, and back
        let counted = app.webViews.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Seite 2 '")).firstMatch
        app.webViews.firstMatch.swipeLeft()
        XCTAssertTrue(counted.waitForExistence(timeout: 5), "the swipe turned no page")
        // a turned page puts the bar and the button away; a tap on the text brings them back
        let menu = app.buttons["reader-menu"]
        XCTAssertTrue(menu.waitForNonExistence(timeout: 5), "the bars stay while reading")
        shot("b5b-next", after: 1)
        app.webViews.firstMatch.swipeRight()
        XCTAssertTrue(app.webViews.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Seite 1 '")).firstMatch.waitForExistence(timeout: 5))
        app.webViews.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.82)).tap()
        XCTAssertTrue(menu.waitForExistence(timeout: 5), "a tap brings no bars back")
        shot("b5c-bars")
        menu.tap()
        shot("b5d-text")
        press("Scrollen")
        shot("b5e-scroll")
        press("Seiten")
        press("Markierungen")
        shot("b5f-marks")
        press("Inhalt")
        shot("b5g-contents")
        // a chapter of the list leads there and closes the menu
        app.buttons.containing(NSPredicate(format: "label CONTAINS 'The first well'")).element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["book-back"].waitForExistence(timeout: 5))
        shot("b5h-there")
        app.buttons["book-back"].tap()
        XCTAssertTrue(app.buttons["book-read"].waitForExistence(timeout: 10), "back does not close the book")
        shot("b6-back")
        app.buttons["book-read"].tap()
        XCTAssertTrue(words.waitForExistence(timeout: 30), "the book does not open a second time")
        shot("b7-again", after: 3)
    }
}
