import Foundation
import AppKit

@main struct PictureReferenceSmoke {
    @MainActor static func main() throws {
        let folder = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        let source = folder.appendingPathComponent("reference.png")
        let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:1024,pixelsHigh:1536,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        let context = NSGraphicsContext(bitmapImageRep:rep)!
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = context
        NSColor.white.setFill(); NSBezierPath(rect:NSRect(x:0,y:0,width:1024,height:1536)).fill()
        NSColor.black.setStroke(); let circle = NSBezierPath(ovalIn:NSRect(x:200,y:500,width:624,height:624)); circle.lineWidth = 12; circle.stroke()
        NSGraphicsContext.restoreGraphicsState()
        let original = rep.representation(using:.png,properties:[:])!; try original.write(to:source)
        let ref = try PictureReference.load(source)
        precondition(ref.width == 512 && ref.height == 768)
        precondition(ref.dimensions(edge:768) == (512,768))
        precondition(ref.dimensions(edge:512) == (352,512))
        precondition(try! Data(contentsOf:source) == original)
        let invalid = folder.appendingPathComponent("invalid.png"); try Data([0,1,2]).write(to:invalid)
        do { _ = try PictureReference.load(invalid); fatalError("bad input accepted") } catch { }
        let python=URL(fileURLWithPath:"/local/python"), model=URL(fileURLWithPath:"/local/model"), out=folder.appendingPathComponent("output.png")
        let edit=FluxRuntime.renderArguments(python:python,backend:.flux,model:model,output:out,text:"Make a flower",edge:768,seed:1,reference:source,dimensions:ref.dimensions(edge:768))
        precondition(edit.contains("mflux.models.flux2.cli.flux2_edit_generate") && edit.suffix(2) == ["--image-paths",source.path])
        let plain=FluxRuntime.renderArguments(python:python,backend:.flux,model:model,output:out,text:"Make a flower",edge:512,seed:1)
        precondition(plain.contains("mflux.models.flux2.cli.flux2_generate") && !plain.contains("--image-paths"))
        let other=FluxRuntime.renderArguments(python:python,backend:.zImage,model:model,output:out,text:"Make a flower",edge:512,seed:1,reference:source,dimensions:(352,512))
        precondition(!other.contains("--image-paths"))
        print("PASS: reference validation, portrait dimensions, input unchanged, edit and text-only CLI arguments")
    }
}
