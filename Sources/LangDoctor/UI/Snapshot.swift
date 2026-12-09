import Cocoa
import SwiftUI

/// Development aid: `LangDoctor --snapshot <dir>` renders the settings pages to PNGs offscreen,
/// in light and dark mode, without starting the key monitor or touching the real config.
@MainActor
enum Snapshot {
    static func run(outputDir: String) {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)

        var config = Config()
        config.providers.append(Provider(name: "DeepSeek", format: .openai, baseURL: "https://api.deepseek.com/v1",
                                         apiKey: "sk-demo", model: "deepseek-chat"))
        config.providers.append(Provider(name: "Ollama（本地）", format: .openai,
                                         baseURL: "http://localhost:11434/v1", model: "qwen3:8b"))
        config.providers[0].apiKey = "sk-ant-demo"
        config.hotkey = "ctrl+opt+space"
        let state = AppState(config: config)
        state.accessibilityGranted = false

        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            let suffix = appearance == .aqua ? "light" : "dark"
            for page in SettingsPage.allCases {
                state.settingsPage = page
                render(SettingsView().environmentObject(state), size: NSSize(width: 780, height: 560),
                       appearance: appearance, to: "\(outputDir)/\(page.rawValue)-\(suffix).png")
            }
            let editor = ProviderEditor(draft: config.providers[1], isNew: false, canDelete: true,
                                        extraInstructions: "", onSave: { _ in }, onDelete: {})
            render(editor, size: NSSize(width: 560, height: 640), appearance: appearance,
                   to: "\(outputDir)/editor-\(suffix).png")
        }
    }

    private static func render<V: View>(_ view: V, size: NSSize, appearance: NSAppearance.Name, to path: String) {
        let hosting = NSHostingController(rootView: view)
        let window = NSWindow(contentViewController: hosting)
        window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.appearance = NSAppearance(named: appearance)
        window.setContentSize(size)
        window.setFrameOrigin(NSPoint(x: -4000, y: -4000))
        window.orderFrontRegardless()
        // Let SwiftUI lay out and render.
        for _ in 0..<8 { RunLoop.main.run(until: Date().addingTimeInterval(0.15)) }

        guard let frameView = window.contentView?.superview,
              let rep = frameView.bitmapImageRepForCachingDisplay(in: frameView.bounds) else { return }
        frameView.cacheDisplay(in: frameView.bounds, to: rep)
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: URL(fileURLWithPath: path))
        }
        window.orderOut(nil)
    }
}
