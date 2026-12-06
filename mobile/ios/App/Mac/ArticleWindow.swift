import SwiftUI

/// What a window of its own shows: one article.
struct ArticleWindow: Hashable, Codable {
    var id: String
}

struct ArticleWindowView: View {
    let window: ArticleWindow
    @State private var status = ExtensionStatus()
    @State private var speaker = Speaker()
    @State private var summaries = Summaries()
    @State private var questions = Questions()
    @State private var router = Router()
    private let models = AppModels.shared

    var body: some View {
        NavigationStack {
            ReaderView(id: window.id)
        }
        .environment(models.library)
        .environment(models.feeds)
        .environment(models.sync)
        .environment(models.account)
        .environment(models.pass)
        .environment(status)
        .environment(speaker)
        .environment(summaries)
        .environment(questions)
        .environment(router)
    }
}
