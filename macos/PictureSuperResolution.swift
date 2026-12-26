import Foundation
import Darwin
import CoreGraphics
import ImageIO

enum PictureSuperResolution {
    enum Model: String, Sendable {
        case general = "realesrgan-x4plus"
        case illustration = "realesrgan-x4plus-anime"
    }
    static var runtime: URL? {
        if let configured = ProcessInfo.processInfo.environment["HIKMETGAH_UPSCALE_RUNTIME"], configured.hasPrefix("/") {
            let url = URL(fileURLWithPath:configured,isDirectory:true)
            if available(url) { return url }
        }
        if let bundled = Bundle.main.resourceURL?.appendingPathComponent("print-ai"), available(bundled) { return bundled }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Hikmetgâh/PrintRuntime",isDirectory:true)
    }
    static func available(_ root: URL? = runtime) -> Bool {
        guard let root else { return false }
        let fm = FileManager.default
        return fm.isExecutableFile(atPath:root.appendingPathComponent("realesrgan-ncnn-vulkan").path) &&
            [Model.general, .illustration].allSatisfy { model in
                ["param","bin"].allSatisfy { fm.isReadableFile(atPath:root.appendingPathComponent("models/"+model.rawValue+"."+$0).path) }
            }
    }
    static func dimensions(_ data: Data) -> (Int,Int)? {
        guard data.count <= 64_000_000, let source = CGImageSourceCreateWithData(data as CFData,nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
              let w = props[kCGImagePropertyPixelWidth] as? NSNumber, let h = props[kCGImagePropertyPixelHeight] as? NSNumber
        else { return nil }
        return (w.intValue,h.intValue)
    }
    static func upscale(_ png: Data, model: Model, root: URL? = runtime,
                        progress: @escaping @Sendable (Double) async -> Void = { _ in }) async throws -> Data {
        guard let root, available(root) else { throw LocalError.file(T("Die KI-Hochskalierung ist nicht verfügbar. Wähle den Druckexport ohne KI.")) }
        guard let (w,h) = dimensions(png), (1...1024).contains(w), (1...1024).contains(h) else {
            throw LocalError.file(T("Die KI-Hochskalierung unterstützt Bilder bis 1024 × 1024 Pixel. Wähle den Druckexport ohne KI."))
        }
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("hikmetgah-print-"+UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:dir,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer { try? fm.removeItem(at:dir) }
        let input = dir.appendingPathComponent("input.png"), output = dir.appendingPathComponent("output.png")
        let log = dir.appendingPathComponent("progress.log")
        try png.write(to:input,options:.atomic)
        guard fm.createFile(atPath:log.path,contents:nil,attributes:[.posixPermissions:0o600]) else { throw LocalError.persistence }
        let writer = try FileHandle(forWritingTo:log); defer { try? writer.close() }
        let reader = try FileHandle(forReadingFrom:log); defer { try? reader.close() }
        let p = Process()
        p.executableURL = root.appendingPathComponent("realesrgan-ncnn-vulkan")
        p.arguments = ["-i",input.path,"-o",output.path,"-m",root.appendingPathComponent("models").path,"-n",model.rawValue,"-s","4","-t","128","-f","png"]
        p.currentDirectoryURL = dir
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = writer
        p.standardError = writer
        try Task.checkCancellation()
        try p.run()
        defer {
            if p.isRunning {
                p.terminate()
                let deadline = Date().addingTimeInterval(1)
                while p.isRunning && Date() < deadline { usleep(30_000) }
                if p.isRunning { kill(p.processIdentifier,SIGKILL) }
                p.waitUntilExit()
            }
        }
        let start = Date()
        var pending = "", last: Double = 0
        while p.isRunning {
            try Task.checkCancellation()
            guard Date().timeIntervalSince(start) < 600 else { throw LocalError.file(T("Die KI-Hochskalierung wurde wegen Zeitüberschreitung beendet.")) }
            let bytes = try reader.read(upToCount:65_536) ?? Data()
            pending += String(decoding:bytes,as:UTF8.self).replacingOccurrences(of:"\r",with:"\n")
            let lines = pending.split(separator:"\n",omittingEmptySubsequences:false)
            pending = String(lines.last ?? "")
            for line in lines.dropLast() where line.hasSuffix("%") {
                if let value = Double(line.dropLast()), (0...100).contains(value), value/100 > last {
                    last = value/100
                    await progress(last)
                }
            }
            if pending.count > 4096 { pending = "" }
            try await Task.sleep(for:.milliseconds(150))
        }
        try Task.checkCancellation()
        guard p.terminationStatus == 0,
              let count = try? output.resourceValues(forKeys:[.fileSizeKey]).fileSize, count <= 64_000_000,
              let result = try? Data(contentsOf:output), let (ow,oh) = dimensions(result),
              ow == w*4, oh == h*4 else {
            throw LocalError.file(T("Die KI-Hochskalierung ist fehlgeschlagen. Wähle bei Bedarf den Druckexport ohne KI."))
        }
        await progress(1)
        return result
    }
}
