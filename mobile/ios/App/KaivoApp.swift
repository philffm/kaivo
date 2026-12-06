import SwiftUI

@main
struct KaivoApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    init() {
        ReaderLook.migrate()
        #if DEBUG
        if LaunchOptions.seed { SampleData.seed() }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView().tint(KaivoTokens.accent)
        }
        .backgroundTask(.appRefresh(BackgroundRefresh.identifier)) { await BackgroundRefresh.run() }
        .commands { KaivoCommands() }
        // an article of its own, beside the others (from its menu: "Open in New Window")
        WindowGroup("Article", for: ArticleWindow.self) { $window in
            if let window { ArticleWindowView(window: window).tint(KaivoTokens.accent) }
        }
    }
}
