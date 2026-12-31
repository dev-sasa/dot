// Erzeugt das Hintergrundbild des Installers: ein großer, blasser grauer Punkt (transparent)
import Cocoa
let px = 600
let img = NSImage(size: NSSize(width: px, height: px), flipped: false) { r in
    let d = CGFloat(px) * 0.62
    NSColor(calibratedWhite: 0.5, alpha: 0.13).setFill()
    NSBezierPath(ovalIn: NSRect(x: -d * 0.18, y: -d * 0.18, width: d, height: d)).fill()
    return true
}
let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
