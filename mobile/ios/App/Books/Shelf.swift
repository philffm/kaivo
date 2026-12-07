import CryptoKit
import Foundation
import Observation
import os

/// A book of the library as its card tells it (plugin/formats/book-v1.md).
struct BookCard: Codable, Identifiable, Equatable {
    struct Briefing: Codable, Equatable {
        struct Quote: Codable, Equatable {
            let text: String
            let found: Bool?
            let close: Bool?
            let chapter: String?
        }
        let known: Bool
        let about: String?
        let ideas: [String]?
        let audience: String?
        let quotes: [Quote]?
        var tags: [String]? = nil
    }
    let id: String
    let title: String
    let authors: [String]?
    let size: Int
    /// A small picture as a data address; empty where the book has none.
    let cover: String?
    let briefing: Briefing?
    /// The language of the edition, as the book says it: words are broken at the ends of lines by its rules.
    var language: String? = nil

    var byline: String { (authors ?? []).joined(separator: ", ") }
    /// The briefing's topics, as an article's tags: the category first.
    var topics: [String] { (briefing?.tags ?? []).filter { !$0.hasPrefix("🌐") } }

    /// The books the chosen topics leave (all of them, or with `either` at least one) and the search finds.
    static func narrowed(_ books: [BookCard], to chosen: [String], either: Bool = false, search: String = "") -> [BookCard] {
        books.filter { book in
            (chosen.isEmpty || (either ? chosen.contains(where: book.topics.contains) : chosen.allSatisfy(book.topics.contains)))
                && (search.isEmpty || ([book.title, book.byline] + book.topics).contains { $0.localizedStandardContains(search) })
        }
    }
    var picture: Data? {
        guard let cover, cover.hasPrefix("data:image/"), let comma = cover.firstIndex(of: ",") else { return nil }
        return Data(base64Encoded: String(cover[cover.index(after: comma)...]))
    }
}

/// The library's books on this device: their cards as last seen, which stand without the network too, and the EPUBs that
/// were taken down. A book is downloaded when it is first opened, or when asked for, and stays until it is removed here.
@MainActor
@Observable
final class Shelf {
    /// What the library lists, and what was opened here from another app (those stay on this device only).
    private(set) var fromLibrary: [BookCard] = []
    private(set) var imported: [BookCard] = [] { didSet { look() } }
    /// A book opened to be read once: listed while its page is up, gone after.
    private(set) var once: BookCard?
    var books: [BookCard] { (once.map { [$0] } ?? []) + imported + fromLibrary }
    /// The books whose file is on this device.
    private(set) var here: Set<String> = []
    /// The books on their way.
    private(set) var loading: Set<String> = []
    var problem: String?
    /// The book whose page is up, and the one open to be read. Held here, not by the views that opened them: those are made
    /// anew when the window changes its shape, and would forget that a book is open.
    var shown: BookCard? { didSet { if shown == nil { once = nil } } }
    var reading: BookCard?
    @ObservationIgnored private let sync: () -> LibrarySync?
    @ObservationIgnored private let changed: () -> Void
    private static let logger = Logger(subsystem: "eu.byphil.kaivo", category: "books")

    init(sync: @escaping () -> LibrarySync?, changed: @escaping () -> Void = {}) {
        self.sync = sync
        self.changed = changed
    }

    private struct Answer: Decodable { let books: [BookCard] }

    private var list: URL? { sync()?.booksFolder.appending(path: "shelf.json") }

    /// What was seen last, then what the library says now.
    func refresh() async {
        guard let sync = sync(), let list else { fromLibrary = []; look(); return }
        let before = try? Data(contentsOf: list)
        if let before, fromLibrary.isEmpty, let answer = try? JSONDecoder().decode(Answer.self, from: before) { fromLibrary = answer.books }
        look()
        do {
            let now = try await sync.books(previous: before)
            fromLibrary = try JSONDecoder().decode(Answer.self, from: now).books
            try BookFiles.write(now, to: list)
            // what has left the library leaves the device
            for id in kept() where !fromLibrary.contains(where: { $0.id == id }) { remove(id) }
        } catch {
            // without the network the shelf stands as it was
            Self.logger.info("\(String(describing: error), privacy: .public)")
        }
        look()
    }

