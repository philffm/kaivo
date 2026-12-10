import XCTest

/// The Kaivo extension in Safari on the folded iPhone Duo: mark a sentence, comment on a word, find both in Kaivo's
/// notes. Needs the extension switched on and allowed, and a fresh demo page already open in Safari.
/// Skipped without TEST_RUNNER_KAIVO_MARKS. Recorded by videos/scripts/ios-duo-safari.mjs, which places the demo page:
/// the positions below are fractions of the outer display for that page's layout.
final class SafariFlowTests: XCTestCase {
    private var marks: [String] = []
    private var marksPath = ""

    private func mark(_ name: String) {
        marks.append("\(name) \(Date().timeIntervalSince1970)")
        try? marks.joined(separator: "\n").write(toFile: marksPath, atomically: true, encoding: .utf8)
    }

    private func pause(_ seconds: Double) { Thread.sleep(forTimeInterval: seconds) }

    @MainActor
    func testReadAndMark() throws {
        continueAfterFailure = false
        guard let path = ProcessInfo.processInfo.environment["KAIVO_FLOW_MARKS"] else { throw XCTSkip("only for the recording") }
        marksPath = path
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        safari.activate()
        let page = safari.webViews.firstMatch
        XCTAssertTrue(page.waitForExistence(timeout: 60))
        func at(_ x: Double, _ y: Double) -> XCUICoordinate { safari.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }
        func button(_ name: String) -> XCUIElement {
            let b = safari.buttons[name].firstMatch
            XCTAssertTrue(b.waitForExistence(timeout: 15), "button \(name)")
            return b
        }
        pause(1.5)
        mark("start")
        pause(2.2)

        // a sentence: select its first word, pull the handle to its end, keep it
        mark("select")
        at(0.11, 0.465).press(forDuration: 1.0)
        pause(1.4)
        at(0.232, 0.49).press(forDuration: 0.15, thenDragTo: at(0.73, 0.49), withVelocity: .slow, thenHoldForDuration: 0.3)
        pause(1.4)
        mark("highlight")
        button("Highlight").tap()
        pause(2.2)

        // a word with a thought attached
        mark("comment")
        at(0.36, 0.717).press(forDuration: 1.0)
        pause(1.2)
        button("Highlight and comment").tap()
        pause(1.0)
        let field = safari.textViews["Comment"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        let save = button("Save")
        // the very first use of a keyboard can swallow the text (its introduction): then type again
        for _ in 0..<3 where !save.isEnabled {
            field.tap()
            pause(0.6)
            field.typeText("Breakfast, now with newsletters #toast")
            pause(1.0)
        }
        XCTAssertTrue(save.isEnabled, "the comment is typed")
        save.tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 10), "the comment box closes after saving")
        pause(1.8)

        // Kaivo from Safari's page menu: everything marked is in Notes
        mark("menu")
        button("MoreMenuButton").tap()
        pause(1.2)
        mark("kaivo")
        // the extension's short name: "Kaivo Hub" since the rename, "Kaivo" in older builds
        let hub = safari.buttons["Kaivo Hub"].firstMatch
        (hub.waitForExistence(timeout: 5) ? hub : button("Kaivo")).tap()
        pause(3.0)
        // the sheet opens on "Page" (a set-up card without a provider): go to Notes first, the tab bar is in the half sheet
        let firstTab = safari.buttons["Notes"].firstMatch
        if firstTab.waitForExistence(timeout: 3) && firstTab.isHittable { firstTab.tap() } else { at(0.56, 0.945).tap() }
        pause(1.2)
        // the sheet opens at half height: pull it up by its top edge so Kaivo fills the screen
        mark("expand")
        at(0.5, 0.43).press(forDuration: 0.1, thenDragTo: at(0.5, 0.04), withVelocity: .slow, thenHoldForDuration: 0.2)
        pause(1.8)
        mark("notes")
        // "Everything": a switch in older builds, a menu button since the notes got their own toolbar
        let notesFilter = safari.descendants(matching: .any).matching(identifier: "Everything").firstMatch
        // the other screens are in the page too, only off to the side: "exists" says nothing, it has to be hittable
        // the tab bar: Feeds · Page · Library · Notes · More (older builds: Feeds · Summarize · History · Notes)
        let notesTab = safari.buttons["Notes"].firstMatch
        if notesTab.waitForExistence(timeout: 3) && notesTab.isHittable { notesTab.tap(); pause(2.5) }
        for y in [0.945, 0.955, 0.93, 0.945] where !(notesFilter.exists && notesFilter.isHittable) {
            at(0.56, y).tap()
            pause(2.5)
        }
        XCTAssertTrue(notesFilter.exists && notesFilter.isHittable, "Kaivo's Notes tab is open")
        pause(1.6)
        mark("list")
        at(0.4, 0.88).press(forDuration: 0.05, thenDragTo: at(0.4, 0.62), withVelocity: .slow, thenHoldForDuration: 0.1)
        pause(3.0)
        mark("end")
        pause(1.5)
    }

    /// Removes every highlight in Kaivo's Notes (left over from earlier takes) so the next take starts clean.
    /// Skipped without KAIVO_CLEAN; run before the recording.
    @MainActor
    func testClearNotes() throws {
        guard ProcessInfo.processInfo.environment["KAIVO_CLEAN"] != nil else { throw XCTSkip("only before the recording") }
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        safari.activate()
        XCTAssertTrue(safari.webViews.firstMatch.waitForExistence(timeout: 60))
        func at(_ x: Double, _ y: Double) -> XCUICoordinate { safari.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }
        pause(2)
        let cont = safari.buttons["Continue"].firstMatch
        if cont.waitForExistence(timeout: 3) { cont.tap(); pause(1.5) }
        safari.buttons["MoreMenuButton"].firstMatch.tap()
        pause(1.2)
        let hub = safari.buttons["Kaivo Hub"].firstMatch
        XCTAssertTrue(hub.waitForExistence(timeout: 8)); hub.tap()
        pause(3)
        let notesTab = safari.buttons["Notes"].firstMatch
        XCTAssertTrue(notesTab.waitForExistence(timeout: 8) && notesTab.isHittable, "Kaivo's sheet is open")
        notesTab.tap()
        pause(1.5)
        at(0.5, 0.42).press(forDuration: 0.1, thenDragTo: at(0.5, 0.04), withVelocity: .slow, thenHoldForDuration: 0.2)
        pause(2)
        for _ in 0..<40 {
            let remove = safari.buttons["Remove"].firstMatch
            guard remove.waitForExistence(timeout: 2), remove.isHittable else { break }
            remove.tap()
            pause(0.8)
            if safari.alerts.count > 0 { safari.alerts.buttons["Remove"].firstMatch.tap(); pause(0.5) }
        }
    }
}
