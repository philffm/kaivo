import SwiftUI

/// Under the questions: what was written on the article and the passages marked in it, folded to one row like the summary,
/// with how many there are.
struct ArticleNotes: View {
    let article: Article
    @Environment(Library.self) private var library
    @State private var open = false

    var body: some View {
        let items = library.entries.filter { $0.article == article.id && $0.kind != .question }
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
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .background(KaivoTokens.accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .tint(KaivoTokens.accent)
        }
    }

    private func row(_ item: NoteItem) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: item.kind == .note ? "note.text" : item.kind == .ghost ? "sparkles" : "highlighter")
                .font(.footnote).foregroundStyle(KaivoTokens.accent).frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: item.text).font(.subheadline)
                if let comment = item.comment, !comment.isEmpty {
                    Text(verbatim: comment).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
