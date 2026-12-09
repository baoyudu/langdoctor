import SwiftUI

extension SettingsPage {
    var title: String {
        switch self {
        case .general: return "通用"
        case .providers: return "模型服务"
        case .writing: return "写作偏好"
        case .about: return "权限与关于"
        }
    }

    var symbol: String {
        switch self {
        case .general: return "gearshape.fill"
        case .providers: return "cpu.fill"
        case .writing: return "text.quote"
        case .about: return "lock.shield.fill"
        }
    }

    var color: Color {
        switch self {
        case .general: return .gray
        case .providers: return .brand
        case .writing: return .orange
        case .about: return .blue
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        HStack(spacing: 0) {
            Sidebar()
                .frame(width: 214)
            Divider()
            VStack(spacing: 0) {
                // Sits in the (transparent) title bar, like System Settings.
                Text(state.settingsPage.title)
                    .font(.system(size: 15, weight: .semibold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 30)
                    .frame(height: 52)
                Group {
                    switch state.settingsPage {
                    case .general: GeneralPage()
                    case .providers: ProvidersPage()
                    case .writing: WritingPage()
                    case .about: AboutPage()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .ignoresSafeArea()
        .tint(.brand)
        .frame(minWidth: 760, minHeight: 540)
    }
}

// MARK: - Sidebar

private struct Sidebar: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Color.clear.frame(height: 52) // room for the traffic lights
            ForEach(SettingsPage.allCases) { page in
                SidebarRow(page: page, selected: state.settingsPage == page) {
                    state.settingsPage = page
                }
            }
            Spacer()
            StatusFooter()
        }
        .padding(.horizontal, 10)
        .background(SidebarMaterial())
    }
}

private struct SidebarRow: View {
    let page: SettingsPage
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                SymbolTile(symbol: page.symbol, color: page.color, size: 22)
                Text(page.title)
                    .font(.system(size: 13, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Color.white : Color.primary)
                Spacer()
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(selected ? AnyShapeStyle(Color.brand.gradient)
                                   : AnyShapeStyle(Color.primary.opacity(hovering ? 0.06 : 0)))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

/// Translucent sidebar background.
private struct SidebarMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

private struct StatusFooter: View {
    @EnvironmentObject var state: AppState

    private var status: (String, Color) {
        if !state.accessibilityGranted { return ("需要辅助功能权限", .orange) }
        if !state.enabled { return ("已暂停", .secondary) }
        return ("运行中", .green)
    }

    var body: some View {
        HStack(spacing: 10) {
            AppMark(size: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text("LangDoctor").font(.system(size: 12, weight: .semibold))
                HStack(spacing: 5) {
                    Circle().fill(status.1).frame(width: 6, height: 6)
                    Text(status.0).font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 14)
    }
}

// MARK: - General

private struct GeneralPage: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    AppMark(size: 48)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("LangDoctor").font(.title3.weight(.semibold))
                        Text("在任意输入框连按三下空格：中文翻译成地道英文，英文自动修正语法和用词。")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, 6)
            }

            Section {
                Toggle("启用 LangDoctor", isOn: $state.enabled)
                Toggle("开机自动启动", isOn: Binding(
                    get: { state.launchAtLogin },
                    set: { state.setLaunchAtLogin($0) }
                ))
            }

            Section {
                Toggle("连按三下空格", isOn: $state.config.tripleSpace)
                if state.config.tripleSpace {
                    LabeledContent("连按间隔") {
                        HStack(spacing: 10) {
                            Slider(value: $state.config.tripleSpaceWindow, in: 0.3...0.9, step: 0.05)
                                .frame(width: 180)
                            Text(String(format: "%.2f 秒", state.config.tripleSpaceWindow))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .frame(width: 52, alignment: .trailing)
                        }
                    }
                }
                LabeledContent("快捷键") {
                    HotkeyRecorder(hotkey: $state.config.hotkey)
                }
            } header: {
                Text("触发方式")
            } footer: {
                Text("三下空格要在设定的间隔内按完。快捷键可选，按下后同样会处理当前输入框。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Providers

private struct EditingProvider: Identifiable {
    var provider: Provider
    var isNew: Bool
    var id: UUID { provider.id }
}

private struct ProvidersPage: View {
    @EnvironmentObject var state: AppState
    @State private var editing: EditingProvider?

    var body: some View {
        Form {
            Section {
                Picker("当前服务", selection: Binding(
                    get: { state.activeProvider?.id },
                    set: { if let id = $0 { state.activate(id) } }
                )) {
                    ForEach(state.config.providers) { provider in
                        Text(provider.name).tag(Optional(provider.id))
                    }
                }
                if let active = state.activeProvider {
                    LabeledContent("模型") {
                        Text(active.model.isEmpty ? "未选择" : active.model)
                            .font(.system(.body, design: .monospaced))
                            .foregroundStyle(active.model.isEmpty ? .orange : .secondary)
                            .textSelection(.enabled)
                    }
                }
            } header: {
                Text("正在使用")
            }

            Section {
                ForEach(state.config.providers) { provider in
                    ProviderRow(provider: provider, isActive: provider.id == state.activeProvider?.id)
                        .contentShape(Rectangle())
                        .onTapGesture { editing = EditingProvider(provider: provider, isNew: false) }
                        .contextMenu {
                            Button("设为当前服务") { state.activate(provider.id) }
                            Button("编辑…") { editing = EditingProvider(provider: provider, isNew: false) }
                            Button("复制") { duplicate(provider) }
                            Divider()
                            Button("删除", role: .destructive) { delete(provider) }
                                .disabled(state.config.providers.count <= 1)
                        }
                }
            } header: {
                HStack {
                    Text("服务列表")
                    Spacer()
                    Menu {
                        ForEach(ProviderPreset.all) { preset in
                            Button {
                                editing = EditingProvider(provider: preset.makeProvider(), isNew: true)
                            } label: {
                                Label(preset.name, systemImage: preset.symbol)
                            }
                        }
                    } label: {
                        Label("添加服务", systemImage: "plus")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
            } footer: {
                Text("支持 Anthropic Messages 和 OpenAI Chat Completions 两种接口格式。OpenAI 兼容格式可接入 OpenAI、DeepSeek、OpenRouter、Ollama、LM Studio 等。点击条目进行编辑。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .sheet(item: $editing) { item in
            ProviderEditor(
                draft: item.provider,
                isNew: item.isNew,
                canDelete: state.config.providers.count > 1,
                extraInstructions: state.config.extraInstructions,
                onSave: { save($0, isNew: item.isNew) },
                onDelete: { delete(item.provider) }
            )
        }
    }

    private func save(_ provider: Provider, isNew: Bool) {
        if let index = state.config.providers.firstIndex(where: { $0.id == provider.id }) {
            state.config.providers[index] = provider
        } else {
            state.config.providers.append(provider)
        }
        // A newly added service is probably the one the user wants to use.
        if isNew { state.activate(provider.id) }
    }

    private func duplicate(_ provider: Provider) {
        var copy = provider
        copy.id = UUID()
        copy.name += " 副本"
        state.config.providers.append(copy)
    }

    private func delete(_ provider: Provider) {
        guard state.config.providers.count > 1 else { return }
        state.config.providers.removeAll { $0.id == provider.id }
        if state.config.activeProviderID == provider.id {
            state.config.activeProviderID = state.config.providers.first?.id
        }
    }
}

private struct ProviderRow: View {
    let provider: Provider
    let isActive: Bool

    var body: some View {
        HStack(spacing: 12) {
            ProviderBadge(name: provider.name, size: 30)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(provider.name).fontWeight(.medium)
                    if isActive { Pill(text: "使用中", color: .brand) }
                }
                HStack(spacing: 6) {
                    Pill(text: provider.format.displayName)
                    Text(provider.model.isEmpty ? "未选择模型" : provider.model)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(provider.model.isEmpty ? .orange : .secondary)
                        .lineLimit(1)
                }
            }
            Spacer()
            if provider.resolvedAPIKey == nil && provider.format == .anthropic {
                Image(systemName: "key.slash")
                    .foregroundStyle(.orange)
                    .help("未设置 API Key")
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 3)
    }
}

// MARK: - Writing

private struct WritingPage: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        Form {
            Section {
                ZStack(alignment: .topLeading) {
                    if state.config.extraInstructions.isEmpty {
                        Text("例如：Use American spelling. 语气保持简洁随意。")
                            .foregroundStyle(.tertiary)
                            .padding(.top, 1)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                    TextEditor(text: $state.config.extraInstructions)
                        .font(.body)
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 84)
                }
            } header: {
                Text("额外要求")
            } footer: {
                Text("会附加在内置提示词之后，可以指定拼写习惯、语气、专有名词的写法等。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                LabeledContent("最多处理字数") {
                    HStack(spacing: 8) {
                        TextField("", value: $state.config.maxChars, format: .number)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 72)
                            .labelsHidden()
                        Stepper("", value: $state.config.maxChars, in: 200...50_000, step: 500)
                            .labelsHidden()
                    }
                }
            } header: {
                Text("安全")
            } footer: {
                Text("超过这个长度会跳过，避免在文档编辑器里误把整篇文档替换掉。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                // Defaults include apps that may not be installed; only list the ones that are.
                ForEach(state.config.excludedApps.filter {
                    NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil
                }, id: \.self) { bundleID in
                    AppRow(bundleID: bundleID) {
                        state.config.excludedApps.removeAll { $0 == bundleID }
                    }
                }
            } header: {
                HStack {
                    Text("不触发的应用")
                    Spacer()
                    Button {
                        if let id = AppPicker.pickBundleID(), !state.config.excludedApps.contains(id) {
                            state.config.excludedApps.append(id)
                        }
                    } label: {
                        Label("添加应用", systemImage: "plus").font(.system(size: 12, weight: .medium))
                    }
                    .buttonStyle(.borderless)
                }
            } footer: {
                Text("终端和代码编辑器里经常连续输入空格，默认不触发。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Permissions & About

private struct AboutPage: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    SymbolTile(symbol: "accessibility", color: .blue, size: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("辅助功能")
                        Text("用于监听三连空格和读写输入框")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if state.accessibilityGranted {
                        Label("已授权", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                            .font(.callout.weight(.medium))
                    } else {
                        Button("打开系统设置") {
                            NSWorkspace.shared.open(URL(string:
                                "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
            } header: {
                Text("权限")
            } footer: {
                if !state.accessibilityGranted {
                    Text("授权后几秒内自动生效。如果重新构建过应用，需要先在列表中删除旧的 LangDoctor 再重新添加。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                LabeledContent("配置文件") {
                    Button("在访达中显示") {
                        state.saveNow()
                        NSWorkspace.shared.activateFileViewerSelecting([Config.fileURL])
                    }
                    .buttonStyle(.borderless)
                }
                if let error = state.saveError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .font(.caption)
                }
            } header: {
                Text("数据")
            } footer: {
                Text("API Key 只保存在本机配置文件中（仅当前用户可读），只会发送给你配置的服务地址。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                LabeledContent("版本",
                               value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev")
            }
        }
        .formStyle(.grouped)
    }
}
