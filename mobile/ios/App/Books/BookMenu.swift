import SwiftUI

/// Everything a reader can do with the open book, behind the same button as at an article: its contents, its highlights and
/// how the text looks.
struct BookMenu: View {
    enum Tab: String, CaseIterable, Identifiable {
        case contents, highlights, text
        var id: Self { self }
        var title: LocalizedStringKey {
            switch self {
            case .contents: "Contents"
            case .highlights: "Highlights"
            case .text: "Text"
            }
        }
    }

    let page: BookPage
    @Binding var tab: Tab
    let close: () -> Void
    @State private var chapters: [Row] = []
    @State private var marks: [Row] = []
    @AppStorage(BookLook.modeKey) private var mode = ""

    private struct Row: Identifiable {
        let id: Int
        let title: String
        var place = ""
        var current = false
    }

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch tab {
                case .contents: list(chapters) { page.run("kaivoBook.go(i)", ["i": $0]) }
                case .highlights:
                    if marks.isEmpty { ContentUnavailableView("No highlights yet.", systemImage: "highlighter") }
                    else { list(marks) { page.run("kaivoBook.jump(n)", ["n": $0]) } }
                case .text: text
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.top, 12)
            // at the foot of the sheet, where the thumb is
            Picker("Reader menu", selection: $tab) {
                ForEach(Tab.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .task {
            chapters = rows(await page.value("return kaivoBook.toc()"), id: "i", title: "title")
            marks = rows(await page.value("return kaivoBook.marks()"), id: "n", title: "text", place: "chapter")
        }
    }

    private var text: some View {
        VStack(spacing: 8) {
            Picker("Appearance", selection: Binding(get: { mode == "scroll" ? "scroll" : "pages" }, set: { mode = $0 })) {
                Text("Pages").tag("pages")
                Text("Scroll").tag("scroll")
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 20)
            ReaderDisplayPanel()
        }
    }

    private func list(_ rows: [Row], go: @escaping (Int) -> Void) -> some View {
        List(rows) { row in
            Button {
                go(row.id)
                close()
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: row.title).lineLimit(3)
                        if !row.place.isEmpty { Text(verbatim: row.place).font(.footnote).foregroundStyle(.secondary) }
                    }
                    if row.current { Spacer(); Image(systemName: "checkmark").foregroundStyle(KaivoTokens.accent) }
                }
            }
            .foregroundStyle(.primary)
            .accessibilityAddTraits(row.current ? .isSelected : [])
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    private func rows(_ value: Any?, id: String, title: String, place: String = "") -> [Row] {
        (value as? [[String: Any]] ?? []).compactMap { item in
            guard let number = item[id] as? Int, let words = item[title] as? String else { return nil }
            return Row(id: number, title: words, place: item[place] as? String ?? "", current: item["current"] as? Bool ?? false)
        }
    }
}
