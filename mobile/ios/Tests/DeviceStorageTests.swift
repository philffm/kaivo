import XCTest
@testable import Kaivo

final class DeviceStorageTests: XCTestCase {
    func testCountsEveryFileButTheFolderLeftOut() throws {
        let top = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: top) }
        for (name, size) in [("library.sqlite", 100), ("pictures/a/one.jpg", 20), ("books/b.epub", 5000)] {
            let file = top.appending(path: name)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(count: size).write(to: file)
        }
        XCTAssertEqual(DeviceStorage.bytes(in: top, except: "books"), 120)
        XCTAssertEqual(DeviceStorage.bytes(in: top), 5120)
    }
}
