import SwiftUI

extension IncomingBook {
    /// Copies a file another app offers into a folder of ours while the access lasts: nil where it cannot be read.
    static func borrow(_ url: URL) -> URL? {
        let opened = url.startAccessingSecurityScopedResource()
        defer { if opened { url.stopAccessingSecurityScopedResource() } }
        let folder = FileManager.default.temporaryDirectory.appending(path: "incoming", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let target = folder.appending(path: UUID().uuidString + ".epub")
        let name = url.deletingPathExtension().lastPathComponent
        do { try FileManager.default.copyItem(at: url, to: target) } catch { return nil }
        // the title is the file's name: kept beside it
        try? Data(name.utf8).write(to: target.appendingPathExtension("name"))
        return target
    }

    var title: String { (try? String(contentsOf: file.appendingPathExtension("name"), encoding: .utf8)) ?? file.deletingPathExtension().lastPathComponent }
}

/// What to do with an EPUB that comes from another app (Files, Mail, a share sheet): keep it on the shelf or read it once.
struct OpenBookView: View {
    let book: IncomingBook
    @Environment(SyncModel.self) private var sync
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var failed = false

    private var size: String {
        ((try? book.file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0).formatted(.byteCount(style: .file))
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        RoundedRectangle(cornerRadius: 6).fill(KaivoTokens.accent.opacity(0.2)).frame(width: 48, height: 68)
                            .overlay { Image(systemName: "book.closed").foregroundStyle(KaivoTokens.accent) }
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: book.title).font(.system(.headline, design: .serif))
                            Text(verbatim: size).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
                Section {
                    Button { take(keeping: true) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Label("Add to this device", systemImage: "books.vertical")
                            Text("Stays on the shelf. Highlights are not possible in it yet.").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    Button { take(keeping: false) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Label("Read once", systemImage: "book")
                            Text("Opens now and is not kept.").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                } footer: {
                    if failed { Text("The book could not be opened.").foregroundStyle(.red) }
                    else { Text("A book from another app is kept on this device only. Your library does not take books from the phone yet.") }
                }
            }
            .navigationTitle("Open in Kaivou")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    private func take(keeping: Bool) {
        do {
            let card = try sync.shelf.open(file: book.file, keeping: keeping)
            router.incomingBook = nil
            router.tab = "library"
            // the sheet has to be gone before the book's page comes up
            Task {
                try? await Task.sleep(for: .milliseconds(450))
                if keeping { sync.shelf.shown = card } else { sync.shelf.readOnce(card) }
            }
        } catch { failed = true }
    }
}
