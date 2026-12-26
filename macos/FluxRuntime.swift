import Foundation

@MainActor enum FluxRuntime {
    static let version = "0.25.0"
    static let root = ChatDisk.url.deletingLastPathComponent()
        .appendingPathComponent("ImageRuntime",isDirectory:true)
    static let folder = root.appendingPathComponent("mflux-" + version,isDirectory:true)
    static var python: URL? {
        let path = folder.appendingPathComponent("bin/python")
        let marker = folder.appendingPathComponent("HikmetgahRuntimeVersion")
        guard FileManager.default.isExecutableFile(atPath:path.path),
              (try? String(contentsOf:marker,encoding:.utf8)) == version else { return nil }
        return path
    }
    static var environment: [String:String] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return ["PATH":"/usr/bin:/bin:/usr/sbin:/sbin","HOME":home,"HF_HUB_OFFLINE":"1",
                "TRANSFORMERS_OFFLINE":"1","HF_HUB_DISABLE_TELEMETRY":"1","DO_NOT_TRACK":"1"]
    }
    static func prepare(runProcess: (ServerLifetime?) -> Void) async throws {
        if python != nil { return }
        let candidates = ["/opt/homebrew/bin/python3.13","/Library/Frameworks/Python.framework/Versions/3.13/bin/python3.13","/usr/local/bin/python3.13",
                          "/opt/homebrew/bin/python3.12","/Library/Frameworks/Python.framework/Versions/3.12/bin/python3.12","/usr/local/bin/python3.12"]
        let fm = FileManager.default
        guard let executable = candidates.first(where:{ fm.isExecutableFile(atPath:$0) }) else {
            throw LocalError.file(T("Für die optionale MLX-Bild-Engine fehlt Python 3.12 oder 3.13."))
        }
        try fm.createDirectory(at:root,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        let stage = root.appendingPathComponent(".setup-" + UUID().uuidString,isDirectory:true)
        var success = false
        defer { if !success { try? fm.removeItem(at:stage) }; runProcess(nil) }
        func launch(_ args: [String], timeout: Int) async throws {
            let process = try ServerLifetime(command:["--run"] + args,environment:environment)
            runProcess(process)
            defer { process.terminate(); runProcess(nil) }
            let end = ContinuousClock.now.advanced(by:.seconds(timeout))
            while process.isRunning && ContinuousClock.now < end {
                try await Task.sleep(for:.milliseconds(200))
            }
            try Task.checkCancellation()
            guard process.exitCode == 0 else { throw LocalError.file(T("Die lokale MLX-Bild-Engine konnte nicht eingerichtet werden.")) }
        }
        try await launch([executable,"-I","-m","venv",stage.path],timeout:180)
        let stagedPython = stage.appendingPathComponent("bin/python").path
        try await launch([stagedPython,"-I","-m","pip","--isolated","--disable-pip-version-check",
                          "install","--only-binary=:all:","--no-cache-dir","--index-url","https://pypi.org/simple","mflux==" + version],timeout:600)
        try await launch([stagedPython,"-I","-m",PictureMLXBackend.flux.module,"--help"],timeout:90)
        try await launch([stagedPython,"-I","-m",PictureMLXBackend.zImage.module,"--help"],timeout:90)
        try version.write(to:stage.appendingPathComponent("HikmetgahRuntimeVersion"),atomically:true,encoding:.utf8)
        if fm.fileExists(atPath:folder.path) {
            let previous = root.appendingPathComponent(".previous-" + UUID().uuidString)
            try fm.moveItem(at:folder,to:previous)
            do { try fm.moveItem(at:stage,to:folder) }
            catch { try? fm.moveItem(at:previous,to:folder); throw error }
        } else {
            try fm.moveItem(at:stage,to:folder)
        }
        success = true
    }
    static func renderArguments(python: URL, backend: PictureMLXBackend, model: URL, output: URL, text: String, edge: Int, seed: UInt32, reference: URL? = nil, dimensions: (Int,Int)? = nil) -> [String] {
        let edit = backend == .flux && reference != nil
        let module = edit ? "mflux.models.flux2.cli.flux2_edit_generate" : backend.module
        let size = edit ? (dimensions ?? (edge,edge)) : (edge,edge)
        var arguments =
        ["--run",python.path,"-I","-m",module,"--model",model.path,"--base-model",backend.baseModel,
         "--prompt=" + text,"--width",String(size.0),"--height",String(size.1),"--steps",String(backend.steps),"--seed",String(seed),
         "--low-ram","--no-exif","--output",output.path]
        if edit, let reference { arguments += ["--image-paths",reference.path] }
        return arguments
    }
}
