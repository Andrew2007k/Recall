import AppKit
let dir = URL(fileURLWithPath:CommandLine.arguments[1])
func rgb(_ r: CGFloat,_ g: CGFloat,_ b: CGFloat) -> NSColor { .init(srgbRed:r,green:g,blue:b,alpha:1) }
for base in [16,32,128,256,512] {
    for mult in [1,2] {
        let px = base*mult
        let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:px,pixelsHigh:px,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:bitmap)
        let ctx = NSGraphicsContext.current!.cgContext
        ctx.scaleBy(x:CGFloat(px)/1024,y:CGFloat(px)/1024)
        let square = NSBezierPath(roundedRect:NSRect(x:94,y:94,width:836,height:836),xRadius:192,yRadius:192)
        ctx.saveGState()
        ctx.setShadow(offset:CGSize(width:0,height:-13),blur:28,color:NSColor.black.withAlphaComponent(0.38).cgColor)
        rgb(0.04,0.10,0.15).setFill(); square.fill()
        ctx.restoreGState()
        NSGradient(starting:rgb(0.16,0.29,0.33),ending:rgb(0.035,0.07,0.13))!.draw(in:square,angle:-70)
        NSColor.white.withAlphaComponent(0.17).setStroke(); square.lineWidth = 5; square.stroke()
        func card(_ x: CGFloat,_ y: CGFloat,_ angle: CGFloat,_ a: NSColor,_ b: NSColor,_ sparkle: Bool) {
            ctx.saveGState()
            ctx.translateBy(x:x,y:y); ctx.rotate(by:angle*CGFloat.pi/180)
            let rect = NSBezierPath(roundedRect:NSRect(x:-183,y:-235,width:366,height:470),xRadius:68,yRadius:68)
            ctx.saveGState()
            ctx.setShadow(offset:CGSize(width:-6,height:-15),blur:35,color:NSColor.black.withAlphaComponent(0.43).cgColor)
            b.setFill(); rect.fill(); ctx.restoreGState()
            NSGradient(starting:a,ending:b)!.draw(in:rect,angle:-65)
            NSColor.white.withAlphaComponent(0.43).setStroke(); rect.lineWidth = 5; rect.stroke()
            if sparkle {
                let path = NSBezierPath()
                path.move(to:NSPoint(x:0,y:141))
                path.curve(to:NSPoint(x:126,y:0),controlPoint1:NSPoint(x:19,y:33),controlPoint2:NSPoint(x:25,y:22))
                path.curve(to:NSPoint(x:0,y:-141),controlPoint1:NSPoint(x:25,y:-22),controlPoint2:NSPoint(x:19,y:-33))
                path.curve(to:NSPoint(x:-126,y:0),controlPoint1:NSPoint(x:-19,y:-33),controlPoint2:NSPoint(x:-25,y:-22))
                path.curve(to:NSPoint(x:0,y:141),controlPoint1:NSPoint(x:-25,y:22),controlPoint2:NSPoint(x:-19,y:33))
                path.close(); rgb(0.04,0.22,0.26).setFill(); path.fill()
            }
            ctx.restoreGState()
        }
        card(420,508,19,rgb(0.52,0.83,1),rgb(0.14,0.44,0.84),false)
        card(586,516,-11,rgb(0.66,1,0.90),rgb(0.17,0.78,0.71),true)
        NSGraphicsContext.restoreGraphicsState()
        let filename = "icon_\(base)x\(base)" + (mult == 2 ? "@2x" : "") + ".png"
        try bitmap.representation(using:.png,properties:[:])!.write(to:dir.appendingPathComponent(filename))
    }
}

func chunk(_ fourCC: String,_ body: Data) -> Data {
    var size = UInt32(body.count+8).bigEndian
    return Data(fourCC.utf8) + withUnsafeBytes(of:&size) { Data($0) } + body
}
var frames = Data()
for (base,lo,hi) in [(16,"icp4","ic11"),(32,"icp5","ic12"),(128,"ic07","ic13"),(256,"ic08","ic14"),(512,"ic09","ic10")] {
    let prefix = "icon_\(base)x\(base)"
    frames += chunk(lo,try Data(contentsOf:dir.appendingPathComponent(prefix+".png")))
    frames += chunk(hi,try Data(contentsOf:dir.appendingPathComponent(prefix+"@2x.png")))
}
try chunk("icns",frames).write(to:URL(fileURLWithPath:CommandLine.arguments[2]))
