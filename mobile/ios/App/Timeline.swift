import Observation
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

/// Which articles of the list are on screen, kept outside the views so that scrolling does not redraw the list: only the timeline reads it.
@Observable
final class VisibleRows {
    var ids: Set<String> = []
    /// The topics at the head of the list are on screen: nothing is laid over them unless the finger is on the timeline.
    var topics = false
}

/// The edge of a long list that is filed by month. It shows what the list is made of: the years, and a letter for each month; the month
/// the list is at is marked, and named for a moment while the list moves below the topics. Dragging along it moves the list with the
/// finger, article by article and within an article, so that it does not jump from month to month; the month is named beside the finger,
/// and shortly after the finger lifts, the name goes back into the strip.
struct TimelineScrubber: View {
    let groups: [MonthGroup]
    let visible: VisibleRows
    /// An article to bring to the head of the list, and how far (0 up to 1) the finger is already past its beginning.
    let pick: (Article, CGFloat) -> Void
    /// The month the finger last chose; the list's own position takes over when it scrolls.
    @State private var chosen: String?
    @State private var touch: CGFloat?
    /// The last place asked of the list, so that a finger at rest asks for nothing.
    @State private var asked = ""
    /// The list moved a moment ago: its month is named.
    @State private var moving = false
    @State private var lastTouching = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static func title(_ group: MonthGroup) -> String {
        group.start?.formatted(.dateTime.month(.wide).year()) ?? String(localized: "Undated")
    }

    /// One line of the strip: a year, or a month (an index into `groups`).
    private enum Mark: Hashable {
        case year(Int, before: Int)
        case month(Int)
    }

    private var marks: [Mark] { Self.marks(groups) }

    private static func marks(_ groups: [MonthGroup]) -> [Mark] {
        var out: [Mark] = []
        var year: Int?
        for (at, group) in groups.enumerated() {
            let now = group.start.map { Calendar.current.component(.year, from: $0) }
            if let now, now != year { out.append(.year(now, before: at)); year = now }
            out.append(.month(at))
        }
        return out
    }

    /// The month the list is at: the first one that has an article on screen.
    private var position: String? {
        groups.first { group in group.articles.contains { visible.ids.contains($0.id) } }?.id
    }

    private var active: String? { touch != nil ? chosen : (position ?? chosen) }

    var body: some View {
        GeometryReader { geometry in
            let height = geometry.size.height
            let marks = marks
            strip(marks, height: height)
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        let y = min(max(0, drag.location.y), height)
                        touch = y
                        let spot = Self.spot(at: y / max(1, height), in: groups)
                        let group = groups[spot.group]
                        if group.id != chosen { chosen = group.id }
                        guard group.articles.indices.contains(spot.article) else { return }
                        let article = group.articles[spot.article]
                        let now = "\(article.id)·\(Int(spot.within * 24))"
                        if now != asked { asked = now; pick(article, spot.within) }
                    }
                    .onEnded { _ in touch = nil; asked = "" })
                // under the finger, without steps: the letters mark months, this marks the place
                .overlay(alignment: .top) {
                    if let touch {
                        Capsule().fill(KaivoTokens.accent).frame(width: 30, height: 3)
                            .offset(y: min(max(0, touch - 1.5), height - 3))
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                // an overlay, so that its width does not change the strip's: the strip is 30 points wide, the month's name is not
                .overlay(alignment: .topTrailing) {
                    if let label = pillText {
                        Text(verbatim: label)
                            .font(.title3.weight(.bold))
                            .lineLimit(1)
                            .fixedSize()
                            .foregroundStyle(Color(.systemBackground))
                            .padding(.horizontal, 16).padding(.vertical, 8)
                            .background(KaivoTokens.accent, in: Capsule())
                            .offset(x: -40, y: min(max(0, (touch ?? rowCentre(marks, height: height)) - 20), height - 40))
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                            // out of the strip, and back into it
                            .transition(reduceMotion ? .opacity : .scale(scale: 0.5, anchor: .trailing).combined(with: .offset(x: 24)).combined(with: .opacity))
                    }
                }
            .animation(reduceMotion ? .easeOut(duration: 0.2) : .snappy(duration: 0.28), value: pillText == nil)
            .sensoryFeedback(.selection, trigger: chosen)
        }
        .frame(width: 30)
        // while the list moves its month is named for a moment, and so is the month the finger left. Every run ends with the name put
        // away or hands over to the next run, so that it cannot stay behind.
        .task(id: Moment(position: position, touching: touch != nil)) {
            let lifted = lastTouching && touch == nil
            lastTouching = touch != nil
            guard touch == nil else { moving = false; return }
            moving = true
            try? await Task.sleep(for: .milliseconds(lifted ? 450 : 900))
            if !Task.isCancelled { moving = false }
        }
        .accessibilityElement()
        .accessibilityLabel("Timeline")
        .accessibilityValue(Text(verbatim: (groups.first { $0.id == active } ?? groups[0]).start == nil ? String(localized: "Undated") : Self.title(groups.first { $0.id == active } ?? groups[0])))
        .accessibilityAdjustableAction { direction in
            let at = groups.firstIndex { $0.id == active } ?? 0
            let next = min(max(0, at + (direction == .increment ? 1 : -1)), groups.count - 1)
            chosen = groups[next].id
            if let first = groups[next].articles.first { pick(first, 0) }
        }
    }

