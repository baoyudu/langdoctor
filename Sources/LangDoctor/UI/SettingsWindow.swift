import Cocoa
import SwiftUI

/// Hosts the SwiftUI settings in a regular window. While it's open the app shows in the Dock and
/// ⌘-Tab so it behaves like a normal window; it goes back to menu-bar-only when closed.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let state: AppState

    init(state: AppState) {
        self.state = state
    }

    func show(page: SettingsPage? = nil) {
        if let page { state.settingsPage = page }
        state.accessibilityGranted = AXIsProcessTrusted()

        if window == nil {
            let hosting = NSHostingController(rootView: SettingsView().environmentObject(state))
            let window = NSWindow(contentViewController: hosting)
            window.title = "LangDoctor"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.setContentSize(NSSize(width: 780, height: 560))
            window.center()
            window.setFrameAutosaveName("LangDoctorSettings")
            self.window = window
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        state.accessibilityGranted = AXIsProcessTrusted()
    }

    func windowWillClose(_ notification: Notification) {
        state.saveNow()
        NSApp.setActivationPolicy(.accessory)
    }
}
