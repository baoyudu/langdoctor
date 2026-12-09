import Cocoa
import SwiftUI

/// What the status bubble shows.
struct HUDMessage: Equatable {
    enum Kind: Equatable {
        /// Request in flight: animated "• • •".
        case working
        /// Text was replaced.
        case success
        /// Nothing to change.
        case unchanged
        /// Neutral info with the LangDoctor glyph (ready, switched service).
        case info
        /// Skipped or not applied.
        case warning
        /// Request failed.
        case error
    }

    var kind: Kind
    var title: String
    var detail: String?
    /// Keycap shown at the end, e.g. ("⌘Z", "撤销").
    var shortcut: (key: String, label: String)?

    init(_ kind: Kind, _ title: String, detail: String? = nil, shortcut: (key: String, label: String)? = nil) {
        self.kind = kind
        self.title = title
        self.detail = detail
        self.shortcut = shortcut
    }

    static func == (a: HUDMessage, b: HUDMessage) -> Bool {
        a.kind == b.kind && a.title == b.title && a.detail == b.detail
            && a.shortcut?.key == b.shortcut?.key && a.shortcut?.label == b.shortcut?.label
    }
}

/// Floating status bubble that never takes focus from the app you're typing in.
@MainActor
final class HUD {
    private final class Model: ObservableObject {
        @Published var message = HUDMessage(.info, "")
        @Published var visible = false
        @Published var alignment: Alignment = .topLeading
    }

    /// The panel is larger than the bubble so the shadow and the spring animation have room;
    /// it ignores the mouse, so the transparent margin is harmless.
    private static let margin: CGFloat = 28
    private static let panelSize = NSSize(width: 620, height: 150)

    private let panel: NSPanel
    private let model = Model()
    private var hideWork: DispatchWorkItem?
    private var generation = 0

    init() {
        panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: HUD.panelSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false // drawn by SwiftUI, which follows the bubble's shape and size
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        let host = NSHostingView(rootView: HUDContainer(model: model, margin: HUD.margin))
        host.frame = NSRect(origin: .zero, size: HUD.panelSize)
        panel.contentView = host
    }

    /// Shows `message` next to `anchor` (a field's screen frame) or near the bottom of the screen.
    /// `duration` nil keeps it visible until the next call.
    func show(_ message: HUDMessage, near anchor: NSRect?, duration: TimeInterval? = 1.8) {
        hideWork?.cancel()
        generation += 1

        let bubble = NSHostingController(rootView: HUDBubble(message: message))
            .sizeThatFits(in: NSSize(width: HUD.panelSize.width - 2 * HUD.margin, height: HUD.panelSize.height))
        let screen = anchor.flatMap { a in NSScreen.screens.first { $0.frame.intersects(a) } }
            ?? NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }
            ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let m = HUD.margin, size = HUD.panelSize

        // Where the bubble goes (screen coordinates, y up), and which corner of the panel it hugs.
        var x: CGFloat
        var y: CGFloat // bubble's top edge when below the field, bottom edge otherwise
        let alignment: Alignment
        if let a = anchor, a.minY - 8 - bubble.height >= visible.minY {
            x = a.minX
            y = a.minY - 8
            alignment = .topLeading
        } else if let a = anchor {
            x = a.minX
            y = min(a.maxY + 8, visible.maxY - bubble.height - 8)
            alignment = .bottomLeading
        } else {
            x = visible.midX - bubble.width / 2
            y = visible.minY + 72
            alignment = .bottomLeading
        }
        x = min(max(x, visible.minX + 8), visible.maxX - bubble.width - 8)

        let originY = alignment == .topLeading ? y + m - size.height : y - m
        panel.setFrame(NSRect(x: x - m, y: originY, width: size.width, height: size.height), display: false)
        panel.orderFrontRegardless()

        if model.visible, model.alignment == alignment {
            // Already on screen: morph into the new message.
            withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) { model.message = message }
        } else {
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) {
                model.visible = false
                model.alignment = alignment
                model.message = message
            }
            // Next run-loop turn, so SwiftUI has the hidden state to animate from.
            let current = generation
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == current else { return }
                withAnimation(.spring(response: 0.34, dampingFraction: 0.74)) { self.model.visible = true }
            }
        }

        if let duration {
            let work = DispatchWorkItem { [weak self] in self?.hide() }
            hideWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
        }
    }

    func hide() {
        hideWork?.cancel()
        generation += 1
        let current = generation
        withAnimation(.easeIn(duration: 0.16)) { model.visible = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { [weak self] in
            // Skip if show() was called again while fading out.
            guard let self, self.generation == current else { return }
            self.panel.orderOut(nil)
        }
    }

    private struct HUDContainer: View {
        @ObservedObject var model: Model
        let margin: CGFloat

        var body: some View {
            let fromTop = model.alignment == .topLeading
            HUDBubble(message: model.message)
                .scaleEffect(model.visible ? 1 : 0.9, anchor: fromTop ? .topLeading : .bottomLeading)
                .offset(y: model.visible ? 0 : (fromTop ? -6 : 6))
                .opacity(model.visible ? 1 : 0)
                .padding(margin)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: model.alignment)
        }
    }
}

// MARK: - Bubble

/// Ink pill matching the app icon: same dark gradient, mint accents. Dark in both appearances
/// so it reads on any background, like the system volume HUD.
struct HUDBubble: View {
    let message: HUDMessage