    private struct Moment: Equatable {
        var position: String?
        var touching: Bool
    }

    private var pillText: String? {
        guard touch != nil || (moving && !visible.topics), let group = groups.first(where: { $0.id == active }) else { return nil }
        return Self.title(group)
    }

    /// Where a finger at `fraction` of the strip stands: the month's line it is on, and how far down that line, spread over the
    /// month's articles. A year's line is the beginning of its first month.
    static func spot(at fraction: CGFloat, in groups: [MonthGroup]) -> (group: Int, article: Int, within: CGFloat) {
        let marks = marks(groups)
        let line = min(max(0, fraction), 0.999999) * CGFloat(marks.count)
        let row = min(marks.count - 1, Int(line))
        switch marks[row] {
        case .year(_, let before): return (before, 0, 0)
        case .month(let at):
            let along = (line - CGFloat(row)) * CGFloat(groups[at].articles.count)
            let article = min(max(0, groups[at].articles.count - 1), Int(along))
            return (at, article, min(max(0, along - CGFloat(article)), 1))
        }
    }

    private func rowCentre(_ marks: [Mark], height: CGFloat) -> CGFloat {
        guard let at = marks.firstIndex(where: { if case .month(let i) = $0 { return groups[i].id == active }; return false }) else { return 0 }
        return (CGFloat(at) + 0.5) / CGFloat(marks.count) * height
    }

    private func strip(_ marks: [Mark], height: CGFloat) -> some View {
        // a letter needs about 12 points; where the months are too many for that, the years and a tick for each month stand
        let letters = height / CGFloat(marks.count) >= 12
        return VStack(spacing: 0) {
            ForEach(Array(marks.enumerated()), id: \.offset) { _, mark in
                Group {
                    switch mark {
                    case .year(let year, _):
                        Text(verbatim: String(format: "’%02d", year % 100)).font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary)
                    case .month(let at):
                        let on = groups[at].id == active
                        if letters {
                            Text(verbatim: letter(groups[at]))
                                .font(.system(size: 11, weight: on ? .heavy : .semibold))
                                .foregroundStyle(on ? Color(.systemBackground) : .secondary)
                                .frame(width: 22, height: 18)
                                .background(on ? AnyShapeStyle(KaivoTokens.accent) : AnyShapeStyle(.clear), in: Capsule())
                        } else {
                            Capsule().fill(on ? AnyShapeStyle(KaivoTokens.accent) : AnyShapeStyle(Color(.tertiaryLabel)))
                                .frame(width: on ? 16 : 6, height: on ? 4 : 3)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: 30, height: height)
        .background(.thinMaterial, in: Capsule())
        .contentShape(Capsule())
    }

    /// The month's first letter, in the reader's language; a dot for the articles with no date.
    private func letter(_ group: MonthGroup) -> String {
        guard let start = group.start else { return "·" }
        return Calendar.current.veryShortMonthSymbols[Calendar.current.component(.month, from: start) - 1]
    }
}
