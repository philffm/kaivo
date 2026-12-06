import SwiftUI

/// The library's books above its articles: covers side by side. Nothing at all without books.
struct BooksSection: View {
    let shelf: Shelf
    var chosen: [String] = []
    var either = false
    var search = ""

    var body: some View {
        let books = BookCard.narrowed(shelf.books, to: chosen, either: either, search: search)
        if !books.isEmpty {
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(books) { book in
                            Button { shelf.shown = book } label: { BookCover(book: book) }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("book-" + book.id)
                        }
                    }
                    .padding(.vertical, 4)
                }
                // the row runs from edge to edge, so that covers scroll out of the screen; at rest they line up with the text
                .contentMargins(.horizontal, EdgeToEdge.inset, for: .scrollContent)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            } header: {
                Text("Books").padding(.leading, EdgeToEdge.inset)
            }
            .modifier(EdgeToEdge())
        }
    }
}

/// The page of the chosen book, and from it the reading. Hung on the whole list, with what is open kept in the shelf: a row
/// of a list, and what hangs on it, is made anew or dropped whenever the list pleases, and the open book went with it.
struct BookPresentation: ViewModifier {
    let shelf: Shelf

    func body(content: Content) -> some View {
        content.sheet(item: Binding(get: { shelf.shown }, set: { shelf.shown = $0; if $0 == nil { shelf.reading = nil } })) {
            BookSheet(shelf: shelf, id: $0.id)
        }
    }
}

/// A section without the list's side margins. Before iOS 26 the list keeps them, and its row ends where the others do.
private struct EdgeToEdge: ViewModifier {
    static var inset: CGFloat { if #available(iOS 26, *) { 20 } else { 0 } }

    func body(content: Content) -> some View {
        if #available(iOS 26, *) { content.listSectionMargins(.horizontal, 0) } else { content }
    }
}

struct BookCover: View {
    let book: BookCard

    var body: some View {
        Group {
            if let data = book.picture, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Text(verbatim: book.title)
                    .font(.system(.caption2, design: .serif))
                    .multilineTextAlignment(.leading)
                    .padding(6)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(.quaternary)
            }
        }
        .frame(width: 72, height: 104)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .accessibilityElement()
        .accessibilityLabel(Text(verbatim: [book.title, book.byline].filter { !$0.isEmpty }.joined(separator: ", ")))
    }
}

/// One book: read it, keep it here or not, and the briefing its card carries.
private struct BookSheet: View {
    let shelf: Shelf
    let id: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if let book = shelf.books.first(where: { $0.id == id }) {
                    Section {
                        HStack(alignment: .top, spacing: 14) {
                            BookCover(book: book)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(verbatim: book.title).font(.system(.headline, design: .serif))
                                if !book.byline.isEmpty { Text(verbatim: book.byline).foregroundStyle(.secondary) }
                                Text(verbatim: book.size.formatted(.byteCount(style: .file))).font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    }
                    Section {
                        Button {
                            Task { if await shelf.keep(book.id) { shelf.reading = book } }
                        } label: {
                            HStack {
                                Label("Read", systemImage: "book")
                                if shelf.loading.contains(book.id) { Spacer(); ProgressView() }
                            }
                        }
                        .accessibilityIdentifier("book-read")
                        if shelf.here.contains(book.id) {
                            Button("Remove from this iPhone", systemImage: "iphone.slash") { shelf.remove(book.id) }
                        } else {
                            Button("Keep on this iPhone", systemImage: "arrow.down.circle") { Task { await shelf.keep(book.id) } }
                                .disabled(shelf.loading.contains(book.id))
                        }
                    } footer: {
                        if let problem = shelf.problem { Text(verbatim: problem).foregroundStyle(.red) }
                    }
                    if let briefing = book.briefing, briefing.known { BriefingSections(briefing: briefing) }
                }
            }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .navigationBarTitleDisplayMode(.inline)
            .fullScreenCover(item: Binding(get: { shelf.reading }, set: { shelf.reading = $0 })) { BookReader(shelf: shelf, book: $0) }
        }
    }
}

/// The briefing as the browser made it: read here, not asked for.
private struct BriefingSections: View {
    let briefing: BookCard.Briefing

    var body: some View {
        Section {
            if let topics = briefing.tags?.filter({ !$0.hasPrefix("🌐") }), !topics.isEmpty {
                Text(verbatim: topics.joined(separator: " · ")).font(.footnote).foregroundStyle(.secondary)
                    .accessibilityIdentifier("book-topics")
            }
            if let about = briefing.about { Text(verbatim: about) }
            ForEach(briefing.ideas ?? [], id: \.self) { idea in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: "•").foregroundStyle(.secondary)
                    Text(verbatim: idea)
                }
            }
            if let audience = briefing.audience, !audience.isEmpty { Text(verbatim: audience).font(.footnote).foregroundStyle(.secondary) }
        } header: {
            Text("Briefing")
        } footer: {
            Text("From the model’s knowledge, not from reading your copy.")
        }
        if let quotes = briefing.quotes, !quotes.isEmpty {
            Section("Quotes") {
                ForEach(quotes, id: \.text) { quote in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: quote.text).font(.system(.body, design: .serif))
                        Group {
                            if quote.found == true {
                                if quote.close == true { Text("Similar passage in your copy") } else { Text("Found in your copy") }
                            } else if quote.found == false {
                                Text("Not found in your copy")
                            } else {
                                Text("Could not be checked in your copy")
                            }
                        }
                        .font(.footnote).foregroundStyle(.secondary)
                    }
                    .textSelection(.enabled)
                }
            }
        }
    }
}
