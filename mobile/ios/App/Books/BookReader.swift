import SwiftUI
import UniformTypeIdentifiers
import WebKit
import os

/// A book opened to be read: the extension's reading view (js/bookPage.js) in a web view that reaches nothing but the app.
struct BookReader: View {
    let shelf: Shelf
    let book: BookCard
    @State private var failed = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if failed {
            ContentUnavailableView {
                Label("This book could not be opened.", systemImage: "book.closed")
            } actions: {
                Button("Done") { dismiss() }
            }
        } else {
            BookWeb(shelf: shelf, book: book, close: { dismiss() }, fail: { failed = true })
                .ignoresSafeArea()
        }
    }
}

private struct BookWeb: UIViewRepresentable {
    let shelf: Shelf
    let book: BookCard
    let close: () -> Void
    let fail: () -> Void

    func makeCoordinator() -> BookBridge { BookBridge(shelf: shelf, book: book, close: close, fail: fail) }

    func makeUIView(context: Context) -> WKWebView {
        let setup = WKWebViewConfiguration()
        setup.websiteDataStore = .nonPersistent()
        setup.setURLSchemeHandler(BookFilesHandler(file: shelf.file(book.id)), forURLScheme: BookFilesHandler.scheme)
        setup.userContentController.addScriptMessageHandler(context.coordinator, contentWorld: .page, name: "kaivo")
        let web = WKWebView(frame: .zero, configuration: setup)
        web.navigationDelegate = context.coordinator
        web.isOpaque = false
        web.backgroundColor = .systemBackground
        web.scrollView.contentInsetAdjustmentBehavior = .never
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
    private let close: () -> Void
    private let fail: () -> Void
    private static let places = "bookPlaces"

    init(shelf: Shelf, book: BookCard, close: @escaping () -> Void, fail: @escaping () -> Void) {
        self.shelf = shelf
        self.book = book
        self.close = close
        self.fail = fail
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) async -> (Any?, String?) {
        guard let body = message.body as? [String: Any], let what = body["what"] as? String else { return (nil, "no request") }
        do {
            switch what {
            case "open":
                let marks = try JSONSerialization.jsonObject(with: try await shelf.marks(book.id))
                return (["card": ["id": book.id, "title": book.title, "authors": book.authors ?? []], "marks": marks, "sizes": BookLook.sizes()], nil)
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
