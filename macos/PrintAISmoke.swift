import Foundation
import CoreGraphics
import ImageIO

@main struct PrintAISmoke {
    static func main() async throws {
        let root = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        let dir = URL(fileURLWithPath:CommandLine.arguments[2],isDirectory:true)
        precondition(PictureSuperResolution.available(root))
        for (name,model) in [("line",PictureSuperResolution.Model.illustration),("photo",.general)] {
            let input = dir.appendingPathComponent(name+".png")
            let original = try Data(contentsOf:input)
            let data = try await PictureSuperResolution.upscale(original, model:model,root:root) { n in
                print("progress",n)
            }
            guard let (w,h) = PictureSuperResolution.dimensions(data),w==2048,h==2048 else { fatalError("invalid result") }
            let png = try PicturePrint.export(png:data,format:.png)
            let pdf = try PicturePrint.export(png:data,format:.pdf)
            let source = CGImageSourceCreateWithData(png as CFData,nil)!
            let props = CGImageSourceCopyPropertiesAtIndex(source,0,nil) as! [CFString:Any]
            let px = props[kCGImagePropertyPixelWidth] as! NSNumber
            let py = props[kCGImagePropertyPixelHeight] as! NSNumber
            let d = props[kCGImagePropertyDPIWidth] as! NSNumber
            precondition(px.intValue==2480 && py.intValue==3508 && abs(d.doubleValue-300)<0.1)
            let doc = CGPDFDocument(CGDataProvider(data:pdf as CFData)!)!
            let page = doc.page(at:1)!.getBoxRect(.mediaBox)
            precondition(doc.numberOfPages == 1 && abs(page.width-PicturePrint.pointSize.width)<0.1 && abs(page.height-PicturePrint.pointSize.height)<0.1)
            precondition(try! Data(contentsOf:input)==original)
            try data.write(to:dir.appendingPathComponent(name+"-actual-4x.png"))
            try png.write(to:dir.appendingPathComponent(name+"-actual-A4.png"))
            try pdf.write(to:dir.appendingPathComponent(name+"-actual-A4.pdf"))
            print("PASS \(name) 2048², A4 PDF/PNG verified, original unchanged")
        }
        let cancelData = try Data(contentsOf:dir.appendingPathComponent("photo.png"))
        let task = Task { try await PictureSuperResolution.upscale(cancelData,model:.general,root:root) }
        try await Task.sleep(for:.milliseconds(500)); task.cancel()
        do { _ = try await task.value; fatalError("cancel succeeded unexpectedly") }
        catch is CancellationError { print("PASS cancelled AI processing") }
    }
}
