import SwiftUI

/// The one control the system does not have: topics as a cluster of bubbles, larger and deeper in colour for the more
/// used ones. Tapping one filters the list and leads on to the topic net. Pressing one and pulling it onto another puts
/// the two together: the articles with both, or with either (as dragging the bubbles does in the extension).
struct TopicBubbles: View {
    struct Topic: Identifiable, Equatable {
        var name: String
        var count: Int
        var id: String { name }
    }

    let topics: [Topic]
    let pick: (String) -> Void
    /// How many articles two topics leave together (`either`: with at least one of them).
    var count: (_ pair: [String], _ either: Bool) -> Int = { _, _ in 0 }
    /// Two topics were put together and one of the two ways chosen; nil: the bubbles cannot be combined.
    var join: ((_ pair: [String], _ either: Bool) -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    @State private var held: Held?
    @State private var frames: [String: CGRect] = [:]
    /// The two that were put together, while the choice is open.
    @State private var pair: [String] = []

    private struct Held: Equatable {
        var name: String
        var offset: CGSize
        var over: String?
    }
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        // bubbles cannot hold very large words: the topics stand in rows then, each in full
        if textSize.isAccessibilitySize { rows } else { cluster }
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(topics) { topic in
                Button { Haptic.chosen(); pick(topic.name) } label: {
                    Text(verbatim: topic.name).font(.headline).multilineTextAlignment(.leading)
                        .padding(.horizontal, 18).padding(.vertical, 10)
                        .background(KaivoTokens.accent.opacity(0.18), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Topic \(topic.name)")
                .accessibilityValue(Text(verbatim: topic.count.formatted()))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var cluster: some View {
        let most = Double(topics.map(\.count).max() ?? 1)
        // area follows how often a topic is used; a small taper keeps equally used topics from looking like a row of coins
        let radii = topics.enumerated().map { index, topic in
            CGFloat(max(0.5, (Double(topic.count) / most).squareRoot() - 0.07 * Double(index)))
        }
        return BubbleLayout(radii: radii) {
            ForEach(Array(topics.enumerated()), id: \.element.id) { rank, topic in
                let pulled = held?.name == topic.name ? held : nil
                let under = held?.over == topic.name
                bubble(topic, rank: rank)
                    .scaleEffect((pulled != nil || under) && !reduceMotion ? (under ? 1.14 : 1.06) : 1)
                    .overlay { if under { Circle().strokeBorder(KaivoTokens.accent, lineWidth: 3).padding(-5) } }
                    .shadow(color: .black.opacity(pulled != nil ? 0.22 : 0), radius: 8, y: 4)
                    .offset(pulled?.offset ?? .zero)
                    .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: under)
                    .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: pulled == nil)
                    .onTapGesture { Haptic.chosen(); pick(topic.name) }
                    .modifier(Pull(space: "bubbles") { phase in if join != nil { pull(topic.name, phase) } })
                    .scaleEffect(shown || reduceMotion ? 1 : 0.3)
                    .opacity(shown || reduceMotion ? 1 : 0)
                    .animation(reduceMotion ? nil : .spring(duration: 0.55, bounce: 0.35).delay(Double(rank) * 0.05), value: shown)
                    // the place in the cluster, outside of what moves and grows
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("bubbles")) } action: { frames[topic.name] = $0 }
                    .zIndex(pulled == nil ? 0 : 1)
            }
        }
        .coordinateSpace(.named("bubbles"))
        .overlay(alignment: .bottom) {
            if let held, let over = held.over {
                Text(verbatim: "\(held.name) + \(over)")
                    .font(.footnote.weight(.semibold)).lineLimit(1)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(.regularMaterial, in: Capsule())
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .sensoryFeedback(.impact, trigger: held?.over) { _, now in now != nil }
        .confirmationDialog(Text(verbatim: NetLayout.together(pair).joined(separator: " · ")),
                            isPresented: Binding(get: { !pair.isEmpty }, set: { if !$0 { pair = [] } }), titleVisibility: .visible, presenting: pair) { two in
            let both = count(two, false)
            if both > 0 { Button("Both topics · \(both.formatted())") { join?(two, false) } }
            Button("Either topic · \(count(two, true).formatted())") { join?(two, true) }
        }
        .onAppear { shown = true }
        .onDisappear { held = nil }
    }

    /// The bubble under the finger, other than the one being pulled.
    static func target(at point: CGPoint, in frames: [String: CGRect], except name: String) -> String? {
        frames.filter { $0.key != name }
            .map { (name: $0.key, away: hypot(point.x - $0.value.midX, point.y - $0.value.midY), reach: $0.value.width / 2) }
            .filter { $0.away < $0.reach }
            .min { $0.away < $1.away }?.name
    }

    private func pull(_ name: String, _ phase: Pull.Phase) {
        switch phase {
        case .moved(let offset, let point):
            held = Held(name: name, offset: offset, over: Self.target(at: point, in: frames, except: name))
        case .ended(let point):
            held = nil
            if let over = Self.target(at: point, in: frames, except: name) { pair = [name, over] }
        case .cancelled:
            held = nil
        }
    }

    private func bubble(_ topic: Topic, rank: Int) -> some View {
        let strong = rank == 0
        let depth = [1.0, 0.55, 0.34, 0.24, 0.18, 0.14][min(rank, 5)]
        // no Button: its tap would also fire at the end of a pull, wherever the bubble was let go
        return Text(verbatim: topic.name)
            .font(rank == 0 ? .headline : .footnote.weight(.semibold))
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .minimumScaleFactor(0.6)
            .padding(6)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(strong ? Color(.systemBackground) : Color.primary)
            .background(Circle().fill(Color(.systemBackground)).overlay(Circle().fill(KaivoTokens.accent.opacity(strong ? 1 : depth))))
            .contentShape(Circle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Topic \(topic.name)")
            .accessibilityValue(Text(verbatim: topic.count.formatted()))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { pick(topic.name) }
            .accessibilityActions {
                if join != nil {
                    ForEach(topics.filter { $0.name != topic.name }) { other in
                        Button("Combine with \(other.name)") { pair = [topic.name, other.name] }
                    }
                }
            }
    }
}

struct PressedBubble: ButtonStyle {
    let reduceMotion: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.92 : 1)
            .animation(.snappy(duration: 0.2), value: configuration.isPressed)
    }
}

private struct BubbleLayout: Layout {
    let radii: [CGFloat]
    private let maxHeight: CGFloat = 220

