import SwiftUI

/// Under the questions: what was written on the article and the passages marked in it, folded to one row like the summary,
/// with how many there are.
struct ArticleNotes: View {
    let article: Article
    /// To the paragraph that holds these words.
    let show: (String) -> Void
    @Environment(Library.self) private var library
    @State private var open = false

    var body: some View {
        let items = library.notes(of: article.id)
        if !items.isEmpty {
            DisclosureGroup(isExpanded: $open) {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(items) { row($0) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 8).padding(.bottom, 4)
            } label: {
                HStack(spacing: 8) {
                    Label("Notes", systemImage: "note.text").font(.headline)
                    Text(verbatim: items.count.formatted()).font(.subheadline).foregroundStyle(.secondary)
                }
                .frame(minHeight: 44)
                .foregroundStyle(KaivoTokens.accent)
                .accessibilityElement(children: .combine)
            }
            .foldedCard()
        }
    }

    /// The words in the article that a note belongs to: a marked passage is its own words, a note quotes one.
    private func place(_ item: NoteItem) -> String? {
        let words = item.kind == .note ? item.quote : item.text
        return words.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
    }

    @ViewBuilder
    private func row(_ item: NoteItem) -> some View {
        if let words = place(item) {
            Button { show(words) } label: { content(item).contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .accessibilityHint("Goes to the place in the article")
        } else {
            content(item)
        }
    }

    private func content(_ item: NoteItem) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: item.kind == .note ? "note.text" : item.kind == .ghost ? "sparkles" : "highlighter")
                .font(.footnote).foregroundStyle(KaivoTokens.accent).frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: item.text).font(.subheadline).multilineTextAlignment(.leading)
                if let comment = item.comment, !comment.isEmpty {
                    Text(verbatim: comment).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: 36)
    }
}

extension View {
    /// The look of a folded section under an article's title: a tinted card.
    func foldedCard() -> some View {
        self.padding(.horizontal, 16)
            .padding(.vertical, 6)
            .background(KaivoTokens.accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .tint(KaivoTokens.accent)
    }
}

/// The links in the text of the article, as the browser lists them: the sources first, each with the sentence it stands in.
struct ArticleLinks: View {
    let links: [ArticleLink]
    @State private var open = false

    var body: some View {
        if !links.isEmpty {
            DisclosureGroup(isExpanded: $open) {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(links) { row($0) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 8).padding(.bottom, 4)
            } label: {
                HStack(spacing: 8) {
                    Label("Links", systemImage: "link").font(.headline)
                    Text(verbatim: links.count.formatted()).font(.subheadline).foregroundStyle(.secondary)
                }
                .frame(minHeight: 44)
                .foregroundStyle(KaivoTokens.accent)
                .accessibilityElement(children: .combine)
            }
            .foldedCard()
        }
    }

    @ViewBuilder
    private func row(_ link: ArticleLink) -> some View {
        if let url = URL(string: link.url) {
            Link(destination: url) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        if link.kind == .source {
                            Image(systemName: "checkmark.seal").font(.footnote).foregroundStyle(KaivoTokens.accent).accessibilityLabel("Source")
                        }
                        Text(verbatim: link.title).font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading)
                    }
                    if !link.context.isEmpty {
                        Text(verbatim: link.context).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.leading).lineLimit(3)
                    }
                    Text(verbatim: link.host).font(.caption).foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(minHeight: 36)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}
