import Foundation
import CoreGraphics
import ImageIO
@main struct PicturePrintSmoke {
    static func main() throws {
        let source = URL(fileURLWithPath:CommandLine.arguments[1]); let folder = URL(fileURLWithPath:CommandLine.arguments[2],isDirectory:true)
        let original = try Data(contentsOf:source)
        let png = try PicturePrint.export(png:original,format:.png)
        let pdf = try PicturePrint.export(png:original,format:.pdf)
        guard let p = CGImageSourceCreateWithData(png as CFData,nil), let props = CGImageSourceCopyPropertiesAtIndex(p,0,nil) as? [CFString:Any],
              let w = props[kCGImagePropertyPixelWidth] as? NSNumber, let h = props[kCGImagePropertyPixelHeight] as? NSNumber,
              let xDPI = props[kCGImagePropertyDPIWidth] as? NSNumber, let yDPI = props[kCGImagePropertyDPIHeight] as? NSNumber,
              w.intValue == 2480, h.intValue == 3508, abs(xDPI.doubleValue-300)<0.1, abs(yDPI.doubleValue-300)<0.1,
              let provider = CGDataProvider(data:pdf as CFData), let doc = CGPDFDocument(provider), doc.numberOfPages == 1, let page = doc.page(at:1)
        else { fatalError("print format or DPI not verified") }
        let box = page.getBoxRect(.mediaBox); precondition(abs(box.width-PicturePrint.pointSize.width)<0.1 && abs(box.height-PicturePrint.pointSize.height)<0.1)
        let fit = PicturePrint.fit(CGSize(width:1024,height:1536),in:CGRect(x:118,y:118,width:2244,height:3272)); precondition(fit.width >= 1 && fit.minX >= 118 && fit.minY >= 118 && abs(fit.width/fit.height-2.0/3.0)<0.001)
        precondition(try! Data(contentsOf:source) == original)
        try png.write(to:folder.appendingPathComponent("test-A4.png"));try pdf.write(to:folder.appendingPathComponent("test-A4.pdf"))
        print("PASS: A4 PNG 2480×3508 / 300 dpi; PDF one A4 page; aspect ratio, margins and original unchanged")
    }
}
