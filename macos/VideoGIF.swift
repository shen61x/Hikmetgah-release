import Foundation
import AVFoundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

enum VideoGIF {
    static let maxSeconds = 10.0
    static let maxDimension = 480
    static let fps = 10.0
    static func verifyDestination(_ destination: URL,input: URL) throws {
        let target = destination.standardizedFileURL.resolvingSymlinksInPath()
        guard target.isFileURL, target.pathExtension.lowercased() == "gif",
              target != input.standardizedFileURL.resolvingSymlinksInPath() else {
            throw LocalError.file(T("Das Originalvideo wird nicht überschrieben. Wähle eine neue GIF-Datei."))
        }
        let fm = FileManager.default
        if fm.fileExists(atPath:destination.path) || (try? fm.destinationOfSymbolicLink(atPath:destination.path)) != nil {
            throw LocalError.file(T("Eine vorhandene Datei wird nicht überschrieben. Wähle einen neuen Dateinamen."))
        }
    }
    static func export(_ input: VideoClip.Input,start: Double,end: Double,to destination: URL,
                       progress: @escaping @Sendable (Double) async -> Void = { _ in }) async throws {
        try Task.checkCancellation()
        try verifyDestination(destination,input:input.url)
        let range = try VideoClip.range(start:start,end:end,duration:input.duration)
        let seconds = range.duration.seconds
        guard seconds <= maxSeconds else { throw LocalError.file(T("Für GIF wähle einen Ausschnitt von maximal 10 Sekunden.")) }
        let count = max(1,min(100,Int((seconds*fps).rounded())))
        let delay = seconds/Double(count)
        let fm = FileManager.default
        let dir = destination.deletingLastPathComponent().appendingPathComponent(".hikmetgah-gif-"+UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:dir,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer { try? fm.removeItem(at:dir) }
        let output = dir.appendingPathComponent("clip.gif")
        guard let writer = CGImageDestinationCreateWithURL(output as CFURL, UTType.gif.identifier as CFString,count,nil) else {
            throw LocalError.file(T("Der GIF-Export ist fehlgeschlagen."))
        }
        CGImageDestinationSetProperties(writer,[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFLoopCount:0]] as CFDictionary)
        let gen=AVAssetImageGenerator(asset:input.asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width:maxDimension,height:maxDimension)
        // Sample at frame centres and allow half an output frame of tolerance for VFR sources.
        let tolerance = CMTime(seconds:delay/2,preferredTimescale:60000)
        gen.requestedTimeToleranceBefore = tolerance
        gen.requestedTimeToleranceAfter = tolerance
        await progress(0)
        try await withTaskCancellationHandler(operation: {
            for index in 0..<count {
                try Task.checkCancellation()
                let offset = CMTime(seconds:(Double(index)+0.5)*delay,preferredTimescale:60000)
                let (frame,_) = try await gen.image(at:CMTimeAdd(range.start,offset))
                try Task.checkCancellation()
                CGImageDestinationAddImage(writer,frame,[kCGImagePropertyGIFDictionary:[
                    kCGImagePropertyGIFDelayTime:delay,kCGImagePropertyGIFUnclampedDelayTime:delay
                ]] as CFDictionary)
                await progress(Double(index+1)/Double(count+1))
            }
        },onCancel:{ gen.cancelAllCGImageGeneration() })
        try Task.checkCancellation()
        guard CGImageDestinationFinalize(writer),
              let source = CGImageSourceCreateWithURL(output as CFURL,nil),
              CGImageSourceGetCount(source)==count,
              let props = CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
              let w=props[kCGImagePropertyPixelWidth] as? NSNumber,let h=props[kCGImagePropertyPixelHeight] as? NSNumber,
              w.intValue>0,h.intValue>0,max(w.intValue,h.intValue)<=maxDimension else {
            throw LocalError.file(T("Der GIF-Export ist fehlgeschlagen."))
        }
        try Task.checkCancellation()
        try verifyDestination(destination,input:input.url)
        try fm.moveItem(at:output,to:destination)
        await progress(1)
    }
}
