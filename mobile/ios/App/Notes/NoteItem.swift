import Foundation

/// One thing in "Notes": a note, a highlight of the reader or of the AI (with its comment), or a question about an
/// article that was saved to the notes in the browser.
struct NoteItem: Identifiable, Hashable, Decodable {
    enum Kind: String, Decodable { case note, user, ghost, question }

    var kind: Kind
    /// The note's, the highlight's or the question's id.
    var id: String
    /// The note, the marked words, or the question.
    var text: String
    var tags: [String]?
    var when: String
    var url: String?
    /// The passage a note quotes.
    var quote: String?
    /// What the reader wrote on a highlight.
    var comment: String?
    /// The answer to a question: paragraphs, "- " points and **bold**.
    var answer: String?
    /// Kept on this device only, while a library is joined.
    var here: Bool?
    /// The article it belongs to, where that is in the app.
    var article: String?
    var title: String?
    /// From a book on an e-reader: `title` is the book's, and there is no article.
    var book: Bool?
    /// The book's authors, and the chapter a passage of it is in.
    var author: String?
    var chapter: String?
    /// The comment is still the words typed on the e-reader.
    var fromReader: Bool?

    var date: Date { FeedParser.parseDate(when) ?? .distantPast }
    var isHighlight: Bool { kind == .user || kind == .ghost }

    /// What was written, with its tags as they were typed: for editing.
    var written: String {
        let words = kind == .note ? text : comment ?? ""
        return ([words] + (tags ?? []).map { "#" + $0 }).filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// The views the extension's "Notes" offers.
    enum Filter: CaseIterable, Identifiable {
        case all, mine, ai, notes, questions, books
        var id: Self { self }
        func holds(_ item: NoteItem) -> Bool {
            switch self {
            case .all: true
            case .mine: item.kind == .user && item.book != true   // passages of books have a view of their own
            case .ai: item.kind == .ghost
            case .notes: item.kind == .note
            case .questions: item.kind == .question
            case .books: item.book == true
            }
        }
        /// "Books" only where there are any.
        static func offered(_ items: [NoteItem]) -> [Filter] {
            items.contains { $0.book == true } ? allCases : allCases.filter { $0 != .books }
        }
    }

    /// Newest first, a day at a time.
    static func days(_ items: [NoteItem], calendar: Calendar = .current) -> [(day: Date, items: [NoteItem])] {
        Dictionary(grouping: items) { calendar.startOfDay(for: $0.date) }
            .map { (day: $0.key, items: $0.value.sorted { ($1.when, $0.id) < ($0.when, $1.id) }) }
            .sorted { $0.day > $1.day }
    }

    /// What entries belong to, for "By source": a book, an article, a page that is not in the app, or nothing.
    struct Source: Identifiable, Hashable {
        enum Kind { case book, article, page, none }
        var id: String
        var kind: Kind
        var items: [NoteItem]

        var newest: String { items.map(\.when).max() ?? "" }
        private var address: URL? { items.compactMap(\.url).first { !$0.isEmpty }.flatMap { URL(string: $0) } }
        private var host: String? { address?.host().map { $0.hasPrefix("www.") ? String($0.dropFirst(4)) : $0 } }
        /// Nil where there is no source.
        var title: String? {
            if kind == .none { return nil }
            if let title = items.compactMap(\.title).first(where: { !$0.isEmpty }) { return title }
            return host.map { $0 + (address.map { $0.path() == "/" ? "" : $0.path() } ?? "") } ?? items.compactMap(\.url).first
        }
        /// A book's authors, an article's site.
        var detail: String? {
            let words: String? = switch kind {
            case .book: items.compactMap(\.author).first
            case .article: host
            case .page, .none: nil
            }
            return words?.isEmpty == false ? words : nil
        }
    }

    /// The same entries by their source: the one with the newest entry first, what has none last. A book reads front to
    /// back (the notes about it, then its passages, oldest first), everything else newest first (the browser: groupBySource).
    static func sources(_ items: [NoteItem]) -> [Source] {
        func place(_ item: NoteItem) -> (id: String, kind: Source.Kind) {
            if item.book == true { return ("book:" + (item.url ?? item.title ?? ""), .book) }
            if let article = item.article { return ("article:" + article, .article) }
            let page = item.url?.split(separator: "#").first.map(String.init) ?? ""
            return page.isEmpty ? ("none", .none) : ("page:" + page, .page)
        }
        func newer(_ a: NoteItem, _ b: NoteItem) -> Bool { (b.when, a.id) < (a.when, b.id) }
        func inBook(_ a: NoteItem, _ b: NoteItem) -> Bool {
            let (first, second) = (a.kind == .note, b.kind == .note)
            if first != second { return first }
            return first ? newer(a, b) : (a.when, a.id) < (b.when, b.id)
        }
        return Dictionary(grouping: items) { place($0).id }
            .map { id, held in
                let kind = place(held[0]).kind
                return Source(id: id, kind: kind, items: held.sorted(by: kind == .book ? inBook : newer))
            }
            .sorted { a, b in
                if (a.kind == .none) != (b.kind == .none) { return b.kind == .none }
                return (b.newest, a.id) < (a.newest, b.id)
            }
    }

    /// "#todo" at the end of what was typed becomes a tag, as in the browser (noteText.js). For the samples; a real
    /// library does this with the extension's own function.
    static func split(_ input: String) -> (text: String, tags: [String]) {
        var words = input.trimmingCharacters(in: .whitespacesAndNewlines).split(whereSeparator: \.isWhitespace).map(String.init)
        var tags: [String] = []
        while let last = words.last, last.hasPrefix("#"), last.count > 1 {
            tags.insert(String(last.dropFirst()), at: 0)
            words.removeLast()
        }
        return (words.joined(separator: " "), tags)
    }
}
