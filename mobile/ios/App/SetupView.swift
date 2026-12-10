import SwiftUI

/// "Settings": the synced library first, then the model, then Kaivou in Safari. Shown as a sheet.
struct SettingsView: View {
    enum Page: Hashable { case sync, model, safari, storage, account, look }

    @Environment(\.dismiss) private var dismiss
    @Environment(ExtensionStatus.self) private var status
    @Environment(SyncModel.self) private var sync
    @Environment(Account.self) private var account
    @State private var path: [Page]
    @State private var welcoming = false
    /// What Kaivou keeps on this device, once counted.
    @State private var stored: Int64?

    /// `start`: a page to open right away, as if its row had been tapped.
    init(start: Page? = nil) { _path = State(initialValue: start.map { [$0] } ?? []) }

    private enum Go { case page(Page), feeds, welcome }
    private enum Area: CaseIterable {
        case sources, reading, summaries, data, help
        var title: LocalizedStringKey {
            switch self {
            case .sources: "Sources"
            case .reading: "Reading"
            case .summaries: "Summaries"
            case .data: "Data"
            case .help: "Help"
            }
        }
    }
    private struct Item: Identifiable {
        let id: String
        let title: String
        let icon: String
        let detail: Text?
        let area: Area
        let words: String
        let go: Go
    }

    @Environment(\.horizontalSizeClass) private var width
    @State private var search = ""
    @State private var managing = false

    private var items: [Item] {
        [
            Item(id: "settings-sync", title: String(localized: "Sync"), icon: "arrow.triangle.2.circlepath", detail: syncText, area: .sources,
                 words: "library folder server write back", go: .page(.sync)),
            Item(id: "settings-feeds", title: String(localized: "Your feeds"), icon: "dot.radiowaves.up.forward", detail: nil, area: .sources,
                 words: "rss opml import export tags mute", go: .feeds),
            Item(id: "settings-safari", title: String(localized: "Kaivou in Safari"), icon: "safari", detail: safariText, area: .sources,
                 words: "extension", go: .page(.safari)),
            Item(id: "settings-look", title: String(localized: "Appearance"), icon: "textformat.size", detail: nil, area: .reading,
                 words: "font size text spacing theme dark reader look", go: .page(.look)),
            Item(id: "settings-model", title: String(localized: "Model for summaries"), icon: "cpu", detail: nil, area: .summaries,
                 words: "ai on device server ollama", go: .page(.model)),
            Item(id: "settings-storage", title: String(localized: "Storage"), icon: "internaldrive", detail: stored.map { Text(verbatim: $0.fileSize) }, area: .data,
                 words: "space delete books podcasts", go: .page(.storage)),
            Item(id: "settings-account", title: String(localized: "Account and Support Pass"), icon: "person.crop.circle",
                 detail: account.user.map { Text(verbatim: $0.email) }, area: .data, words: "pass purchase subscription email", go: .page(.account)),
            Item(id: "settings-welcome", title: String(localized: "How to start"), icon: "questionmark.circle", detail: nil, area: .help,
                 words: "welcome help tour", go: .welcome),
        ]
    }

