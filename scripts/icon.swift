// Run with the output iconset directory as the only argument.
import AppKit
let output = URL(fileURLWithPath: CommandLine.arguments[1])
for size in [16, 32, 128, 256, 512] {
    for density in [1, 2] {
        let pixels = size * density
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        let graphics = NSGraphicsContext(bitmapImageRep: bitmap)!
        NSGraphicsContext.current = graphics
        graphics.cgContext.scaleBy(x: CGFloat(pixels) / 100, y: CGFloat(pixels) / 100)
        let tile = NSBezierPath(roundedRect: NSRect(x: 6, y: 6, width: 88, height: 88), xRadius: 21, yRadius: 21)
        NSGradient(starting: NSColor(srgbRed: 0.24, green: 0.25, blue: 0.25, alpha: 1),
                   ending: NSColor(srgbRed: 0.09, green: 0.10, blue: 0.11, alpha: 1))!.draw(in: tile, angle: -72)
        NSColor(srgbRed: 0.51, green: 0.40, blue: 0.31, alpha: 1).setStroke()
        tile.lineWidth = 1.4
        tile.stroke()
        let inset = NSBezierPath(roundedRect: NSRect(x: 16, y: 16, width: 68, height: 68), xRadius: 15, yRadius: 15)
        NSColor(srgbRed: 0.10, green: 0.11, blue: 0.12, alpha: 1).setFill()
        inset.fill()
        for (index, bar) in [(30, 15), (40, 34), (50, 47), (60, 30), (70, 17)].enumerated() {
            let tone = index == 2 ? NSColor(srgbRed: 0.98, green: 0.77, blue: 0.52, alpha: 1)
                : NSColor(srgbRed: 0.75, green: 0.54, blue: 0.32, alpha: 1)
            tone.setFill()
            NSBezierPath(roundedRect: NSRect(x: Double(bar.0)-2.4, y: 50-Double(bar.1)/2, width: 4.8, height: Double(bar.1)),
                         xRadius: 1.6, yRadius: 1.6).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        let suffix = density == 2 ? "@2x" : ""
        try bitmap.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
    }
}
