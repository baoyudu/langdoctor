import Cocoa

struct Hotkey: Equatable {
    let keyCode: Int64
    let modifiers: CGEventFlags

    static let relevantModifiers: CGEventFlags = [.maskCommand, .maskControl, .maskAlternate, .maskShift]

    /// Parses strings like "ctrl+opt+space" or "cmd+shift+e". Returns nil for empty/invalid input.
    static func parse(_ string: String) -> Hotkey? {
        let parts = string.lowercased().split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }
        guard let keyName = parts.last, !keyName.isEmpty else { return nil }
        var mods: CGEventFlags = []
        for part in parts.dropLast() {
            switch part {
            case "cmd", "command", "⌘": mods.insert(.maskCommand)
            case "ctrl", "control", "⌃": mods.insert(.maskControl)
            case "opt", "option", "alt", "⌥": mods.insert(.maskAlternate)
            case "shift", "⇧": mods.insert(.maskShift)
            default: return nil
            }
        }
        guard !mods.isEmpty, let code = keyCodes[keyName] else { return nil }
        return Hotkey(keyCode: code, modifiers: mods)
    }

    /// Config-string name for a key code ("e", "space", "f5"…), used by the hotkey recorder.
    static func name(forKeyCode code: Int64) -> String? { canonicalNames[code] }

    private static let canonicalNames: [Int64: String] = {
        var names: [Int64: String] = [:]
        for (name, code) in keyCodes where name != "enter" { names[code] = name }
        return names
    }()

    /// Human-readable form, e.g. "ctrl+opt+space" → "⌃⌥ Space".
    static func display(_ string: String) -> String {
        let parts = string.lowercased().split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }
        guard let key = parts.last else { return string }
        let mods = Set(parts.dropLast())
        var symbols = ""
        if mods.contains("ctrl") || mods.contains("control") { symbols += "⌃" }
        if mods.contains("opt") || mods.contains("option") || mods.contains("alt") { symbols += "⌥" }
        if mods.contains("shift") { symbols += "⇧" }
        if mods.contains("cmd") || mods.contains("command") { symbols += "⌘" }
        let keyName: String
        switch key {
        case "space": keyName = "Space"
        case "return", "enter": keyName = "↩"
        case "tab": keyName = "⇥"
        default: keyName = key.uppercased()
        }
        return symbols + " " + keyName
    }

    /// ANSI virtual key codes.
    static let keyCodes: [String: Int64] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9,
        "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17,
        "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25, "7": 26,
        "-": 27, "8": 28, "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35,
        "return": 36, "enter": 36, "l": 37, "j": 38, "'": 39, "k": 40, ";": 41, "\\": 42,
        ",": 43, "/": 44, "n": 45, "m": 46, ".": 47, "tab": 48, "space": 49, "`": 50,
        "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97, "f7": 98, "f8": 100,
        "f9": 101, "f10": 109, "f11": 103, "f12": 111,
    ]
}

enum TriggerSource {
    case tripleSpace
    case hotkey
}

/// Watches global key presses through a CGEventTap and fires on triple-space or the hotkey.
/// The event that completes a trigger is swallowed so it never reaches the target app.
final class KeyMonitor {
    /// Marks key events we synthesize ourselves (Cmd+A/C/V…) so the tap ignores them.
    static let syntheticMarker: Int64 = 0x4C44_4F43

    var onTrigger: ((TriggerSource) -> Void)?
    /// Returns false when the frontmost app is excluded or the tool is disabled.
    var isAllowed: () -> Bool = { true }

    var tripleSpaceEnabled = true
    var tripleSpaceWindow: TimeInterval = 0.5
    var hotkey: Hotkey?

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var spaceTimes: [TimeInterval] = []

    var isRunning: Bool { tap != nil }

    /// Requires Accessibility permission; returns false if the tap can't be created.
    func start() -> Bool {
        guard tap == nil else { return true }
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let monitor = Unmanaged<KeyMonitor>.fromOpaque(refcon).takeUnretainedValue()
            return monitor.handle(type: type, event: event)
        }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        self.source = source
        return true
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)

        // macOS disables taps that are slow or when the user does certain things; turn it back on.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return pass
        }
        guard type == .keyDown else { return pass }
        if event.getIntegerValueField(.eventSourceUserData) == Self.syntheticMarker { return pass }

        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        let mods = event.flags.intersection(Hotkey.relevantModifiers)
        let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0

        if let hotkey, keyCode == hotkey.keyCode, mods == hotkey.modifiers {
            spaceTimes.removeAll()
            guard !isRepeat, isAllowed() else { return pass }
            fire(.hotkey)
            return nil
        }

        guard tripleSpaceEnabled, keyCode == 49, mods.isEmpty, !isRepeat else {
            spaceTimes.removeAll()
            return pass
        }

        let now = ProcessInfo.processInfo.systemUptime
        spaceTimes.append(now)
        if spaceTimes.count > 3 { spaceTimes.removeFirst(spaceTimes.count - 3) }
        if spaceTimes.count == 3, now - spaceTimes[0] <= tripleSpaceWindow {
            spaceTimes.removeAll()
            guard isAllowed() else { return pass }
            fire(.tripleSpace)
            return nil
        }
        return pass
    }

    private func fire(_ source: TriggerSource) {
        // Leave the tap callback immediately; do the work on the next main-loop turn.
        DispatchQueue.main.async { [weak self] in self?.onTrigger?(source) }
    }
}
