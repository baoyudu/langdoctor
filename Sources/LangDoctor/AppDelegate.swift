import Cocoa

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var state: AppState!
    private var settings: SettingsWindowController!
    private let monitor = KeyMonitor()
    private let hud = HUD()
    private var statusItem: NSStatusItem!
    private var permissionTimer: Timer?

    private var busy = false
    private var lastOriginal: String?
    private var lastResult: String?

    private var config: Config { state.config }

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        let firstRun = !Config.fileExists
        var loadError: Error?
        let config: Config
        do {
            config = try Config.load()
        } catch {
            loadError = error
            config = Config()
        }

        state = AppState(config: config)
        state.onConfigChange = { [weak self] in self?.applyConfig() }
        settings = SettingsWindowController(state: state)

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        monitor.onTrigger = { [weak self] source in
            Task { @MainActor in await self?.run(source) }
        }
        monitor.isAllowed = { [weak self] in
            guard let self, self.state.enabled, !self.busy else { return false }
            guard let front = NSWorkspace.shared.frontmostApplication,
                  front.processIdentifier != ProcessInfo.processInfo.processIdentifier // not in our own settings
            else { return false }
            guard !self.config.excludedApps.contains(front.bundleIdentifier ?? "") else { return false }
            return TextBridge.focusLooksLikeTextInput()
        }
        TextBridge.configureTimeouts()

        applyConfig()
        startMonitorWhenTrusted()

        if let loadError {
            alert("配置文件读取失败",
                  "\(Config.fileURL.path)\n\n\(loadError.localizedDescription)\n\n本次使用默认配置，修改设置后会覆盖该文件。")
        }
        if firstRun || config.activeProvider?.resolvedAPIKey == nil {
            settings.show(page: .providers)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        state.saveNow()
    }

    /// Reopening the app from Finder/Spotlight while it's running shows the settings.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        settings.show()
        return true
    }

    private func applyConfig() {
        monitor.tripleSpaceEnabled = config.tripleSpace
        monitor.tripleSpaceWindow = config.tripleSpaceWindow
        monitor.hotkey = Hotkey.parse(config.hotkey)
        updateIcon()
    }

    /// The event tap needs Accessibility permission. Ask once, then poll until it's granted.
    private func startMonitorWhenTrusted() {
        let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        if AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary), monitor.start() {
            state.accessibilityGranted = true
            updateIcon()
            return
        }
        updateIcon()
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] timer in
            Task { @MainActor in
                guard let self else { return }
                let trusted = AXIsProcessTrusted()
                if self.state.accessibilityGranted != trusted { self.state.accessibilityGranted = trusted }
                guard trusted, self.monitor.start() else { return }
                timer.invalidate()
                self.permissionTimer = nil
                self.updateIcon()
                self.hud.show(HUDMessage(.info, "LangDoctor 已就绪", detail: self.readyHint), near: nil, duration: 2.4)
            }
        }
    }

    private var readyHint: String {
        if config.tripleSpace { return "在输入框连按三下空格试试" }
        if !config.hotkey.isEmpty { return "按 \(Hotkey.display(config.hotkey)) 处理当前输入框" }
        return "在设置中开启触发方式"
    }

    // MARK: - The main flow

    private func run(_ source: TriggerSource) async {
        guard !busy else { return }
        busy = true
        updateIcon()
        defer {
            busy = false
            updateIcon()
        }

        guard let app = NSWorkspace.shared.frontmostApplication else { return }
        let pid = app.processIdentifier
        TextBridge.enableAccessibility(for: pid)
        let element = TextBridge.focusedElement()
        let anchor = element.flatMap(TextBridge.frame(of:))
        if let element, TextBridge.isSecure(element) { return }

        guard let provider = config.activeProvider else {
            hud.show(HUDMessage(.warning, "还没有模型服务", detail: "请先在设置中添加"), near: anchor, duration: 3)
            return
        }

        await TextBridge.waitForModifierRelease()

        // 1. Read the field (Cmd+A, Cmd+C), then give the user their clipboard back.
        let clipboard = TextBridge.PasteboardSnapshot()
        let copied = await TextBridge.copyAll()
        clipboard.restore()
        guard let raw = copied else {
            hud.show(HUDMessage(.warning, "没有读到文本"), near: anchor)
            return
        }
        // Collapse the selection (caret goes to the end) so typing during the wait can't wipe the field.
        TextBridge.postKey(TextBridge.Key.rightArrow)

        // Spaces typed by the trigger itself end up at the end of the text.
        let trailingSpaces = raw.reversed().prefix { $0 == " " || $0 == "\u{3000}" }.count
        let text = String(raw.dropLast(trailingSpaces))
        let triggerSpaces = source == .tripleSpace ? min(trailingSpaces, 2) : 0

        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            TextBridge.deleteBackward(count: triggerSpaces)
            return
        }
        guard text.count <= config.maxChars else {
            hud.show(HUDMessage(.warning, "文本太长，已跳过", detail: "\(text.count) / \(config.maxChars) 字"),
                     near: anchor, duration: 2.5)
            return
        }

        let valueBefore = element.flatMap(TextBridge.value(of:))
        let translating = text.unicodeScalars.contains { $0.properties.isIdeographic }
        hud.show(HUDMessage(.working, translating ? "正在翻译" : "正在润色", detail: provider.name),
                 near: anchor, duration: nil)

        // 2. Ask the model.
        let result: String
        do {
            result = try await LLMClient(provider: provider, extraInstructions: config.extraInstructions)
                .rewrite(text)
        } catch {
            hud.show(HUDMessage(.error, "处理失败", detail: error.localizedDescription), near: anchor, duration: 4.5)
            if stillFocused(pid: pid, element: element, valueBefore: valueBefore) {
                TextBridge.deleteBackward(count: triggerSpaces)
            }
            return
        }
        lastOriginal = text
        lastResult = result

        // 3. Only write back if the user is still in the same, unchanged field.
        guard stillFocused(pid: pid, element: element, valueBefore: valueBefore) else {
            hud.show(HUDMessage(.warning, "输入框已变化", detail: "结果未写入，可在菜单栏复制"), near: nil, duration: 3.2)
            return
        }
        if result == text {
            TextBridge.deleteBackward(count: triggerSpaces)
            hud.show(HUDMessage(.unchanged, "无需修改", detail: "原文已经很好"), near: anchor)
            return
        }

        await TextBridge.waitForModifierRelease()
        let clipboardBeforePaste = TextBridge.PasteboardSnapshot()
        await TextBridge.replaceAll(with: result)
        clipboardBeforePaste.restore()
        hud.show(HUDMessage(.success, translating ? "已翻译" : "已润色", shortcut: ("⌘Z", "撤销")), near: anchor, duration: 2.2)
    }

    private func stillFocused(pid: pid_t, element: AXUIElement?, valueBefore: String?) -> Bool {
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return false }
        guard let element else { return true } // No AX info for this app; nothing more to check.
        if let current = TextBridge.focusedElement(), !CFEqual(current, element) { return false }
        if let valueBefore, let now = TextBridge.value(of: element), now != valueBefore { return false }
        return true
    }

    // MARK: - Menu bar

    private func updateIcon() {
        guard let button = statusItem?.button else { return }
        if monitor.isRunning {
            // "• • ✦" when idle, "• • •" while a request is running.
            button.image = Logo.menuBarImage(busy: busy)
        } else {
            let image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: "LangDoctor")
            image?.isTemplate = true
            button.image = image
        }
        button.appearsDisabled = !state.enabled
    }

    /// Rebuilt each time the menu opens so it always reflects the current state.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        if !monitor.isRunning {
            menu.addItem(disabled("需要“辅助功能”权限"))
            menu.addItem(item("打开辅助功能设置…", #selector(openAccessibilitySettings)))
            menu.addItem(.separator())
        }

        let toggle = item("启用", #selector(toggleEnabled))
        toggle.state = state.enabled ? .on : .off
        menu.addItem(toggle)

        // Quick provider switching.
        menu.addItem(.separator())
        menu.addItem(disabled("模型服务"))
        let activeID = config.activeProvider?.id
        for provider in config.providers {
            let title = provider.model.isEmpty ? provider.name : "\(provider.name)  ·  \(provider.model)"
            let entry = item(title, #selector(selectProvider(_:)))
            entry.representedObject = provider.id
            entry.state = provider.id == activeID ? .on : .off
            menu.addItem(entry)
        }

        if let lastOriginal, let lastResult {
            menu.addItem(.separator())
            menu.addItem(disabled("上一次"))
            menu.addItem(item("复制原文：" + preview(lastOriginal), #selector(copyLastOriginal)))
            menu.addItem(item("复制结果：" + preview(lastResult), #selector(copyLastResult)))
        }

        menu.addItem(.separator())
        menu.addItem(item("设置…", #selector(openSettings), key: ","))
        menu.addItem(item("退出 LangDoctor", #selector(quit), key: "q"))
    }

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    private func disabled(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private func preview(_ s: String) -> String {
        let oneLine = s.replacingOccurrences(of: "\n", with: " ")
        return oneLine.count > 40 ? String(oneLine.prefix(40)) + "…" : oneLine
    }

    // MARK: - Actions

    @objc private func toggleEnabled() {
        state.enabled.toggle()
    }

    @objc private func selectProvider(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        state.activate(id)
        if let provider = config.activeProvider {
            hud.show(HUDMessage(.info, "已切换到 \(provider.name)", detail: provider.model.isEmpty ? nil : provider.model),
                     near: nil)
        }
    }

    @objc private func copyLastOriginal() { copyToClipboard(lastOriginal) }
    @objc private func copyLastResult() { copyToClipboard(lastResult) }

    private func copyToClipboard(_ s: String?) {
        guard let s else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s, forType: .string)
    }

    @objc private func openSettings() { settings.show() }

    @objc private func openAccessibilitySettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        NSWorkspace.shared.open(url)
    }

    @objc private func quit() { NSApp.terminate(nil) }

    private func alert(_ title: String, _ message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}
