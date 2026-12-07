import SwiftUI

/// "Notes": notes, the reader's highlights and the AI's, and the questions saved to the notes, newest first.
struct NotesView: View {
    @Environment(Library.self) private var library
    @Environment(Router.self) private var router
    @Environment(SyncModel.self) private var sync
    @State private var filter = NoteItem.Filter.all
    @State private var draft = ""
    @State private var editing: NoteItem?
    @AppStorage("notesBySource") private var bySource = false
    /// The sources opened or closed by hand, and those shown whole. The first one is open by itself.
    @State private var opened: [String: Bool] = [:]
    @State private var whole: Set<String> = []
    private static let shownOfASource = 5
    @FocusState private var writing: Bool
    /// iPad and Mac: entries stand side by side as cards.
    @Environment(\.horizontalSizeClass) private var width


    var body: some View {
        @Bindable var router = router
        let entries = library.entries
        let shown = entries.filter { filter.holds($0) }
        let offered = NoteItem.Filter.offered(entries)
        NavigationStack(path: $router.notesPath) {
            List {
                Section {
                    let arrange = Picker("Arrange", selection: $bySource) {
                        Text("By date").tag(false)
                        Text("By source").tag(true)
                    }
                    .pickerStyle(.segmented)
                    if width == .regular {
                        // a wide screen: the filters and the order share one line, neither runs across it
                        HStack(spacing: 16) {
                            chips(offered)
                            arrange.fixedSize()
                        }
                        .listRowInsets(EdgeInsets()).listRowBackground(Color.clear).listRowSeparator(.hidden)
                    } else {
                        arrange.listRowInsets(EdgeInsets()).listRowBackground(Color.clear).listRowSeparator(.hidden)
                        chips(offered).listRowInsets(EdgeInsets()).listRowBackground(Color.clear).listRowSeparator(.hidden)
                    }
                }
                if bySource {
                    let sources = NoteItem.sources(shown)
                    ForEach(sources) { section($0, first: $0.id == sources.first?.id) }
                } else {
                    ForEach(NoteItem.days(shown), id: \.day) { day in
                        Section {
                            cards(day.items)
                        } header: {
                            // "today" starts a line here
                            Text(verbatim: Self.heading(Dates.relativeDay(day.day))).textCase(nil)
                        }
                    }
                }
                // still being read: say so, rather than show an empty screen
                if shown.isEmpty && !library.loaded {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 80).listRowBackground(Color.clear).listRowSeparator(.hidden)
                }
                if shown.isEmpty && library.loaded {
                    ContentUnavailableView("No notes yet", systemImage: "note.text",
                                           description: Text("Highlights, notes and saved questions appear here."))
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .pullDownToSearch()
            // the last book is gone: so is its view
            .onChange(of: offered.contains(.books)) { _, books in if !books && filter == .books { filter = .all } }
            .navigationTitle("Notes")
            .toolbar { SyncToolbar(sync: sync) }
            .safeAreaInset(edge: .bottom) { composer }
            .routes()
            .sheet(item: $editing) { item in
                NoteEditor(quote: item.isHighlight ? item.text : nil, title: item.isHighlight ? "Comment" : "Note", text: item.written) {
                    library.write($0, on: item)
                }
            }
        }
    }

    private static func heading(_ words: String) -> String { words.prefix(1).localizedUppercase + words.dropFirst() }

    private func chips(_ offered: [NoteItem.Filter]) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(offered) { choice in
                    Button { filter = choice } label: {
                        name(choice).font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14)
                            .frame(minHeight: 36)
                            .foregroundStyle(filter == choice ? Color(.systemBackground) : .primary)
                            .background(filter == choice ? KaivoTokens.accent : Color(.secondarySystemGroupedBackground), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(filter == choice ? .isSelected : [])
                }
            }
            .padding(.vertical, 4)
        }
        .scrollIndicators(.hidden)
    }

    private func name(_ choice: NoteItem.Filter) -> Text {
        switch choice {
        case .all: Text("All")
        case .mine: Text("Mine")
        case .ai: Text("AI")
        case .notes: Text("Notes")
        case .questions: Text("Questions")
        case .books: Text("Books")
        }
    }

    /// A source: its heading opens and closes it, its entries follow one by one.
    private func section(_ source: NoteItem.Source, first: Bool) -> some View {
        let open = opened[source.id] ?? first
        let all = whole.contains(source.id)
        let article = source.items.compactMap(\.article).first.flatMap { library.article($0) }
        return Section {
            Button { opened[source.id] = !open } label: { SourceHeading(source: source, open: open) }
                .buttonStyle(.plain)
                .accessibilityValue(open ? Text("Expanded") : Text("Collapsed"))
            if open {
                cards(all ? source.items : Array(source.items.prefix(Self.shownOfASource)), grouped: true)
                if !all && source.items.count > Self.shownOfASource {
                    Button("Show \(source.items.count - Self.shownOfASource) more") { whole.insert(source.id) }
                }
                if let article {
                    Button("Open article", systemImage: "doc.text") { router.notesPath.append(.article(article.id)) }
                }
            }
        }
    }

    /// One row each on a phone; on a wide screen, as many columns of cards as fit.
    @ViewBuilder private func cards(_ items: [NoteItem], grouped: Bool = false) -> some View {
        if width == .regular {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 12, alignment: .top)], alignment: .leading, spacing: 12) {
                ForEach(items) { item in
                    actions(note(item, grouped: grouped)
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 16, style: .continuous)), item)
                }
            }
            .padding(.vertical, 4)
            .listRowInsets(EdgeInsets()).listRowBackground(Color.clear).listRowSeparator(.hidden)
        } else {
            ForEach(items) { row($0, grouped: grouped) }
        }
    }

    private func note(_ item: NoteItem, grouped: Bool) -> NoteRow {
        NoteRow(item: item,
                open: item.article.flatMap { library.article($0) }.map { article in { router.notesPath.append(.article(article.id)) } },
                keep: { library.keep(item); Haptic.done() }, dismiss: { library.delete(item); Haptic.light() }, grouped: grouped)
    }

    private func row(_ item: NoteItem, grouped: Bool = false) -> some View {
        actions(note(item, grouped: grouped), item)
    }

    private func actions(_ content: some View, _ item: NoteItem) -> some View {
        content
            .swipeActions {
                if item.kind != .question {
                    Button("Delete", systemImage: "trash", role: .destructive) { library.delete(item); Haptic.removed() }
                } else if let article = item.article {
                    // the question stays with its article; it only leaves the notes
                    Button("Remove from notes", systemImage: "minus.circle") { library.setQuestion(article, turn: item.id, noted: false) }
                }
            }
            .onDrag { NSItemProvider(object: item.text as NSString) }
            .contextMenu {
                if item.kind == .note {
                    Button("Edit", systemImage: "pencil") { editing = item }
                } else if item.isHighlight {
                    Button("Comment", systemImage: "text.bubble") { editing = item }
                }
                if item.kind != .question {
                    Button("Delete", systemImage: "trash", role: .destructive) { library.delete(item); Haptic.removed() }
                }
            }
    }

    /// Writing a note, where the thumb is.
    private var composer: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField("Write a note … #tags", text: $draft, axis: .vertical)
                .lineLimit(1...5)
                .focused($writing)
                .padding(.vertical, 8)
                .accessibilityIdentifier("composer")
            Button {
                library.addNote(draft)
                draft = ""
                writing = false
            } label: {
                Image(systemName: "arrow.up.circle.fill").font(.title)
            }
            .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .frame(minWidth: 44, minHeight: 44)
            .accessibilityLabel("Save note")
        }
        .padding(.leading, 16)
        .padding(.trailing, 4)
        .modifier(ComposerGround())
        // a line of a note, not the width of a large window
        .frame(maxWidth: width == .regular ? 680 : .infinity)
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
        // ⌘N: the field takes the typing
        .task(id: router.noteRequest) {
            guard router.noteRequest != router.noteHandled else { return }
            router.noteHandled = router.noteRequest
            try? await Task.sleep(for: .milliseconds(150))
            writing = true
        }
    }
}

