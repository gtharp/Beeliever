// Draws the Beeliever app icon (honey hexagon + snowflake) into an .iconset.
// Usage: swift scripts/make_icon.swift <output.iconset>
import AppKit

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset"
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)

func draw(size: CGFloat) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = size
    // Rounded-square background, dark slate gradient.
    let inset = s * 0.09
    let bg = NSBezierPath(roundedRect: NSRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset),
                          xRadius: s * 0.2, yRadius: s * 0.2)
    NSGradient(colors: [NSColor(calibratedRed: 0.13, green: 0.17, blue: 0.22, alpha: 1),
                        NSColor(calibratedRed: 0.05, green: 0.07, blue: 0.10, alpha: 1)])!
        .draw(in: bg, angle: -90)

    // Honey hexagon.
    let c = NSPoint(x: s / 2, y: s / 2)
    let r = s * 0.29
    let hex = NSBezierPath()
    for i in 0..<6 {
        let a = CGFloat(i) * .pi / 3 + .pi / 6
        let p = NSPoint(x: c.x + r * cos(a), y: c.y + r * sin(a))
        i == 0 ? hex.move(to: p) : hex.line(to: p)
    }
    hex.close()
    NSGradient(colors: [NSColor(calibratedRed: 1.0, green: 0.80, blue: 0.25, alpha: 1),
                        NSColor(calibratedRed: 0.98, green: 0.52, blue: 0.10, alpha: 1)])!
        .draw(in: hex, angle: -60)

    // Snowflake symbol in the middle.
    if let sym = NSImage(systemSymbolName: "snowflake", accessibilityDescription: nil)?
        .withSymbolConfiguration(.init(pointSize: s * 0.26, weight: .bold)) {
        let tinted = NSImage(size: sym.size, flipped: false) { rect in
            sym.draw(in: rect)
            NSColor.white.set()
            rect.fill(using: .sourceAtop)
            return true
        }
        let w = tinted.size.width, h = tinted.size.height
        tinted.draw(in: NSRect(x: c.x - w / 2, y: c.y - h / 2, width: w, height: h))
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

// Menu bar app (no Dock icon): keep crisp Retina sizes up to 512px (256@2x),
// avoiding the ~450 KB 1024px bitmap bloat in AppIcon.icns.
for base in [16, 32, 128, 256] {
    for scale in [1, 2] {
        let px = CGFloat(base * scale)
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        try! draw(size: px).write(to: URL(fileURLWithPath: "\(out)/\(name)"))
    }
}
print("wrote \(out)")
