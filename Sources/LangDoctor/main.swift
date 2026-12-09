import Cocoa

// `LangDoctor --rewrite "some text"` runs one request and prints the result (handy for testing
// the API key and prompt without the GUI).
let args = CommandLine.arguments
if args.count >= 3, args[1] == "--rewrite" {
    let input = args.dropFirst(2).joined(separator: " ")
    Task.detached {
        do {
            let config = try Config.load()
            guard let provider = config.activeProvider else { throw LLMError("没有配置模型服务") }
            let output = try await LLMClient(provider: provider, extraInstructions: config.extraInstructions)
                .rewrite(input)
            print(output)
            exit(0)
        } catch {
            FileHandle.standardError.write(Data("error: \(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }
    dispatchMain()
}

if args.count >= 3, args[1] == "--snapshot" {
    MainActor.assumeIsolated { Snapshot.run(outputDir: args[2]) }
    exit(0)
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
