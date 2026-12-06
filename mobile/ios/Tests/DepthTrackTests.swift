import XCTest
@testable import Kaivo

final class DepthTrackTests: XCTestCase {
    private let passages = [
        Passage(text: String(repeating: "a", count: 100)),
        Passage(kind: .image, text: "", image: "x"),
        Passage(text: String(repeating: "b", count: 500), marks: [Mark(start: 250, length: 50), Mark(start: 400, length: 100, ai: true)]),
    ]

    func testSpotsLieWhereTheWordsAre() {
        let spots = DepthTrack.spots(passages)   // 100 + 400 (picture) + 500
        XCTAssertEqual(spots.map(\.ai), [false, true])
        XCTAssertEqual(spots[0].from, 0.75, accuracy: 0.001)
        XCTAssertEqual(spots[0].to, 0.80, accuracy: 0.001)
        XCTAssertEqual(spots[1].to, 1, accuracy: 0.001)
        XCTAssertTrue(DepthTrack.spots([]).isEmpty)
    }

    func testWindowAndSeeking() throws {
        let window = try XCTUnwrap(DepthTrack.window(passages, visible: [0: (0.5, 1), 1: (0, 0.5)]))
        XCTAssertEqual(window.lowerBound, 0.05, accuracy: 0.001)
        XCTAssertEqual(window.upperBound, 0.30, accuracy: 0.001)
        XCTAssertNil(DepthTrack.window(passages, visible: [:]))
        XCTAssertEqual(DepthTrack.index(passages, at: 0), 0)
        XCTAssertEqual(DepthTrack.index(passages, at: 0.3), 1)
        XCTAssertEqual(DepthTrack.index(passages, at: 2), 2)
        XCTAssertNil(DepthTrack.index([], at: 0.5))
    }

    func testTheGripKeepsItsSizeAndReachesBothEnds() {
        func top(_ window: ClosedRange<Double>, scrolled: Double = 0, byPage: Bool = false) -> Double {
            DepthTrack.gripTop(window, scrolled: scrolled, byPage: byPage, height: 600)
        }
        let end = 600 - DepthTrack.grip
        XCTAssertEqual(top(0...0.1), 0)
        XCTAssertEqual(top(0.9...1), end, accuracy: 0.001)
        // more or fewer characters on screen: the grip moves little and is as high as before
        XCTAssertEqual(top(0.45...0.55), end / 2, accuracy: 0.001)
        XCTAssertEqual(top(0.4...0.6), end / 2, accuracy: 0.001)
        // every paragraph on screen, or a short article: the page says how far it is
        XCTAssertEqual(top(0...1, scrolled: 1), end, accuracy: 0.001)
        XCTAssertEqual(top(0...0.6, scrolled: 0.5, byPage: true), end / 2, accuracy: 0.001)
    }

    func testTheGripUnderThePointerIsWhereThePageItStandsForWouldPutIt() {
        let window = 0.3...0.5
        for pointer in stride(from: 22.0, through: 578.0, by: 37.0) {
            let top = DepthTrack.target(pointer: pointer, height: 600, window: window)
            // a page that starts at `top` has the same width, and its grip lies under the pointer
            let moved = top...(top + (window.upperBound - window.lowerBound))
            let grip = DepthTrack.gripTop(moved, scrolled: 0, height: 600)
            XCTAssertEqual(grip, pointer - DepthTrack.grip / 2, accuracy: 0.001)
        }
        XCTAssertEqual(DepthTrack.target(pointer: 0, height: 600, window: window), 0)
        XCTAssertEqual(DepthTrack.target(pointer: 600, height: 600, window: window), 0.8, accuracy: 0.0001)
        XCTAssertEqual(DepthTrack.target(pointer: 300, height: 600, window: 0...1, byPage: true), 0.5, accuracy: 0.0001)
    }
}
