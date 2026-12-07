import SwiftUI
import UniformTypeIdentifiers

struct FeedsView: View {
    @Environment(FeedsModel.self) private var feeds
    @Environment(Router.self) private var router
    @Environment(SyncModel.self) private var sync
    @State private var filter = FeedFilter.all
    /// Only the feeds of this category; nil for all of them.
    @State private var category: String?
    /// Among the podcasts: the loaded ones only.
    @State private var loadedOnly = false
    @State private var podcastStore = PodcastStore.shared
    @State private var sheet: Sheet?

    private enum Sheet: String, Identifiable { case add, manage; var id: String { rawValue } }

    var body: some View {
        @Bindable var router = router
        ListAndDetail(path: $router.feedsPath, empty: "Choose an article", symbol: "dot.radiowaves.up.forward") { selection in
            List(selection: selection) {
                if feeds.feeds.isEmpty {
                    Section {
                        ContentUnavailableView("No feeds yet", systemImage: "dot.radiowaves.up.forward",
                                               description: Text("Follow sites and podcasts you choose. Pick one to start."))
                    }
                    .listRowBackground(Color.clear)
                    SuggestedSection()
                } else {
                    let entries = feeds.entries
                    // offered where there is something to listen to
                    let podcasts = entries.contains(where: \.isPodcast)
                    let chosen = filter == .podcasts && !podcasts ? .all : filter
                    Picker("Show", selection: Binding(get: { chosen }, set: { filter = $0 })) {
                        Text("All").tag(FeedFilter.all)
                        Text("Unread").tag(FeedFilter.unread)
                        if podcasts { Text("Podcasts").tag(FeedFilter.podcasts) }
                    }
                    .pickerStyle(.segmented)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    let categories = feeds.categories
                    // one that no feed has any more counts as none
                    let narrowed = category.flatMap { categories.contains($0) ? $0 : nil }
                    if !categories.isEmpty {
                        ScrollView(.horizontal) {
                            HStack(spacing: 8) {
                                ForEach(categories, id: \.self) { name in
                                    let on = narrowed == name
                                    let unread = entries.filter { !$0.stored.read && $0.feed.has(category: name) && (chosen != .podcasts || $0.isPodcast) }.count
                                    chip(Text(verbatim: unread > 0 ? "\(name)  \(unread)" : name), on: on) { category = on ? nil : name }
                                }
                            }
                            .padding(.vertical, 1)
                        }
                        .scrollIndicators(.hidden)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .accessibilityIdentifier("categories")
                    }
                    let inCategory = narrowed.map { name in entries.filter { $0.feed.has(category: name) } } ?? entries
                    let loaded = inCategory.filter { if case .loaded = podcastStore.state($0.id) { true } else { false } }
                    if chosen == .podcasts && !loaded.isEmpty {
                        HStack(spacing: 8) {
                            chip(Text("All episodes"), on: !loadedOnly) { loadedOnly = false }
                            chip(Text("Loaded · \(loaded.count)"), on: loadedOnly) { loadedOnly = true }
                        }
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    }
                    Section {
                        let shown = chosen == .podcasts && loadedOnly && !loaded.isEmpty ? loaded : inCategory.filter(chosen.shows)
                        ForEach(shown) { entry in
                            NavigationLink(value: Route.item(feed: entry.feed.url, id: entry.stored.item.id)) { EntryRow(entry: entry, episode: chosen == .podcasts) }
                                .swipeActions(edge: .leading) {
                                    Button { feeds.setRead(entry, !entry.stored.read); Haptic.light() } label: {
                                        if entry.stored.read {
                                            Label("Mark unread", systemImage: "circle.fill")
                                        } else {
                                            Label("Mark read", systemImage: "checkmark")
                                        }
                                    }
                                    .tint(KaivoTokens.accent)
                                }
                        }
                        if shown.isEmpty {
                            if feeds.refreshing { ProgressView().frame(maxWidth: .infinity) } else { Text("Nothing new.").foregroundStyle(.secondary) }
                        }
                    } footer: {
                        SampleNote()
                    }
                }
            }
            .navigationTitle("Feeds")
            .refreshable { await feeds.refresh() }
            .toolbar {
                SyncToolbar(sync: sync)
                if !feeds.feeds.isEmpty {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { sheet = .manage } label: { Label("Your feeds", systemImage: "list.bullet") }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { sheet = .add } label: { Label("Add feed", systemImage: "plus") }
                }
            }
            .onChange(of: router.feedsSheetRequest, initial: true) { _, asked in
                guard let asked else { return }
                router.feedsSheetRequest = nil
                sheet = Sheet(rawValue: asked)
            }
            .sheet(item: $sheet) { which in
                if which == .add { AddFeedView() } else { ManageFeedsView() }
            }
        }
    }

