import CoreSpotlight
import SwiftUI
import WidgetKit

/// System components only, so the app looks and behaves like the iPhone it runs on (Liquid Glass on iOS 26 and later).
/// Do not give bars or lists a background of their own: that switches the system material off.
struct RootView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var library: Library
    @State private var sync: SyncModel
    @State private var account: Account
    @State private var pass: PassStore
    @State private var feeds: FeedsModel
    @State private var status = ExtensionStatus()
    @State private var speaker = Speaker()
    @State private var router = Router()
    @State private var summaries = Summaries()
    @State private var questions = Questions()
    @State private var inbox = InboxWatch()
    @State private var fetching = false
    @State private var widgetWork: Task<Void, Never>?
    @State private var welcoming = false
    @AppStorage(WelcomeView.seenKey) private var welcomed = false
    @Environment(\.horizontalSizeClass) private var width

    init() {
        // the same ones the work in the background uses
        let models = AppModels.shared
        _library = State(initialValue: models.library)
        _sync = State(initialValue: models.sync)
        _account = State(initialValue: models.account)
        _pass = State(initialValue: models.pass)
        _feeds = State(initialValue: models.feeds)
    }

    var body: some View {
        @Bindable var sync = sync
        @Bindable var router = router
        return tabs
            .environment(\.tabsStay, width == .regular)
            .environment(library)
            .environment(feeds)
            .environment(status)
            .environment(speaker)
            .environment(router)
            .environment(summaries)
            .environment(questions)
            .environment(sync)
            .environment(account)
            .environment(pass)
            // renewals and purchases that wait are heard from the start on
            .task { pass.start() }
            // what the menu bar and the keyboard shortcuts ask of this window
            .focusedSceneValue(\.windowActions, actions)
            // a web address dropped on the window is saved like one that was shared
            .dropDestination(for: URL.self) { urls, _ in saveDropped(urls) }
            .dropDestination(for: String.self) { texts, _ in saveDropped(texts.compactMap { SharedLinks.link(in: $0) }) }
            // continued from another device, or chosen in the system's search
            .onContinueUserActivity(ReadingActivity.type) { activity in
                if let id = activity.userInfo?["id"] as? String { router.open(.article(id)) }
            }
            .onContinueUserActivity(CSSearchableItemActionType) { activity in
                if let identifier = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String, let id = SpotlightIndex.article(of: identifier) {
                    router.open(.article(id))
                }
            }
            // a scanned library code leads straight to the screen that asks before it connects
            .sheet(isPresented: $sync.shown) {
                NavigationStack {
                    LibrarySyncView().toolbar { Button("Done") { sync.shown = false } }
                }
                .environment(sync)
                .environment(account)
                .environment(pass)
            }
            .fullScreenCover(item: Binding(get: { WakeCenter.shared.playing }, set: { WakeCenter.shared.playing = $0 })) { request in
                WakePlayerView(request: request)
                    .environment(library)
                    .environment(feeds)
                    .environment(router)
            }
            .onAppear {
                #if DEBUG
                if #available(iOS 26.0, *), LaunchOptions.ring {
                    // `-KaivoRing YES`: let the alarm ring in a few seconds, without tapping through the settings
                    Task {
                        do { try await WakeAlarm.test(WakeSettings.load(), in: 20); print("KaivoRing: scheduled") }
                        catch { print("KaivoRing: \(error)") }
                    }
                }
                if LaunchOptions.wake { WakeCenter.shared.playing = WakeRequest(mode: .briefing, noBadNews: false) }
                if LaunchOptions.touches { TouchDots.install() }
                #endif
            }
            .onOpenURL { url in
                #if DEBUG
                if url.host() == "wake-preview" { WakeCenter.shared.playing = WakeRequest(mode: .briefing, noBadNews: false); return }
                #endif
                if url.isFileURL {
                    // an EPUB from Files or another app: the choice comes first (the file is copied while the access lasts)
                    guard url.pathExtension.lowercased() == "epub", let copy = IncomingBook.borrow(url) else { return }
                    router.incomingBook = IncomingBook(file: copy)
                    return
                }
                if url.scheme == "aish-library" {
                    sync.shown = true
                    Task { await sync.read(url.absoluteString) }
                    return
                }
                if let link = DeepLink(url) { router.open(link) }
            }
            .sheet(isPresented: $router.palette) {
                CommandPalette(actions: actions)
                .environment(library).environment(feeds).environment(sync).environment(router)
            }
            .sheet(item: $router.incomingBook) { OpenBookView(book: $0).environment(sync) }
            .sheet(isPresented: $welcoming, onDismiss: { welcomed = true }) {
                WelcomeView().environment(status).interactiveDismissDisabled()
            }
            // once, when the library has been read and holds nothing yet
            .onChange(of: library.loaded, initial: true) { _, loaded in
                if loaded && WelcomeView.isDue(empty: library.articles.isEmpty, seen: welcomed) { welcoming = true }
            }
            // asked for by Siri or a shortcut: acted on once the library is there
            .onChange(of: AppRequests.shared.pending, initial: true) { _, _ in answerRequest() }
            .onChange(of: library.loaded) { _, _ in answerRequest() }
            // a summary that has just been written goes to the library
            .onChange(of: summaries.running) { before, now in
                if before != nil && now == nil { Task { await sync.changedHere() } }
            }
            .onChange(of: scenePhase, initial: true) { _, phase in
                if phase == .active {
                    status.refresh()
                    takeHandedOver()
                    // the session is renewed and the pass looked at before the library is asked for
                    Task {
                        await account.refresh()
                        await pass.finishOpen()
                        await sync.fetch()
                    }
                    Task { await feeds.refresh(ifOlderThan: 15 * 60) }
                    // what arrives while the app is in front shows at once
                    inbox.start([SafariInbox.directory, SharedLinks.directory]) { takeHandedOver() }
                } else if phase == .background {
                    inbox.stop()
                    AudioPlayer.shared.note()
                    BackgroundRefresh.schedule()
                }
            }
            // not before the library is read: the widgets would show an empty one
            // (made a moment after the last change, off the way of the tab bar: it goes through every article and feed item)
            .onChange(of: library.loaded ? [library.revision, feeds.revision] : nil, initial: true) { _, value in
                guard !LaunchOptions.samples, value != nil else { return }
                widgetWork?.cancel()
                widgetWork = Task {
                    try? await Task.sleep(for: .seconds(1))
                    guard !Task.isCancelled else { return }
                    SharedStore.write(snapshot, to: Snapshot.file)
                    WidgetCenter.shared.reloadAllTimelines()
                    SpotlightIndex.update(articles: library.articles, notes: library.entries)
                }
            }
    }

    private func answerRequest() {
        guard library.loaded, let request = AppRequests.shared.pending else { return }
        AppRequests.shared.pending = nil
        switch request {
        case .continueReading:
            // the first started article, as "Today" and the widget show it
            if let article = library.articles.first(where: { $0.progress > 0 && $0.progress < 1 }) ?? library.articles.first {
                router.open(.article(article.id))
            }
        case .briefing:
            router.open(.today)
            let text = feeds.briefingText
            if !text.isEmpty && speaker.current != "briefing" { speaker.toggle("briefing", text: text, title: String(localized: "Briefing")) }
        case .continueEpisode:
            guard let (id, sound, title, show) = Self.episodeToContinue(PodcastStore.shared, feeds) else { return router.open(.today) }
            if let entry = feeds.entries.first(where: { $0.id == id }) { router.open(.item(feed: entry.feed.url, id: entry.stored.item.id)) }
            speaker.stop()
            if AudioPlayer.shared.current != id || !AudioPlayer.shared.playing { AudioPlayer.shared.toggle(id, url: sound, title: title, show: show) }
        }
    }

    /// The episode listened to last that is not finished and can still be played.
    static func episodeToContinue(_ podcasts: PodcastStore, _ feeds: FeedsModel) -> (String, URL, String, String)? {
        let entries = feeds.entries
        for id in podcasts.started {
            if let entry = entries.first(where: { $0.id == id }), let sound = entry.stored.item.audio.flatMap(URL.init(string:)) {
                return (id, sound, entry.stored.item.title, entry.feed.name)
            }
            if podcasts.file(id) != nil, let kept = podcasts.episode(id), let sound = URL(string: kept.address) { return (id, sound, kept.title, kept.show) }
        }
        return nil
    }

    /// Web addresses dropped on the window (from a browser's address bar, a page, a message). → whether there was one
    private func saveDropped(_ urls: [URL]) -> Bool {
        let links = urls.filter { SharedLinks.isWeb($0) }
        for url in links {
            SharedLinks.add(SharedLink(url: url.absoluteString, title: url.host() ?? "", summarize: false, date: .now, recommendation: nil))
        }
        if !links.isEmpty { takeHandedOver() }
        return !links.isEmpty
    }

    /// What Safari and the share sheet have left for the app.
    private func takeHandedOver() {
        let fromSafari = library.importFromSafari()
        Task {
            if fromSafari { await sync.changedHere() }
        }
        Task {
            await library.takeShared()
            await finishShared()
        }
        feeds.importFromSafari()
    }

    /// Fetches the text of shared links, one after the other, and starts the summaries asked for with them. A page that
    /// cannot be fetched is tried again the next time the app is opened.
    private func finishShared() async {
        guard !fetching else { return }
        fetching = true
        defer { fetching = false }
        var tried: Set<Article.ID> = []
        defer { if !tried.isEmpty { Task { await sync.changedHere() } } }
        while let article = library.articles.first(where: { $0.pending != nil && !tried.contains($0.id) }) {
            tried.insert(article.id)
            if article.passages.isEmpty, let url = article.url, let page = await PageFetcher().fetch(url) {
                library.fill(article.id, with: page)
            }
            guard let now = library.article(article.id), !now.passages.isEmpty else { continue }
            if now.pending?.summary == true {
                // stays asked for until the summary is there: without a server, or after a failure, it is tried again
                if ModelEndpoint.current != nil { summaries.summarize(now.id, in: library, asking: false) }
            } else {
                library.nothingPending(now.id)
            }
        }
    }

    /// What the menu bar, the keyboard and ⌘K (or the Search tab) ask of this window.
    private var actions: WindowActions {
        WindowActions(
            goTo: { router.tab = $0 },
            newNote: { router.tab = "notes"; router.noteRequest += 1 },
            sync: { Task { await sync.fetch() }; Task { await feeds.refresh(ifOlderThan: 0) } },
            find: { router.tab = "library"; router.findRequest += 1 },
            settings: { router.tab = "today"; router.settingsRequest += 1 },
            palette: { router.palette = true })
    }

    @ViewBuilder
    private var tabs: some View {
        #if DEBUG
        if router.tab == "widgets" { WidgetGallery() } else { tabView }
        #else
        tabView
        #endif
    }

    /// Tabs at the bottom where it is narrow; where there is room (unfolded, a tablet) the system can show them at the top
    /// or as a sidebar. They must stay reachable while a list and an article are side by side.
    @ViewBuilder
    private var tabView: some View {
        @Bindable var router = router
        if #available(iOS 18.0, *) {
            TabView(selection: $router.tab) {
                Tab("Today", systemImage: "sun.max", value: "today") { TodayView() }
                Tab("Feeds", systemImage: "dot.radiowaves.up.forward", value: "feeds") { FeedsView() }
                Tab("Library", systemImage: "books.vertical", value: "library") { LibraryView() }
                Tab("Notes", systemImage: "note.text", value: "notes") { NotesView() }
                // a phone: what ⌘K finds and does, as a tab of its own at the thumb (beside the others from iOS 26 on)
                if width == .compact {
                    Tab("Find", systemImage: "text.magnifyingglass", value: "search", role: .search) {
                        CommandPalette(actions: actions, asTab: true)
                    }
                }
            }
            .tabViewStyle(.sidebarAdaptable)
        } else {
            classicTabs
        }
    }

    private var classicTabs: some View {
        @Bindable var router = router
        return TabView(selection: $router.tab) {
            TodayView()
                .tabItem { Label("Today", systemImage: "sun.max") }
                .tag("today")
            FeedsView()
                .tabItem { Label("Feeds", systemImage: "dot.radiowaves.up.forward") }
                .tag("feeds")
            LibraryView()
                .tabItem { Label("Library", systemImage: "books.vertical") }
                .tag("library")
            NotesView()
                .tabItem { Label("Notes", systemImage: "note.text") }
                .tag("notes")
        }
    }

    private var snapshot: Snapshot { Snapshot.make(library: library, feeds: feeds) }
}

