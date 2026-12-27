import Foundation

enum LlamaRuntime {
    static let preferenceKey = "hikmetgah.llamaServerPath"
    static func serverURL(environment: [String:String] = ProcessInfo.processInfo.environment,
                          bundleResources: URL? = Bundle.main.resourceURL,
                          home: URL = FileManager.default.homeDirectoryForCurrentUser) throws -> URL {
        let fm = FileManager.default
        if let explicit = environment["HIKMETGAH_LLAMA_SERVER"], !explicit.isEmpty {
            guard explicit.hasPrefix("/"), fm.isExecutableFile(atPath: explicit) else {
                throw LocalError.startup(T("HIKMETGAH_LLAMA_SERVER muss auf eine ausführbare Datei zeigen."))
            }
            return URL(fileURLWithPath:explicit)
        }
        if let configured = UserDefaults.standard.string(forKey:preferenceKey), !configured.isEmpty {
            guard configured.hasPrefix("/"), fm.isExecutableFile(atPath:configured) else {
                throw LocalError.startup(T("Die ausgewählte llama.cpp-Engine ist nicht verfügbar."))
            }
            return URL(fileURLWithPath:configured)
        }
        if let bundle = bundleResources?.appendingPathComponent("llama-runtime/llama-server"),
           fm.isExecutableFile(atPath:bundle.path) { return bundle }
        let legacy = home.appendingPathComponent(".local/share/qwen4-mac-test/runtime/llama-b13368/llama-server")
        let paths = [legacy.path, home.appendingPathComponent(".local/bin/llama-server").path,
            home.appendingPathComponent("bin/llama-server").path, "/opt/homebrew/bin/llama-server", "/usr/local/bin/llama-server"] +
            (environment["PATH"] ?? "").split(separator:":").filter { $0.hasPrefix("/") }.map { String($0)+"/llama-server" }
        for path in paths where fm.isExecutableFile(atPath:path) { return URL(fileURLWithPath:path) }
        throw LocalError.startup(T("Keine llama.cpp-Engine gefunden. Wähle eine ausführbare llama-server-Datei aus."))
    }
}
