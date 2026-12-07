import SwiftUI

/// Pulling a list down opens the search (⌘K): on a phone the Search tab, on iPad and Mac the sheet. The lists keep
/// themselves up to date, so the pull no longer refreshes; "Sync now" is one of the search's commands.
struct PullDownToSearch: ViewModifier {
    @Environment(Router.self) private var router
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulled: CGFloat = 0
    @State private var armed = false
    private static let far: CGFloat = 90

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content
                .onScrollGeometryChange(for: CGFloat.self) { -($0.contentOffset.y + $0.contentInsets.top) } action: { _, now in
                    pulled = max(0, now)
                    // far enough: a tick says that letting go opens the search; pulling back takes it back
                    if now >= Self.far, !armed { armed = true; Haptic.light() }
                    if now < Self.far * 0.8 { armed = false }
                }
                // the finger lifting: SwiftUI's scroll phase follows the first scroll view inside (a row of chips),
                // so the list's own pan says when it ends
                .background(ReleaseWatch { if armed { open() }; armed = false })
                .overlay(alignment: .top) {
                    if pulled > 16 {
                        Label(armed ? "Release to search" : "Pull to search", systemImage: "magnifyingglass")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(armed ? KaivoTokens.accent : .secondary)
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(.regularMaterial, in: Capsule())
                            .opacity(min(1, pulled / Self.far))
                            .scaleEffect(reduceMotion ? 1 : 0.85 + 0.15 * min(1, pulled / Self.far))
                            .padding(.top, 8)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
        } else {
            content
        }
    }

    private func open() {
        if width == .compact { router.tab = "search" } else { router.palette = true }
    }
}

extension View {
    func pullDownToSearch() -> some View { modifier(PullDownToSearch()) }
}

/// Calls [released] when the finger lifts from the vertical list this view stands beside.
private struct ReleaseWatch: UIViewRepresentable {
    let released: () -> Void
    func makeUIView(context: Context) -> Watch { Watch() }
    func updateUIView(_ view: Watch, context: Context) { view.released = released }

    final class Watch: UIView {
        var released: () -> Void = {}
        private weak var watched: UIScrollView?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil, watched == nil else { return }
            // the tallest vertical scroll view that holds this spot: the list, not a row of chips in it
            DispatchQueue.main.async { [weak self] in self?.attach() }
        }

        private func attach() {
            guard let window else { return }
            let spot = convert(CGPoint(x: bounds.midX, y: bounds.midY), to: window)
            var ancestor: UIView? = superview
            for _ in 0..<8 {
                guard let view = ancestor else { break }
                let found = Self.scrollViews(in: view).filter { scroll in
                    scroll.convert(scroll.bounds, to: window).contains(spot) && scroll.bounds.height > 200 && !(scroll.contentSize.width > scroll.bounds.width + 1 && scroll.contentSize.height <= scroll.bounds.height)
                }
                if let list = found.max(by: { $0.bounds.height < $1.bounds.height }) {
                    watched = list
                    list.panGestureRecognizer.addTarget(self, action: #selector(panned(_:)))
                    return
                }
                ancestor = view.superview
            }
        }

        @objc private func panned(_ pan: UIPanGestureRecognizer) {
            if pan.state == .ended || pan.state == .cancelled { released() }
        }

        private static func scrollViews(in view: UIView) -> [UIScrollView] {
            ((view as? UIScrollView).map { [$0] } ?? []) + view.subviews.flatMap(scrollViews(in:))
        }
    }
}

