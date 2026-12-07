import SwiftUI
import UniformTypeIdentifiers
import WebKit
import os

/// A book opened to be read. The text is the extension's reading view (js/bookPage.js) in a web view that reaches nothing
/// but the app; the bar, the button and the menu around it are the app's, as at an article.
struct BookReader: View {
    let shelf: Shelf
    let book: BookCard
    @State private var page = BookPage()
    @State private var failed = false
    @State private var menu = false
    @State private var menuTab = BookMenu.Tab.text
    private var stored = StoredReaderLook()
    @AppStorage(BookLook.modeKey) private var mode = ""
    @Environment(\.dismiss) private var dismiss

    init(shelf: Shelf, book: BookCard) {
        self.shelf = shelf
        self.book = book
    }

    var body: some View {
        if failed {
            ContentUnavailableView {
                Label("This book could not be opened.", systemImage: "book.closed")
            } actions: {
                Button("Done") { dismiss() }
            }
        } else {
            NavigationStack {
                BookWeb(shelf: shelf, book: book, page: page, close: { dismiss() }, fail: { failed = true })
                    .ignoresSafeArea()
                    // what the bar and the device's corners take, as measured while the bar shows
                    .background { GeometryReader { inner in
                        Color.clear.onChange(of: Room(width: inner.size.width, insets: inner.safeAreaInsets), initial: true) { _, now in page.measured(now) }
                    } }
                    .overlay(alignment: .bottomTrailing) { if page.chrome { menuButton } }
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            // through the page, which keeps the place first
                            Button("Back", systemImage: "chevron.backward") { if page.ready { page.run("kaivoBook.close()") } else { dismiss() } }
                                .accessibilityIdentifier("book-back")
                        }
                        ToolbarItem(placement: .principal) {
                            VStack(spacing: 0) {
                                Text(verbatim: book.title).font(.subheadline.weight(.semibold))
                                Text(verbatim: page.chapter).font(.caption).foregroundStyle(.secondary)
                            }
                            .lineLimit(1)
                        }
                    }
                    .toolbar(page.chrome ? .visible : .hidden, for: .navigationBar)
            }
            .alert("Highlights in books need “Write back”", isPresented: $page.explainWriteBack) {
                Button("OK") {}
            } message: {
                Text("A highlight in a book is saved in your library. Switch on “Write back” in Settings, Sync, Library folder. Books you opened from another app cannot be highlighted yet.")
            }
            .statusBarHidden(!page.chrome)
            .animation(.easeInOut(duration: 0.2), value: page.chrome)
            .preferredColorScheme(stored.look.ground.scheme)
            .onChange(of: stored.look) { _, _ in page.relook() }
            .onChange(of: mode) { _, _ in page.relook() }
        }
    }

    private var menuButton: some View {
        Button { menu = true } label: {
            Image(systemName: "ellipsis").font(.title2.weight(.bold)).frame(width: 56, height: 56).contentShape(Circle())
                .foregroundStyle(KaivoTokens.accent)
        }
        .buttonStyle(.plain)
        .modifier(FloatingGlass(shape: Circle()))
        .accessibilityLabel("Reader menu")
        .accessibilityIdentifier("reader-menu")
        .padding(.trailing, 20)
        .padding(.bottom, 8)
        .popover(isPresented: $menu) {
            BookMenu(page: page, tab: $menuTab) { menu = false }
                .modifier(PopoverSize())
                .presentationDetents([.medium, .large])
                .presentationBackgroundInteraction(.enabled(upThrough: .medium))
                .presentationDragIndicator(.visible)
                // solid: the book behind it would show through the choices
                .presentationBackground(Color(.secondarySystemBackground))
        }
    }
}

private struct Room: Equatable {
    var width: CGFloat
    var insets: EdgeInsets
}

/// The open page as the app's bars see it: where the reader is, whether the bars show, and what can be asked of it.
@MainActor
@Observable
final class BookPage {
    @ObservationIgnored weak var web: WKWebView?
    @ObservationIgnored private(set) var room: [String: Double] = [:]
    @ObservationIgnored private var width: CGFloat = 0
    var ready = false
    /// "Highlight" was chosen where marks stay out of the library: the reader says why.
    var explainWriteBack = false
    /// Highlights can be written into the library the book lies in.
    @ObservationIgnored var writes = false
    var chrome = true
    var chapter = ""

    func run(_ script: String, _ arguments: [String: Any] = [:]) {
        Task { _ = await value(script, arguments) }
    }

    func value(_ script: String, _ arguments: [String: Any] = [:]) async -> Any? {
        guard ready, let web else { return nil }
        return try? await web.callAsyncJavaScript(script, arguments: arguments, contentWorld: .page)
    }

