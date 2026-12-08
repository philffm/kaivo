import Observation
import SwiftUI

enum Route: Hashable {
    case article(String)
    case item(feed: String, id: String)
}

/// Which tab is shown and what is open in it, so a widget or link can lead to an article.
@Observable
final class Router {
    var tab = LaunchOptions.startTab {
        didSet { if oldValue != "search" && tab != oldValue { tabBeforeSearch = oldValue } }
    }
    /// Where the phone's Search tab goes back to when it is closed.
    var tabBeforeSearch = "today"
    var todayPath: [Route] = []
    var feedsPath: [Route] = []
    var notesPath: [Route] = []
    /// The topics the library is narrowed down to, in the order they were chosen: the reader's tags set them too.
    var chosenTopics: [String] = LaunchOptions.topics {
        didSet { if chosenTopics.count != 2 { topicsEither = false } }
    }
    /// Two chosen topics: the articles with either of them, instead of with both.
    var topicsEither = LaunchOptions.either
    var libraryPath: [Route] = LaunchOptions.startArticle.map { [.article($0)] } ?? []
    /// Asked for from the menu bar or the keyboard: each screen answers once (it may not be there yet when it is asked for).
    /// An EPUB handed over by another app, waiting for the choice what to do with it.
    var incomingBook: IncomingBook?
    var noteRequest = 0
    var noteHandled = 0
    var findRequest = 0
    var findHandled = 0
    var settingsRequest = 0
    var settingsHandled = 0
    /// The settings page asked for by ⌘K; nil: the overview.
    var settingsPage: SettingsView.Page?
    /// ⌘K is open.
    var palette = false
    /// "add" or "manage": the Feeds tab opens that sheet.
    var feedsSheetRequest: String?
    var importRequest = 0
    var importHandled = 0

    func open(_ link: DeepLink) {
        switch link {
        case .today:
            tab = "today"; todayPath = []
        case .article(let id):
            tab = "library"; libraryPath = [.article(id)]
        case .item(let feed, let id):
            tab = "feeds"; feedsPath = [.item(feed: feed, id: id)]
        }
    }
}

extension View {
    /// The screens a list in any tab can lead to.
    func routes() -> some View {
        navigationDestination(for: Route.self) { RouteView(route: $0) }
    }
}

struct IncomingBook: Identifiable, Equatable {
    let id = UUID()
    let file: URL
}
