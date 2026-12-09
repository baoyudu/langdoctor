import Foundation

enum APIFormat: String, Codable, CaseIterable, Identifiable {
    case anthropic
    case openai

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .anthropic: return "Anthropic"
        case .openai: return "OpenAI 兼容"
        }
    }

    var placeholderURL: String {
        switch self {
        case .anthropic: return "https://api.anthropic.com"
        case .openai: return "https://api.openai.com/v1"
        }
    }
}

/// One configured model service: an API format, an endpoint, a key and a model.
struct Provider: Codable, Identifiable, Equatable, Hashable {
    var id = UUID()
    var name: String
    var format: APIFormat
    var baseURL: String
    var apiKey: String = ""
    var model: String = ""
    /// Anthropic `output_config.effort`. Empty = not sent (needed for most non-Claude endpoints).
    var effort: String = ""

    init(id: UUID = UUID(), name: String, format: APIFormat, baseURL: String,
         apiKey: String = "", model: String = "", effort: String = "") {
        self.id = id
        self.name = name
        self.format = format
        self.baseURL = baseURL
        self.apiKey = apiKey
        self.model = model
        self.effort = effort
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "未命名"
        format = try c.decodeIfPresent(APIFormat.self, forKey: .format) ?? .openai
        baseURL = try c.decodeIfPresent(String.self, forKey: .baseURL) ?? ""
        apiKey = try c.decodeIfPresent(String.self, forKey: .apiKey) ?? ""
        model = try c.decodeIfPresent(String.self, forKey: .model) ?? ""
        effort = try c.decodeIfPresent(String.self, forKey: .effort) ?? ""
    }

    /// Key from the provider, falling back to ANTHROPIC_API_KEY for the Anthropic API itself.
    var resolvedAPIKey: String? {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !key.isEmpty { return key }
        if format == .anthropic {
            let env = ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"]?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !env.isEmpty { return env }
        }
        return nil
    }

    static func anthropicDefault(apiKey: String = "") -> Provider {
        Provider(name: "Claude", format: .anthropic, baseURL: "https://api.anthropic.com",
                 apiKey: apiKey, model: "claude-opus-5-5", effort: "low")
    }
}

/// Starting points offered when adding a service.
struct ProviderPreset: Identifiable {
    let id: String
    let name: String
    let format: APIFormat
    let baseURL: String
    let model: String
    let effort: String
    let symbol: String

    static let all: [ProviderPreset] = [
        .init(id: "anthropic", name: "Claude", format: .anthropic, baseURL: "https://api.anthropic.com",
              model: "claude-opus-5-5", effort: "low", symbol: "sparkle"),
        .init(id: "openai", name: "OpenAI", format: .openai, baseURL: "https://api.openai.com/v1",
              model: "", effort: "", symbol: "circle.hexagongrid"),
        .init(id: "deepseek", name: "DeepSeek", format: .openai, baseURL: "https://api.deepseek.com/v1",
              model: "deepseek-chat", effort: "", symbol: "water.waves"),
        .init(id: "openrouter", name: "OpenRouter", format: .openai, baseURL: "https://openrouter.ai/api/v1",
              model: "", effort: "", symbol: "arrow.triangle.branch"),
        .init(id: "ollama", name: "Ollama（本地）", format: .openai, baseURL: "http://localhost:11434/v1",
              model: "", effort: "", symbol: "desktopcomputer"),
        .init(id: "custom", name: "自定义", format: .openai, baseURL: "",
              model: "", effort: "", symbol: "slider.horizontal.3"),
    ]

    func makeProvider() -> Provider {
        Provider(name: id == "custom" ? "自定义服务" : name, format: format, baseURL: baseURL,
                 model: model, effort: effort)
    }
}

/// User settings, stored as JSON at ~/.config/langdoctor/config.json.
/// Every field is optional in the file; missing ones fall back to the defaults below.
struct Config: Codable, Equatable {
    var providers: [Provider] = [.anthropicDefault()]
    var activeProviderID: UUID?

    /// Trigger by tapping space three times quickly.
    var tripleSpace: Bool = true
    /// Max seconds between the first and third space press.
    var tripleSpaceWindow: Double = 0.5
    /// Optional extra hotkey, e.g. "ctrl+opt+space", "cmd+shift+e". Empty = disabled.
    var hotkey: String = ""