    private static let ink = LinearGradient(
        colors: [Color(red: 0x2A / 255, green: 0x2E / 255, blue: 0x37 / 255),
                 Color(red: 0x17 / 255, green: 0x19 / 255, blue: 0x1E / 255)],
        startPoint: .top, endPoint: .bottom)

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 19, style: .continuous)
        HStack(spacing: 9) {
            HUDIcon(kind: message.kind)
                .id(message.kind)
                .transition(.swap(.scale(scale: 0.4).combined(with: .opacity)))

            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(message.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.95))
                    .fixedSize()
                if let detail = message.detail {
                    let text = Text(detail)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.white.opacity(0.5))
                    // Short details stay on one line at their natural width; long ones (errors) wrap.
                    if detail.count > 40 {
                        text.lineLimit(3)
                            .frame(width: 340, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        text.fixedSize()
                    }
                }
            }
            .id(message.title + (message.detail ?? ""))
            .transition(.swap(.opacity))

            if let shortcut = message.shortcut {
                HStack(spacing: 5) {
                    Text(shortcut.key)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.85))
                        .fixedSize()
                        .padding(.horizontal, 5)
                        .frame(height: 18)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(.white.opacity(0.1))
                                .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .strokeBorder(.white.opacity(0.12), lineWidth: 0.5))
                        )
                    Text(shortcut.label)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.5))
                        .fixedSize()
                }
                .padding(.leading, 3)
                .transition(.swap(.opacity))
            }
        }
        .padding(.leading, 9)
        .padding(.trailing, 15)
        .padding(.vertical, 8)
        .frame(minHeight: 38)
        .background(
            ZStack {
                shape.fill(Self.ink)
                // Faint brand glow from the left, where the icon sits.
                shape.fill(RadialGradient(colors: [Logo.glow.opacity(0.16), Logo.glow.opacity(0)],
                                          center: UnitPoint(x: 0, y: 0.5), startRadius: 0, endRadius: 90))
            }
        )
        .overlay(
            // Hairline rim, brighter along the top edge.
            shape.strokeBorder(
                LinearGradient(colors: [.white.opacity(0.2), .white.opacity(0.06)], startPoint: .top, endPoint: .bottom),
                lineWidth: 0.75)
        )
        .compositingGroup()
        .shadow(color: .black.opacity(0.28), radius: 14, y: 6)
        .shadow(color: .black.opacity(0.18), radius: 1.5, y: 0.5)
    }
}

private extension AnyTransition {
    /// Old content gets out of the way quickly, new content fades in once it has, so two
    /// messages never sit on top of each other mid-morph.
    static func swap(_ base: AnyTransition) -> AnyTransition {
        .asymmetric(insertion: base.animation(.easeOut(duration: 0.2).delay(0.09)),
                    removal: base.animation(.easeIn(duration: 0.08)))
    }
}

private struct HUDIcon: View {
    let kind: HUDMessage.Kind

    var body: some View {
        ZStack {
            switch kind {
            case .working:
                WorkingDots()
            case .info:
                tile(Logo.mint.opacity(0.16)) {
                    LogoGlyph()
                        .fill(LinearGradient(colors: [Logo.mint, Logo.emerald], startPoint: .top, endPoint: .bottom),
                              style: FillStyle(eoFill: true))
                        .frame(width: 13, height: 11.5)
                        .offset(y: 0.5)
                }
            case .success:
                tile(LinearGradient(colors: [Logo.mint, Color(red: 0x10 / 255, green: 0xB9 / 255, blue: 0x81 / 255)],
                                    startPoint: .top, endPoint: .bottom)) {
                    symbol("checkmark", weight: .heavy, color: Color(red: 0x06 / 255, green: 0x2E / 255, blue: 0x22 / 255))
                }
            case .unchanged:
                tile(Logo.mint.opacity(0.16)) {
                    symbol("checkmark", weight: .bold, color: Logo.mint)
                }
            case .warning:
                tile(Color(red: 1, green: 0.74, blue: 0.27).opacity(0.18)) {
                    symbol("exclamationmark", weight: .heavy, color: Color(red: 1, green: 0.78, blue: 0.36))
                }
            case .error:
                tile(Color(red: 1, green: 0.42, blue: 0.42).opacity(0.18)) {
                    symbol("xmark", weight: .heavy, color: Color(red: 1, green: 0.52, blue: 0.5))
                }
            }
        }
        .frame(width: 22, height: 22)
    }

    private func tile<S: ShapeStyle, Content: View>(_ fill: S, @ViewBuilder _ content: () -> Content) -> some View {
        Circle().fill(fill).overlay(content())
    }

    private func symbol(_ name: String, weight: Font.Weight, color: Color) -> some View {
        Image(systemName: name)
            .font(.system(size: 10, weight: weight))
            .foregroundStyle(color)
    }
}

/// "• • •" like the busy menu-bar glyph, with a wave running through the dots.
private struct WorkingDots: View {
    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 3) {
                ForEach(0..<3) { i in
                    let phase = max(0, sin((t * 2 * .pi / 1.1) - Double(i) * 0.9))
                    Circle()
                        .fill(Logo.mint)
                        .frame(width: 4.5, height: 4.5)
                        .opacity(0.35 + 0.65 * phase)
                        .offset(y: -2.5 * phase)
                }
            }
        }
    }
}

