import SwiftUI

/// What the menu bar and the keyboard can ask of the window in front.
struct WindowActions {
    var goTo: (String) -> Void
    var newNote: () -> Void
    var sync: () -> Void
    var find: () -> Void
    var settings: () -> Void
    var palette: () -> Void = {}
}

private struct WindowActionsKey: FocusedValueKey { typealias Value = WindowActions }

extension FocusedValues {
    var windowActions: WindowActions? {
        get { self[WindowActionsKey.self] }
        set { self[WindowActionsKey.self] = newValue }
    }
}

/// The menu bar (a Mac, or an iPad with a keyboard: held ⌘ shows the same list).
struct KaivoCommands: Commands {
    @FocusedValue(\.windowActions) private var actions
    @AppStorage(StoredReaderLook.stepKey) private var step = 0

    private func bigger(_ by: Int) {
        step = min(max(step + by, ReaderLook.steps.lowerBound), ReaderLook.steps.upperBound)
    }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Note") { actions?.newNote() }.keyboardShortcut("n")
            Button("Sync") { actions?.sync() }.keyboardShortcut("r")
        }
        CommandGroup(after: .pasteboard) {
            Button("Find") { actions?.find() }.keyboardShortcut("f")
            Button("Go to Anything…") { actions?.palette() }.keyboardShortcut("k")
        }
        CommandGroup(replacing: .appSettings) {
            Button("Settings") { actions?.settings() }.keyboardShortcut(",")
        }
        CommandGroup(before: .toolbar) {
            Button("Today") { actions?.goTo("today") }.keyboardShortcut("1")
            Button("Feeds") { actions?.goTo("feeds") }.keyboardShortcut("2")
            Button("Library") { actions?.goTo("library") }.keyboardShortcut("3")
            Button("Notes") { actions?.goTo("notes") }.keyboardShortcut("4")
            Divider()
            Button("Bigger Text") { bigger(1) }.keyboardShortcut("+")
            Button("Smaller Text") { bigger(-1) }.keyboardShortcut("-")
            Divider()
        }
    }
}