    /// Refuse to process more than this many characters (protects against Cmd+A selecting a whole document).
    var maxChars: Int = 4000
    /// Bundle IDs where triggers are ignored (terminals and code editors, where repeated spaces are normal).
    var excludedApps: [String] = Config.defaultExcludedApps
    /// Appended to the system prompt, e.g. "Use British spelling."
    var extraInstructions: String = ""

    static let defaultExcludedApps = [
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "dev.warp.Warp-Stable",
        "net.kovidgoyal.kitty",
        "com.mitchellh.ghostty",
        "io.alacritty",
        "com.github.wez.wezterm",
        "com.apple.dt.Xcode",
        "com.microsoft.VSCode",
        "com.todesktop.230313mzl4w4u92", // Cursor
        "dev.zed.Zed",
        "com.sublimetext.4",
        "com.jetbrains.intellij",
        "com.jetbrains.pycharm",
        "com.jetbrains.WebStorm",
        "com.jetbrains.goland",
        "com.google.android.studio",
    ]

    var activeProvider: Provider? {
        providers.first { $0.id == activeProviderID } ?? providers.first
    }

    init() {
        activeProviderID = providers.first?.id
    }

    private enum CodingKeys: String, CodingKey {
        case providers, activeProviderID, tripleSpace, tripleSpaceWindow, hotkey, maxChars, excludedApps,
             extraInstructions
        // v0.1 single-provider fields, read once for migration.
        case apiKey, baseURL, model, effort
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Config()
        if let providers = try c.decodeIfPresent([Provider].self, forKey: .providers) {
            self.providers = providers
        } else {
            var legacy = Provider.anthropicDefault()
            legacy.apiKey = try c.decodeIfPresent(String.self, forKey: .apiKey) ?? ""
            legacy.baseURL = try c.decodeIfPresent(String.self, forKey: .baseURL) ?? legacy.baseURL
            legacy.model = try c.decodeIfPresent(String.self, forKey: .model) ?? legacy.model
            legacy.effort = try c.decodeIfPresent(String.self, forKey: .effort) ?? legacy.effort
            providers = [legacy]
        }
        activeProviderID = try c.decodeIfPresent(UUID.self, forKey: .activeProviderID) ?? providers.first?.id
        tripleSpace = try c.decodeIfPresent(Bool.self, forKey: .tripleSpace) ?? d.tripleSpace
        tripleSpaceWindow = try c.decodeIfPresent(Double.self, forKey: .tripleSpaceWindow) ?? d.tripleSpaceWindow
        hotkey = try c.decodeIfPresent(String.self, forKey: .hotkey) ?? d.hotkey
        maxChars = try c.decodeIfPresent(Int.self, forKey: .maxChars) ?? d.maxChars
        excludedApps = try c.decodeIfPresent([String].self, forKey: .excludedApps) ?? d.excludedApps
        extraInstructions = try c.decodeIfPresent(String.self, forKey: .extraInstructions) ?? d.extraInstructions
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(providers, forKey: .providers)
        try c.encodeIfPresent(activeProviderID, forKey: .activeProviderID)
        try c.encode(tripleSpace, forKey: .tripleSpace)
        try c.encode(tripleSpaceWindow, forKey: .tripleSpaceWindow)
        try c.encode(hotkey, forKey: .hotkey)
        try c.encode(maxChars, forKey: .maxChars)
        try c.encode(excludedApps, forKey: .excludedApps)
        try c.encode(extraInstructions, forKey: .extraInstructions)
    }

    // MARK: - Persistence

    static var fileURL: URL {
        if let path = ProcessInfo.processInfo.environment["LANGDOCTOR_CONFIG"], !path.isEmpty {
            return URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/langdoctor/config.json")
    }

    static var fileExists: Bool { FileManager.default.fileExists(atPath: fileURL.path) }

    /// Loads the config, creating the file with defaults if it doesn't exist.
    static func load() throws -> Config {
        guard fileExists else {
            let config = Config()
            try config.save()
            return config
        }
        let data = try Data(contentsOf: fileURL)
        return try JSONDecoder().decode(Config.self, from: data)
    }

    func save() throws {
        let url = Config.fileURL
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(self).write(to: url, options: .atomic)
        // The file holds API keys: keep it private to the user.
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
