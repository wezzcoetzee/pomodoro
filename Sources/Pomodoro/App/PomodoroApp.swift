import SwiftUI

@main
struct PomodoroApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // AppKit owns every window (see SettingsWindowController); `App` still
        // needs one scene, and an empty Settings scene adds nothing visible.
        Settings { EmptyView() }
    }
}
