import Foundation
import AVFoundation
import UniformTypeIdentifiers

enum VideoClip {
    static let maxBytes: Int64 = 10_000_000_000
    static let maxSeconds: Double = 7200
    static let minimumSeconds: Double = 0.1
    struct Input {
        let url: URL
        let asset: AVURLAsset
        let duration: CMTime
        let bytes: Int64
        let hasAudio: Bool
        var seconds: Double { duration.seconds }
    }
    static func load(_ file: URL) async throws -> Input {
        let url = file.standardizedFileURL.resolvingSymlinksInPath()
        guard url.isFileURL, ["mp4","mov","m4v"].contains(url.pathExtension.lowercased()),
              let values = try? url.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey]),
              values.isRegularFile == true, let size = values.fileSize, size > 0, Int64(size) <= maxBytes else {
            throw LocalError.file(T("Wähle ein lokales MP4-, MOV- oder M4V-Video bis 10 GB."))
        }
        let asset = AVURLAsset(url:url,options:[AVURLAssetPreferPreciseDurationAndTimingKey:true])
        let duration = try await asset.load(.duration)
        let tracks = try await asset.loadTracks(withMediaType:.video)
        let playable = try await asset.load(.isPlayable)
        let exportable = try await asset.load(.isExportable)
        let protected = try await asset.load(.hasProtectedContent)
        guard duration.seconds.isFinite, duration.seconds >= minimumSeconds, duration.seconds <= maxSeconds,
              !tracks.isEmpty, playable, exportable, !protected else {
            throw LocalError.file(T("Das Video ist nicht lesbar oder überschreitet 2 Stunden."))
        }
        let audio = try await asset.loadTracks(withMediaType:.audio)
        return Input(url:url,asset:asset,duration:duration,bytes:Int64(size),hasAudio:!audio.isEmpty)
    }
    static func range(start: Double, end: Double, duration: CMTime) throws -> CMTimeRange {
        guard start.isFinite, end.isFinite, duration.seconds.isFinite,
              start >= 0, end <= duration.seconds, end-start >= minimumSeconds-0.000001 else {
            throw LocalError.file(T("Wähle gültige Schnittmarken mit mindestens 0,1 Sekunden Abstand."))
        }
        let s = CMTime(seconds:start,preferredTimescale:60000)
        let e = end == duration.seconds ? duration : CMTime(seconds:end,preferredTimescale:60000)
        let r = CMTimeRange(start:s,end:e)
        guard r.isValid,r.duration.seconds >= minimumSeconds-0.000001 else {
            throw LocalError.file(T("Wähle gültige Schnittmarken mit mindestens 0,1 Sekunden Abstand."))
        }
        return r
    }
    static func verifyDestination(_ destination: URL,input: URL) throws {
        let target = destination.standardizedFileURL.resolvingSymlinksInPath()
        guard target.isFileURL, target.pathExtension.lowercased() == "mp4",
              target != input.standardizedFileURL.resolvingSymlinksInPath() else {
            throw LocalError.file(T("Das Originalvideo wird nicht überschrieben. Wähle eine neue MP4-Datei."))
        }
        // Never replace an existing object, including hard links or aliases to the input.
        let fm = FileManager.default
        if fm.fileExists(atPath:destination.path) || (try? fm.destinationOfSymbolicLink(atPath:destination.path)) != nil {
            throw LocalError.file(T("Eine vorhandene Datei wird nicht überschrieben. Wähle einen neuen Dateinamen."))
        }
    }
    @MainActor static func export(_ input: Input,start: Double,end: Double,to destination: URL,
                                  progress: @escaping @MainActor (Double) -> Void = { _ in }) async throws {
        try Task.checkCancellation()
        try verifyDestination(destination,input:input.url)
        let selected = try range(start:start,end:end,duration:input.duration)
        guard let session = AVAssetExportSession(asset:input.asset,presetName:AVAssetExportPresetHighestQuality),
              session.supportedFileTypes.contains(.mp4) else {
            throw LocalError.file(T("Dieses Video kann nicht als MP4 exportiert werden."))
        }
        let fm = FileManager.default
        // Stage beside the destination so the final rename never copies partial bytes.
        let dir = destination.deletingLastPathComponent().appendingPathComponent(".hikmetgah-video-"+UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:dir,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer { try? fm.removeItem(at:dir) }
        let output = dir.appendingPathComponent("clip.mp4")
        session.outputURL = output
        session.outputFileType = .mp4
        session.timeRange = selected
        session.shouldOptimizeForNetworkUse = true
        progress(0)
        let monitor = Task { @MainActor in
            while !Task.isCancelled {
                progress(min(0.99,max(0,Double(session.progress))))
                do { try await Task.sleep(for:.milliseconds(150)) } catch { break }
            }
        }
        defer { monitor.cancel() }
        try await withTaskCancellationHandler(operation: {
            try Task.checkCancellation()
            await withCheckedContinuation { (continuation: CheckedContinuation<Void,Never>) in
                session.exportAsynchronously { continuation.resume() }
            }
            try Task.checkCancellation()
        },onCancel:{ session.cancelExport() })
        guard session.status == .completed else {
            if session.status == .cancelled { throw CancellationError() }
            throw LocalError.file(T("Der Videoexport ist fehlgeschlagen.") + (session.error.map { " "+$0.localizedDescription } ?? ""))
        }
        // Make sure export is a nonempty readable MP4 and correct clip length.
        let result = try await load(output)
        let duration = selected.duration.seconds
        guard abs(result.seconds-duration) <= 0.15,
              !input.hasAudio || result.hasAudio else {
            throw LocalError.file(T("Der exportierte Ausschnitt konnte nicht überprüft werden."))
        }
        try Task.checkCancellation()
        try verifyDestination(destination,input:input.url)
        try fm.moveItem(at:output,to:destination)
        progress(1)
    }
}
