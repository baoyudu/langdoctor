import Cocoa

/// Small floating status bubble that never takes focus from the app you're typing in.
final class HUD {
    private let panel: NSPanel
    private let label: NSTextField
    private var hideWork: DispatchWorkItem?
    private var generation = 0

    init() {
        panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 34),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        let background = NSVisualEffectView()
        background.material = .hudWindow
        background.state = .active
        background.blendingMode = .behindWindow
        background.wantsLayer = true
        background.layer?.cornerRadius = 9
        background.layer?.masksToBounds = true

        label = NSTextField(labelWithString: "")
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.textColor = .labelColor
        label.lineBreakMode = .byTruncatingTail
        label.maximumNumberOfLines = 1
        label.translatesAutoresizingMaskIntoConstraints = false

        background.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 14),
            label.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -14),
            label.centerYAnchor.constraint(equalTo: background.centerYAnchor),
        ])
        panel.contentView = background
    }

    /// Shows `text` next to `anchor` (a field's screen frame) or near the bottom of the screen.
    /// `duration` nil keeps it visible until the next call.
    func show(_ text: String, near anchor: NSRect?, duration: TimeInterval? = 1.6) {
        hideWork?.cancel()
        generation += 1
        label.stringValue = text
        let width = min(max(label.intrinsicContentSize.width + 28, 120), 520)
        let size = NSSize(width: width, height: 34)

        let screen = anchor.flatMap { a in NSScreen.screens.first { $0.frame.intersects(a) } }
            ?? NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }
            ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        var origin: NSPoint
        if let a = anchor {
            // Prefer just below the field; go above it if there's no room.
            origin = NSPoint(x: a.minX, y: a.minY - size.height - 6)
            if origin.y < visible.minY { origin.y = a.maxY + 6 }
        } else {
            origin = NSPoint(x: visible.midX - size.width / 2, y: visible.minY + 80)
        }
        origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - size.width - 8)
        origin.y = min(max(origin.y, visible.minY + 8), visible.maxY - size.height - 8)

        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        // Going through the animator cancels a fade-out that may still be running.
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0
            panel.animator().alphaValue = 1
        }
        panel.orderFrontRegardless()

        if let duration {
            let work = DispatchWorkItem { [weak self] in self?.hide() }
            hideWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
        }
    }

    func hide() {
        hideWork?.cancel()
        let current = generation
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.2
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            // Skip if show() was called again while fading out.
            guard let self, self.generation == current else { return }
            self.panel.orderOut(nil)
        })
    }
}