    private func chip(_ title: Text, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            title.font(.subheadline.weight(.semibold)).padding(.horizontal, 16).frame(minHeight: 36)
                .foregroundStyle(on ? Color(.systemBackground) : KaivoTokens.accent)
                .background(on ? KaivoTokens.accent : Color(.secondarySystemGroupedBackground), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct EntryRow: View {
    let entry: FeedEntry
    /// Shown as an episode: how far it was heard, and whether it is loaded.
    var episode = false
    @State private var podcasts = PodcastStore.shared
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Circle().fill(entry.stored.read ? Color.clear : KaivoTokens.accent).frame(width: 8, height: 8).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: entry.stored.item.title).font(.body.weight(entry.stored.read ? .regular : .medium)).fontDesign(.serif).lineLimit(textSize.isAccessibilitySize ? nil : 3)
                Text(verbatim: [entry.feed.name, entry.stored.item.published.map { Dates.relativeDay($0) }].compactMap { $0 }.joined(separator: " · "))
                    .font(.footnote).foregroundStyle(.secondary)
                if episode, let at = podcasts.resumeAt(entry.id), podcasts.listening(entry.id).of > 0 {
                    ProgressView(value: min(at, podcasts.listening(entry.id).of), total: podcasts.listening(entry.id).of).frame(maxWidth: 110)
                }
            }
            if episode, let sound = entry.stored.item.audio.flatMap(URL.init(string:)) {
                Spacer(minLength: 0)
                mark(sound)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(entry.stored.read ? Text(verbatim: "") : Text("Unread"))
        .accessibilityActions {
            if episode, let sound = entry.stored.item.audio.flatMap(URL.init(string:)), [.none, .failed].contains(podcasts.state(entry.id)) {
                Button("Load episode") { podcasts.load(entry.id, title: entry.stored.item.title, show: entry.feed.name, url: sound) }
            }
        }
    }

    @ViewBuilder
    private func mark(_ sound: URL) -> some View {
        switch podcasts.state(entry.id) {
        case .loaded:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(KaivoTokens.accent).frame(width: 36, height: 36)
                .accessibilityLabel("On this device")
        case .loading, .waiting:
            ProgressView().frame(width: 36, height: 36)
        case .none, .failed:
            Button { podcasts.load(entry.id, title: entry.stored.item.title, show: entry.feed.name, url: sound) } label: {
                Image(systemName: "arrow.down.circle").font(.title3).frame(width: 36, height: 36)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Load episode")
        }
    }
}

/// The starter list shared with the extension and the Android app (shared/suggested-feeds.json).
struct SuggestedSection: View {
    @Environment(FeedsModel.self) private var feeds
    @State private var adding: String?
    @State private var failure: FeedFetcher.Failure?

    var body: some View {
        Section {
            ForEach(feeds.suggestions) { suggestion in
                Button {
                    adding = suggestion.url
                    Task {
                        do { try await feeds.add(suggestion.url, title: suggestion.name, tags: suggestion.tags ?? []) }
                        catch { failure = error as? FeedFetcher.Failure ?? .unreachable }
                        adding = nil
                    }
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: suggestion.name).foregroundStyle(Color.primary)
                            if let note = suggestion.note { Text(verbatim: note).font(.footnote).foregroundStyle(.secondary) }
                        }
                        Spacer()
                        if adding == suggestion.url { ProgressView() } else { Image(systemName: "plus.circle").accessibilityHidden(true) }
                    }
                }
                .disabled(adding != nil)
            }
        } header: {
            Text("Suggested")
        } footer: {
            if let failure { Text(failure.message).foregroundStyle(.red) }
        }
    }
}

