import Foundation

/// A link in the text of an article, with the sentence it stands in.
struct ArticleLink: Hashable, Identifiable {
    enum Kind: Int { case source, mention, other }
    var url: String
    var title: String
    var host: String
    /// The sentence the link stands in; empty for a link that stands alone (in a list, on its own line).
    var context: String
    var kind: Kind
    var id: String { url }
}

/// The links in an article's saved text, as the browser lists them ("Links in this article", plugin/src/modules/articleLinks.js):
/// resolved against the article's address, without navigation, social buttons, legal pages, the article itself and repeats.
/// A source is what a sentence cites ("according to a study") or a paper; the sources come first, then the links in the running
/// text, then the rest, each in the order of the text. Pure.
enum LinkExtractor {
    static let most = 40

    private static func pattern(_ source: String) -> NSRegularExpression {
        // swiftlint:disable:next force_try
        try! NSRegularExpression(pattern: source, options: [.caseInsensitive])
    }

    private static let cues = pattern(#"\b(according to|study|studies|report|survey|research|researchers|data|paper|analysis|published|found|finds|shows?|showed|estimates?|figures|statistics|trial|review|journal|source|laut|studie|bericht|umfrage|daten|forscher|zeigt|zeigte|analyse|untersuchung|quelle|selon|étude|rapport|enquête|données|chercheurs|según|estudio|informe|encuesta|datos|secondo|studio|rapporto|indagine|dati|volgens|onderzoek|gegevens|segundo|estudo|relatório|dados|według|badanie|raport|согласно|исследование|отчёт|данные)\b"#)
    private static let researchHosts = pattern(#"(^|\.)(doi\.org|arxiv\.org|nature\.com|science\.org|sciencedirect\.com|springer\.com|link\.springer\.com|wiley\.com|tandfonline\.com|ncbi\.nlm\.nih\.gov|pubmed\.ncbi\.nlm\.nih\.gov|nih\.gov|jstor\.org|ssrn\.com|researchgate\.net|plos\.org|biorxiv\.org|medrxiv\.org|thelancet\.com|bmj\.com|nejm\.org|who\.int|oecd\.org|europa\.eu|un\.org|worldbank\.org|imf\.org|destatis\.de|ourworldindata\.org)$"#)
    private static let skipHosts = pattern(#"(^|\.)(facebook\.com|twitter\.com|x\.com|t\.co|linkedin\.com|instagram\.com|pinterest\.com|reddit\.com|whatsapp\.com|wa\.me|telegram\.me|t\.me|tiktok\.com|doubleclick\.net|googleadservices\.com|amazon-adsystem\.com|addthis\.com|sharethis\.com|disqus\.com|flipboard\.com)$"#)
    private static let skipPaths = pattern(#"/(login|log-in|signin|sign-in|signup|sign-up|register|subscribe|subscription|newsletter|account|privacy|datenschutz|impressum|imprint|terms|agb|cookies?|cookie-policy|contact|kontakt|about-us|advertis\w*|jobs|careers|shop|cart|search|tag|tags|category|categories|author|authors|topics?|thema|themen)(/|$)"#)
    private static let skipFiles = pattern(#"\.(jpe?g|png|gif|webp|svg|mp3|mp4|mov|zip|exe|dmg)(\?|#|$)"#)
    private static let doiPath = pattern(#"/doi/|10\.\d{4,9}/"#)
    private static let anchor = try! NSRegularExpression(pattern: #"<a\b[^>]*?\bhref\s*=\s*(?:"([^"]*)"|'([^']*)')[^>]*>(.*?)</a\s*>"#, options: [.caseInsensitive, .dotMatchesLineSeparators])
    private static let blockOpen = try! NSRegularExpression(pattern: #"<(p|li|blockquote|dd|td|figcaption|h[1-6])\b[^>]*>"#, options: [.caseInsensitive])
    private static let tracking: Set<String> = ["utm_source", "utm_medium", "utm_campaign", "utm_term", "utm_content", "fbclid", "gclid", "ref", "source"]

    private static func matches(_ regex: NSRegularExpression, _ text: String) -> Bool {
        regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    /// The same page key as the browser's: the host without "www.", the path without its last slash and the query without
    /// tracking, in lower case.
    static func key(_ url: URL) -> String {
        guard let host = url.host(percentEncoded: false)?.lowercased() else { return url.absoluteString.lowercased() }
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let query = (components?.queryItems ?? []).filter { !tracking.contains($0.name.lowercased()) }
            .map { $0.name + ($0.value.map { "=" + $0 } ?? "") }.joined(separator: "&")
        var path = url.path(percentEncoded: false)
        while path.hasSuffix("/") { path.removeLast() }
        return (host.hasPrefix("www.") ? String(host.dropFirst(4)) : host) + path.lowercased() + (query.isEmpty ? "" : "?" + query.lowercased())
    }

    nonisolated static func links(in html: String, base: String, max: Int = most) -> [ArticleLink] {
        guard !html.isEmpty else { return [] }
        let baseURL = URL(string: base)
        let selfKey = baseURL.map(key) ?? ""
        let whole = NSRange(html.startIndex..., in: html)
        var found: [(link: ArticleLink, order: Int)] = []
        var at: [String: Int] = [:]
        for hit in anchor.matches(in: html, range: whole) {
            guard let whereHref = Range(hit.range(at: 1), in: html) ?? Range(hit.range(at: 2), in: html),
                  let whereText = Range(hit.range(at: 3), in: html), let whereAll = Range(hit.range, in: html) else { continue }
            let raw = decode(String(html[whereHref])).trimmingCharacters(in: .whitespacesAndNewlines)
            let lowered = raw.lowercased()
            if raw.isEmpty || raw.hasPrefix("#") || ["mailto:", "tel:", "javascript:", "data:"].contains(where: lowered.hasPrefix) { continue }
            guard var parts = (URL(string: raw, relativeTo: baseURL)?.absoluteURL).flatMap({ URLComponents(url: $0, resolvingAgainstBaseURL: true) }),
                  parts.scheme == "http" || parts.scheme == "https" else { continue }
            parts.fragment = nil
            guard let url = parts.url, let rawHost = url.host(percentEncoded: false)?.lowercased() else { continue }
            let pageKey = key(url)
            if pageKey.isEmpty || pageKey == selfKey { continue }
            let host = rawHost.hasPrefix("www.") ? String(rawHost.dropFirst(4)) : rawHost
            let path = url.path(percentEncoded: false)
            if matches(skipHosts, host) || matches(skipFiles, path) { continue }
            let research = matches(researchHosts, host)
            if matches(skipPaths, path) && !research { continue }
            if (path.isEmpty || path == "/") && url.query == nil { continue }   // a site's home page is navigation, not a source
            let text = clean(strip(String(html[whereText])))
            let (tag, block) = enclosing(html, hit: whereAll)
            let blockText = clean(strip(block))
            let prose = ["p", "blockquote", "dd", "td", "figcaption"].contains(tag) && blockText.count > text.count + 25
            let listProse = tag == "li" && blockText.count > text.count + 40
            let context = prose || listProse ? sentence(in: blockText, around: text) : ""
            let paper = path.lowercased().hasSuffix(".pdf") || research || matches(doiPath, url.absoluteString)
            let kind: ArticleLink.Kind = paper || (!context.isEmpty && matches(cues, context)) ? .source : (prose || listProse) ? .mention : .other
            if let earlier = at[pageKey] {   // the same link twice: the strongest reading stays
                if kind == .source && found[earlier].link.kind != .source {
                    found[earlier].link.kind = .source
                    if !context.isEmpty { found[earlier].link.context = context }
                }
                continue
            }
            let title = text.count > 2 && !text.lowercased().hasPrefix("http") ? String(text.prefix(140)) : host + (path.count > 1 ? String(path.prefix(60)) : "")
            at[pageKey] = found.count
            found.append((ArticleLink(url: url.absoluteString, title: title, host: host, context: context, kind: kind), found.count))
        }
        return found.sorted { ($0.link.kind.rawValue, $0.order) < ($1.link.kind.rawValue, $1.order) }.prefix(max).map(\.link)
    }

    // MARK: - Pieces

    private static func clean(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// The text of some HTML: a tag that breaks the text (a paragraph, a line, a list item) is a space, one that does not (a link, an emphasis)
    /// is nothing, so that "report</a>, it" reads "report, it".
    private static func strip(_ html: String) -> String {
        let broken = html.replacingOccurrences(of: #"</?(br|p|div|li|ul|ol|h[1-6]|blockquote|tr|td|th|dd|dt|figcaption|figure|section|article)\b[^>]*>"#, with: " ", options: [.regularExpression, .caseInsensitive])
        return decode(broken.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression))
    }

    private static func decode(_ text: String) -> String {
        text.replacingOccurrences(of: "&nbsp;", with: " ").replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">").replacingOccurrences(of: "&amp;", with: "&")
    }

    /// The block (paragraph, list item, quote, …) a link stands in, and its tag name in lower case; nothing where there is none.
    private static func enclosing(_ html: String, hit: Range<String.Index>) -> (String, String) {
        let before = NSRange(html.startIndex..<hit.lowerBound, in: html)
        guard let open = blockOpen.matches(in: html, range: before).last, let tagRange = Range(open.range(at: 1), in: html),
              let openRange = Range(open.range, in: html) else { return ("", "") }
        let tag = html[tagRange].lowercased()
        let close = html.range(of: "</\(tag)", options: .caseInsensitive, range: hit.upperBound..<html.endIndex)?.lowerBound ?? html.endIndex
        return (tag, String(html[openRange.lowerBound..<close]))
    }

    /// The sentence of a block that holds the words of the link (the start of the block where they are not found), at most about 220 characters.
    static func sentence(in block: String, around anchorText: String) -> String {
        let text = clean(block)
        guard !text.isEmpty else { return "" }
        let marker = "\u{1}"
        let split = text.replacingOccurrences(of: #"([.!?]+["“”’)\]]*)\s+"#, with: "$1" + marker, options: .regularExpression)
            .components(separatedBy: marker)
        let anchor = clean(anchorText)
        let position = anchor.isEmpty ? nil : text.range(of: anchor).map { text.distance(from: text.startIndex, to: $0.lowerBound) }
        var passed = 0
        var hit = split.first ?? ""
        for part in split {
            if let position, position >= passed, position < passed + part.count + 1 { hit = part; break }
            passed += part.count + 1
        }
        hit = hit.trimmingCharacters(in: .whitespaces)
        if hit.count <= 220 { return hit }
        let start = max(0, (hit.range(of: anchor).map { hit.distance(from: hit.startIndex, to: $0.lowerBound) } ?? 0) - 90)
        let slice = hit.dropFirst(start).prefix(210)
        return (start > 0 ? "…" : "") + slice.trimmingCharacters(in: .whitespaces) + "…"
    }
}
