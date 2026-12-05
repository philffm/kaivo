import SwiftUI

/// The topics of an article, as the library keeps them, in a row that wraps under its title.
struct ArticleTags: View {
    let tags: [String]
    /// What a tap on a tag does; without it the tags are only shown.
    var pick: ((String) -> Void)?
    /// Adds a chip that changes them.
    var edit: (() -> Void)?

    var body: some View {
        ChipFlow(spacing: 8) {
            ForEach(tags, id: \.self) { tag in
                chip(tag)
            }
            if let edit {
                Button(action: edit) {
                    Label(tags.isEmpty ? LocalizedStringKey("Add topics") : LocalizedStringKey("Edit"), systemImage: tags.isEmpty ? "plus" : "pencil")
                        .font(.footnote.weight(.medium))
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .overlay(Capsule().strokeBorder(KaivoTokens.accent.opacity(0.4)))
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(KaivoTokens.accent)
                .accessibilityLabel("Edit topics")
                .accessibilityIdentifier("edit-topics")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func chip(_ tag: String) -> some View {
        if let pick {
            Button { Haptic.chosen(); pick(tag) } label: { label(tag).frame(minHeight: 44).contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .accessibilityHint("Shows the articles with this topic")
        } else {
            label(tag)
        }
    }

    private func label(_ tag: String) -> some View {
        Text(verbatim: tag)
            .font(.footnote.weight(.medium))
            .lineLimit(1)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(KaivoTokens.accent.opacity(0.14), in: Capsule())
            .accessibilityLabel("Topic \(tag)")
    }
}

/// Rows of chips that wrap where the line ends.
private struct ChipFlow: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += line + spacing; line = 0 }
            x += size.width + spacing
            line = max(line, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: widest, height: y + line)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, line: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX { x = bounds.minX; y += line + spacing; line = 0 }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            line = max(line, size.height)
        }
    }
}
