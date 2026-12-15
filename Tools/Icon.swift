import AppKit

// Generate the macOS iconset directly from vector paths.
let directory = URL(fileURLWithPath: CommandLine.arguments[1])
func drawIcon(_ pixels: Int) throws -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes:nil, pixelsWide:pixels, pixelsHigh:pixels,
        bitsPerSample:8, samplesPerPixel:4, hasAlpha:true, isPlanar:false,
        colorSpaceName:.deviceRGB, bytesPerRow:0, bitsPerPixel:0)!
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:rep)
    let scale = CGFloat(pixels) / 1024
    NSGraphicsContext.current!.cgContext.scaleBy(x:scale,y:scale)
    let tile = NSBezierPath(roundedRect:NSRect(x:94,y:94,width:836,height:836),xRadius:192,yRadius:192)
    NSGradient(starting:NSColor(srgbRed:0.18,green:0.21,blue:0.32,alpha:1),
               ending:NSColor(srgbRed:0.05,green:0.06,blue:0.12,alpha:1))!.draw(in:tile,angle:-65)
    NSColor.white.withAlphaComponent(0.16).setStroke()
    tile.lineWidth = 6
    tile.stroke()
    func arc(_ start:CGFloat,_ end:CGFloat,_ color:NSColor) {
        let path = NSBezierPath()
        path.appendArc(withCenter:NSPoint(x:512,y:500),radius:282,startAngle:start,endAngle:end,clockwise:true)
        path.lineWidth = 77
        path.lineCapStyle = .round
        color.setStroke()
        path.stroke()
    }
    arc(213,53,NSColor(srgbRed:0.30,green:0.90,blue:0.72,alpha:1))
    arc(28,-33,NSColor(srgbRed:0.66,green:0.54,blue:1,alpha:1))
    let pulse = NSBezierPath()
    pulse.move(to:NSPoint(x:528,y:604))
    for point in [(384,409),(499,409),(462,269),(640,475),(523,475),(570,604)] {
        pulse.line(to:NSPoint(x:point.0,y:point.1))
    }
    pulse.close()
    pulse.lineWidth = 20
    pulse.lineJoinStyle = .round
    NSColor.white.set()
    pulse.fill()
    pulse.stroke()
    return rep.representation(using:.png,properties:[:])!
}

for points in [16,32,128,256,512] {
    for factor in [1,2] {
        let suffix = factor == 2 ? "@2x" : ""
        let url = directory.appendingPathComponent("icon_\(points)x\(points)\(suffix).png")
        try drawIcon(points * factor).write(to:url)
    }
}
