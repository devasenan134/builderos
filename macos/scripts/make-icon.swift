// Renders the BuilderOS app icon. Run: swift scripts/make-icon.swift <out-dir>
// Writes AppIcon.iconset/*.png and a 1024px PNG (also used for the Android icon).
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "build/icon")
let set = out.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)

func render(_ px: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px)
    let inset = s * 0.09                      // macOS icon grid: art inside ~82%
    let rect = NSRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let shape = NSBezierPath(roundedRect: rect, xRadius: rect.width * 0.225, yRadius: rect.width * 0.225)
    NSGradient(colors: [NSColor(red: 0.09, green: 0.082, blue: 0.075, alpha: 1),
                        NSColor(red: 0.19, green: 0.173, blue: 0.157, alpha: 1)])!.draw(in: shape, angle: 90)
    NSColor.white.withAlphaComponent(0.08).setStroke()
    shape.lineWidth = max(1, s / 256)
    shape.stroke()
    // Symbol
    let cfg = NSImage.SymbolConfiguration(pointSize: rect.width * 0.46, weight: .semibold)
        .applying(.init(paletteColors: [NSColor(red: 0.384, green: 0.816, blue: 0.776, alpha: 1)]))
    if let sym = NSImage(systemSymbolName: "hammer.fill", accessibilityDescription: nil)?.withSymbolConfiguration(cfg) {
        let sz = sym.size
        sym.draw(in: NSRect(x: rect.midX - sz.width / 2, y: rect.midY - sz.height / 2, width: sz.width, height: sz.height))
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

for (name, px) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128),
                   ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
    try! render(px).representation(using: .png, properties: [:])!.write(to: set.appendingPathComponent("icon_\(name).png"))
}
try! render(1024).representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent("icon-1024.png"))

// Android adaptive icon: only the hammer, on a 108dp canvas whose middle 72dp is what phones show.
// The dark background is drawable/ic_launcher_background.xml, so it fills whatever shape the phone uses.
func foreground(_ px: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px)
    let cfg = NSImage.SymbolConfiguration(pointSize: s * 0.31, weight: .semibold)
        .applying(.init(paletteColors: [NSColor(red: 0.384, green: 0.816, blue: 0.776, alpha: 1)]))
    if let sym = NSImage(systemSymbolName: "hammer.fill", accessibilityDescription: nil)?.withSymbolConfiguration(cfg) {
        sym.draw(in: NSRect(x: (s - sym.size.width) / 2, y: (s - sym.size.height) / 2, width: sym.size.width, height: sym.size.height))
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

for (density, px) in [("mdpi", 108), ("hdpi", 162), ("xhdpi", 216), ("xxhdpi", 324), ("xxxhdpi", 432)] {
    let dir = out.appendingPathComponent("android/mipmap-\(density)")
    try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try! foreground(px).representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent("ic_launcher_foreground.png"))
}
print("wrote \(set.path)")
