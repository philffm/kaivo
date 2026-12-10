import SwiftUI

/// ⌘K: one field that finds what is saved (articles, highlights and notes, books, feeds) and does what the menus do,
/// each command with its shortcut, so that the keyboard is learnt on the way. Arrows move, Return runs, Escape closes.
struct CommandPalette: View {
    @Environment(Library.self) private var library
    @Environment(FeedsModel.self) private var feeds
    @Environment(SyncModel.self) private var sync
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    let actions: WindowActions
    /// The phone's Search tab: no sheet to close, and the field is focused each time the tab is chosen.
    var asTab = false
    @State private var query = ""
    @State private var chosen = 0
    @FocusState private var typing: Bool

    struct Entry: Identifiable {
        enum Group: Int, CaseIterable { case actions, goTo, articles, notes, books, feeds, settings }
        let id: String
        let group: Group
        let title: String
        var detail: String = ""
        let icon: String
        var shortcut: String = ""
        /// What the words are found in, beyond the title.
        var words: String = ""
        let run: () -> Void
    }

    var body: some View {
        let shown = results
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Find anything or run a command", text: $query)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .focused($typing)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .onSubmit { run(shown) }
                    .onKeyPress(.downArrow) { move(1, in: shown); return .handled }
                    .onKeyPress(.upArrow) { move(-1, in: shown); return .handled }
                    .onKeyPress(.escape) { close(); return .handled }
                    .accessibilityIdentifier("palette-field")
                if asTab {
                    // the phone's Search tab: back to where the search was started from, like Cancel beside a search field
                    Button("Cancel", action: close)
                        .accessibilityIdentifier("palette-close")
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 16)
            Divider()
            ScrollViewReader { proxy in
                List {
                    ForEach(Entry.Group.allCases, id: \.self) { group in
                        let entries = shown.enumerated().filter { $0.element.group == group }
                        if !entries.isEmpty {
                            Section(Self.name(group)) {
                                ForEach(entries, id: \.element.id) { index, entry in
                                    row(entry, selected: index == chosen).id(entry.id)
                                        .onTapGesture { chosen = index; run(shown) }
                                }
                            }
                        }
                    }
                    if shown.isEmpty {
                        Text("Nothing found").foregroundStyle(.secondary)
                    }
                }
                .listStyle(.plain)
                .onChange(of: chosen) { _, now in
                    guard shown.indices.contains(now) else { return }
                    proxy.scrollTo(shown[now].id)
                }
            }
            if !asTab {
            Divider()
            HStack(spacing: 18) {
                Text("↵ Run")
                Text("↑↓ Move")
                Text("esc Close")
                Spacer()
            }
            .font(.footnote).foregroundStyle(.secondary)
            .padding(.horizontal, 20).padding(.vertical, 10)
            }
        }
        .onChange(of: query) { _, _ in chosen = 0 }
        .onAppear { typing = true }
        .modifier(PaletteFrame(asTab: asTab))
    }

    private func row(_ entry: Entry, selected: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: entry.icon)
                .frame(width: 28, height: 28)
                .background((selected ? Color.white.opacity(0.2) : KaivoTokens.accent.opacity(0.12)), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .foregroundStyle(selected ? .white : KaivoTokens.accent)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: entry.title).lineLimit(1)
                if !entry.detail.isEmpty { Text(verbatim: entry.detail).font(.footnote).lineLimit(1).opacity(0.7) }
            }
            Spacer(minLength: 8)
            if !entry.shortcut.isEmpty && !asTab { Text(verbatim: entry.shortcut).font(.footnote.monospaced()).opacity(0.7) }
        }
        .foregroundStyle(selected ? .white : .primary)
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(selected ? KaivoTokens.accent : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .contentShape(Rectangle())
        .listRowSeparator(.hidden)
        .listRowInsets(EdgeInsets(top: 1, leading: 8, bottom: 1, trailing: 8))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    private func move(_ by: Int, in shown: [Entry]) {
        guard !shown.isEmpty else { return }
        chosen = (chosen + by + shown.count) % shown.count
    }

    private func close() {
        guard asTab else { dismiss(); return }
        query = ""
        typing = false
        router.tab = router.tabBeforeSearch
    }

    private func run(_ shown: [Entry]) {
        guard shown.indices.contains(chosen) else { return }
        let entry = shown[chosen]
        if asTab {
            // the tab stays as it was found: empty for the next search
            query = ""
            typing = false
            entry.run()
            return
        }
        dismiss()
        // after the palette has gone, so that a sheet it opens is not refused
        Task { try? await Task.sleep(for: .milliseconds(250)); entry.run() }
    }

    private static func name(_ group: Entry.Group) -> LocalizedStringKey {
        switch group {
        case .actions: "Actions"
        case .goTo: "Go to"
        case .articles: "Articles"
        case .notes: "Highlights and notes"
        case .books: "Books"
        case .feeds: "Feeds"
        case .settings: "Settings"
        }
    }

    // MARK: what can be found

    private var results: [Entry] {
        let words = query.lowercased().split(separator: " ").map(String.init)
        func holds(_ entry: Entry) -> Bool {
            let text = (entry.title + " " + entry.detail + " " + entry.words).lowercased()
            return words.allSatisfy { text.contains($0) }
        }
        if words.isEmpty { return commands + places }
        let limits: [Entry.Group: Int] = [.articles: 6, .notes: 4, .books: 3, .feeds: 3, .settings: 4]
        var found: [Entry] = []
        for group in Entry.Group.allCases {
            let all: [Entry] = switch group {
            case .actions: commands
            case .goTo: places
            case .articles: articles
            case .notes: notes
            case .books: books
            case .feeds: feedEntries
            case .settings: settingsPages
            }
            found += all.filter(holds).prefix(limits[group] ?? 10)
        }
        return found
    }

    private var commands: [Entry] {
        [
            Entry(id: "new-note", group: .actions, title: String(localized: "New note"), icon: "square.and.pencil", shortcut: "⌘N", words: "write") { actions.newNote() },
            Entry(id: "sync", group: .actions, title: String(localized: "Sync now"), icon: "arrow.triangle.2.circlepath", shortcut: "⌘R", words: "refresh fetch") { actions.sync() },
            Entry(id: "find", group: .actions, title: String(localized: "Search the library"), icon: "magnifyingglass", shortcut: "⌘F", words: "find") { actions.find() },
            Entry(id: "add-feed", group: .actions, title: String(localized: "Add a feed…"), icon: "plus", words: "rss subscribe podcast") {
                router.tab = "feeds"; router.feedsSheetRequest = "add"
            },
            Entry(id: "manage-feeds", group: .actions, title: String(localized: "Your feeds"), icon: "list.bullet", words: "manage opml tags mute") {
                router.tab = "feeds"; router.feedsSheetRequest = "manage"
            },
            Entry(id: "import", group: .actions, title: String(localized: "Import a file…"), icon: "square.and.arrow.down", words: "epub book") {
                router.tab = "library"; router.importRequest += 1
            },
            Entry(id: "settings", group: .actions, title: String(localized: "Settings"), icon: "gearshape", shortcut: "⌘,", words: "preferences") { actions.settings() },
        ]
    }

    private var places: [Entry] {
        [("today", String(localized: "Today"), "sun.max", "⌘1"), ("feeds", String(localized: "Feeds"), "dot.radiowaves.up.forward", "⌘2"),
         ("library", String(localized: "Library"), "books.vertical", "⌘3"), ("notes", String(localized: "Notes"), "note.text", "⌘4")]
            .map { tab, title, icon, key in Entry(id: "go-" + tab, group: .goTo, title: title, icon: icon, shortcut: key) { actions.goTo(tab) } }
    }

    private var articles: [Entry] {
        library.articles.map { article in
            Entry(id: "article-" + article.id, group: .articles, title: article.title, detail: article.host, icon: "doc.text",
                  words: article.tags.joined(separator: " ")) { router.open(.article(article.id)) }
        }
    }

    private var notes: [Entry] {
        library.entries.map { note in
            Entry(id: "note-" + note.id, group: .notes, title: note.text, detail: note.title ?? "", icon: note.isHighlight ? "highlighter" : "note.text",
                  words: (note.tags ?? []).joined(separator: " ") + " " + (note.comment ?? "")) {
                if let id = note.article, library.article(id) != nil { router.open(.article(id)) } else { router.tab = "notes" }
            }
        }
    }

    private var books: [Entry] {
        sync.shelf.books.map { book in
            Entry(id: "book-" + book.id, group: .books, title: book.title, detail: book.byline, icon: "book.closed", words: book.topics.joined(separator: " ")) {
                router.tab = "library"
                Task { try? await Task.sleep(for: .milliseconds(300)); sync.shelf.shown = book }
            }
        }
    }

    private var feedEntries: [Entry] {
        feeds.feeds.map { feed in
            Entry(id: "feed-" + feed.url, group: .feeds, title: feed.name, detail: URL(string: feed.url)?.host() ?? "", icon: "dot.radiowaves.up.forward",
                  words: feed.tags.joined(separator: " ")) { router.tab = "feeds"; router.feedsSheetRequest = "manage" }
        }
    }

    private var settingsPages: [Entry] {
        let pages: [(SettingsView.Page, String, String, String)] = [
            (.sync, String(localized: "Sync"), "arrow.triangle.2.circlepath", "library folder server write back"),
            (.safari, String(localized: "Kaivou in Safari"), "safari", "extension"),
            (.look, String(localized: "Appearance"), "textformat.size", "font size text spacing theme dark"),
            (.model, String(localized: "Model for summaries"), "cpu", "ai on device server ollama"),
            (.storage, String(localized: "Storage"), "internaldrive", "space delete books podcasts"),
            (.account, String(localized: "Account and Support Pass"), "person.crop.circle", "subscription purchase"),
        ]
        return pages.map { page, title, icon, words in
            Entry(id: "settings-\(page)", group: .settings, title: title, detail: String(localized: "Settings"), icon: icon, words: words) {
                router.settingsPage = page; actions.settings()
            }
        }
    }
}

/// A sheet on iPad and Mac (⌘K); the whole tab on a phone, below its status bar.
private struct PaletteFrame: ViewModifier {
    let asTab: Bool
    func body(content: Content) -> some View {
        if asTab {
            content.background(Color(.systemBackground))
        } else {
            content
                .presentationDetents([.large])
                .frame(minWidth: 520, idealWidth: 640, minHeight: 420, idealHeight: 560)
        }
    }
}
