import CoreSpotlight
import SwiftUI
import UniformTypeIdentifiers

/// The saved articles and the reader's own highlights and notes in the system's search (Spotlight on the Mac and the
/// iPad, Search on the iPhone). Only what is new or changed since the last time is handed over; what is gone is taken out.
@MainActor
enum SpotlightIndex {
    private static var indexed: [String: Int] = [:]
    private static let domain = "eu.byphil.kaivo.library"
    private static let articlePrefix = "article:", notePrefix = "note:"

    /// The article an identifier from a search result leads to.
    static func article(of identifier: String) -> String? {
        if identifier.hasPrefix(articlePrefix) { return String(identifier.dropFirst(articlePrefix.count)) }
        if identifier.hasPrefix(notePrefix) { return identifier.dropFirst(notePrefix.count).split(separator: "|", maxSplits: 1).first.map(String.init) }
        return nil
    }

    static func update(articles: [Article], notes: [NoteItem]) {
        guard CSSearchableIndex.isIndexingAvailable() else { return }
        var wanted: [String: (hash: Int, make: () -> CSSearchableItem)] = [:]
        for article in articles {
            let id = articlePrefix + article.id
            let hash = [article.title, article.host, article.tags.joined(separator: ","), article.summary.first ?? ""].hashValue
            wanted[id] = (hash, {
                let set = CSSearchableItemAttributeSet(contentType: .content)
                set.title = article.title
                set.contentDescription = article.summary.first { !$0.isEmpty } ?? article.passages.first { $0.kind == .text && !$0.text.isEmpty }?.text
                set.keywords = article.tags + [article.host]
                set.authorNames = [article.host]
                set.contentURL = article.url
                return CSSearchableItem(uniqueIdentifier: id, domainIdentifier: domain, attributeSet: set)
            })
        }
        for note in notes where (note.kind == .user || note.kind == .note) && !(note.article ?? "").isEmpty && note.book != true {
            let id = "\(notePrefix)\(note.article ?? "")|\(note.id)"
            let hash = [note.text, note.comment ?? "", note.title ?? ""].hashValue
            wanted[id] = (hash, {
                let set = CSSearchableItemAttributeSet(contentType: .text)
                set.title = String(note.text.prefix(80))
                set.contentDescription = [note.comment, note.title].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
                set.textContent = note.text
                set.keywords = note.tags
                return CSSearchableItem(uniqueIdentifier: id, domainIdentifier: domain, attributeSet: set)
            })
        }
        let gone = indexed.keys.filter { wanted[$0] == nil }
        let fresh = wanted.filter { indexed[$0.key] != $0.value.hash }
        guard !gone.isEmpty || !fresh.isEmpty else { return }
        let items = fresh.values.map { $0.make() }
        for id in gone { indexed[id] = nil }
        for (id, entry) in fresh { indexed[id] = entry.hash }
        let index = CSSearchableIndex.default()
        if !gone.isEmpty { index.deleteSearchableItems(withIdentifiers: gone) { _ in } }
        if !items.isEmpty { index.indexSearchableItems(items) { _ in } }
    }

    /// Everything goes (when the library is wiped or the app is signed out).
    static func removeAll() {
        indexed = [:]
        CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: [domain]) { _ in }
    }
}

/// Handoff: the article open on one device can be continued on another with the same account.
enum ReadingActivity {
    static let type = "eu.byphil.kaivo.reading"
}

extension View {
    /// Offers the article being read to the other devices.
    func handoff(article: Article) -> some View {
        userActivity(ReadingActivity.type) { activity in
            activity.title = article.title
            activity.isEligibleForHandoff = true
            activity.isEligibleForSearch = false
            activity.userInfo = ["id": article.id]
            activity.requiredUserInfoKeys = ["id"]
        }
    }
}