    func relook() { run("kaivoBook.look(look)", ["look": BookLook.read()]) }

    /// The room the text keeps clear of. Only a new shape of the window or a taller bar moves it: hiding the bars must not.
    fileprivate func measured(_ now: Room) {
        guard chrome else { return }
        let same = now.width == width
        width = now.width
        let next = ["top": max(Double(now.insets.top), same ? room["top"] ?? 0 : 0), "bottom": max(Double(now.insets.bottom), same ? room["bottom"] ?? 0 : 0),
                    "left": Double(now.insets.leading), "right": Double(now.insets.trailing)]
        guard next != room else { return }
        room = next
        run("kaivoBook.room(frame)", ["frame": next])
    }

    /// A page was turned: the bars step aside. Not under VoiceOver, which has no tap on bare text to bring them back.
    func turned() { if !UIAccessibility.isVoiceOverRunning { chrome = false } }
    func tapped() { chrome = UIAccessibility.isVoiceOverRunning || !chrome }
}

/// The system's menu at selected words, with "Highlight" first, as at an article.
private final class BookWebView: WKWebView {
    weak var page: BookPage?

    override func buildMenu(with builder: any UIMenuBuilder) {
        super.buildMenu(with: builder)
        guard builder.system == .context, let page else { return }
        // also where this device only reads the library: the choice then says what to switch on
        let highlight = UIAction(title: String(localized: "Highlight"), image: UIImage(systemName: "highlighter")) { [weak page] _ in
            guard let page else { return }
            if page.writes {
                page.run("kaivoBook.highlight()")
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            } else {
                page.explainWriteBack = true
            }
        }
        builder.insertChild(UIMenu(options: .displayInline, children: [highlight]), atStartOfMenu: .root)
    }
}

private struct BookWeb: UIViewRepresentable {
    let shelf: Shelf
    let book: BookCard
    let page: BookPage
    let close: () -> Void
    let fail: () -> Void

    func makeCoordinator() -> BookBridge { BookBridge(shelf: shelf, book: book, page: page, close: close, fail: fail) }

    func makeUIView(context: Context) -> WKWebView {
        let setup = WKWebViewConfiguration()
        setup.websiteDataStore = .nonPersistent()
        setup.setURLSchemeHandler(BookFilesHandler(file: shelf.file(book.id)), forURLScheme: BookFilesHandler.scheme)
        setup.userContentController.addScriptMessageHandler(context.coordinator, contentWorld: .page, name: "kaivo")
        let web = BookWebView(frame: .zero, configuration: setup)
        web.navigationDelegate = context.coordinator
        web.isOpaque = false
        web.backgroundColor = .systemBackground
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.page = page
        page.web = web
        web.load(URLRequest(url: URL(string: BookFilesHandler.scheme + "://reader/book.html")!))
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {}

    static func dismantleUIView(_ web: WKWebView, coordinator: BookBridge) {
        web.configuration.userContentController.removeScriptMessageHandler(forName: "kaivo", contentWorld: .page)
    }
}

/// The look of the articles (ReaderLook), in the words of the reading view (modules/readerLook.js). Pages or scrolling is
/// only the books' so far.
@MainActor
enum BookLook {
    static let modeKey = "readerMode"

    /// The body text's size in points at every step, as the system's text size has it now.
    static func sizes() -> [Double] {
        let system = DynamicTypeSize(UIApplication.shared.preferredContentSizeCategory) ?? .large
        return ReaderLook.steps.map { Double(ReaderLook(step: $0).font(.body, system: system).pointSize) }
    }

    static func read(_ defaults: UserDefaults = .standard) -> [String: Any] {
        let step = min(max(defaults.integer(forKey: StoredReaderLook.stepKey), ReaderLook.steps.lowerBound), ReaderLook.steps.upperBound)
        var look: [String: Any] = [
            "size": step - ReaderLook.steps.lowerBound,
            "face": defaults.string(forKey: "readerFace") ?? ReaderLook.Face.serif.rawValue,
            "spacing": defaults.string(forKey: "readerSpacing") ?? ReaderLook.Spacing.normal.rawValue,
            "ground": defaults.string(forKey: "readerGround") ?? ReaderLook.Ground.auto.rawValue,
        ]
        // chosen before the look was shared: it stood beside the places
        let old = (defaults.dictionary(forKey: "bookPlaces")?["_view"] as? [String: Any])?["mode"]
        if let mode = defaults.string(forKey: modeKey) ?? old as? String { look["mode"] = mode }
        return look
    }

