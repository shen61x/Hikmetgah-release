import Foundation
import AVFoundation
import ImageIO
import UniformTypeIdentifiers
@main struct GIFSmoke {
    @MainActor static func main() async throws {
        let root=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        let input=try await VideoClip.load(root.appendingPathComponent("original.mov"))
        let bytes=try Data(contentsOf:input.url)
        let target=URL(fileURLWithPath:CommandLine.arguments[2])
        try await VideoGIF.export(input,start:1,end:3,to:target) { print("progress", $0) }
        let source=CGImageSourceCreateWithURL(target as CFURL,nil)!
        precondition(CGImageSourceGetType(source) as String? == UTType.gif.identifier)
        precondition(CGImageSourceGetCount(source)==20)
        let props=CGImageSourceCopyProperties(source,nil) as! [CFString:Any]
        let gif=props[kCGImagePropertyGIFDictionary] as! [CFString:Any]
        precondition((gif[kCGImagePropertyGIFLoopCount] as! NSNumber).intValue==0)
        var duration=0.0
        for i in 0..<20 {
            let frame=CGImageSourceCopyPropertiesAtIndex(source,i,nil) as! [CFString:Any]
            let data=frame[kCGImagePropertyGIFDictionary] as! [CFString:Any]
            duration+=(data[kCGImagePropertyGIFUnclampedDelayTime] as! NSNumber).doubleValue
            precondition((frame[kCGImagePropertyPixelWidth] as! NSNumber).intValue==96 && (frame[kCGImagePropertyPixelHeight] as! NSNumber).intValue==128)
        }
        precondition(abs(duration-2)<0.02)
        precondition(try! Data(contentsOf:input.url)==bytes)
        let cancelled=target.deletingLastPathComponent().appendingPathComponent("cancel.gif")
        let task=Task { try await VideoGIF.export(input,start:0,end:4,to:cancelled) }
        try await Task.sleep(for:.milliseconds(1));task.cancel()
        do { try await task.value;fatalError("cancel accepted") } catch { precondition(task.isCancelled) }
        precondition(!FileManager.default.fileExists(atPath:cancelled.path))
        do { try VideoGIF.verifyDestination(target,input:input.url);fatalError("overwrite accepted") } catch {}
        print("PASS 20-frame animated loop GIF, 2 seconds, portrait orientation, no original changes, cancellation and overwrite guard.")
    }
}
