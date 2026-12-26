import AppKit
import UniformTypeIdentifiers

@MainActor enum ImageClipboard {
    static func write(png: Data, image: NSImage, to pasteboard: NSPasteboard = .general) -> Bool {
        let item = NSPasteboardItem()
        let pngType = NSPasteboard.PasteboardType(UTType.png.identifier)
        guard item.setData(png,forType:pngType) else { return false }
        if let tiff = image.tiffRepresentation { item.setData(tiff,forType:.tiff) }
        pasteboard.clearContents()
        return pasteboard.writeObjects([item])
    }
}
