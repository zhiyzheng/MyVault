import AppKit
let folder = "build/MyVault.iconset"
try FileManager.default.createDirectory(atPath:folder,withIntermediateDirectories:true)
for n in [16,32,128,256,512] {
    for s in 1...2 {
        let px=n*s
        let b=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:px,pixelsHigh:px,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:b)
        let c=NSGraphicsContext.current!.cgContext
        let f=CGFloat(px)/1024;c.scaleBy(x:f,y:f)
        let p=NSBezierPath(roundedRect:NSRect(x:85,y:85,width:854,height:854),xRadius:195,yRadius:195)
        NSGradient(colors:[NSColor(red:0.02,green:0.72,blue:0.63,alpha:1),NSColor(red:0.02,green:0.18,blue:0.31,alpha:1)])!.draw(in:p,angle:-65)
        NSColor.white.set()
        let sh=NSBezierPath(roundedRect:NSRect(x:371,y:410,width:282,height:358),xRadius:141,yRadius:141)
        sh.lineWidth=65;sh.stroke()
        NSBezierPath(roundedRect:NSRect(x:263,y:250,width:498,height:335),xRadius:78,yRadius:78).fill()
        NSColor(red:0.02,green:0.35,blue:0.4,alpha:1).set()
        NSBezierPath(ovalIn:NSRect(x:456,y:404,width:112,height:112)).fill()
        NSBezierPath(roundedRect:NSRect(x:484,y:320,width:56,height:120),xRadius:26,yRadius:26).fill()
        let name=folder+"/icon_\(n)x\(n)"+(s==2 ? "@2x":"")+".png"
        try b.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:name))
    }
}
