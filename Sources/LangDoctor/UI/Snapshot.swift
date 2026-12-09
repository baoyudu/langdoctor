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
        renderMarks(to: outputDir)
        renderHUD(to: outputDir)
    }

    /// Every HUD state on a light and a dark backdrop.
    private static func renderHUD(to dir: String) {
        let messages: [HUDMessage] = [
            HUDMessage(.working, "正在翻译", detail: "Claude"),
            HUDMessage(.success, "已润色", shortcut: ("⌘Z", "撤销")),
            HUDMessage(.unchanged, "无需修改", detail: "原文已经很好"),
            HUDMessage(.info, "LangDoctor 已就绪", detail: "在输入框连按三下空格试试"),
            HUDMessage(.warning, "文本太长，已跳过", detail: "5210 / 4000 字"),
            HUDMessage(.error, "处理失败", detail: "HTTP 401：invalid x-api-key"),
            HUDMessage(.error, "处理失败", detail: "无法连接到服务器：The request timed out. 请检查网络或代理设置，以及 Base URL 是否正确。"),
        ]
        let sheet = HStack(spacing: 0) {
            ForEach([false, true], id: \.self) { dark in
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(messages.indices, id: \.self) { HUDBubble(message: messages[$0]) }
                }
                .padding(36)
                .frame(width: 540, height: 560, alignment: .topLeading)
                .background(dark ? Color(white: 0.12) : Color(white: 0.96))
            }
        }
        render(sheet, size: NSSize(width: 1080, height: 560), appearance: .aqua, to: "\(dir)/hud.png")
    }

    /// The menu-bar glyphs (idle / busy) on light and dark bars at 1× and 2× plus a magnified copy,
    /// and the in-app mark at a few sizes.
    private static func renderMarks(to dir: String) {
        let sheet = NSImage(size: NSSize(width: 520, height: 300), flipped: true) { _ in
            for (row, dark) in [false, true].enumerated() {
                let y = CGFloat(row) * 110
                (dark ? NSColor(white: 0.16, alpha: 1) : NSColor(white: 0.93, alpha: 1)).setFill()
                NSRect(x: 0, y: y, width: 520, height: 110).fill()
                let fg: NSColor = dark ? .white : .black
                for (i, busy) in [false, true].enumerated() {
                    let x = 20 + CGFloat(i) * 250
                    for (j, scale) in [CGFloat(1), 2, 5].enumerated() {
                        let size = NSSize(width: 18 * scale, height: 16 * scale)
                        let origin = NSPoint(x: x + [0, 30, 80][j], y: y + 55 - size.height / 2)
                        let tinted = NSImage(size: size, flipped: false) { rect in
                            Logo.menuBarImage(busy: busy).draw(in: rect)
                            fg.set()
                            rect.fill(using: .sourceAtop)
                            return true
                        }
                        tinted.draw(in: NSRect(origin: origin, size: size))
                    }
                }
            }
            return true
        }
        if let tiff = sheet.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: "\(dir)/menubar.png"))
        }
        let marks = HStack(alignment: .center, spacing: 24) {
            ForEach([96, 48, 28], id: \.self) { AppMark(size: CGFloat($0)) }
        }
        .padding(30)
        .background(Color(white: 0.95))
        render(marks, size: NSSize(width: 330, height: 160), appearance: .aqua, to: "\(dir)/appmark.png")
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
