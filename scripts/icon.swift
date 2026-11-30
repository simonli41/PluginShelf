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
        NSGradient(starting: NSColor(red: 0.13, green: 0.58, blue: 0.51, alpha: 1),
                   ending: NSColor(red: 0.02, green: 0.21, blue: 0.22, alpha: 1))!.draw(in: tile, angle: -65)
        for (x, h) in [(28, 17), (39, 33), (50, 46), (61, 28), (72, 16)] {
            NSColor(white: 0.98, alpha: 1).setFill()
            NSBezierPath(roundedRect: NSRect(x: Double(x)-3, y: 53-Double(h)/2, width: 6, height: Double(h)), xRadius: 3, yRadius: 3).fill()
        }
        NSColor(red: 0.62, green: 0.91, blue: 0.70, alpha: 1).setFill()
        NSBezierPath(roundedRect: NSRect(x: 25, y: 20, width: 50, height: 4), xRadius: 2, yRadius: 2).fill()
        NSGraphicsContext.restoreGraphicsState()
        let suffix = density == 2 ? "@2x" : ""
        try bitmap.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
    }
}
