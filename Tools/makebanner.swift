// Erzeugt das README-Bild:  makebanner <ausgabe.png> [breite hoehe]   (Standard 1600x700)
import Cocoa

let args = CommandLine.arguments
let W: CGFloat = args.count > 3 ? CGFloat(Double(args[2]) ?? 1600) : 1600
let H: CGFloat = args.count > 3 ? CGFloat(Double(args[3]) ?? 700) : 700
let img = NSImage(size: NSSize(width: W, height: H), flipped: false) { r in
    // Hintergrund
    NSGradient(starting: NSColor(calibratedRed: 0.09, green: 0.10, blue: 0.13, alpha: 1),
               ending: NSColor(calibratedRed: 0.15, green: 0.16, blue: 0.20, alpha: 1))!.draw(in: r, angle: -35)
    // Inhalt (Entwurf 1600x700) mittig platzieren, falls das Bild ein anderes Format hat
    let t = NSAffineTransform(); t.translateX(by: (W - 1600) / 2, yBy: (H - 700) / 2); t.concat()

    func text(_ s: String, _ x: CGFloat, _ y: CGFloat, size: CGFloat, weight: NSFont.Weight = .regular,
              color: NSColor = .white, align: NSTextAlignment = .left, width: CGFloat = 900) {
        let p = NSMutableParagraphStyle(); p.alignment = align
        let a: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size, weight: weight),
                                                .foregroundColor: color, .paragraphStyle: p]
        (s as NSString).draw(in: NSRect(x: x, y: y, width: width, height: size * 1.4), withAttributes: a)
    }
    func dot(_ cx: CGFloat, _ cy: CGFloat, _ d: CGFloat, _ c: NSColor, ring: Bool = false) {
        let rect = NSRect(x: cx - d/2, y: cy - d/2, width: d, height: d)
        let p = NSBezierPath(ovalIn: ring ? rect.insetBy(dx: d*0.06, dy: d*0.06) : rect)
        if ring { p.lineWidth = d * 0.1; c.setStroke(); p.stroke() } else { c.setFill(); p.fill() }
    }

    // App-Symbol
    let icon = NSRect(x: 110, y: 400, width: 200, height: 200)
    NSColor(calibratedWhite: 0.13, alpha: 1).setFill()
    NSBezierPath(roundedRect: icon, xRadius: 46, yRadius: 46).fill()
    NSColor(calibratedWhite: 1, alpha: 0.08).setStroke()
    let b = NSBezierPath(roundedRect: icon.insetBy(dx: 1, dy: 1), xRadius: 46, yRadius: 46); b.lineWidth = 2; b.stroke()
    dot(icon.midX, icon.midY, 70, NSColor(calibratedWhite: 0.62, alpha: 1))

    // Titel
    text("Dot", 350, 495, size: 120, weight: .bold)
    text("The answer, quietly in your menu bar.", 354, 440, size: 38, weight: .regular,
         color: NSColor(calibratedWhite: 0.72, alpha: 1))

    // Mock-Menüleiste
    let bar = NSRect(x: 110, y: 270, width: 1380, height: 70)
    NSColor(calibratedWhite: 0.05, alpha: 0.85).setFill()
    NSBezierPath(roundedRect: bar, xRadius: 18, yRadius: 18).fill()
    let gray = NSColor(calibratedWhite: 0.55, alpha: 1)
    text("Select a question, press ⌃⌥⌘L", 140, 288, size: 30, color: gray)
    // Symbole der Menüleiste (Platzhalter)
    for (i, w) in [44, 34, 46].enumerated() {
        let x = 1000 + CGFloat(i) * 80
        gray.withAlphaComponent(0.55).setFill()
        NSBezierPath(roundedRect: NSRect(x: x, y: 292, width: CGFloat(w), height: 24), xRadius: 6, yRadius: 6).fill()
    }
    dot(1275, 305, 24, NSColor.systemGreen.withAlphaComponent(0.8))
    text("B, C", 1296, 288, size: 30, weight: .semibold, color: NSColor(calibratedWhite: 0.85, alpha: 1), width: 120)
    text("14:02", 1400, 288, size: 30, color: gray, width: 100)

    // Zustände
    let states: [(String, NSColor, Bool)] = [
        ("ready", .systemGray, false), ("answer", .systemGreen, false), ("error", .systemRed, false),
        ("same question", .systemYellow, false), ("paused", .systemGray, true), ("Caps Lock on", .systemPurple, false)]
    let slot = (W - 220) / CGFloat(states.count)
    for (i, s) in states.enumerated() {
        let cx = 110 + slot * (CGFloat(i) + 0.5)
        dot(cx, 160, 46, s.1.withAlphaComponent(0.9), ring: s.2)
        text(s.0, cx - slot/2, 84, size: 28, color: NSColor(calibratedWhite: 0.7, alpha: 1), align: .center, width: slot)
    }
    return true
}
let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
