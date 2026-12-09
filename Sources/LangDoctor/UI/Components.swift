import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension Color {
    /// Brand green from the app icon.
    static let brand = Color(red: 5 / 255, green: 150 / 255, blue: 105 / 255)
}

/// Rounded, colored symbol tile like the ones in System Settings' sidebar.
struct SymbolTile: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 22

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(
                RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
                    .fill(color.gradient)
            )
    }
}

/// Monogram tile for a provider, with a stable color per name.
struct ProviderBadge: View {
    let name: String
    var size: CGFloat = 30

    private static let palette: [Color] = [.orange, .teal, .indigo, .pink, .blue, .purple, .mint, .brown]

    private var color: Color {
        // FNV-1a, so similar names still land on different colors.
        var hash: UInt32 = 2_166_136_261
        for byte in name.utf8 { hash = (hash ^ UInt32(byte)) &* 16_777_619 }
        return Self.palette[Int(hash % UInt32(Self.palette.count))]
    }

    var body: some View {
        Text(String(name.trimmingCharacters(in: .whitespaces).first ?? "?").uppercased())
            .font(.system(size: size * 0.46, weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(
                RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
                    .fill(color.gradient)
            )
    }
}

/// The app's mark (matches assets/icon.svg), drawn so it looks right even when run unbundled.
struct AppMark: View {
    var size: CGFloat = 32

    var body: some View {
        Text("L")
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(
                RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                    .fill(Color.brand.gradient)
                    .shadow(color: .black.opacity(0.12), radius: 1, y: 0.5)
            )
    }
}

/// Small rounded label, e.g. "使用中" or an API format.
struct Pill: View {
    let text: String
    var color: Color = .secondary

    var body: some View {
        Text(text)
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(Capsule().fill(color.opacity(0.13)))
    }
}

/// Click, then press a key combination. Esc cancels.
struct HotkeyRecorder: View {
    @Binding var hotkey: String
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 6) {
            Button(action: toggle) {
                Text(label)
                    .font(.system(size: 12, weight: .medium, design: hotkey.isEmpty || recording ? .default : .rounded))
                    .foregroundStyle(recording ? Color.brand : (hotkey.isEmpty ? .secondary : .primary))
                    .frame(minWidth: 116)
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)

            if !hotkey.isEmpty, !recording {
                Button {
                    hotkey = ""
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .help("清除快捷键")
            }
        }
        .onDisappear(perform: stop)
    }

    private var label: String {
        if recording { return "请按下组合键…" }
        return hotkey.isEmpty ? "点击录制" : Hotkey.display(hotkey)
    }

    private func toggle() {
        recording ? stop() : start()
    }

    private func start() {
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { // Esc
                stop()
                return nil
            }
            let flags = event.modifierFlags.intersection([.control, .option, .shift, .command])
            guard !flags.isEmpty, let key = Hotkey.name(forKeyCode: Int64(event.keyCode)) else {
                NSSound.beep()
                return nil
            }
            var parts: [String] = []
            if flags.contains(.control) { parts.append("ctrl") }
            if flags.contains(.option) { parts.append("opt") }
            if flags.contains(.shift) { parts.append("shift") }
            if flags.contains(.command) { parts.append("cmd") }
            parts.append(key)
            hotkey = parts.joined(separator: "+")
            stop()
            return nil
        }
    }

    private func stop() {
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

/// Row showing an app's icon and name for a bundle ID.
struct AppRow: View {
    let bundleID: String
    var onRemove: () -> Void

    private var appURL: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) }

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: appURL.map { NSWorkspace.shared.icon(forFile: $0.path) }
                ?? NSWorkspace.shared.icon(for: .application))
                .resizable()
                .frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(appURL.map { FileManager.default.displayName(atPath: $0.path) } ?? bundleID)
                Text(bundleID).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button(action: onRemove) {
                Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("移除")
        }
        .padding(.vertical, 1)
    }
}

enum AppPicker {
    /// Lets the user pick an .app and returns its bundle identifier.
    @MainActor
    static func pickBundleID() -> String? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = false
        panel.prompt = "添加"
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return Bundle(url: url)?.bundleIdentifier
    }
}
