import ApplicationServices
import Cocoa

/// Reads and replaces the contents of the focused text field in another app.
///
/// Reading and writing both go through Cmd+A / Cmd+C / Cmd+V, so the text we read is exactly
/// what we later replace, it works in Electron/web apps, and the replacement can be undone with
/// Cmd+Z. Accessibility is used only to detect password fields, to locate the field on screen,
/// and to check that the field didn't change while the model was running.
enum TextBridge {
    enum Key {
        static let a: CGKeyCode = 0
        static let c: CGKeyCode = 8
        static let v: CGKeyCode = 9
        static let delete: CGKeyCode = 51
        static let rightArrow: CGKeyCode = 124
    }

    // MARK: - Accessibility

    private static var axEnabledPIDs = Set<pid_t>()

    /// Electron apps only build their accessibility tree when asked to.
    static func enableAccessibility(for pid: pid_t) {
        guard !axEnabledPIDs.contains(pid) else { return }
        axEnabledPIDs.insert(pid)
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
    }

    /// Keep AX calls short: they're made from the event-tap callback, which macOS disables if it stalls.
    /// Setting it on the system-wide element applies globally.
    static func configureTimeouts() {
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.25)
    }

    private static let textRoles: Set<String> = ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"]

    /// False when the focused element is clearly not an editable text input (e.g. a Finder file list,
    /// a password field). Unknown cases (no AX info) return true so non-accessible apps still work.
    static func focusLooksLikeTextInput() -> Bool {
        if let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier {
            enableAccessibility(for: pid)
        }
        guard let element = focusedElement() else { return true }
        if isSecure(element) { return false }
        if let role = attribute(element, kAXRoleAttribute) as? String, textRoles.contains(role) { return true }
        // Web/Electron editors (contenteditable) don't use the text roles but do expose a text selection.
        var names: CFArray?
        guard AXUIElementCopyAttributeNames(element, &names) == .success,
              let list = names as? [String]
        else { return true }
        return list.contains(kAXSelectedTextRangeAttribute as String)
    }

    static func focusedElement() -> AXUIElement? {
        let system = AXUIElementCreateSystemWide()
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID()
        else { return nil }
        return (value as! AXUIElement)
    }

    private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }

    static func isSecure(_ element: AXUIElement) -> Bool {
        let role = attribute(element, kAXRoleAttribute) as? String
        let subrole = attribute(element, kAXSubroleAttribute) as? String
        return role == "AXSecureTextField" || subrole == (kAXSecureTextFieldSubrole as String)
    }

    static func value(of element: AXUIElement) -> String? {
        attribute(element, kAXValueAttribute) as? String
    }

    /// Element frame in Cocoa screen coordinates (origin bottom-left).
    static func frame(of element: AXUIElement) -> NSRect? {
        guard let posRef = attribute(element, kAXPositionAttribute),
              let sizeRef = attribute(element, kAXSizeAttribute),
              CFGetTypeID(posRef) == AXValueGetTypeID(),
              CFGetTypeID(sizeRef) == AXValueGetTypeID()
        else { return nil }
        var pos = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(posRef as! AXValue, .cgPoint, &pos),
              AXValueGetValue(sizeRef as! AXValue, .cgSize, &size),
              size.width > 0, size.height > 0
        else { return nil }
        // AX uses top-left origin relative to the primary screen.
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        return NSRect(x: pos.x, y: primaryHeight - pos.y - size.height, width: size.width, height: size.height)
    }

    // MARK: - Keyboard

    static func postKey(_ code: CGKeyCode, flags: CGEventFlags = []) {
        let source = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { continue }
            event.flags = flags
            event.setIntegerValueField(.eventSourceUserData, value: KeyMonitor.syntheticMarker)
            event.post(tap: .cghidEventTap)
        }
    }

    /// Waits (up to ~1s) until the user lets go of modifier keys, so they don't mix with our Cmd+A/C/V.
    static func waitForModifierRelease() async {
        for _ in 0..<50 {
            let flags = CGEventSource.flagsState(.combinedSessionState).intersection(Hotkey.relevantModifiers)
            if flags.isEmpty { return }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    // MARK: - Clipboard

    /// Copy of everything on the pasteboard, so we can put the user's clipboard back afterwards.
    struct PasteboardSnapshot {
        private let items: [[(NSPasteboard.PasteboardType, Data)]]

        init(_ pasteboard: NSPasteboard = .general) {
            items = (pasteboard.pasteboardItems ?? []).map { item in
                item.types.compactMap { type in item.data(forType: type).map { (type, $0) } }
            }
        }

        func restore(_ pasteboard: NSPasteboard = .general) {
            pasteboard.clearContents()
            guard !items.isEmpty else { return }
            let restored = items.map { entries -> NSPasteboardItem in
                let item = NSPasteboardItem()
                for (type, data) in entries { item.setData(data, forType: type) }
                return item
            }
            pasteboard.writeObjects(restored)
        }
    }

    /// Selects all text in the focused field and copies it. Returns nil if nothing was copied.
    static func copyAll() async -> String? {
        let pasteboard = NSPasteboard.general
        let before = pasteboard.changeCount
        postKey(Key.a, flags: .maskCommand)
        try? await Task.sleep(nanoseconds: 50_000_000)
        postKey(Key.c, flags: .maskCommand)
        for _ in 0..<30 {
            try? await Task.sleep(nanoseconds: 20_000_000)
            if pasteboard.changeCount != before {
                return pasteboard.string(forType: .string)
            }
        }
        return nil
    }

    /// Replaces the whole field with `text` via select-all + paste.
    static func replaceAll(with text: String) async {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        // Ask clipboard managers not to record this temporary entry (nspasteboard.org convention).
        item.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
        item.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.AutoGeneratedType"))
        pasteboard.writeObjects([item])

        postKey(Key.a, flags: .maskCommand)
        try? await Task.sleep(nanoseconds: 50_000_000)
        postKey(Key.v, flags: .maskCommand)
        // Some apps (notably Electron) read the pasteboard asynchronously.
        try? await Task.sleep(nanoseconds: 400_000_000)
    }

    static func deleteBackward(count: Int) {
        for _ in 0..<count { postKey(Key.delete) }
    }
}
