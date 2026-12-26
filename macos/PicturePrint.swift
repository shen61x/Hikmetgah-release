import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

enum PicturePrint {
    enum Format: Sendable { case pdf, png }
    static let dpi: CGFloat = 300
    static let pointSize = CGSize(width:210*72/25.4,height:297*72/25.4)
    static let pixelSize = CGSize(width:2480,height:3508)
    static func fit(_ source: CGSize, in bounds: CGRect) -> CGRect {
        let scale = min(bounds.width/source.width,bounds.height/source.height)
        let size = CGSize(width:source.width*scale,height:source.height*scale)
        return CGRect(x:bounds.midX-size.width/2,y:bounds.midY-size.height/2,width:size.width,height:size.height)
    }
    static func pageImage(png: Data) throws -> CGImage {
        guard png.count <= 64_000_000, let source = CGImageSourceCreateWithData(png as CFData,nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
              let w = props[kCGImagePropertyPixelWidth] as? NSNumber, let h = props[kCGImagePropertyPixelHeight] as? NSNumber,
              (1...4096).contains(w.intValue), (1...4096).contains(h.intValue),
              let image = CGImageSourceCreateImageAtIndex(source,0,nil),
              let cs = CGColorSpace(name:CGColorSpace.sRGB),
              let context = CGContext(data:nil,width:Int(pixelSize.width),height:Int(pixelSize.height),bitsPerComponent:8,bytesPerRow:0,space:cs,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)
        else { throw LocalError.file(T("Der Druckexport konnte nicht erstellt werden.")) }
        let page = CGRect(origin:.zero,size:pixelSize)
        context.setFillColor(red:1,green:1,blue:1,alpha:1)
        context.fill(page)
        context.interpolationQuality = .high
        let margin = (10*dpi/25.4).rounded(.up)
        context.draw(image,in:fit(CGSize(width:image.width,height:image.height),in:page.insetBy(dx:margin,dy:margin)))
        guard let result = context.makeImage() else { throw LocalError.file(T("Der Druckexport konnte nicht erstellt werden.")) }
        return result
    }
    static func export(png: Data, format: Format) throws -> Data {
        let image = try pageImage(png:png)
        let result = NSMutableData()
        switch format {
        case .png:
            guard let dest = CGImageDestinationCreateWithData(result,UTType.png.identifier as CFString,1,nil) else { throw LocalError.file(T("Der Druckexport konnte nicht erstellt werden.")) }
            CGImageDestinationAddImage(dest,image,[kCGImagePropertyDPIWidth:dpi,kCGImagePropertyDPIHeight:dpi] as CFDictionary)
            guard CGImageDestinationFinalize(dest) else { throw LocalError.file(T("Der Druckexport konnte nicht erstellt werden.")) }
        case .pdf:
            var page = CGRect(origin:.zero,size:pointSize)
            guard let consumer = CGDataConsumer(data:result as CFMutableData), let ctx = CGContext(consumer:consumer,mediaBox:&page,nil) else { throw LocalError.file(T("Der Druckexport konnte nicht erstellt werden.")) }
            ctx.beginPDFPage(nil); ctx.interpolationQuality = .high; ctx.draw(image,in:page); ctx.endPDFPage(); ctx.closePDF()
        }
        guard result.length > 0 else { throw LocalError.file(T("Der Druckexport konnte nicht erstellt werden.")) }
        return result as Data
    }
}