    private var found: [Item] {
        let query = search.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return items }
        return items.filter { ($0.title + " " + $0.words).localizedStandardContains(query) }
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if width == .regular && search.isEmpty { tiles } else { list }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $search, prompt: "Search settings")
            .toolbar { Button("Done") { dismiss() } }
            .navigationDestination(for: Page.self) { page in
                switch page {
                case .sync: LibrarySyncView()
                case .model: ModelServerView()
                case .safari: SafariSetupView()
                case .storage: StorageView()
                case .account: AccountView()
                case .look: ReaderDisplayPanel().navigationTitle("Appearance").navigationBarTitleDisplayMode(.inline)
                }
            }
            .task { await sync.refresh() }
            .task(id: path.isEmpty) {
                let library = await Task.detached { DeviceStorage.libraryBytes() }.value
                stored = library + Int64(sync.shelf.bytesHere) + PodcastStore.shared.totalBytes
            }
            .sheet(isPresented: $welcoming) { WelcomeView().environment(status) }
            .sheet(isPresented: $managing) { ManageFeedsView() }
        }
    }

    private func open(_ go: Go) {
        switch go {
        case .page(let page): path.append(page)
        case .feeds: managing = true
        case .welcome: welcoming = true
        }
    }

    private func label(_ item: Item) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: item.title)
                if let detail = item.detail { detail.font(.footnote).foregroundStyle(.secondary) }
            }
        } icon: {
            if item.id == "settings-sync" { SyncGlyph() } else { Image(systemName: item.icon) }
        }
    }

    /// A list, by what the settings are for; on its own (and flat) while searching.
    private var list: some View {
        List {
            if search.isEmpty {
                ForEach(Area.allCases, id: \.self) { area in
                    Section(area.title) {
                        ForEach(items.filter { $0.area == area }) { item in
                            Button { open(item.go) } label: { HStack { label(item); Spacer(); Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary) } }
                                .foregroundStyle(.primary)
                                .accessibilityIdentifier(item.id)
                        }
                    }
                }
            } else if found.isEmpty {
                ContentUnavailableView.search(text: search)
            } else {
                Section {
                    ForEach(found) { item in
                        Button { open(item.go) } label: { label(item) }
                            .foregroundStyle(.primary)
                            .accessibilityIdentifier(item.id)
                    }
                }
            }
            if search.isEmpty { links }
        }
    }

    /// On a wide window: the areas as tiles (one per setting), each opening its page.
    private var tiles: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 12)], spacing: 12) {
                ForEach(items) { item in
                    Button { open(item.go) } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            Image(systemName: item.icon).font(.title3).foregroundStyle(KaivoTokens.accent)
                                .frame(width: 40, height: 40).background(KaivoTokens.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                            Text(verbatim: item.title).font(.headline)
                            if let detail = item.detail { detail.font(.footnote).foregroundStyle(.secondary) }
                            Spacer(minLength: 0)
                        }
                        .frame(maxWidth: .infinity, minHeight: 120, alignment: .topLeading)
                        .padding(14)
                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
                        .contentShape(RoundedRectangle(cornerRadius: 16))
                    }
                    .buttonStyle(.plain)
                    .hoverEffect(.highlight)
                    .accessibilityIdentifier(item.id)
                }
            }
            .padding(16)
            VStack(alignment: .leading, spacing: 10) { linkViews }.padding(.horizontal, 20).padding(.bottom, 20).frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color(.systemGroupedBackground))
    }

    @ViewBuilder private var linkViews: some View {
        if let url = URL(string: "https://kaivou.byphil.eu/privacy.html") { Link("Privacy policy", destination: url) }
        if let url = URL(string: "https://kaivou.byphil.eu/") {
            Link(destination: url) { Text(verbatim: "kaivou.byphil.eu") }.accessibilityLabel("Kaivou website")
        }
    }

    private var links: some View { Section { linkViews } }

    private var syncText: Text? {
        if let progress = sync.progress, sync.running, progress.total > 0 { return Text("\(String(progress.done)) of \(String(progress.total)) entries") }
        if sync.running { return Text("Syncing") }
        if sync.failed { return Text("Last sync failed") }
        if let state = sync.state { return Text(verbatim: [state.server, state.root].compactMap { $0 }.joined(separator: " · ")) }
        return nil
    }

    private var safariText: Text? {
        switch status.state {
        case .on: Text("Switched on")
        case .off: Text("Not switched on")
        case .unknown: nil
        }
    }

    @ViewBuilder
    private var syncLine: some View {
        if let progress = sync.progress, sync.running, progress.total > 0 {
            Text("\(String(progress.done)) of \(String(progress.total)) entries")
        } else if sync.running {
            Text("Syncing")
        } else if sync.failed {
            Text("Last sync failed")
        } else if let state = sync.state {
            Text(verbatim: [state.server, state.root].compactMap { $0 }.joined(separator: " · "))
        }
    }
}

/// Gets the Safari extension switched on and says what it does on an iPhone.
struct SafariSetupView: View {
    @Environment(ExtensionStatus.self) private var status

    var body: some View {
        List {
            Section {
                VStack(spacing: 10) {
                    Image("Logo")
                        .resizable()
                        .frame(width: 72, height: 72)
                        .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
                        .accessibilityHidden(true)
                    Text(verbatim: "Kaivou").font(.largeTitle.weight(.semibold)).fontDesign(.serif)
                    Text("Go to the source. Take it with you.").foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }
            if status.state == .on {
                Section {
                    Label("Kaivou is on in Safari", systemImage: "checkmark.circle.fill")
                } footer: {
                    Text("Open an article in Safari, tap the page menu in the address bar and choose Kaivou.")
                }
            } else {
                Section("Switch on Kaivou in Safari") {
                    Label("Open Settings → Apps → Safari → Extensions.", systemImage: "1.circle")
                    Label("Turn on Kaivou.", systemImage: "2.circle")
                    Label("Allow it on websites, then open an article and tap the page menu in the address bar.", systemImage: "3.circle")
                    if #available(iOS 26.2, *) {
                        Button("Open extension settings") { status.openSettings() }
                    }
                }
            }
            Section("In Safari") {
                feature("text.alignleft", "Summaries", "Articles, PDFs and videos, with the AI model you choose.")
                feature("highlighter", "Highlights", "Mark a passage and find it again with its source.")
                feature("books.vertical", "Library", "What you save stays on your device.")
            }
        }
        .navigationTitle("Kaivou in Safari")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func feature(_ symbol: String, _ title: LocalizedStringKey, _ text: LocalizedStringKey) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(text).font(.subheadline).foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: symbol)
        }
    }
}
