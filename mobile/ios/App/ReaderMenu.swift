import SwiftUI

/// Everything a reader can do with the open article, behind one button: the summary and its questions, how the text
/// looks, reading aloud, and the rest. The sheet leaves the article visible, and usable at half height.
struct ReaderMenu: View {
    enum Page: String, CaseIterable, Identifiable {
        case summary, text, listen, more
        var id: Self { self }
        var title: LocalizedStringKey {
            switch self {
            case .summary: "In short"
            case .text: "Text"
            case .listen: "Listen"
            case .more: "More"
            }
        }
    }

    let article: Article
    @Binding var page: Page
    let headings: [Passage]
    let summarize: () -> Void
    /// To a passage of the article; the menu closes first.
    let go: (Passage.ID) -> Void
    /// To the passage that holds these words.
    let show: (String) -> Void
    let listen: () -> Void
    let close: () -> Void
    /// The height the sheet should have for this page; nil where it keeps its usual heights.
    var onFit: (CGFloat?) -> Void = { _ in }
    @State private var showServer = false
    @State private var recommending = false

    @Environment(Summaries.self) private var summaries
    @Environment(Speaker.self) private var speaker
    @Environment(\.dynamicTypeSize) private var textSize
    @AppStorage(Speaker.paceKey) private var pace = 1.0

    /// The height each of the short pages needs, as they report it.
    @State private var measured: [Page: CGFloat] = [:]
    @State private var tabsHeight: CGFloat = 0
    /// The room the home indicator takes below the tabs.
    @State private var homeIndicator: CGFloat = 0
    /// The question field has the keyboard: the tabs step aside, as the keyboard would push them up into the page.
    @State private var typing = false

    /// The sheet's height for a page that does not fill it (Text, Listen): the page, the tabs, the grip above and the screen's lower
    /// edge. nil for the pages that scroll: those keep the sheet's usual heights.
    private var fit: CGFloat? {
        guard page == .text || page == .listen, let need = measured[page], tabsHeight > 0 else { return nil }
        return need + tabsHeight + 12 + homeIndicator
    }

    /// The inset of the screen's lower edge (the home indicator), 0 on a phone without one.
    private static var homeIndicatorRoom: CGFloat {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first?.keyWindow?.safeAreaInsets.bottom ?? 0
    }

    var body: some View {
        VStack(spacing: 0) {
            // closed like any sheet: pulled down (beside the button: a tap elsewhere)
            Group {
                switch page {
                case .summary: summary
                case .text: ReaderDisplayPanel { measured[.text] = $0 }
                case .listen: reading
                case .more: more
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.top, 12)
            // the tabs are at the foot of the sheet, where the thumb is; the row does not grow with the text:
            // at very large sizes a menu stands in its place
            if !typing {
                Group {
                    if textSize.isAccessibilitySize {
                        pages.pickerStyle(.menu).font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                    } else {
                        pages.pickerStyle(.segmented)
                    }
                }
                .accessibilityIdentifier("menu-pages")
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tabsHeight = $0 }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        // said once the parts have stopped changing: a sheet that is told several heights in a row keeps the first
        .onAppear { homeIndicator = Self.homeIndicatorRoom }
        .task(id: fit) {
            try? await Task.sleep(for: .milliseconds(150))
            if !Task.isCancelled { onFit(fit) }
        }
        .modifier(ReaderPrompts(id: article.id, active: true, showServer: $showServer))
        .sheet(isPresented: $recommending) { RecommendView(article: article) }
    }

    private var pages: some View {
        Picker("Reader menu", selection: $page) {
            ForEach(Page.allCases) { Text($0.title).tag($0) }
        }
    }

    private var summary: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if !article.passages.isEmpty || !article.summary.isEmpty {
                    SummaryCard(article: article, open: .constant(true), waiting: summaries.isWaiting(article.id),
                                step: summaries.running == article.id ? summaries.step : (0, 0),
                                again: ModelEndpoint.current != nil, plain: true, summarize: summarize)
                }
                if !article.passages.isEmpty {
                    ArticleQuestions(article: article, show: show, setUp: { showServer = true }) { now in
                        typing = now
                        if now { proxy.keepInView(ArticleQuestions.composer) }
                    }
                } else {
                    Text("The text of this article is not on this device yet.").foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .scrollDismissesKeyboard(.interactively)
        }
    }

    private var reading: some View {
        let on = speaker.current == article.id
        return ScrollView {
            VStack(spacing: 18) {
                Button(action: listen) {
                    Image(systemName: on ? "stop.fill" : "play.fill").font(.title)
                        .frame(width: 76, height: 76)
                        .foregroundStyle(Color(.systemBackground))
                        .background(KaivoTokens.accent, in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(article.passages.isEmpty)
                .accessibilityLabel(on ? "Stop" : "Listen")
                .accessibilityIdentifier("menu-listen")
                Text(on ? "Reading aloud…" : "Read the article aloud").font(.subheadline).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 8) {
                    Text("Speed").font(.subheadline.weight(.semibold))
                    Picker("Speed", selection: $pace) {
                        ForEach(Speaker.paces, id: \.factor) { Text(verbatim: $0.factor.formatted() + " ×").tag($0.factor) }
                    }
                    .pickerStyle(.segmented)
                    if on { Text("A new speed applies from the next start.").font(.footnote).foregroundStyle(.secondary) }
                }
            }
            .padding(20)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measured[.listen] = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .defaultScrollAnchor(.bottom)
    }

    private var more: some View {
        List {
            if let url = article.url {
                Section {
                    Button { recommending = true } label: { Label("Recommend…", systemImage: "paperplane") }
                        .accessibilityIdentifier("recommend")
                    ShareLink(item: url, subject: Text(article.title)) { Label("Share…", systemImage: "square.and.arrow.up") }
                    Button { UIPasteboard.general.url = url; close() } label: { Label("Copy link", systemImage: "link") }
                    Link(destination: url) { Label("Open in Safari", systemImage: "safari") }
                }
            }
            if headings.count > 1 {
                Section("Contents") {
                    ForEach(headings) { heading in
                        Button { go(heading.id) } label: { Text(verbatim: heading.text).foregroundStyle(.primary) }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .tint(KaivoTokens.accent)
    }
}

extension ScrollViewProxy {
    /// Brings a field to the lower edge of what the keyboard leaves free, once the keyboard has made its room.
    func keepInView(_ id: String) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            withAnimation(.snappy) { scrollTo(id, anchor: .bottom) }
        }
    }
}

/// A round button of glass that floats over the article; before iOS 26 of blurred material.
struct FloatingGlass<S: Shape>: ViewModifier {
    let shape: S

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular.interactive(), in: shape)
        } else {
            content.background(.regularMaterial, in: shape).shadow(color: .black.opacity(0.16), radius: 10, y: 4)
        }
    }
}
