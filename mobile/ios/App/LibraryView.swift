import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    fileprivate enum Filter: String, CaseIterable, Identifiable {
        case all, unread, highlighted
        var id: Self { self }
        var title: LocalizedStringKey { self == .all ? "All" : self == .unread ? "Unread" : "Highlighted" }
    }

    @Environment(Library.self) private var library
    @State private var search = LaunchOptions.search ?? ""
    @State private var filter = Filter.all
    /// The topics narrowed down to, in the order they were chosen (kept by the router: the reader's tags set them as well).
    private var chosen: [String] {
        get { router.chosenTopics }
        nonmutating set { router.chosenTopics = newValue }
    }
    /// A topic held over the middle of the net.
    @State private var preview: String?
    /// The article a note is being written about, and the one asked about deleting (from the menu of a long press).
    /// The articles whose text holds the search (the titles are matched at once; the text is read beside the screen).
    @State private var textMatches: [ArticleSearch.Match] = []
    /// What is on screen, for the timeline (not observed here: scrolling must not redraw the list).
    @State private var visibleRows = VisibleRows()
    @State private var noting: Article?
    @State private var deleting: Article?
    /// The search field is open (⌘F asks for it).
    @State private var searching = false
    @State private var importing = false
    @Environment(Router.self) private var router
    @Environment(SyncModel.self) private var sync
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// What the filter and the search leave, before any topic.
    private var matching: [Article] {
        library.articles.filter { article in
            article.matches(filter)
                && (search.isEmpty || ([article.title, article.host] + article.tags).contains { $0.localizedStandardContains(search) })
        }
    }

    /// An article in a list: opens, swipes away, and offers its menu to a long press. `snippet`: where the search found it.
    private func row(_ article: Article, snippet: String? = nil) -> some View {
        NavigationLink(value: Route.article(article.id)) {
            VStack(alignment: .leading, spacing: 6) {
                ArticleRow(article: article)
                if let snippet { Text(ArticleSearch.marked(snippet, words: search)).font(.footnote).foregroundStyle(.secondary).lineLimit(3) }
            }
        }
        .onAppear { visibleRows.ids.insert(article.id) }
        .onDisappear { visibleRows.ids.remove(article.id) }
        .swipeActions {
            Button("Delete", systemImage: "trash", role: .destructive) { library.remove(article.id); Haptic.removed() }
        }
        .hoverEffect(.highlight)
        .onDrag { article.url.map { NSItemProvider(object: $0 as NSURL) } ?? NSItemProvider() }
        .contextMenu {
            ArticleMenu(article: article, note: { noting = article }, delete: { deleting = article })
        } preview: {
            ArticlePreview(article: article)
        }
    }

    private func askToDelete(_ route: Route?) -> KeyPress.Result {
        guard case .article(let id)? = route, let article = library.article(id) else { return .ignored }
        deleting = article
        return .handled
    }

    var body: some View {
        @Bindable var router = router
        return ListAndDetail(path: $router.libraryPath, empty: "Choose an article", symbol: "books.vertical") { selection in
            let matching = matching   // filtered once for the list and the net
            let either = router.topicsEither && chosen.count == 2
            let shown = Library.narrowed(matching, to: chosen, either: either)
            let listed = preview.map { topic in shown.filter { $0.tags.contains(topic) } } ?? shown
            // filed by month, after the topics have narrowed it down: only the months that have something
            let groups = Months.group(listed)
            // from about three months on, the edge of the list is a timeline
            let scrubber = groups.count >= 4 && search.isEmpty
            return ScrollViewReader { proxy in
            List(selection: selection) {
                // before anything is typed: what was begun and not finished. In the list, not as suggestions: those are
                // drawn without a ground over the list on a Mac, and the two ran into each other
                if searching && search.isEmpty {
                    let begun = library.articles.filter { $0.progress > 0 && $0.progress < 1 }.prefix(5)
                    if !begun.isEmpty { Section("Continue reading") { ForEach(Array(begun)) { row($0) } } }
                }
                if !library.articles.isEmpty {
                    Section {
                        Group {
                            if chosen.isEmpty {
                                TopicBubbles(topics: Array(library.topics.prefix(6)), pick: { name in
                                    withAnimation(reduceMotion ? nil : .snappy) { chosen = [name] }
                                }, count: { pair, either in
                                    Library.narrowed(matching, to: pair, either: either).count
                                }, join: { pair, either in
                                    withAnimation(reduceMotion ? nil : .snappy) { chosen = pair; router.topicsEither = either }
                                })
                            } else {
                                let related = either ? [] : Library.related(shown, to: chosen)
                                TopicNet(chosen: $router.chosenTopics, either: $router.topicsEither,
                                         pairCounts: chosen.count == 2 ? (Library.narrowed(matching, to: chosen).count, Library.narrowed(matching, to: chosen, either: true).count) : (0, 0),
                                         articles: shown.count, related: related,
                                         // further out only from a single topic: with two, the way back would be lost
                                         beyond: chosen.count == 1 ? Library.beyond(matching, from: chosen, through: Array(related.prefix(NetLayout.most)), most: NetLayout.outerMost) : [],
                                         preview: $preview)
                            }
                        }
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                        .onAppear { visibleRows.topics = true }
                        .onDisappear { visibleRows.topics = false }
                    }
                    .listRowSeparator(.hidden)
                }
                // the graph is the overview and stands first; the books follow it, and the articles with their own switch
                BooksSection(shelf: sync.shelf, chosen: chosen, either: either, search: search)
                if !library.articles.isEmpty {
                    Section {
                        Picker("Show", selection: $filter) {
                            ForEach(Filter.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                    }
                    .listRowSeparator(.hidden)
                }
                if !search.isEmpty {
                    // by what was found, not by month: the titles first, then what the words of the articles hold
                    let titled = Set(listed.map(\.id))
                    let inText = textMatches.compactMap { match -> (Article, String)? in
                        guard !titled.contains(match.id), let article = library.article(match.id), article.matches(filter),
                              !Library.narrowed([article], to: chosen, either: either).isEmpty else { return nil }
                        return (article, match.snippet)
                    }
                    if !listed.isEmpty {
                        Section("Titles") { ForEach(listed) { row($0) } }
                    }
                    if !inText.isEmpty {
                        Section("In the text") { ForEach(inText, id: \.0.id) { row($0.0, snippet: $0.1) } }
                    }
                    if listed.isEmpty && inText.isEmpty && BookCard.narrowed(sync.shelf.books, to: chosen, either: either, search: search).isEmpty {
                        ContentUnavailableView.search(text: search)
                    }
                } else if groups.isEmpty {
                    Section {
                    if listed.isEmpty {
                        if !search.isEmpty {
                            ContentUnavailableView.search(text: search)
                        } else if library.articles.isEmpty, let failure = library.failure {
                            // an empty list must not pass for an empty library
                            ContentUnavailableView("The library could not be read.", systemImage: "exclamationmark.triangle",
                                                   description: Text(verbatim: failure))
                        } else if library.loaded {
                            ContentUnavailableView("No articles", systemImage: "books.vertical",
                                                   description: library.articles.isEmpty ? Text("Save articles from your feeds and they appear here.") : Text("Nothing matches this filter."))
                        }
                    }
                    } header: {
                    if !chosen.isEmpty {
                        let names = either ? TopicNet.eitherNames(chosen) : NetLayout.together(chosen + [preview].compactMap { $0 }).joined(separator: " + ")
                        HStack(spacing: 4) {
                            if preview != nil { Text("Preview"); Text(verbatim: "·") }
                            Text(verbatim: "\(names) · \(listed.count.formatted())")
                        }
                        .textCase(nil)
                    }
                    } footer: {
                        if !listed.isEmpty { SampleNote() }
                    }
                } else {
                    ForEach(groups) { group in
                        Section {
                            ForEach(group.articles) { article in row(article) }
                        } header: {
                            VStack(alignment: .leading, spacing: 2) {
                                if group.id == groups.first?.id, !chosen.isEmpty {
                                    if !chosen.isEmpty {
                                        let names = either ? TopicNet.eitherNames(chosen) : NetLayout.together(chosen + [preview].compactMap { $0 }).joined(separator: " + ")
                                        HStack(spacing: 4) {
                                            if preview != nil { Text("Preview"); Text(verbatim: "·") }
                                            Text(verbatim: "\(names) · \(listed.count.formatted())")
                                        }
                                        .textCase(nil)
                                    }
                                }
                                HStack {
                                    Text(verbatim: TimelineScrubber.title(group))
                                    Spacer()
                                    Text(verbatim: group.articles.count.formatted()).foregroundStyle(.secondary)
                                }
                            }
                        } footer: {
                            if group.id == groups.last?.id { SampleNote() }
                        }
                    }
                }
            }
            .navigationTitle("Library")
            .toolbar {
                SyncToolbar(sync: sync)
                ToolbarItem(placement: .topBarLeading) {
                    Button { importing = true } label: { Label("Import a file…", systemImage: "square.and.arrow.down") }
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [UTType("org.idpf.epub-container") ?? .data]) { result in
                guard case .success(let url) = result, let copy = IncomingBook.borrow(url) else { return }
                router.incomingBook = IncomingBook(file: copy)
            }
            .searchable(text: $search, isPresented: $searching, prompt: "Words, topics, sources")
            .pullDownToSearch()
            .task(id: router.importRequest) {
                guard router.importRequest != router.importHandled else { return }
                router.importHandled = router.importRequest
                importing = true
            }
            .task(id: router.findRequest) {
                guard router.findRequest != router.findHandled else { return }
                router.findHandled = router.findRequest
                searching = true
            }
            // Delete takes the chosen article away, after asking
            .onKeyPress(.delete) { askToDelete(selection.wrappedValue) }
            .onKeyPress(.deleteForward) { askToDelete(selection.wrappedValue) }
            .task { await sync.shelf.refresh() }
            .onChange(of: sync.fetching) { _, fetching in
                if !fetching { Task { await sync.shelf.refresh() } }
            }
            // the words of the articles are read beside the screen once the typing has paused
            .task(id: search) {
                guard !search.isEmpty else { textMatches = []; return }
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
                let articles = library.articles, words = search
                let found = await Task.detached(priority: .userInitiated) { ArticleSearch.inText(articles, words: words) }.value
                if !Task.isCancelled { textMatches = found }
            }
            .modifier(BookPresentation(shelf: sync.shelf))
            .sheet(item: $noting) { article in
                NoteEditor(quote: nil, title: "Note", text: "") { library.addNote($0, url: article.link, title: article.title) }
            }
            .confirmationDialog("Delete this article?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                                titleVisibility: .visible, presenting: deleting) { article in
                Button("Delete", role: .destructive) { library.remove(article.id); Haptic.removed() }
            }
            // the timeline has a strip of its own beside the list
            .safeAreaInset(edge: .trailing, spacing: 0) {
                if scrubber {
                    TimelineScrubber(groups: groups, visible: visibleRows) { article, within in
                        // an anchor a little above the top takes the list part of the way into the row (a row is about an
                        // eighth of the list): the next article is reached without a jump
                        proxy.scrollTo(article.id, anchor: UnitPoint(x: 0.5, y: -within * 0.13))
                    }
                    .padding(.vertical, 90)
                    .padding(.trailing, 4)
                }
            }
            }
        }
    }
}

private extension Article {
    /// Whether the library's "All / Unread / Highlighted" filter lets it through.
    func matches(_ filter: LibraryView.Filter) -> Bool {
        filter == .all || (filter == .unread ? isUnread : firstHighlight != nil)
    }
}
