import Foundation
import AppKit
import ImageIO

// Only normalized, bounded local image data enters the editing engine. The original is never changed.
struct PictureReference {
    let name: String
    let png: Data
    let width: Int
    let height: Int
    static func load(_ url: URL) throws -> Self {
        let values = try url.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey])
        guard values.isRegularFile == true, let count = values.fileSize, (1...40_000_000).contains(count),
              let source = CGImageSourceCreateWithURL(url as CFURL,[kCGImageSourceShouldCache:false] as CFDictionary),
              CGImageSourceGetCount(source) == 1,
              let props = CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
              let w = props[kCGImagePropertyPixelWidth] as? NSNumber, let h = props[kCGImagePropertyPixelHeight] as? NSNumber,
              w.intValue > 0, h.intValue > 0, w.intValue <= 12000, h.intValue <= 12000,
              Int64(w.intValue)*Int64(h.intValue) <= 64_000_000,
              let image = CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceThumbnailMaxPixelSize:768,kCGImageSourceShouldCacheImmediately:true] as CFDictionary),
              let data = NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:]), data.count <= 8_000_000
        else { throw LocalError.file(T("Die Bildvorlage konnte nicht geöffnet werden. Wähle eine einzelne PNG-, JPEG- oder HEIC-Datei bis 40 MB.")) }
        return Self(name:url.lastPathComponent,png:data,width:image.width,height:image.height)
    }
    func dimensions(edge: Int) -> (Int,Int) {
        let scale = Double(edge)/Double(max(width,height))
        func aligned(_ n: Int) -> Int { max(256,min(edge,Int((Double(n)*scale/32).rounded())*32)) }
        return (aligned(width),aligned(height))
    }
}