struct AddFeedView: View {
    @Environment(FeedsModel.self) private var feeds
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @State private var loading = false
    @State private var failure: FeedFetcher.Failure?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Address of a site or feed", text: $address)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onSubmit(add)
                    Button(action: add) {
                        if loading { ProgressView() } else { Text("Add feed") }
                    }
                    .disabled(loading || address.isEmpty)
                } footer: {
                    if let failure { Text(failure.message).foregroundStyle(.red) }
                }
                SuggestedSection()
            }
            .navigationTitle("Add feed")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }

    private func add() {
        guard !loading, !address.isEmpty else { return }
        loading = true
        failure = nil
        Task {
            do { try await feeds.add(address); dismiss() }
            catch { failure = error as? FeedFetcher.Failure ?? .unreachable }
            loading = false
        }
    }
}

/// Your feeds: filter, open one to change it, select several to tag, mute or remove them, OPML in and out.
struct ManageFeedsView: View {
    @Environment(FeedsModel.self) private var feeds
    @Environment(\.dismiss) private var dismiss
    @State private var filter: Filter = .all
    @State private var picked = Set<String>()
    @State private var editing = EditMode.inactive
    @State private var tagging = false
    @State private var importing = false
    @State private var report: String?
    @State private var deleting = false

    enum Filter: Hashable { case all, broken, tag(String) }

    private var shown: [Feed] {
        switch filter {
        case .all: feeds.feeds
        case .broken: feeds.feeds.filter { feeds.states[$0.url]?.failed == true }
        case .tag(let tag): feeds.feeds.filter { $0.has(category: tag) }
        }
    }
    private var broken: Int { feeds.feeds.filter { feeds.states[$0.url]?.failed == true }.count }

