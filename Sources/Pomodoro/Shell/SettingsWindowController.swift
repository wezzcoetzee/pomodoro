import AppKit
import SwiftUI

/// Hosts `SettingsView` in a window AppKit owns.
///
/// SwiftUI's `Settings` scene can't be opened from AppKit on macOS 14+: the
/// `showSettingsWindow:` action reports success and shows nothing, and an
/// `LSUIElement` app has no app menu to reach it through either.
@MainActor
final class SettingsWindowController {
    private static let size = NSSize(width: 420, height: 640)

    private let window: NSWindow

    init(model: AppModel) {
        window = NSWindow(
            contentRect: NSRect(origin: .zero, size: Self.size),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: true
        )
        window.title = "Pomodoro Settings"
        window.isReleasedWhenClosed = false
        // The grouped Form scrolls, so it has no natural height of its own.
        window.contentViewController = NSHostingController(
            rootView: SettingsView(preferences: model.preferences)
                .environmentObject(model)
                .frame(height: Self.size.height)
        )
        window.center()
    }

    func present() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}
