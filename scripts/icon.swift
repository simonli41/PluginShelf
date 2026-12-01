// Draw the original app icon at each macOS iconset size in sRGB.
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

private func color(_ rgb: UInt32, alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((rgb >> 16) & 255) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, alpha: alpha)
}

private func rounded(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: CGRect(x: x, y: y, width: width, height: height),
           cornerWidth: radius, cornerHeight: radius, transform: nil)
}

private struct Icon {
    let context: CGContext
    let pixels: Int
    var small: Bool { pixels <= 32 }

    func fill(_ path: CGPath, _ tint: CGColor) {
        context.setFillColor(tint)
        context.addPath(path)
        context.fillPath()
    }

    func stroke(_ path: CGPath, _ tint: CGColor, width: CGFloat) {
        context.setStrokeColor(tint)
        context.setLineWidth(width)
        context.setLineJoin(.round)
        context.setLineCap(.round)
        context.addPath(path)
        context.strokePath()
    }

    func gradient(_ path: CGPath, _ stops: [(CGFloat, UInt32)], from start: CGPoint, to end: CGPoint) {
        let colors = stops.map { color($0.1) } as CFArray
        let locations = stops.map(\.0)
        let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: locations)!
        context.saveGState()
        context.addPath(path)
        context.clip()
        context.drawLinearGradient(gradient, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        context.restoreGState()
    }

    func raised(_ path: CGPath, _ tint: UInt32, offset: CGFloat, blur: CGFloat, opacity: CGFloat) {
        context.saveGState()
        if !small {
            context.setShadow(offset: CGSize(width: 0, height: offset), blur: blur, color: color(0x010E14, alpha: opacity))
        }
        fill(path, color(tint))
        context.restoreGState()
    }

    func draw() {
        let scale = CGFloat(pixels) / 1024
        context.scaleBy(x: scale, y: scale)
        let tile = rounded(98, 98, 828, 828, 188)
        raised(tile, 0x161A44, offset: -12, blur: 27, opacity: 0.35)
        gradient(tile, [(0, 0x91DBEF), (0.36, 0x536CC4), (0.72, 0x4A459F), (1, 0x262B65)],
                 from: CGPoint(x: 160, y: 915), to: CGPoint(x: 845, y: 98))
        if !small {
            context.saveGState()
            context.addPath(tile)
            context.clip()
            for i in 0..<17 {
                let t = CGFloat(i) / 16
                let trace = CGMutablePath()
                trace.move(to: CGPoint(x: 80, y: 660 + t * 115))
                trace.addCurve(to: CGPoint(x: 956, y: 376 - t * 110),
                               control1: CGPoint(x: 320, y: 1030 - t * 95),
                               control2: CGPoint(x: 635, y: 185 + t * 165))
                stroke(trace, color(0xEEFAFF, alpha: 0.16), width: 2.5)
            }
            context.restoreGState()
            stroke(rounded(101, 101, 822, 822, 185), color(0xE2F8FF, alpha: 0.7), width: 4)
        }

        let face = rounded(187, 276, 650, 472, 122)
        fill(face, color(0x222553, alpha: 0.34))
        stroke(face, color(0xE2F4FF, alpha: small ? 0.54 : 0.41), width: small ? 14 : 7)
        let heights: [CGFloat] = [68, 145, 246, 312, 192, 257, 105]
        for (index, height) in heights.enumerated() {
            let x = 289 + CGFloat(index) * 67
            let bar = rounded(x, 512 - height / 2, 44, height, 22)
            if !small { raised(bar, 0xAFD3F0, offset: -5, blur: 8, opacity: 0.28) }
            gradient(bar, [(0, 0xFFFFFF), (1, 0xCDE9FF)],
                     from: CGPoint(x: x, y: 670), to: CGPoint(x: x + 44, y: 355))
        }
    }

}

let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
for size in [16, 32, 128, 256, 512] {
    for density in [1, 2] {
        let pixels = size * density
        let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                                space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        Icon(context: context, pixels: pixels).draw()
        let suffix = density == 2 ? "@2x" : ""
        let target = output.appendingPathComponent("icon_\(size)x\(size)\(suffix).png")
        let png = CGImageDestinationCreateWithURL(target as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(png, context.makeImage()!, nil)
        precondition(CGImageDestinationFinalize(png), "Could not write " + target.path)
    }
}