    private func arrangement(width: CGFloat) -> (centers: [CGPoint], scale: CGFloat, size: CGSize) {
        let centers = CirclePacking.centers(radii: radii, gap: 0.05)
        let box = CirclePacking.bounds(centers: centers, radii: radii)
        guard box.width > 0, box.height > 0 else { return (centers, 0, CGSize(width: width, height: 0)) }
        // room for the selection ring around the outer bubbles
        let scale = min((width - 12) / box.width, (maxHeight - 12) / box.height)
        let size = CGSize(width: width, height: box.height * scale + 12)
        let left = (width - box.width * scale) / 2
        return (centers.map { CGPoint(x: left + ($0.x - box.minX) * scale, y: 6 + ($0.y - box.minY) * scale) }, scale, size)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrangement(width: proposal.width ?? 340).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let a = arrangement(width: bounds.width)
        for (index, view) in subviews.enumerated() where index < radii.count {
            let diameter = radii[index] * 2 * a.scale
            view.place(at: CGPoint(x: bounds.minX + a.centers[index].x, y: bounds.minY + a.centers[index].y), anchor: .center,
                       proposal: ProposedViewSize(width: diameter, height: diameter))
        }
    }
}

/// Places circles close together without overlap, wider than tall. The same input always gives the same picture.
enum CirclePacking {
    static func centers(radii: [CGFloat], gap: CGFloat) -> [CGPoint] {
        var placed: [CGPoint] = []
        for (index, radius) in radii.enumerated() {
            if placed.isEmpty { placed.append(.zero); continue }
            var best: (point: CGPoint, cost: CGFloat)?
            // candidates: touching one of the circles already there, all the way round
            for other in 0..<index {
                let distance = radii[other] + radius + gap
                for step in 0..<72 {
                    let angle = CGFloat(step) * .pi / 36
                    let p = CGPoint(x: placed[other].x + cos(angle) * distance, y: placed[other].y + sin(angle) * distance)
                    let free = (0..<index).allSatisfy { hypot(p.x - placed[$0].x, p.y - placed[$0].y) >= radii[$0] + radius + gap - 0.0001 }
                    // height costs more than width, so the cluster spreads sideways
                    let cost = hypot(p.x, p.y * 2.2)
                    if free && cost < (best?.cost ?? .infinity) { best = (p, cost) }
                }
            }
            placed.append(best?.point ?? CGPoint(x: (placed.map(\.x).max() ?? 0) + 2 + gap, y: 0))
        }
        return placed
    }

    static func bounds(centers: [CGPoint], radii: [CGFloat]) -> CGRect {
        zip(centers, radii).reduce(CGRect.null) { box, circle in
            box.union(CGRect(x: circle.0.x - circle.1, y: circle.0.y - circle.1, width: circle.1 * 2, height: circle.1 * 2))
        }
    }
}
