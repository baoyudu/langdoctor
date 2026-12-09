import SwiftUI

/// Sheet for adding or editing one model service. Edits a draft; nothing changes until "保存".
struct ProviderEditor: View {
    @State var draft: Provider
    let isNew: Bool
    let canDelete: Bool
    let extraInstructions: String
    var onSave: (Provider) -> Void
    var onDelete: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var showKey = false
    @State private var models: [String] = []
    @State private var loadingModels = false
    @State private var modelMessage: String?
    @State private var test: TestState = .idle
    @State private var confirmDelete = false

    private enum TestState {
        case idle
        case running
        case success(String, Int)
        case failure(String)
    }

    private static let sample = "这个功能我明天再仔细看一下，有问题随时找我。"

    private var isValid: Bool {
        !draft.name.trimmingCharacters(in: .whitespaces).isEmpty
            && LLMClient.url(for: draft, .generate) != nil
            && !draft.model.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Form {
                basics
                connection
                model
                testSection
            }
            .formStyle(.grouped)
            Divider()
            footer
        }
        .frame(width: 560, height: 640)
        .tint(.brand)
    }

    // MARK: - Sections

    private var header: some View {
        HStack(spacing: 12) {
            ProviderBadge(name: draft.name, size: 38)
            VStack(alignment: .leading, spacing: 2) {
                Text(isNew ? "添加服务" : draft.name)
                    .font(.headline)
                Text(isNew ? "填写接口地址、密钥和模型" : "\(draft.format.displayName) 接口")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 22)
        .padding(.top, 20)
        .padding(.bottom, 6)
    }

    private var basics: some View {
        Section {
            TextField("名称", text: $draft.name, prompt: Text("例如 DeepSeek"))
            Picker("接口格式", selection: $draft.format) {
                ForEach(APIFormat.allCases) { format in
                    Text(format.displayName).tag(format)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    private var connection: some View {
        Section {
            LabeledContent("Base URL") {
                TextField("Base URL", text: $draft.baseURL, prompt: Text(draft.format.placeholderURL))
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                    .font(.system(.body, design: .monospaced))
                    .autocorrectionDisabled()
            }
            LabeledContent("API Key") {
                HStack(spacing: 6) {
                    Group {
                        if showKey {
                            TextField("API Key", text: $draft.apiKey, prompt: Text(keyPrompt))
                        } else {
                            SecureField("API Key", text: $draft.apiKey, prompt: Text(keyPrompt))
                        }
                    }
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                    .font(.system(.body, design: .monospaced))
                    Button {
                        showKey.toggle()
                    } label: {
                        Image(systemName: showKey ? "eye.slash" : "eye")
                            .foregroundStyle(.secondary)
                            .frame(width: 18)
                    }
                    .buttonStyle(.borderless)
                    .help(showKey ? "隐藏" : "显示")
                }
            }
        } header: {
            Text("连接")
        } footer: {
            VStack(alignment: .leading, spacing: 3) {
                if let url = LLMClient.url(for: draft, .generate) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("请求地址").foregroundStyle(.secondary)
                        Text(url.absoluteString)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
                Text(draft.format == .anthropic
                     ? "按 Anthropic Messages 格式发送（POST /v1/messages）。"
                     : "按 OpenAI Chat Completions 格式发送。Base URL 一般以 /v1 结尾，本地模型可以不填 Key。")
                    .foregroundStyle(.tertiary)
            }
            .font(.caption)
        }
    }

    private var keyPrompt: String {
        draft.format == .anthropic ? "sk-ant-…" : "sk-…（本地服务可留空）"
    }

    private var model: some View {
        Section {
            LabeledContent("模型") {
              HStack(spacing: 6) {
                TextField("模型", text: $draft.model, prompt: Text("输入或从列表选择"))
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                    .font(.system(.body, design: .monospaced))
                    .autocorrectionDisabled()
                Menu {
                    ForEach(models, id: \.self) { id in
                        Button(id) { draft.model = id }
                    }
                } label: {
                    Image(systemName: "chevron.up.chevron.down")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .disabled(models.isEmpty)
                .help(models.isEmpty ? "先获取模型列表" : "选择模型")

                Button(action: fetchModels) {
                    if loadingModels {
                        ProgressView().controlSize(.small).frame(width: 16, height: 16)
                    } else {
                        Image(systemName: "arrow.triangle.2.circlepath").frame(width: 16, height: 16)
                    }
                }
                .buttonStyle(.borderless)
                .disabled(loadingModels)
                .help("从服务获取模型列表")
              }
            }
            if draft.format == .anthropic {
                Picker("思考强度", selection: $draft.effort) {
                    Text("不设置").tag("")
                    Text("低 · low").tag("low")
                    Text("中 · medium").tag("medium")
                    Text("高 · high").tag("high")
                }
            }
        } header: {
            Text("模型")
        } footer: {
            Group {
                if let modelMessage {
                    Text(modelMessage)
                } else if draft.format == .anthropic {
                    Text("思考强度越低越快。Claude 官方接口推荐 low；其他兼容服务如果报错，请设为“不设置”。")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private var testSection: some View {
        Section {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("测试连接")
                    Text("发送：\(Self.sample)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Button(action: runTest) {
                    if case .running = test {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("测试")
                    }
                }
                .disabled(!isValid || isTesting)
            }
            switch test {
            case .idle, .running:
                EmptyView()
            case let .success(text, ms):
                VStack(alignment: .leading, spacing: 6) {
                    Label("连接成功 · \(ms) ms", systemImage: "checkmark.circle.fill")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.green)
                    Text(text)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.primary.opacity(0.05)))
                }
            case let .failure(message):
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
            }
        }
    }

    private var footer: some View {
        HStack {
            if !isNew {
                Button("删除服务", role: .destructive) { confirmDelete = true }
                    .disabled(!canDelete)
                    .confirmationDialog("删除“\(draft.name)”？", isPresented: $confirmDelete) {
                        Button("删除", role: .destructive) {
                            onDelete()
                            dismiss()
                        }
                    }
            }
            Spacer()
            Button("取消") { dismiss() }
                .keyboardShortcut(.cancelAction)
            Button(isNew ? "添加" : "保存") {
                draft.name = draft.name.trimmingCharacters(in: .whitespaces)
                draft.baseURL = draft.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
                draft.apiKey = draft.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
                draft.model = draft.model.trimmingCharacters(in: .whitespaces)
                onSave(draft)
                dismiss()
            }
            .keyboardShortcut(.defaultAction)
            .buttonStyle(.borderedProminent)
            .disabled(!isValid)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    // MARK: - Actions

    private var isTesting: Bool {
        if case .running = test { return true }
        return false
    }

    private func fetchModels() {
        loadingModels = true
        modelMessage = nil
        let client = LLMClient(provider: draft)
        Task {
            do {
                let list = try await client.listModels()
                models = list
                modelMessage = list.isEmpty ? "服务没有返回模型" : "已获取 \(list.count) 个模型，点击 ⌃⌄ 选择"
            } catch {
                models = []
                modelMessage = "获取失败：\(error.localizedDescription)（可以直接手动输入模型名）"
            }
            loadingModels = false
        }
    }

    private func runTest() {
        test = .running
        let client = LLMClient(provider: draft, extraInstructions: extraInstructions)
        Task {
            let start = Date()
            do {
                let result = try await client.rewrite(Self.sample)
                test = .success(result, Int(Date().timeIntervalSince(start) * 1000))
            } catch {
                test = .failure(error.localizedDescription)
            }
        }
    }
}
