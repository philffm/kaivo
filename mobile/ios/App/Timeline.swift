import SwiftUI

/// The articles of one month, newest first; the ones with no date at all stand last in a group of their own.
struct MonthGroup: Identifiable, Equatable {
    /// "2026-11"; "undated" for the articles that have no date.
    let id: String
    /// The first day of the month; nil for the undated.
    let start: Date?
    let articles: [Article]
}

enum Months {
    static let undated = "undated"

    /// The articles by the month they were saved in, the newest month first, and in a month the newest article first.
    nonisolated static func group(_ articles: [Article], calendar: Calendar = .current) -> [MonthGroup] {
        let dated = articles.enumerated().filter { $0.element.savedAt != .distantPast }
            .sorted { ($1.element.savedAt, $0.offset) < ($0.element.savedAt, $1.offset) }
            .map(\.element)
        var groups: [MonthGroup] = []
        for article in dated {
            let parts = calendar.dateComponents([.year, .month], from: article.savedAt)
            let id = String(format: "%04d-%02d", parts.year ?? 0, parts.month ?? 0)
            if let last = groups.last, last.id == id {
                groups[groups.count - 1] = MonthGroup(id: id, start: last.start, articles: last.articles + [article])
            } else {
                groups.append(MonthGroup(id: id, start: calendar.date(from: parts), articles: [article]))
            }
        }
        let rest = articles.filter { $0.savedAt == .distantPast }
        if !rest.isEmpty { groups.append(MonthGroup(id: undated, start: nil, articles: rest)) }
        return groups
    }
}

/// The edge of a long list that is filed by month: dragging along it shows the month under the finger and takes the list there.
/// Years are written, the months between are ticks; with many months only some of the ticks are drawn, the finger still lands on each.
struct TimelineScrubber: View {
    let groups: [MonthGroup]
    let pick: (MonthGroup) -> Void
    @State private var current: String?
    @State private var touch: CGFloat?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static func title(_ group: MonthGroup) -> String {
        group.start?.formatted(.dateTime.month(.wide).year()) ?? String(localized: "Undated")
    }

    var body: some View {
        GeometryReader { geometry in
            let height = geometry.size.height
            ZStack(alignment: .topTrailing) {
                strip(height: height)
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { drag in
                            touch = min(max(0, drag.location.y), height)
                            let index = index(at: drag.location.y, of: height)
                            if groups[index].id != current { current = groups[index].id; pick(groups[index]) }
                        }
                        .onEnded { _ in withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { touch = nil } })
                if let touch, let group = groups.first(where: { $0.id == current }) {
                    Text(verbatim: Self.title(group))
                        .font(.title3.weight(.bold))
                        .foregroundStyle(Color(.systemBackground))
                        .padding(.horizontal, 16).padding(.vertical, 8)
                        .background(KaivoTokens.accent, in: Capsule())
                        .offset(x: -40, y: min(max(0, touch - 20), height - 40))
                        .transition(.opacity)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .sensoryFeedback(.selection, trigger: current)
        }
        .frame(width: 30)
        .accessibilityElement()
        .accessibilityLabel("Timeline")
        .accessibilityValue(Text(verbatim: groups.first { $0.id == current }.map(Self.title) ?? Self.title(groups[0])))
        .accessibilityAdjustableAction { direction in
            let at = groups.firstIndex { $0.id == current } ?? 0
            let next = min(max(0, at + (direction == .increment ? 1 : -1)), groups.count - 1)
            current = groups[next].id
            pick(groups[next])
        }
    }

    private func index(at y: CGFloat, of height: CGFloat) -> Int {
        min(groups.count - 1, max(0, Int(y / max(1, height) * CGFloat(groups.count))))
    }

    private func strip(height: CGFloat) -> some View {
        // a label needs about 16 points; what does not fit is left to the ticks
        let rows = max(1, Int(height / 16))
        let every = max(1, Int((Double(groups.count) / Double(rows)).rounded(.up)))
        return VStack(spacing: 0) {
            ForEach(Array(groups.enumerated()), id: \.element.id) { at, group in
                let year = group.start.map { Calendar.current.component(.year, from: $0) }
                let newYear = at == 0 || year != groups[at - 1].start.map { Calendar.current.component(.year, from: $0) }
                Group {
                    if newYear, let year {
                        Text(verbatim: String(format: "’%02d", year % 100)).font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary)
                    } else if at % every == 0 {
                        Capsule().fill(group.id == current ? AnyShapeStyle(KaivoTokens.accent) : AnyShapeStyle(Color(.tertiaryLabel)))
                            .frame(width: group.id == current ? 14 : 6, height: 3)
                    } else {
                        Color.clear
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: 30, height: height)
        .background(.thinMaterial, in: Capsule())
        .contentShape(Capsule())
    }
}
