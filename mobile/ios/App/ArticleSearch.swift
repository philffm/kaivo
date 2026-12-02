import Foundation
import SwiftUI

/// Search in the words of the articles, not only in their titles. Pure, so that it can run beside the screen and be tested.
enum ArticleSearch {
    struct Match: Equatable {
        var id: String
        /// The words around the first place the search was found, cut at both ends.
        var snippet: String
    }

    private static let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]

    nonisolated static func words(_ query: String) -> [String] {
        query.split(whereSeparator: \.isWhitespace).map(String.init).filter { !$0.isEmpty }
    }

    /// The articles whose text holds every word of the query (anywhere in it, in any order, case and accents aside), in the order
    /// they were given, at most `limit`.
    nonisolated static func inText(_ articles: [Article], words query: String, limit: Int = 40) -> [Match] {
        let wanted = words(query)
        guard !wanted.isEmpty else { return [] }
        var found: [Match] = []
        for article in articles {
            let passages = article.passages.filter { $0.kind == .text }
            guard wanted.allSatisfy({ word in passages.contains { $0.text.range(of: word, options: options) != nil } }),
                  let place = passages.first(where: { $0.text.range(of: wanted[0], options: options) != nil }) else { continue }
            found.append(Match(id: article.id, snippet: snippet(in: place.text, around: wanted[0])))
            if found.count == limit { break }
        }
        return found
    }

    /// `radius` characters on each side of the first place `word` is found; "…" where the text goes on.
    nonisolated static func snippet(in text: String, around word: String, radius: Int = 70) -> String {
        let flat = text.split(whereSeparator: \.isNewline).joined(separator: " ")
        guard let hit = flat.range(of: word, options: options) else { return String(flat.prefix(radius * 2)) }
        let from = flat.index(hit.lowerBound, offsetBy: -radius, limitedBy: flat.startIndex) ?? flat.startIndex
        let to = flat.index(hit.upperBound, offsetBy: radius, limitedBy: flat.endIndex) ?? flat.endIndex
        // not in the middle of a word
        var start = from, end = to
        if from > flat.startIndex, let space = flat[from..<hit.lowerBound].firstIndex(of: " ") { start = flat.index(after: space) }
        if to < flat.endIndex, let space = flat[hit.upperBound..<to].lastIndex(of: " ") { end = space }
        return (start > flat.startIndex ? "…" : "") + flat[start..<end] + (end < flat.endIndex ? "…" : "")
    }

    /// The snippet with the words of the query set bold.
    static func marked(_ snippet: String, words query: String) -> AttributedString {
        var text = AttributedString(snippet)
        for word in words(query) {
            var from = snippet.startIndex
            while let hit = snippet.range(of: word, options: options, range: from..<snippet.endIndex) {
                if let range = Range(hit, in: text) { text[range].font = .footnote.bold(); text[range].foregroundColor = .primary }
                from = hit.upperBound
            }
        }
        return text
    }
}
