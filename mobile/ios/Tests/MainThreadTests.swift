import XCTest
@testable import Kaivo

/// The sync's JavaScript must never make the screen wait. On the phone it did: the engine's own housekeeping timers sat on
/// the main run loop and waited there for a long run to let go of it, until the system ended the app (0x8BADF00D, 5 Dec 2026).
final class MainThreadTests: XCTestCase {
    @MainActor
    func testALongRunOfTheSyncDoesNotHoldTheMainThread() async throws {
        // made here, on the main thread, as the app makes it
        let folder = FileManager.default.temporaryDirectory.appending(path: "main-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let host = try SyncHost(storage: try SyncStorage(url: folder.appending(path: "library.sqlite")))
        var longest = 0.0
        var last = Date.now
        let beat = Timer(timeInterval: 0.05, repeats: true) { _ in
            MainActor.assumeIsolated { longest = max(longest, Date.now.timeIntervalSince(last)); last = .now }
        }
        RunLoop.main.add(beat, forMode: .common)
        defer { beat.invalidate() }
        // a second engine made on the main thread while the first is busy, as when a library is joined during a sync
        let second = Task { @MainActor in
            try await Task.sleep(for: .seconds(4))
            _ = try SyncHost(storage: try SyncStorage(url: folder.appending(path: "second.sqlite")))
        }
        // much memory taken and let go for several seconds, without ever giving the engine back
        _ = try await host.run("""
            const end = Date.now() + 8000; let kept = [];
            while (Date.now() < end) { const x = []; for (let i = 0; i < 20000; i++) x.push({ i, text: 'x'.repeat(i % 200) + i });
                kept.push(x); if (kept.length > 20) kept = []; }
            return kept.length;
            """)
        try await second.value
        longest = max(longest, Date.now.timeIntervalSince(last))
        XCTAssertLessThan(longest, 1.0, "the main thread stood still for \(longest) s")
    }
}
