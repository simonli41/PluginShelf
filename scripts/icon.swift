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

private func circle(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat) -> CGPath {
    CGPath(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2), transform: nil)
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

    func tile() {
        let backing = rounded(99, 99, 826, 826, 182)
        raised(backing, 0x092835, offset: -13, blur: 27, opacity: 0.35)
        gradient(backing, [(0, 0x247188), (0.47, 0x154E65), (1, 0x112C42)],
                 from: CGPoint(x: 227, y: 925), to: CGPoint(x: 830, y: 92))
        if !small {
            stroke(rounded(102, 102, 820, 820, 179), color(0xB3F4FC, alpha: 0.23), width: 4)
        }
    }

    func enclosure() {
        let body = rounded(177, 249, 670, 441, 69)
        raised(body, 0x172930, offset: -19, blur: 29, opacity: 0.61)

        let roof = CGMutablePath()
        roof.move(to: CGPoint(x: 177, y: 619))
        roof.addQuadCurve(to: CGPoint(x: 190, y: 668), control: CGPoint(x: 177, y: 650))
        roof.addLine(to: CGPoint(x: 233, y: 733))
        roof.addQuadCurve(to: CGPoint(x: 274, y: 750), control: CGPoint(x: 246, y: 750))
        roof.addLine(to: CGPoint(x: 750, y: 750))
        roof.addQuadCurve(to: CGPoint(x: 791, y: 733), control: CGPoint(x: 778, y: 750))
        roof.addLine(to: CGPoint(x: 834, y: 668))
        roof.addQuadCurve(to: CGPoint(x: 847, y: 619), control: CGPoint(x: 847, y: 650))
        roof.closeSubpath()
        gradient(roof, [(0, 0xD6E1DF), (0.30, 0x899EA2), (1, 0x536E76)],
                 from: CGPoint(x: 445, y: 750), to: CGPoint(x: 585, y: 626))
        if !small {
            stroke(roof, color(0xB9D6DB, alpha: 0.82), width: 4)
        }

        gradient(body, [(0, 0xB8C9CC), (0.58, 0x687F85), (1, 0x3B525D)],
                 from: CGPoint(x: 460, y: 690), to: CGPoint(x: 565, y: 249))
        let face = rounded(191, 276, 642, 399, 58)
        gradient(face, [(0, 0xF1EEE1), (0.31, 0xD9DFDA), (0.72, 0xACBCBB), (1, 0x819A9D)],
                 from: CGPoint(x: 288, y: 674), to: CGPoint(x: 795, y: 264))

        if !small {
            context.saveGState()
            context.addPath(face)
            context.clip()
            for y in stride(from: 277, to: 675, by: 3) {
                let sheen = (y * 37 % 19) < 9
                let alpha = CGFloat((y * 71 % 11) + 2) / 185
                context.setFillColor(color(sheen ? 0xFFFFFF : 0x364A52, alpha: alpha))
                context.fill(CGRect(x: 191, y: CGFloat(y), width: 642, height: 1.35))
            }
            context.restoreGState()
            stroke(rounded(193, 278, 638, 395, 56), color(0xF8FFF8, alpha: 0.65), width: 3.8)
            fill(rounded(310, 311, 403, 8, 4), color(0x496267, alpha: 0.68))
        }
    }

    func meter() {
        let bezel = rounded(221, 363, 401, 240, 39)
        gradient(bezel, [(0, 0x485C61), (0.65, 0x738C8F), (1, 0xEDF3E8)],
                 from: CGPoint(x: 408, y: 603), to: CGPoint(x: 474, y: 363))
        let glass = rounded(231, 374, 381, 218, 30)
        gradient(glass, [(0, 0x172B33), (0.46, 0x11262D), (1, 0x08191F)],
                 from: CGPoint(x: 371, y: 592), to: CGPoint(x: 484, y: 374))

        if !small {
            for y in [421, 483, 545] {
                fill(rounded(251, CGFloat(y), 341, 2, 1), color(0x74959C, alpha: 0.23))
            }
            stroke(rounded(233, 376, 377, 214, 28), color(0x9EC8CB, alpha: 0.30), width: 3)
        }

        let pulse = CGMutablePath()
        pulse.move(to: CGPoint(x: 263, y: 479))
        if small {
            pulse.addLine(to: CGPoint(x: 322, y: 479))
            pulse.addLine(to: CGPoint(x: 371, y: 544))
            pulse.addLine(to: CGPoint(x: 447, y: 424))
            pulse.addLine(to: CGPoint(x: 500, y: 479))
        } else {
            pulse.addLine(to: CGPoint(x: 301, y: 479))
            pulse.addCurve(to: CGPoint(x: 368, y: 496), control1: CGPoint(x: 333, y: 479), control2: CGPoint(x: 339, y: 565))
            pulse.addCurve(to: CGPoint(x: 426, y: 467), control1: CGPoint(x: 391, y: 439), control2: CGPoint(x: 396, y: 411))
            pulse.addCurve(to: CGPoint(x: 485, y: 497), control1: CGPoint(x: 451, y: 520), control2: CGPoint(x: 465, y: 536))
            pulse.addQuadCurve(to: CGPoint(x: 523, y: 479), control: CGPoint(x: 495, y: 479))
        }
        pulse.addLine(to: CGPoint(x: 579, y: 479))

        if !small {
            stroke(pulse, color(0xFDAA00, alpha: 0.14), width: 35)
            stroke(pulse, color(0xFDAA00, alpha: 0.36), width: 24)
        }
        stroke(pulse, color(small ? 0xFFBA4C : 0xFFD186), width: small ? 44 : 14)
    }

    func dial() {
        let bezel = circle(716, 483, 88)
        gradient(bezel, [(0, 0x567174), (0.52, 0x879E9B), (1, 0xE7ECDD)],
                 from: CGPoint(x: 657, y: 547), to: CGPoint(x: 772, y: 405))
        fill(circle(716, 483, 76), color(0x194553))
        let knob = circle(716, 491, 68)
        gradient(knob, [(0, 0x61CAD4), (0.49, 0x168397), (1, 0x085367)],
                 from: CGPoint(x: 680, y: 541), to: CGPoint(x: 762, y: 425))
        let tick = CGMutablePath()
        tick.move(to: CGPoint(x: 723, y: 503))
        tick.addLine(to: CGPoint(x: 745, y: 531))
        stroke(tick, color(0xE5F6E9), width: small ? 23 : 10)

        if !small {
            stroke(circle(716, 491, 67), color(0x7FDFE2, alpha: 0.66), width: 3.5)
            fill(circle(716, 348, 8), color(0x3B5D62))
            fill(circle(716, 350, 5), color(0xFDB853))
        }
    }

    func draw() {
        let scale = CGFloat(pixels) / 1024
        context.scaleBy(x: scale, y: scale)
        tile()
        enclosure()
        meter()
        dial()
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