    func file(_ id: String) -> URL? {
        if let own = BookFiles.url(in: Self.ownFolder, id: id), FileManager.default.fileExists(atPath: own.path) { return own }
        return sync().flatMap { BookFiles.url(in: $0.booksFolder, id: id) }
    }

    // ── books opened from another app ────────────────────────────────────────
    static var ownFolder: URL { URL.applicationSupportDirectory.appending(path: "Imported books", directoryHint: .isDirectory) }
    private static var ownList: URL { ownFolder.appending(path: "list.json") }

    func loadImported() {
        imported = (try? JSONDecoder().decode([BookCard].self, from: Data(contentsOf: Self.ownList))) ?? []
    }

    /// Takes an EPUB in: its fingerprint names it (the same file twice is one book). The file may be one the app only
    /// borrows from Files, so it is copied while the access lasts. `keeping`: it joins the shelf; else it is only to be read.
    func open(file source: URL, keeping: Bool) throws -> BookCard {
        let opened = source.startAccessingSecurityScopedResource()
        defer { if opened { source.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: source)
        let card = Self.card(for: data, name: source.deletingPathExtension().lastPathComponent)
        if let target = BookFiles.url(in: Self.ownFolder, id: card.id), !FileManager.default.fileExists(atPath: target.path) {
            try BookFiles.write(data, to: target)
        }
        if keeping, !imported.contains(where: { $0.id == card.id }) {
            imported.insert(card, at: 0)
            try? BookFiles.write(JSONEncoder().encode(imported), to: Self.ownList)
        }
        return card
    }

    static func card(for data: Data, name: String) -> BookCard {
        let id = SHA256.hash(data: data).prefix(16).map { String(format: "%02x", $0) }.joined()
        return BookCard(id: id, title: name, authors: nil, size: data.count, cover: nil, briefing: nil)
    }

    /// Opens the book at once, without keeping it.
    func readOnce(_ card: BookCard) {
        once = card
        shown = card
        reading = card
    }

    func isImported(_ id: String) -> Bool { imported.contains { $0.id == id } }

    private func removeImported(_ id: String) {
        imported.removeAll { $0.id == id }
        if let own = BookFiles.url(in: Self.ownFolder, id: id) { try? FileManager.default.removeItem(at: own) }
        try? BookFiles.write(JSONEncoder().encode(imported), to: Self.ownList)
    }

    private func kept() -> [String] {
        guard let folder = sync()?.booksFolder, let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return [] }
        return names.filter { $0.hasSuffix(".epub") }.map { String($0.dropLast(5)) }
    }

    private func look() { here = Set(kept()).union(imported.map(\.id)) }

    /// Makes sure the book's file is on this device. False: it could not be loaded.
    @discardableResult
    func keep(_ id: String) async -> Bool {
        guard let sync = sync(), let file = file(id) else { return false }
        if FileManager.default.fileExists(atPath: file.path) { return true }
        guard !loading.contains(id) else { return false }
        loading.insert(id)
        defer { loading.remove(id); look() }
        problem = nil
        do {
            try await sync.fetchBook(id)
            return true
        } catch {
            problem = String(localized: "The book could not be loaded.")
            Self.logger.error("\(String(describing: error), privacy: .public)")
            return false
        }
    }

    func remove(_ id: String) {
        if isImported(id) { removeImported(id); return }
        if let file = file(id) { try? FileManager.default.removeItem(at: file) }
        look()
    }

    func removeAll() {
        for id in kept() { remove(id) }
    }

    /// What the files here take, in bytes.
    var bytesHere: Int { books.filter { here.contains($0.id) }.reduce(0) { $0 + $1.size } }

    func marks(_ id: String) async throws -> Data {
        // a book from another app has no library behind it: it is read, and nothing is marked in it
        if file(id).map({ $0.path.hasPrefix(Self.ownFolder.path) }) == true { return Data(#"{"highlights":[],"writes":false}"#.utf8) }
        guard let sync = sync() else { throw CocoaError(.fileNoSuchFile) }
        return try await sync.bookMarks(id)
    }

    func mark(_ id: String, ops: Data) async throws -> Data {
        guard let sync = sync() else { throw CocoaError(.fileNoSuchFile) }
        let answer = try await sync.bookMark(id, ops: ops)
        changed()
        return answer
    }
}
