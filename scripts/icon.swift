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
        NSGradient(starting: NSColor(srgbRed: 0.42, green: 0.28, blue: 0.19, alpha: 1),
                   ending: NSColor(srgbRed: 0.20, green: 0.13, blue: 0.10, alpha: 1))!.draw(in: tile, angle: -72)
        let inset = NSBezierPath(roundedRect: NSRect(x: 17, y: 17, width: 66, height: 66), xRadius: 13, yRadius: 13)
        NSGradient(starting: NSColor(srgbRed: 0.95, green: 0.87, blue: 0.73, alpha: 1),
                   ending: NSColor(srgbRed: 0.70, green: 0.54, blue: 0.36, alpha: 1))!.draw(in: inset, angle: -90)
        NSColor(srgbRed: 0.98, green: 0.90, blue: 0.74, alpha: 0.75).setStroke()
        inset.lineWidth = 1.4
        inset.stroke()
        NSColor(srgbRed: 0.28, green: 0.19, blue: 0.13, alpha: 1).setFill()
        let bars: [(CGFloat, CGFloat)] = [(31, 14), (40.5, 27), (50, 38), (59.5, 24), (69, 15)]
        for (x, height) in bars {
            NSBezierPath(roundedRect: NSRect(x: x-2.1, y: 50-height/2, width: 4.2, height: height),
                         xRadius: 1.3, yRadius: 1.3).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        let suffix = density == 2 ? "@2x" : ""
        try bitmap.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
    }
}
