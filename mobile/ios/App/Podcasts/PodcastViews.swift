import SwiftUI

extension Int64 {
    /// "49 MB"
    var fileSize: String { ByteCountFormatter.string(fromByteCount: self, countStyle: .file) }
}

/// Under an episode's controls: load it to the device, see how far that is, or remove it.
struct DownloadLine: View {
    let id: String
    let url: URL
    let title: String
    let show: String
    /// What the feed says the file weighs, when it says something believable.
    let expected: Int64?
    @State private var podcasts = PodcastStore.shared

    var body: some View {
        VStack(spacing: 8) {
            Divider()
            switch podcasts.state(id) {
            case .none:
                row(Label("Load episode", systemImage: "arrow.down.circle"), detail: expected.map(\.fileSize)) { load() }
            case .waiting:
                HStack {
                    Label("Waiting for Wi-Fi", systemImage: "wifi").foregroundStyle(.secondary)
                    Spacer()
                    Button("Load now") { load(mobile: true) }
                    Button("Cancel") { podcasts.remove(id) }.foregroundStyle(.secondary)
                }
                .frame(minHeight: 44)
            case .loading(let done, let total):
                HStack {
                    VStack(alignment: .leading, spacing: 6) {
                        if total > 0 {
                            Text("Loading… \(done.fileSize) of \(total.fileSize)")
                            ProgressView(value: Double(min(done, total)), total: Double(total))
                        } else {
                            Text("Loading… \(done.fileSize)")
                            ProgressView()
                        }
                    }
                    Spacer()
                    Button("Cancel") { podcasts.remove(id) }.frame(minHeight: 44)
                }
            case .loaded(let bytes):
                HStack {
                    Label("On this device", systemImage: "checkmark.circle.fill")
                    Spacer()
                    Text(verbatim: bytes.fileSize).foregroundStyle(.secondary)
                    Button("Remove", role: .destructive) {
                        if AudioPlayer.shared.current == id { AudioPlayer.shared.stop() }
                        podcasts.remove(id)
                    }
                }
                .frame(minHeight: 44)
            case .failed:
                row(Label("The download failed", systemImage: "exclamationmark.circle"), detail: String(localized: "Try again")) { load() }
            }
        }
        .font(.subheadline.weight(.semibold))
        .buttonStyle(.borderless)
    }

    private func load(mobile: Bool = false) { podcasts.load(id, title: title, show: show, url: url, mobile: mobile) }

    private func row(_ label: Label<Text, Image>, detail: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                label
                Spacer()
                if let detail { Text(verbatim: detail).fontWeight(.regular).foregroundStyle(.secondary) }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
    }
}

/// What Kaivou keeps on this device besides the episodes and the books: the library with its articles and pictures, and
/// what the app, its widgets and Safari share.
enum DeviceStorage {
    static func libraryBytes(library: URL = LibraryStore.folder, shared: URL = SharedStore.directory) -> Int64 {
        bytes(in: library, except: "books") + bytes(in: shared)
    }

    /// The space the files of a folder take, without the folder called `except` at its top.
    static func bytes(in folder: URL, except: String? = nil) -> Int64 {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey]
        guard let top = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys)) else { return 0 }
        return top.filter { $0.lastPathComponent != except }.reduce(0) { sum, url in
            let own = try? url.resourceValues(forKeys: keys)
            if own?.isRegularFile == true { return sum + Int64(own?.fileSize ?? 0) }
            return sum + bytes(in: url)
        }
    }
}

/// "Storage": what Kaivou keeps on this device and what it takes: the library, the books taken down and the episodes, and
/// what happens to these.
struct StorageView: View {
    @Environment(SyncModel.self) private var sync
    @State private var podcasts = PodcastStore.shared
    @State private var libraryBytes: Int64?
    @AppStorage(PodcastStore.removeKey) private var removeHeard = false
    @AppStorage(PodcastStore.wifiKey) private var wifiOnly = true

    var body: some View {
        List {
            Section {
                VStack(spacing: 6) {
                    Text(verbatim: total.fileSize).font(.largeTitle.weight(.bold))
                    Text("On this device").font(.subheadline).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
                .accessibilityElement(children: .combine)
            }
            Section {
                LabeledContent("Library", value: libraryBytes?.fileSize ?? "…")
                LabeledContent("Books") { Text(verbatim: counted(sync.shelf.here.count, bookBytes)) }
                LabeledContent("Episodes") { Text(verbatim: counted(podcasts.loaded.count, podcasts.totalBytes)) }
            } footer: {
                Text("The library holds your articles, their pictures and your notes.")
            }
            if !downloaded.isEmpty {
                Section("Books") {
                    ForEach(downloaded) { book in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: book.title).lineLimit(2)
                                Text(verbatim: Int64(book.size).fileSize).font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button { sync.shelf.remove(book.id) } label: { Image(systemName: "xmark").frame(width: 40, height: 44) }
                                .buttonStyle(.borderless)
                                .foregroundStyle(.red)
                                .accessibilityLabel("Remove")
                        }
                        .swipeActions { Button("Remove", systemImage: "trash", role: .destructive) { sync.shelf.remove(book.id) } }
                    }
                }
            }
            if !podcasts.loaded.isEmpty {
                Section("Episodes") {
                    ForEach(podcasts.loaded) { episode in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: episode.title).lineLimit(2)
                                HStack(spacing: 4) {
                                    Text(verbatim: episode.bytes.fileSize + " ·")
                                    state(episode.id)
                                }
                                .font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button { remove(episode.id) } label: { Image(systemName: "xmark").frame(width: 40, height: 44) }
                                .buttonStyle(.borderless)
                                .foregroundStyle(.red)
                                .accessibilityLabel("Remove")
                        }
                        .swipeActions { Button("Remove", systemImage: "trash", role: .destructive) { remove(episode.id) } }
                    }
                }
                if podcasts.heardBytes > 0 {
                    Section {
                        Button("Remove the heard ones (\(podcasts.heardBytes.fileSize))", role: .destructive) {
                            podcasts.removeHeard(except: AudioPlayer.shared.playing ? AudioPlayer.shared.current : nil)
                        }
                    }
                }
            }
            Section {
                Toggle("Remove after listening", isOn: $removeHeard)
                Toggle("Load on Wi-Fi only", isOn: $wifiOnly)
            } footer: {
                Text("Loaded episodes stay on this device: not synced, not in the iCloud backup.")
            }
        }
        .navigationTitle("Storage")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await sync.shelf.refresh()
            libraryBytes = await Task.detached { DeviceStorage.libraryBytes() }.value
        }
    }

    private func counted(_ count: Int, _ bytes: Int64) -> String { count == 0 ? "0" : "\(count) · \(bytes.fileSize)" }

    private var downloaded: [BookCard] { sync.shelf.books.filter { sync.shelf.here.contains($0.id) } }
    private var bookBytes: Int64 { Int64(sync.shelf.bytesHere) }
    private var total: Int64 { (libraryBytes ?? 0) + bookBytes + podcasts.totalBytes }

    private func remove(_ id: String) {
        if AudioPlayer.shared.current == id { AudioPlayer.shared.stop() }
        podcasts.remove(id)
    }

    @ViewBuilder
    private func state(_ id: String) -> some View {
        let l = podcasts.listening(id)
        if l.heard {
            Text("Heard")
        } else if podcasts.resumeAt(id) != nil {
            Text("Started")
        } else {
            Text("New")
        }
    }
}
