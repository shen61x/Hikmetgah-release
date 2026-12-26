import Foundation
import AVFoundation
import CoreGraphics
import ImageIO

@main struct GenerationSmoke {
    @MainActor static func main() async throws {
        let base=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        let model=FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Hikmetgâh/VideoModels/Wan2.2-TI2V-5B",isDirectory:true)
        let engine=base.appendingPathComponent("Hikmetgâh.app/Contents/Resources/video-engine/sd-cli")
        let folder=base.appendingPathComponent("smoke-"+CommandLine.arguments[2],isDirectory:true)
        let ref=CommandLine.arguments[2]=="image"
        let fm=FileManager.default
        for weight in VideoGeneration.weights { try await VideoGeneration.verifyAsync(model.appendingPathComponent(weight.name),weight:weight);print("verified",weight.name) }
        // Installed marker is read-only throughout the test.
        precondition(VideoGeneration.complete(model))
        try fm.createDirectory(at:folder,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        try Data("A smooth red ball rolls slowly from left to right across a bright blue floor, fixed camera, simple colorful animation, clean composition".utf8).write(to:folder.appendingPathComponent("prompt.txt"))
        if ref {
            let ctx=CGContext(data:nil,width:128,height:64,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
            ctx.setFillColor(red:0.1,green:0.4,blue:0.7,alpha:1);ctx.fill(CGRect(x:0,y:0,width:128,height:64))
            ctx.setFillColor(red:0.9,green:0.1,blue:0.1,alpha:1);ctx.fillEllipse(in:CGRect(x:20,y:10,width:30,height:30))
            let dest=CGImageDestinationCreateWithURL(folder.appendingPathComponent("reference.png") as CFURL,"public.png" as CFString,1,nil)!
            CGImageDestinationAddImage(dest,ctx.makeImage()!,nil);precondition(CGImageDestinationFinalize(dest))
        }
        let log=folder.appendingPathComponent("engine.log")
        precondition(fm.createFile(atPath:log.path,contents:nil))
        let writer=try FileHandle(forWritingTo:log);defer{try? writer.close()}
        let args=VideoGeneration.arguments(engine:engine,models:model,folder:folder,quality:.short,reference:ref)
        let cmd=["/usr/bin/sandbox-exec","-p","(version 1)(allow default)(deny network*)"]+args
        let lease=try ServerLifetime(command:["--run"]+cmd,directory:folder,output:writer)
        defer{lease.terminate()}
        let began=Date()
        while lease.isRunning {
            if Date().timeIntervalSince(began)>550 {lease.terminate();throw LocalError.startup("Technical smoke timeout")}
            try await Task.sleep(for:.seconds(1))
        }
        guard lease.exitCode==0 else {throw LocalError.startup("sd-cli failed: "+String(describing:lease.exitCode))}
        let output=folder.appendingPathComponent("generated.mp4")
        try await VideoGeneration.encodeFrames(folder,quality:.short,to:output)
        let video=try await VideoClip.load(output)
        precondition(abs(video.seconds-9.0/8)<0.15 && !video.hasAudio)
        let gen=AVAssetImageGenerator(asset:video.asset)
        let result=try await gen.image(at:.zero)
        precondition(result.image.width==256 && result.image.height==128)
        print("PASS",ref ? "I2V":"T2V",video.seconds,"seconds, 256×128, no audio, actual native engine")
        try await VideoGIF.export(video,start:0,end:video.seconds,to:folder.appendingPathComponent("generated.gif")){_ in}
        print("PASS generated video → GIF")
    }
}
