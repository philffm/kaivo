import Foundation

/// The EPUBs of the library kept on this device, one file per book, named by the book's fingerprint.
enum BookFiles {
    /// nil for anything that is not a fingerprint: the name comes from a file in the library.
    static func url(in folder: URL, id: String) -> URL? {
        guard id.count == 32, id.allSatisfy({ "0123456789abcdef".contains($0) }) else { return nil }
        return folder.appending(path: id + ".epub")
    }

    /// Writes a book. The library has it already, so it stays out of the device's backup.
    static func write(_ data: Data, to file: URL) throws {
        var folder = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        try data.write(to: file, options: .atomic)
    }
}