extension Snapshot {
    @MainActor
    static func make(library: Library, feeds: FeedsModel) -> Snapshot {
        var snapshot = Snapshot()
        snapshot.headlines = feeds.newest.map {
            Headline(id: $0.id, title: $0.stored.item.title, source: $0.feed.name, link: DeepLink.item(feed: $0.feed.url, id: $0.stored.item.id).url)
        }
        // one highlight a day, the same all day
        let highlighted = library.highlighted
        if !highlighted.isEmpty {
            let article = highlighted[(Calendar.current.ordinality(of: .day, in: .era, for: .now) ?? 0) % highlighted.count]
            snapshot.quote = Quote(text: article.firstHighlight ?? "", source: article.host, link: DeepLink.article(article.id).url)
        }
        if let article = library.articles.first(where: { $0.progress > 0 && $0.progress < 1 }) {
            snapshot.reading = Reading(title: article.title, source: article.host, progress: article.progress, link: DeepLink.article(article.id).url)
        }
        return snapshot
    }
}

/// Debug builds can start on a given screen, e.g. `simctl launch booted <id> -KaivoStartTab library` (for screenshots).
enum LaunchOptions {
    static var startTab: String { debugValue("KaivoStartTab") ?? "today" }
    static var startArticle: String? { debugValue("KaivoStartArticle") }
    static var showSummary: Bool { debugValue("KaivoShowSummary") != nil }
    /// `-KaivoShowMenu text`: opens the reader's menu on that page (summary, text, listen, more).
    static var showMenu: String? { debugValue("KaivoShowMenu") }
    /// `-KaivoSpread YES`: the samples saved some weeks apart, to see a long library.
    static var spread: Bool { debugValue("KaivoSpread") != nil }
    /// `-KaivoSearch words`: the library opens with this typed into its search.
    static var search: String? { debugValue("KaivoSearch") }
    /// `-KaivoTopics a,b -KaivoEither YES`: the library opens narrowed to these topics.
    static var topics: [String] { debugValue("KaivoTopics")?.split(separator: ",").map(String.init) ?? [] }
    static var either: Bool { debugValue("KaivoEither") != nil }
    static var touches: Bool { debugValue("KaivoTouches") != nil }
    /// Writes the samples as real data (replacing what is there), for a demo device: widgets and highlights then work.
    static var seed: Bool { debugValue("KaivoSeed") != nil }
    static var demo: Bool { debugValue("KaivoDemo") != nil }
    static var ring: Bool { debugValue("KaivoRing") != nil }
    /// `-KaivoWake YES`: start on the screen that follows the alarm.
    static var wake: Bool { debugValue("KaivoWake") != nil }
    /// App Store screenshots: samples without the "sample" notes and the setup reminder.
    static var screenshots: Bool { debugValue("KaivoScreenshots") != nil }
    /// `-KaivoWriteBack YES`: runs of the library also write back. For trying it against a test place.
    static var writeBack: Bool { debugValue("KaivoWriteBack") != nil }
    /// `-KaivoAPI http://localhost:3926`: byPhil's service stood in for by a test server.
    static var api: URL? { debugValue("KaivoAPI").flatMap { URL(string: $0) } }
    /// Made-up feeds and articles instead of the real ones (never in a release build).
    static var samples: Bool { screenshots || debugValue("KaivoSamples") != nil }

    private static func debugValue(_ key: String) -> String? {
        #if DEBUG
        UserDefaults.standard.string(forKey: key)
        #else
        nil
        #endif
    }
}
