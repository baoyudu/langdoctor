import Cocoa
import ServiceManagement

enum SettingsPage: String, CaseIterable, Identifiable {
    case general, providers, writing, about
    var id: String { rawValue }
}

/// Shared, observable app state. The settings window edits it; AppDelegate reacts to changes.
@MainActor
final class AppState: ObservableObject {
    @Published var config: Config {
        didSet {
            guard config != oldValue else { return }
            scheduleSave()
            onConfigChange?()
        }
    }
    @Published var enabled = true {
        didSet { onConfigChange?() }
    }
    @Published var accessibilityGranted = AXIsProcessTrusted()
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled
    @Published var settingsPage: SettingsPage = .general
    @Published var saveError: String?

    var onConfigChange: (() -> Void)?
    private var saveWork: DispatchWorkItem?

    init(config: Config) {
        self.config = config
    }

    var activeProvider: Provider? { config.activeProvider }

    func activate(_ id: UUID) {
        config.activeProviderID = id
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            saveError = "设置开机启动失败：\(error.localizedDescription)"
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    // MARK: - Saving (debounced, since text fields update on every keystroke)

    private func scheduleSave() {
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.saveNow() }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    func saveNow() {
        saveWork?.cancel()
        saveWork = nil
        do {
            try config.save()
            saveError = nil
        } catch {
            saveError = "保存配置失败：\(error.localizedDescription)"
        }
    }
}
