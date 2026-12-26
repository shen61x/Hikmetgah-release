import Foundation

enum LlamaRuntime {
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
        let legacy = home.appendingPathComponent(".local/share/qwen4-mac-test/runtime/llama-b13368/llama-server")
        if fm.isExecutableFile(atPath:legacy.path) { return legacy }
        if let bundle = bundleResources?.appendingPathComponent("llama-runtime/llama-server"),
           fm.isExecutableFile(atPath:bundle.path) { return bundle }
        throw LocalError.startup(T("Der Modellserver konnte nicht gestartet werden."))
    }
}
