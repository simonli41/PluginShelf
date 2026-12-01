import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

private func color(_ rgb: UInt32, opacity: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((rgb >> 16) & 255) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, alpha: opacity)
}

private func rounded(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: CGRect(x: x, y: y, width: width, height: height),
           cornerWidth: radius, cornerHeight: radius, transform: nil)
}

private struct InstallerIcon {
    let context: CGContext
    let pixels: Int
    var compact: Bool { pixels <= 32 }

    func gradient(_ shape: CGPath, _ top: UInt32, _ bottom: UInt32, from: CGFloat, to: CGFloat) {
        let fill = CGGradient(colorsSpace: colorSpace, colors: [color(top), color(bottom)] as CFArray, locations: nil)!
        context.saveGState()
        context.addPath(shape)
        context.clip()
        context.drawLinearGradient(fill, start: CGPoint(x: 360, y: from), end: CGPoint(x: 630, y: to),
                                   options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        context.restoreGState()
    }

    func stroke(_ shape: CGPath, _ tint: CGColor, width: CGFloat) {
        context.setLineWidth(width)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.setStrokeColor(tint)
        context.addPath(shape)
        context.strokePath()
    }

    func fill(_ shape: CGPath, _ tint: CGColor) {
        context.setFillColor(tint)
        context.addPath(shape)
        context.fillPath()
    }

    func draw() {
        let scale = CGFloat(pixels) / 1024
        context.scaleBy(x: scale, y: scale)
        let tile = rounded(97, 97, 830, 830, 185)
        if !compact {
            context.saveGState()
            context.setShadow(offset: CGSize(width: 0, height: -13), blur: 28, color: color(0x22142B, opacity: 0.36))
            fill(tile, color(0x4B3056))
            context.restoreGState()
        }
        gradient(tile, 0x946397, 0x462B52, from: 931, to: 97)
        if !compact {
            stroke(rounded(100, 100, 824, 824, 182), color(0xF6E0F6, opacity: 0.38), width: 4)
        }

        let body = rounded(206, 249, 612, 248, 61)
        if !compact {
            context.saveGState()
            context.setShadow(offset: CGSize(width: 0, height: -24), blur: 30, color: color(0x261833, opacity: 0.63))
            fill(body, color(0x3D2849))
            context.restoreGState()
        }
        let rim = CGMutablePath()
        rim.move(to: CGPoint(x: 206, y: 464))
        rim.addLine(to: CGPoint(x: 260, y: 566))
        rim.addQuadCurve(to: CGPoint(x: 288, y: 583), control: CGPoint(x: 270, y: 583))
        rim.addLine(to: CGPoint(x: 736, y: 583))
        rim.addQuadCurve(to: CGPoint(x: 764, y: 566), control: CGPoint(x: 754, y: 583))
        rim.addLine(to: CGPoint(x: 818, y: 464))
        rim.closeSubpath()
        gradient(rim, 0xE5D7EB, 0xA486B4, from: 583, to: 460)

        let opening = CGMutablePath()
        opening.move(to: CGPoint(x: 276, y: 477))
        opening.addLine(to: CGPoint(x: 306, y: 544))
        opening.addLine(to: CGPoint(x: 718, y: 544))
        opening.addLine(to: CGPoint(x: 748, y: 477))
        opening.closeSubpath()
        gradient(opening, 0x382644, 0x644D79, from: 544, to: 474)
        gradient(body, 0xF1E6F1, 0xB695BD, from: 496, to: 249)
        if !compact {
            stroke(rounded(209, 252, 606, 242, 58), color(0xFFF7FF, opacity: 0.64), width: 4)
        }
        gradient(rounded(421, 328, 182, 43, 21), 0x785E84, 0x9B7DA5, from: 371, to: 328)

        let arrow = CGMutablePath()
        arrow.move(to: CGPoint(x: 512, y: 748))
        arrow.addLine(to: CGPoint(x: 512, y: 532))
        arrow.move(to: CGPoint(x: 421, y: 620))
        arrow.addLine(to: CGPoint(x: 512, y: 529))
        arrow.addLine(to: CGPoint(x: 603, y: 620))
        if !compact { stroke(arrow, color(0x352747, opacity: 0.43), width: 75) }
        stroke(arrow, color(compact ? 0xD5DFFF : 0xB0BDEB), width: compact ? 83 : 59)
    }
}

let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                                space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        InstallerIcon(context: context, pixels: pixels).draw()
        let suffix = scale == 2 ? "@2x" : ""
        let target = output.appendingPathComponent("icon_\(size)x\(size)\(suffix).png")
        let png = CGImageDestinationCreateWithURL(target as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(png, context.makeImage()!, nil)
        precondition(CGImageDestinationFinalize(png), "Could not write " + target.path)
    }
}