private struct ComposerGround: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        } else {
            content.background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
    }
}

struct NoteRow: View {
    let item: NoteItem
    /// To the article, where it is in the app.
    let open: (() -> Void)?
    let keep: () -> Void
    let dismiss: () -> Void
    /// Below its source's heading: the row says where in the source it is instead of naming it.
    var grouped = false

    /// A word that can be tapped over a finger's height.
    private func target(_ title: LocalizedStringKey) -> some View {
        Text(title).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                kind.font(.footnote.weight(.semibold)).foregroundStyle(tint)
                if item.here == true { Text("Only on this iPhone").font(.footnote).foregroundStyle(.secondary) }
                if grouped {
                    Spacer(minLength: 8)
                    Text(verbatim: place).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            if item.isHighlight {
                Text(verbatim: item.text)
                    .font(.system(.body, design: .serif))
                    .foregroundStyle(item.kind == .ghost ? KaivoTokens.savedNoteGhostFg : KaivoTokens.savedNoteUserFg)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(item.kind == .ghost ? KaivoTokens.savedNoteGhostBg : KaivoTokens.savedNoteUserBg)
            } else {
                Text(verbatim: item.text).font(item.kind == .question ? .headline : .body)
            }
            if let answer = item.answer { Text(Self.marked(answer)).font(.callout) }
            if let quote = item.quote, !quote.isEmpty {
                Text(verbatim: quote).font(.system(.footnote, design: .serif)).foregroundStyle(.secondary)
            }
            if let comment = item.comment, !comment.isEmpty {
                Divider()
                if item.fromReader == true { Text("Your note from the reader").font(.footnote.weight(.semibold)) }
                Text(verbatim: comment).font(.callout)
            }
            if let tags = item.tags, !tags.isEmpty {
                Text(verbatim: tags.map { "#" + $0 }.joined(separator: " ")).font(.footnote).foregroundStyle(KaivoTokens.accent)
            }
            if grouped {
                // the heading names the source
            } else if let title = item.title, let open {
                Button(action: open) {
                    Label { Text(verbatim: title).lineLimit(1) } icon: { Image(systemName: "doc.text") }
                        .font(.footnote).frame(minHeight: 32)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
            } else if item.book == true, let title = item.title {
                Label { Text(verbatim: title).lineLimit(1) } icon: { Image(systemName: "book.closed") }
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if item.kind == .ghost {
                HStack(spacing: 20) {
                    Button(action: keep) { target("Keep").fontWeight(.semibold) }
                    Button(action: dismiss) { target("Dismiss").foregroundStyle(.secondary) }
                }
                .buttonStyle(.borderless)
                .font(.subheadline)
            }
        }
        .padding(.vertical, 4)
    }

    /// The chapter, where there is one, and the day.
    private var place: String {
        [item.chapter, item.when.isEmpty ? nil : item.date.formatted(.dateTime.day().month())].compactMap { $0 }.joined(separator: " · ")
    }

    /// What the entry is called: it says where it is from, a book or the reader's own words.
    private var kind: Label<Text, Image> {
        let book = item.book == true
        return switch item.kind {
        case .note: book ? Label("Your note on the book", systemImage: "note.text") : Label("Your own note", systemImage: "note.text")
        case .user: book ? Label("From the book", systemImage: "book.closed") : Label("Your highlight", systemImage: "highlighter")
        case .ghost: Label("AI highlight", systemImage: "sparkles")
        case .question: Label("Question", systemImage: "questionmark.bubble")
        }
    }

    private var tint: Color {
        switch item.kind {
        case .user: KaivoTokens.savedNoteUserFg
        case .ghost: KaivoTokens.savedNoteGhostFg
        case .note, .question: KaivoTokens.accent
        }
    }

    /// Bold and italic as written; nothing in it can be tapped.
    static func marked(_ answer: String) -> AttributedString {
        // the points of a list stay lines; their sign becomes a bullet
        let answer = answer.replacingOccurrences(of: "(?m)^\\s*[-*]\\s+", with: "• ", options: .regularExpression)
        var text = (try? AttributedString(markdown: answer, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(answer)
        for run in text.runs where run.link != nil { text[run.range].link = nil }
        return text
    }
}

private struct SourceHeading: View {
    let source: NoteItem.Source
    let open: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: source.kind == .book ? "book.closed" : source.kind == .none ? "note.text" : "doc.text")
                .foregroundStyle(KaivoTokens.accent).frame(width: 24).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                if let title = source.title { Text(verbatim: title).font(.headline) } else { Text("Without a source").font(.headline) }
                if !line.isEmpty { Text(verbatim: line).font(.footnote).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 8)
            Text(verbatim: source.items.count.formatted()).font(.footnote).foregroundStyle(.secondary)
            Image(systemName: open ? "chevron.down" : "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.secondary).accessibilityHidden(true)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }

    private var line: String {
        let kind: String? = switch source.kind {
        case .book: String(localized: "Book")
        case .article: String(localized: "Article")
        case .page, .none: nil
        }
        return [source.detail, kind].compactMap { $0 }.joined(separator: " · ")
    }
}
