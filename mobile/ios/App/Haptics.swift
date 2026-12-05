import UIKit

/// What the Taptic Engine says, in one place. Used where something is chosen, done, or has taken a while and arrived; never
/// for what the system already answers by itself (switches, pickers, pull to refresh, long presses). Silent where the
/// phone has system haptics switched off.
@MainActor
enum Haptic {
    /// Something was chosen among others.
    static func chosen() { UISelectionFeedbackGenerator().selectionChanged() }
    /// A small thing changed: marked read, a mark taken away.
    static func light() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    /// It is done: saved, or an answer or summary has arrived.
    static func done() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    /// Something is gone.
    static func removed() { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
    static func failed() { UINotificationFeedbackGenerator().notificationOccurred(.error) }
}