    static func keep(_ look: [String: Any], _ defaults: UserDefaults = .standard) {
        if let size = look["size"] as? Int {
            defaults.set(min(max(size + ReaderLook.steps.lowerBound, ReaderLook.steps.lowerBound), ReaderLook.steps.upperBound), forKey: StoredReaderLook.stepKey)
        }
        if let face = (look["face"] as? String).flatMap(ReaderLook.Face.init(rawValue:)) { defaults.set(face.rawValue, forKey: "readerFace") }
        if let spacing = (look["spacing"] as? String).flatMap(ReaderLook.Spacing.init(rawValue:)) { defaults.set(spacing.rawValue, forKey: "readerSpacing") }
        if let ground = (look["ground"] as? String).flatMap(ReaderLook.Ground.init(rawValue:)) { defaults.set(ground.rawValue, forKey: "readerGround") }
        if let mode = look["mode"] as? String, mode == "pages" || mode == "scroll" { defaults.set(mode, forKey: modeKey) }
    }
}

/// What the page asks of the app: the book's card and highlights, changes to them, and where it was left.
@MainActor
final class BookBridge: NSObject, WKScriptMessageHandlerWithReply, WKNavigationDelegate {
    private let shelf: Shelf
    private let book: BookCard
    private let page: BookPage
    private let close: () -> Void
    private let fail: () -> Void
    private static let places = "bookPlaces"

    init(shelf: Shelf, book: BookCard, page: BookPage, close: @escaping () -> Void, fail: @escaping () -> Void) {
        self.shelf = shelf
        self.book = book
        self.page = page
        self.close = close
        self.fail = fail
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) async -> (Any?, String?) {
        guard let body = message.body as? [String: Any], let what = body["what"] as? String else { return (nil, "no request") }
        do {
            switch what {
            case "open":
                let marks = try JSONSerialization.jsonObject(with: try await shelf.marks(book.id))
                page.writes = (marks as? [String: Any])?["writes"] as? Bool ?? false
                return (["card": ["id": book.id, "title": book.title, "authors": book.authors ?? [], "language": book.language ?? ""], "marks": marks, "sizes": BookLook.sizes(), "frame": page.room], nil)
            case "ready":
                page.ready = true
                return (true, nil)
            case "state":
                if let now = body["now"] as? [String: Any] { page.chapter = now["chapter"] as? String ?? "" }
                return (true, nil)
            case "turned":
                page.turned()
                return (true, nil)
            case "tap":
                page.tapped()
                return (true, nil)
            case "look":
                return (BookLook.read(), nil)
            case "keepLook":
                if let look = body["look"] as? [String: Any] { BookLook.keep(look) }
                return (true, nil)
            case "mark":
                let ops = try JSONSerialization.data(withJSONObject: body["ops"] ?? [])
                return (try JSONSerialization.jsonObject(with: try await shelf.mark(book.id, ops: ops)), nil)
            case "places":
                return (UserDefaults.standard.dictionary(forKey: Self.places) ?? [:], nil)
            case "keep":
                if let places = body["places"] as? [String: Any] { UserDefaults.standard.set(places, forKey: Self.places) }
                return (true, nil)
            case "close":
                close()
                return (true, nil)
            default:
                Logger(subsystem: "eu.byphil.kaivo", category: "books").error("\(body["message"] as? String ?? what, privacy: .public)")
                fail()
                return (true, nil)
            }
        } catch {
            return (nil, "\(error)")
        }
    }

    /// The page is the only one: a book leads nowhere else.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        action.request.url?.scheme == BookFilesHandler.scheme ? .allow : .cancel
    }
}

/// Serves the page: its own two files from the app, the modules and the styles from the extension inside the app, and the
/// one book that is open.
final class BookFilesHandler: NSObject, WKURLSchemeHandler {
    static let scheme = "kaivo-book"
    private let file: URL?

    init(file: URL?) { self.file = file }

    /// nil for a path that leads out of the folder it belongs to, or to nothing.
    func url(for path: String) -> URL? {
        let name = String(path.drop { $0 == "/" })
        switch name {
        case "book.html": return Bundle.main.url(forResource: "book", withExtension: "html")
        case "book.js": return Bundle.main.url(forResource: "bookPage", withExtension: "js")
        case "book.epub": return file
        default:
            guard !name.split(separator: "/").contains(".."), let root = Bundle.main.builtInPlugInsURL?.appending(path: "KaivoExtension.appex") else { return nil }
            return root.appending(path: name)
        }
    }

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let asked = task.request.url, let from = url(for: asked.path), let data = try? Data(contentsOf: from) else {
            task.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        let type = from.pathExtension == "js" ? "text/javascript" : UTType(filenameExtension: from.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        let response = HTTPURLResponse(url: asked, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": type, "Content-Length": String(data.count)])!
        task.didReceive(response)
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}
