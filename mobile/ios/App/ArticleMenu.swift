import SwiftUI

/// What pressing an article in a list for long offers, so that it need not be opened first.
struct ArticleMenu: View {
    let article: Article
    /// Asks for the words of a note about it.
    let note: () -> Void
    /// Asks whether to delete it.
    let delete: () -> Void
    @Environment(Library.self) private var library
    @Environment(Summaries.self) private var summaries
    @Environment(\.supportsMultipleWindows) private var windows
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if windows {
            Button { openWindow(value: ArticleWindow(id: article.id)) } label: { Label("Open in New Window", systemImage: "macwindow.badge.plus") }
        }
        Button(action: note) { Label("Add a note", systemImage: "note.text.badge.plus") }
        // a summary needs a model to write it, and text to write it from
        if article.summary.isEmpty, !article.passages.isEmpty, ModelEndpoint.current != nil {
            Button { summaries.summarize(article.id, in: library) } label: { Label("Summarize", systemImage: "sparkles") }
        }
        if article.isUnread {
            Button { library.read(article.id, upTo: 1) } label: { Label("Mark as read", systemImage: "checkmark.circle") }
        } else {
            Button { library.markUnread(article.id) } label: { Label("Mark as unread", systemImage: "circle") }
        }
        if let url = article.url {
            Button { UIPasteboard.general.url = url } label: { Label("Copy link", systemImage: "link") }
            ShareLink(item: url, subject: Text(article.title)) { Label("Share…", systemImage: "square.and.arrow.up") }
            Link(destination: url) { Label("Open in Safari", systemImage: "safari") }
        }
        Divider()
        Button(role: .destructive, action: delete) { Label("Delete", systemImage: "trash") }
    }
}

/// The article as a card, shown above the menu: enough to know it by, drawn from what the list already holds.
struct ArticlePreview: View {
    let article: Article

    private var lead: String {
        article.summary.first { !$0.isEmpty }
            ?? article.passages.first { $0.kind == .text && $0.heading == nil && !$0.text.isEmpty }?.text ?? ""
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: "\(article.host) · \(article.duration) · \(article.age)").font(.footnote).foregroundStyle(.secondary)
            Text(article.title).font(.title3.weight(.semibold)).fontDesign(.serif)
            if !article.tags.isEmpty { ArticleTags(tags: Array(article.tags.prefix(4))) }
            if !lead.isEmpty { Text(verbatim: lead).font(.subheadline).lineLimit(7) }
            if article.progress > 0 {
                ProgressView(value: min(1, article.progress))
                    .tint(KaivoTokens.accent)
                    .accessibilityValue(Text(verbatim: article.progress.formatted(.percent.precision(.fractionLength(0)))))
            }
        }
        .padding(18)
        .frame(width: 340, alignment: .leading)
    }
}
