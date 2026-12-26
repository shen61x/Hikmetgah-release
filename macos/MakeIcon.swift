import AppKit

func color(_ hex: UInt32) -> NSColor {
    NSColor(srgbRed:CGFloat((hex >> 16) & 255)/255,green:CGFloat((hex >> 8) & 255)/255,blue:CGFloat(hex & 255)/255,alpha:1)
}
func p(_ x: CGFloat,_ y: CGFloat) -> NSPoint { NSPoint(x:x,y:y) }
func tile(_ x: CGFloat,_ y: CGFloat,_ size: CGFloat,_ radius: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect:NSRect(x:x,y:y,width:size,height:size),xRadius:radius,yRadius:radius)
}
func render(_ n: Int) -> Data {
    let b = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:n,pixelsHigh:n,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    let ctx = NSGraphicsContext(bitmapImageRep:b)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = ctx
    ctx.cgContext.clear(CGRect(x:0,y:0,width:n,height:n))
    ctx.cgContext.scaleBy(x:CGFloat(n)/1024,y:CGFloat(n)/1024)
    let square = tile(82,82,860,192)
    NSGradient(starting:color(0x243959),ending:color(0x070D21))!.draw(in:square,angle:-62)
    color(0x647DA1).withAlphaComponent(0.7).setStroke()
    square.lineWidth=6; square.stroke()
    let traces=NSBezierPath()
    for i:CGFloat in [392,512,632] {
        traces.move(to:p(i,731)); traces.line(to:p(i,809))
        traces.move(to:p(i,293)); traces.line(to:p(i,215))
        traces.move(to:p(731,i)); traces.line(to:p(809,i))
        traces.move(to:p(293,i)); traces.line(to:p(215,i))
    }
    traces.lineWidth=25; traces.lineCapStyle = .round
    color(0x75CAE9).setStroke(); traces.stroke()
    let chip=tile(282,282,460,100)
    NSGradient(starting:color(0x244D72),ending:color(0x11192E))!.draw(in:chip,angle:-70)
    color(0x9DE8F6).setStroke(); chip.lineWidth=18; chip.stroke()
    let inset=tile(320,320,384,71)
    color(0x83B8DD).withAlphaComponent(0.35).setStroke(); inset.lineWidth=5; inset.stroke()
    let spark=NSBezierPath()
    spark.move(to:p(512,680))
    spark.curve(to:p(678,512),controlPoint1:p(534,570),controlPoint2:p(579,537))
    spark.curve(to:p(512,346),controlPoint1:p(570,487),controlPoint2:p(537,453))
    spark.curve(to:p(346,512),controlPoint1:p(487,453),controlPoint2:p(454,487))
    spark.curve(to:p(512,680),controlPoint1:p(450,537),controlPoint2:p(490,570)); spark.close()
    NSGradient(starting:color(0xE5FCFF),ending:color(0x68B8F5))!.draw(in:spark,angle:-60)
    NSGraphicsContext.restoreGraphicsState()
    return b.representation(using:.png,properties:[:])!
}
let folder=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
for n in [16,32,128,256,512] {
    try render(n).write(to:folder.appendingPathComponent("icon_\(n)x\(n).png"))
    try render(n*2).write(to:folder.appendingPathComponent("icon_\(n)x\(n)@2x.png"))
}