    var body: some View {
        NavigationStack {
            List(selection: $picked) {
                Section {
                    ForEach(shown) { feed in
                        row(feed)
                            .tag(feed.url)
                            .swipeActions(edge: .leading) {
                                Button(feeds.muted.contains(feed.url) ? "Unmute" : "Mute", systemImage: feeds.muted.contains(feed.url) ? "bell" : "bell.slash") {
                                    feeds.setMuted([feed.url], !feeds.muted.contains(feed.url))
                                }.tint(.indigo)
                            }
                            .swipeActions { Button("Delete", systemImage: "trash", role: .destructive) { feeds.remove(feed.url) } }
                    }
                } header: {
                    Text("\(shown.count) feeds")
                } footer: {
                    Text("Swipe right to mute a feed on this device. Names and tags go to your library with the next sync.")
                }
            }
            .environment(\.editMode, $editing)
            .safeAreaInset(edge: .top, spacing: 0) { filters }
            .navigationTitle("Your feeds")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: String.self) { FeedDetailView(url: $0) }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) { EditButton() }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Import OPML…", systemImage: "square.and.arrow.down") { importing = true }
                        ShareLink(item: exported, preview: SharePreview("Kaivo feeds.opml")) { Label("Export OPML", systemImage: "square.and.arrow.up") }
                    } label: { Label("More", systemImage: "ellipsis.circle") }
                }
                ToolbarItemGroup(placement: .bottomBar) {
                    if editing.isEditing {
                        Button("Tag…") { tagging = true }.disabled(picked.isEmpty)
                        Spacer()
                        Button("Mute") { feeds.setMuted(picked, true); picked = [] }.disabled(picked.isEmpty)
                        Spacer()
                        Button("Delete", role: .destructive) { deleting = true }.disabled(picked.isEmpty)
                    }
                }
            }
            .sheet(isPresented: $tagging) {
                let chosen = feeds.feeds.filter { picked.contains($0.url) }
                TagChecklist(title: "Tag \(chosen.count) feeds", known: feeds.tagCounts,
                             have: Dictionary(chosen.flatMap(\.tags).map { ($0.lowercased(), 1) }, uniquingKeysWith: +),
                             total: chosen.count) { add, remove in
                    feeds.tag(picked, add: add, remove: remove)
                    picked = []
                    editing = .inactive
                }
            }
            .confirmationDialog("Remove \(picked.count) feeds?", isPresented: $deleting, titleVisibility: .visible) {
                Button("Remove", role: .destructive) { feeds.remove(picked); picked = [] }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: Self.opmlTypes) { result in
                guard case .success(let url) = result else { return }
                let opened = url.startAccessingSecurityScopedResource()
                defer { if opened { url.stopAccessingSecurityScopedResource() } }
                let items = (try? Data(contentsOf: url)).map(OPML.parse) ?? []
                let added = feeds.importOPML(items)
                report = items.isEmpty ? String(localized: "No feeds found in this file.") : String(localized: "\(added) new feeds, \(items.count - added) were there already.")
            }
            .alert(report ?? "", isPresented: Binding(get: { report != nil }, set: { if !$0 { report = nil } })) { Button("OK") {} }
        }
    }

    static let opmlTypes: [UTType] = [.xml, .plainText, UTType(filenameExtension: "opml", conformingTo: .xml)].compactMap { $0 }

    /// The file to share: written when the menu is drawn, small enough for that.
    private var exported: URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Kaivo feeds.opml")
        try? OPML.export(feeds.feeds).write(to: url)
        return url
    }

    private var filters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(Text("All"), .all)
                if broken > 0 { chip(Text("Broken · \(broken)"), .broken) }
                ForEach(feeds.categories, id: \.self) { chip(Text(verbatim: $0), .tag($0)) }
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
        }
        .background(.bar)
    }

    private func chip(_ title: Text, _ value: Filter) -> some View {
        Button { filter = value } label: {
            title.font(.subheadline).padding(.horizontal, 12).padding(.vertical, 6)
                .background(filter == value ? KaivoTokens.accent : Color(.secondarySystemFill), in: Capsule())
                .foregroundStyle(filter == value ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(filter == value ? .isSelected : [])
    }

    @ViewBuilder private func row(_ feed: Feed) -> some View {
        let unread = feeds.states[feed.url]?.items.filter { !$0.read }.count ?? 0
        let content = VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(verbatim: feed.name)
                if feeds.muted.contains(feed.url) { Image(systemName: "bell.slash").font(.footnote).foregroundStyle(.secondary).accessibilityLabel("Muted") }
                Spacer()
                if unread > 0 { Text(verbatim: "\(unread)").font(.footnote).foregroundStyle(.secondary) }
            }
            if !feed.tags.isEmpty {
                Text(verbatim: feed.tags.joined(separator: " · ")).font(.footnote).foregroundStyle(KaivoTokens.accent)
            }
            if feeds.states[feed.url]?.failed == true {
                Label("Could not be loaded", systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.secondary)
            } else {
                Text(verbatim: feed.url).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
        if editing.isEditing { content } else { NavigationLink(value: feed.url) { content } }
    }
}

/// One feed: its name and tags, which go to the library, and what is kept on this device.
struct FeedDetailView: View {
    let url: String
    @Environment(FeedsModel.self) private var feeds
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var tags: [String] = []
    @State private var loaded = false

    private var feed: Feed? { feeds.feeds.first { $0.url == url } }

    var body: some View {
        Form {
            Section("Feed") {
                TextField("Name", text: $title)
                LabeledContent("Address") { Text(verbatim: url).font(.footnote).foregroundStyle(.secondary).textSelection(.enabled) }
            }
            Section("Tags") {
                TagEditor(tags: $tags, known: feeds.tagCounts, prompt: "Add a tag")
                    .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            }
            Section {
                Toggle("Mute on this device", isOn: Binding(get: { feeds.muted.contains(url) }, set: { feeds.setMuted([url], $0) }))
            } footer: {
                Text("A muted feed stays in your list but is not fetched and its articles are left out. This is not shared with your other devices.")
            }
            if feeds.states[url]?.failed == true {
                Section { Label("Could not be loaded", systemImage: "exclamationmark.triangle") }
            }
            Section {
                Button("Remove feed", role: .destructive) { feeds.remove(url); dismiss() }
            }
        }
        .navigationTitle(feed?.name ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard !loaded, let feed else { return }
            title = feed.title; tags = feed.tags; loaded = true
        }
        .onDisappear { if loaded, feed != nil { feeds.update(url, title: title.trimmingCharacters(in: .whitespacesAndNewlines), tags: tags) } }
    }
}

extension FeedFetcher.Failure {
    var message: LocalizedStringKey {
        switch self {
        case .address: "That is not a web address."
        case .insecure: "iOS only loads secure (https) addresses."
        case .unreachable: "The address could not be loaded."
        case .tooLarge: "That page is too large to be a feed."
        case .notAFeed: "No feed was found there."
        }
    }
}
