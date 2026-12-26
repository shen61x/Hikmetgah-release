import Foundation
import AVFoundation
import CoreGraphics
import CoreVideo
import ImageIO
import UniformTypeIdentifiers
import AppKit
import CryptoKit

enum VideoGeneration {
    struct Weight {
        let name: String;let bytes: Int64;let sha: String;let remote: String
        var url: URL { URL(string:remote)! }
    }
    static let weights: [Weight] = [
        .init(name:"wan2.1_t2v_1.3B_fp16.safetensors",bytes:2838303560,sha:"be531024cd9018cb5b48c40cfbb6a6191645b1c792eb8bf4f8c1c6e10f924dc5",remote:"https://huggingface.co/Comfy-Org/Wan_2.1_ComfyUI_repackaged/resolve/ddc3310a3aea914622253a6ef0f14b114ef62f3d/split_files/diffusion_models/wan2.1_t2v_1.3B_fp16.safetensors"),
        .init(name:"umt5-xxl-encoder-Q4_K_M.gguf",bytes:3655145312,sha:"17cf97a5bbbc60a646d6105b832b6f657ce904a8a1ad970e4b59df0c67584a40",remote:"https://huggingface.co/city96/umt5-xxl-encoder-gguf/resolve/b535255bee98c2b0a59ea7c0ae2dcd0c6657b3b7/umt5-xxl-encoder-Q4_K_M.gguf"),
        .init(name:"wan_2.1_vae.safetensors",bytes:253815318,sha:"2fc39d31359a4b0a64f55876d8ff7fa8d780956ae2cb13463b0223e15148976b",remote:"https://huggingface.co/Comfy-Org/Wan_2.1_ComfyUI_repackaged/resolve/ddc3310a3aea914622253a6ef0f14b114ef62f3d/split_files/vae/wan_2.1_vae.safetensors"),
    ]
    static let total = weights.reduce(0) { $0+$1.bytes }
    static let root = ChatDisk.url.deletingLastPathComponent().appendingPathComponent("VideoModels/Wan2.1-T2V-1.3B",isDirectory:true)
    static var engine: URL? {
        guard #available(macOS 26.0,*),let path=Bundle.main.resourceURL?.appendingPathComponent("video-engine/sd-cli"),
              FileManager.default.isExecutableFile(atPath:path.path) else { return nil }
        return path
    }
    static let markerName=".verified-v1"
    static var marker: Data { Data(weights.map { $0.name+":"+String($0.bytes)+":"+$0.sha }.joined(separator:"\n").utf8) }
    static func complete(_ folder: URL) -> Bool {
        guard let kind=try? folder.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey]),kind.isDirectory==true,kind.isSymbolicLink != true,
              (try? Data(contentsOf:folder.appendingPathComponent(markerName)))==marker else { return false }
        return weights.allSatisfy{ weight in
            guard let v=try? folder.appendingPathComponent(weight.name).resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey]) else {return false}
            return v.isRegularFile==true && v.isSymbolicLink != true && Int64(v.fileSize ?? 0)==weight.bytes
        }
    }
    static func verify(_ file: URL,weight: Weight) throws {
        guard let v=try? file.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey]),
              v.isRegularFile==true,v.isSymbolicLink != true,Int64(v.fileSize ?? 0)==weight.bytes else { throw LocalError.file(T("Die Videomodell-Prüfsumme ist ungültig.")) }
        let reader=try FileHandle(forReadingFrom:file);defer{try? reader.close()}
        var digest=SHA256(),bytes:Int64=0
        while let data=try reader.read(upToCount:4*1024*1024),!data.isEmpty {
            try Task.checkCancellation();digest.update(data:data);bytes+=Int64(data.count)
        }
        let sha=digest.finalize().map {String(format:"%02x",$0)}.joined()
        guard bytes==weight.bytes,sha==weight.sha else {throw LocalError.file(T("Die Videomodell-Prüfsumme ist ungültig."))}
    }
    static func verifyAsync(_ file: URL,weight:Weight) async throws {
        let job=Task.detached(priority:.utility){try verify(file,weight:weight)}
        try await withTaskCancellationHandler(operation:{try await job.value},onCancel:{job.cancel()})
    }
    static func commit(_ staged:URL,to folder:URL) throws {
        guard !FileManager.default.fileExists(atPath:folder.path) else {throw LocalError.file(T("Ein vorhandener Videomodell-Ordner wird nicht überschrieben."))}
        try marker.write(to:staged.appendingPathComponent(markerName),options:.atomic)
        try FileManager.default.moveItem(at:staged,to:folder)
    }
    enum Quality: String,CaseIterable,Identifiable {
        case short,guided
        var id:String{rawValue}
        var title:String { self == .guided ? "Detail · 448 × 256" : "Vorschau · 256 × 128" }
        var values:(Int,Int,Int,Int) { self == .guided ? (448,256,9,30) : (256,128,9,20) }
        var guidance:Double { self == .guided ? 5.0 : 6.0 }
        static let fps:Int32=8
    }
    enum Phase: String {
        case preparation, verification, reference, launch, engine, frames, encoding, output, timeout, thermal
        var title:String {
            switch self {
            case .preparation:return T("Vorbereitung")
            case .verification:return T("Modellprüfung")
            case .reference:return T("Bildvorlage")
            case .launch:return T("Engine-Start")
            case .engine:return T("Video-KI")
            case .frames:return T("Frame-Prüfung")
            case .encoding:return T("MP4-Kodierung")
            case .output:return T("Ausgabeprüfung")
            case .timeout:return T("Zeitlimit")
            case .thermal:return T("Kritische Systemtemperatur")
            }
        }
    }
    enum Failure: String {
        case memory,metal,dimensions,unsupported,asset,write,terminated,unknown
        var title:String {
            switch self {
            case .memory:return T("Engine meldet fehlenden Speicher")
            case .metal:return T("Engine meldet einen Grafikfehler")
            case .dimensions:return T("Engine meldet ungültige Bildabmessungen")
            case .unsupported:return T("Engine meldet eine nicht unterstützte Einstellung")
            case .asset:return T("Engine meldet einen Modell-/Dateifehler")
            case .write:return T("Engine konnte eine Datei nicht schreiben")
            case .terminated:return T("Engine wurde beendet; Ursache nicht bestätigt")
            case .unknown:return T("Keine eindeutige technische Fehlerursache gemeldet")
            }
        }
    }
    static func logTail(_ url:URL) -> String {
        guard let file=try? FileHandle(forReadingFrom:url) else{return ""}
        defer{try? file.close()}
        guard let end=try? file.seekToEnd() else{return ""}
        try? file.seek(toOffset:end>262144 ? end-262144 : 0)
        return String(decoding:(try? file.read(upToCount:262144)) ?? Data(),as:UTF8.self)
    }
    // Only classify known diagnostic markers; never surface raw prompts, names, or engine lines.
    static func classify(_ report:String,exit:Int32?) -> Failure {
        let diagnostic=report.split(whereSeparator:{ $0=="\n" || $0=="\r" }).filter { line in
            let l=line.lowercased()
            return l.hasPrefix("[e]") || l.hasPrefix("[w]") || l.hasPrefix("error:") ||
                l.hasPrefix("ggml_") || l.contains("mtlcommandbuffererror") || l.contains("ggml_abort")
        }.joined(separator:" ").lowercased()
        if ["out of memory","failed to allocate","allocation failed","bad_alloc","insufficient memory","not enough memory"].contains(where:{diagnostic.contains($0)}){return .memory}
        if ["mtlcommandbuffererror","metal error","metal command buffer","gpu error","device lost"].contains(where:{diagnostic.contains($0)}){return .metal}
        if ["invalid dimension","invalid shape","size mismatch","invalid image size","width must","height must"].contains(where:{diagnostic.contains($0)}){return .dimensions}
        if ["unsupported","not supported","unknown argument","invalid option"].contains(where:{diagnostic.contains($0)}){return .unsupported}
        if ["failed to load","failed to open","cannot open","no such file"].contains(where:{diagnostic.contains($0)}){return .asset}
        if ["failed to save","failed to write","disk full","no space left"].contains(where:{diagnostic.contains($0)}){return .write}
        if let exit,exit>=128{return .terminated}
        return .unknown
    }
    static func diagnostic(phase:Phase,quality:Quality,reference:Bool,exit:Int32?,report:String) -> String {
        let (w,h,frames,steps)=quality.values
        var message=T("Video-KI konnte nicht abgeschlossen werden: %@",phase.title)
        if phase == .engine {message += " · "+classify(report,exit:exit).title}
        if let exit{message+=" · Exit "+String(exit)}
        message+=" · "+String(w)+"×"+String(h)+" / "+String(frames)+" "+T("Frames")+" / "+String(steps)+" "+T("Schritte")+" · "+T(reference ? "Bild zu Video":"Text zu Video")
        return message
    }
    static func fittedReference(_ input: Data,quality:Quality) throws -> Data {
        let (w,h,_,_)=quality.values
        guard let source=CGImageSourceCreateWithData(input as CFData,nil),
              CGImageSourceGetCount(source)==1,
              let image=CGImageSourceCreateImageAtIndex(source,0,nil),image.width>0,image.height>0,
              let context=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,
                                    space:CGColorSpace(name:CGColorSpace.sRGB)!,
                                    bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue) else {
            throw LocalError.file(T("Die Bildvorlage konnte nicht eingepasst werden."))
        }
        let scale=min(Double(w)/Double(image.width),Double(h)/Double(image.height))
        let width=Double(image.width)*scale,height=Double(image.height)*scale
        context.setFillColor(red:0,green:0,blue:0,alpha:1)
        context.fill(CGRect(x:0,y:0,width:w,height:h));context.interpolationQuality = .high
        context.draw(image,in:CGRect(x:(Double(w)-width)/2,y:(Double(h)-height)/2,width:width,height:height))
        let buffer=NSMutableData()
        guard let fitted=context.makeImage(),
              let destination=CGImageDestinationCreateWithData(buffer,UTType.png.identifier as CFString,1,nil) else {
            throw LocalError.file(T("Die Bildvorlage konnte nicht eingepasst werden."))
        }
        CGImageDestinationAddImage(destination,fitted,nil)
        guard CGImageDestinationFinalize(destination) else {throw LocalError.file(T("Die Bildvorlage konnte nicht eingepasst werden."))}
        return buffer as Data
    }
    static func arguments(engine:URL,models:URL,folder:URL,quality:Quality,reference:Bool) -> [String] {
        let (w,h,frames,steps)=quality.values
        var args=["-M","vid_gen","--diffusion-model",models.appendingPathComponent(weights[0].name).path,
                  "--t5xxl",models.appendingPathComponent(weights[1].name).path,"--vae",models.appendingPathComponent(weights[2].name).path,
                  "--prompt-file",folder.appendingPathComponent("prompt.txt").path,
                  "-W",String(w),"-H",String(h),"--video-frames",String(frames),"--fps",String(Quality.fps),"--steps",String(steps),
                  "--cfg-scale",String(quality.guidance),"--sampling-method","euler","--flow-shift","3.0","--seed","-1","--offload-to-cpu","--mmap",
                  "--backend","diffusion=metal,vae=metal,te=cpu","--conv-direct","auto,vae=on",
                  "--flash-attn","on","--auto-fit","off","-o",folder.appendingPathComponent("frame_%03d.png").path]
        if quality == .short {args+=["--vae-tiling","--vae-tile-size","256x256"]}
        return [engine.path]+args
    }
    static func encodeFrames(_ folder:URL,quality:Quality,to output:URL) async throws {
        let (w,h,n,_)=quality.values
        let fm=FileManager.default
        let frames=try fm.contentsOfDirectory(at:folder,includingPropertiesForKeys:[.isRegularFileKey,.fileSizeKey,.isSymbolicLinkKey]).filter{$0.lastPathComponent.range(of:"^frame_[0-9]{3}\\.png$",options:.regularExpression) != nil}.sorted{$0.lastPathComponent<$1.lastPathComponent}
        guard frames.count==n else {throw LocalError.file(T("Die erzeugten Videoframes konnten nicht überprüft werden."))}
        try await encode(w,h,n,Quality.fps,output) { i in
            let file=frames[i]
            let v=try file.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey,.isSymbolicLinkKey])
            guard v.isRegularFile==true,v.isSymbolicLink != true,(v.fileSize ?? 0)<=2_000_000,
                  let source=CGImageSourceCreateWithURL(file as CFURL,nil),let image=CGImageSourceCreateImageAtIndex(source,0,nil),image.width==w,image.height==h else {throw LocalError.file(T("Die erzeugten Videoframes konnten nicht überprüft werden."))}
            return (image,CGRect(x:0,y:0,width:w,height:h))
        }
    }
    static func zoom(_ png:Data,seconds:Int,to output:URL) async throws {
        guard [3,5,8].contains(seconds),let src=CGImageSourceCreateWithData(png as CFData,nil),
              let image=CGImageSourceCreateImageAtIndex(src,0,nil) else {throw LocalError.persistence}
        let portrait=image.height>image.width
        let w=portrait ? 720:1280, h=portrait ? 1280:720
        let n=24*seconds
        let base=max(Double(w)/Double(image.width),Double(h)/Double(image.height))
        try await encode(w,h,n,24,output) { i in
            let t=Double(i)/Double(n-1)
            let scale=base*(1+0.12*t*t*(3-2*t))
            let width=Double(image.width)*scale,height=Double(image.height)*scale
            return (image,CGRect(x:(Double(w)-width)/2,y:(Double(h)-height)/2,width:width,height:height))
        }
    }
    private static func encode(_ w:Int,_ h:Int,_ n:Int,_ fps:Int32,_ output:URL,frame:(Int)throws->(CGImage,CGRect)) async throws {
        let writer=try AVAssetWriter(outputURL:output,fileType:.mp4)
        let input=AVAssetWriterInput(mediaType:.video,outputSettings:[AVVideoCodecKey:AVVideoCodecType.h264,AVVideoWidthKey:w,AVVideoHeightKey:h])
        let adapter=AVAssetWriterInputPixelBufferAdaptor(assetWriterInput:input,sourcePixelBufferAttributes:[kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA,kCVPixelBufferWidthKey as String:w,kCVPixelBufferHeightKey as String:h])
        guard writer.canAdd(input) else {throw LocalError.persistence}
        writer.add(input)
        guard writer.startWriting() else {throw LocalError.persistence}
        writer.startSession(atSourceTime:.zero)
        defer {if writer.status == .writing {writer.cancelWriting()}}
        for i in 0..<n {
            try Task.checkCancellation()
            let (image,rect)=try frame(i)
            guard let pool=adapter.pixelBufferPool else {throw LocalError.persistence}
            var buf:CVPixelBuffer?
            guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault,pool,&buf)==kCVReturnSuccess,let buf else {throw LocalError.persistence}
            CVPixelBufferLockBaseAddress(buf,[])
            let ctx=CGContext(data:CVPixelBufferGetBaseAddress(buf),width:w,height:h,bitsPerComponent:8,bytesPerRow:CVPixelBufferGetBytesPerRow(buf),space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.noneSkipFirst.rawValue|CGBitmapInfo.byteOrder32Little.rawValue)
            ctx?.setFillColor(CGColor(gray:0,alpha:1));ctx?.fill(CGRect(x:0,y:0,width:w,height:h));ctx?.draw(image,in:rect)
            CVPixelBufferUnlockBaseAddress(buf,[])
            guard ctx != nil else {throw LocalError.persistence}
            let start=Date()
            while !input.isReadyForMoreMediaData {
                try Task.checkCancellation()
                guard writer.status == .writing,Date().timeIntervalSince(start)<30 else {throw LocalError.persistence}
                try await Task.sleep(for:.milliseconds(20))
            }
            guard adapter.append(buf,withPresentationTime:CMTime(value:Int64(i),timescale:fps)) else {throw LocalError.persistence}
        }
        writer.endSession(atSourceTime:CMTime(value:Int64(n),timescale:fps));input.markAsFinished()
        await withCheckedContinuation{(c:CheckedContinuation<Void,Never>) in writer.finishWriting{c.resume()}}
        try Task.checkCancellation()
        guard writer.status == .completed else {throw LocalError.file(T("Das erzeugte Video konnte nicht als MP4 kodiert werden."))}
    }
}
