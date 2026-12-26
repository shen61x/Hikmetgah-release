import Foundation
import AVFoundation
import CoreGraphics
import CoreVideo
import CryptoKit

@main struct VideoSmoke {
    @MainActor static func runExport(_ session: AVAssetExportSession) async throws {
        await withCheckedContinuation { (c:CheckedContinuation<Void,Never>) in session.exportAsynchronously { c.resume() } }
        if session.status != .completed { fatalError("fixture export failed: \(String(describing:session.error))") }
    }
    static func fixture(_ dir: URL) async throws -> URL {
        let v = dir.appendingPathComponent("video-only.mov")
        let writer = try AVAssetWriter(outputURL:v,fileType:.mov)
        let input = AVAssetWriterInput(mediaType:.video,outputSettings:[AVVideoCodecKey:AVVideoCodecType.h264,AVVideoWidthKey:128,AVVideoHeightKey:96])
        // Rotate display orientation 90 degrees, while encoded dimensions remain 128x96.
        input.transform = CGAffineTransform(a:0,b:1,c:-1,d:0,tx:96,ty:0)
        let adapter = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput:input,sourcePixelBufferAttributes:[kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA,kCVPixelBufferWidthKey as String:128,kCVPixelBufferHeightKey as String:96])
        writer.add(input); precondition(writer.startWriting()); writer.startSession(atSourceTime:.zero)
        for i in 0..<120 {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for:.milliseconds(2)) }
            var buf: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault,adapter.pixelBufferPool!, &buf)
            let b = buf!; CVPixelBufferLockBaseAddress(b,[])
            let base = CVPixelBufferGetBaseAddress(b)!, stride = CVPixelBufferGetBytesPerRow(b)
            let color: UInt32 = [0xffff0000,0xff00ff00,0xff0000ff,0xffffff00][i/30]
            for y in 0..<96 {
                let pixels = base.advanced(by:y*stride).assumingMemoryBound(to:UInt32.self)
                for x in 0..<128 { pixels[x] = color }
            }
            CVPixelBufferUnlockBaseAddress(b,[])
            precondition(adapter.append(b,withPresentationTime:CMTime(value:Int64(i),timescale:30)))
        }
        writer.endSession(atSourceTime:CMTime(seconds:4,preferredTimescale:600)); input.markAsFinished()
        await withCheckedContinuation { (c:CheckedContinuation<Void,Never>) in writer.finishWriting { c.resume() } }
        precondition(writer.status == .completed)
        let a = dir.appendingPathComponent("tone.wav")
        let format = AVAudioFormat(standardFormatWithSampleRate:44100,channels:1)!
        var audio: AVAudioFile? = try AVAudioFile(forWriting:a,settings:format.settings)
        let pcm = AVAudioPCMBuffer(pcmFormat:format,frameCapacity:176400)!
        pcm.frameLength = 176400
        for i in 0..<Int(pcm.frameLength) { pcm.floatChannelData![0][i] = Float(0.1*sin(2*Double.pi*440*Double(i)/44100)) }
        try audio!.write(from:pcm)
        audio = nil
        let video = AVURLAsset(url:v), tone = AVURLAsset(url:a)
        let vTrack = try await video.loadTracks(withMediaType:.video).first!
        let aTrack = try await tone.loadTracks(withMediaType:.audio).first!
        let composition = AVMutableComposition()
        let mv = composition.addMutableTrack(withMediaType:.video,preferredTrackID:kCMPersistentTrackID_Invalid)!
        let ma = composition.addMutableTrack(withMediaType:.audio,preferredTrackID:kCMPersistentTrackID_Invalid)!
        let time = CMTimeRange(start:.zero,duration:CMTime(seconds:4,preferredTimescale:600))
        try mv.insertTimeRange(time,of:vTrack,at:.zero)
        mv.preferredTransform = try await vTrack.load(.preferredTransform)
        try ma.insertTimeRange(time,of:aTrack,at:.zero)
        let output = dir.appendingPathComponent("original.mov")
        let session = AVAssetExportSession(asset:composition,presetName:AVAssetExportPresetHighestQuality)!
        session.outputURL=output;session.outputFileType = .mov
        try await runExport(session)
        return output
    }
    static func center(_ image: CGImage) -> [UInt8] {
        let pixel = image.cropping(to:CGRect(x:image.width/2,y:image.height/2,width:1,height:1))!
        var values=[UInt8](repeating:0,count:4)
        values.withUnsafeMutableBytes { p in
            let ctx=CGContext(data:p.baseAddress,width:1,height:1,bitsPerComponent:8,bytesPerRow:4,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.draw(pixel,in:CGRect(x:0,y:0,width:1,height:1))
        }
        return values
    }
    @MainActor static func main() async throws {
        let dir = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        let fm = FileManager.default
        try fm.createDirectory(at:dir,withIntermediateDirectories:false)
        let file = try await fixture(dir)
        let original = try Data(contentsOf:file)
        let clip = try await VideoClip.load(file)
        precondition(clip.hasAudio && abs(clip.seconds-4)<0.1)
        let destination = dir.appendingPathComponent("clip.mp4")
        try await VideoClip.export(clip,start:1.0,end:3.0,to:destination){ print("progress", $0) }
        let result=try await VideoClip.load(destination)
        precondition(result.hasAudio && abs(result.seconds-2)<0.1)
        let gen=AVAssetImageGenerator(asset:result.asset)
        gen.appliesPreferredTrackTransform=true;gen.requestedTimeToleranceBefore = .zero;gen.requestedTimeToleranceAfter = .zero
        let first = try await gen.image(at:CMTime(seconds:0.2,preferredTimescale:600)).image
        let last = try await gen.image(at:CMTime(seconds:1.8,preferredTimescale:600)).image
        let f=center(first),l=center(last)
        precondition(f[1]>200 && f[0]<50 && f[2]<50 && l[2]>200 && l[0]<50 && l[1]<50)
        precondition(first.width==96 && first.height==128)
        precondition(try! Data(contentsOf:file)==original)
        print("PASS 2s MP4 from 1–3s: green then blue, rotated portrait 96x128, audio retained, original bytes unchanged.")
        for (start,end) in [(-1.0,1.0),(2.0,1.0),(0.0,5.0),(0.0,0.01),(.nan,1.0)] {
            do { _ = try VideoClip.range(start:start,end:end,duration:clip.duration);fatalError("invalid range accepted") } catch { }
        }
        // Verify even unchanged hard links and existing outputs cannot be overwritten.
        let hard = dir.appendingPathComponent("hard.mp4")
        try fm.linkItem(at:file,to:hard)
        for target in [file,destination,hard] {
            do { try VideoClip.verifyDestination(target,input:file);fatalError("overwrite accepted") } catch { }
        }
        let cancelOutput = dir.appendingPathComponent("cancel.mp4")
        let job=Task { try await VideoClip.export(clip,start:0,end:4,to:cancelOutput) }
        try await Task.sleep(for:.milliseconds(1));job.cancel()
        do { try await job.value;fatalError("cancel completed") } catch is CancellationError {}
        precondition(!fm.fileExists(atPath:cancelOutput.path))
        precondition(try! !fm.contentsOfDirectory(atPath:dir.path).contains(where:{$0.hasPrefix(".hikmetgah-video-")}))
        print("PASS invalid ranges, source/hard-link/existing target rejection; cancelled task left no partial output")
    }
}
