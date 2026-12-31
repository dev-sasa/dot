import Cocoa
func png(_ px: Int, _ path: String) {
    let img = NSImage(size: NSSize(width: px, height: px), flipped: false) { r in
        // Hintergrund: dunkles abgerundetes Quadrat
        let inset = CGFloat(px) * 0.08
        let bg = NSBezierPath(roundedRect: r.insetBy(dx: inset, dy: inset), xRadius: CGFloat(px) * 0.2, yRadius: CGFloat(px) * 0.2)
        NSColor(calibratedWhite: 0.13, alpha: 1).setFill(); bg.fill()
        // grauer Punkt
        let d = CGFloat(px) * 0.34
        let dot = NSBezierPath(ovalIn: NSRect(x: r.midX - d/2, y: r.midY - d/2, width: d, height: d))
        NSColor(calibratedWhite: 0.62, alpha: 1).setFill(); dot.fill()
        return true
    }
    let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}
let dir = CommandLine.arguments[1]
for (name, px) in [("icon_16x16",16),("icon_16x16@2x",32),("icon_32x32",32),("icon_32x32@2x",64),("icon_128x128",128),("icon_128x128@2x",256),("icon_256x256",256),("icon_256x256@2x",512),("icon_512x512",512),("icon_512x512@2x",1024)] {
    png(px, "\(dir)/\(name).png")
}
