import SwiftUI

enum ShelfMetalFinish {
    case aluminum, blackened, brass

    var reflection: Gradient {
        switch self {
        case .aluminum:
            return Gradient(stops: [
                .init(color: Color(hex: 0xAC9D89), location: 0),
                .init(color: Color(hex: 0xEEE5D5), location: 0.035),
                .init(color: Color(hex: 0xD7CBBB), location: 0.24),
                .init(color: Color(hex: 0xC7B8A3), location: 0.48),
                .init(color: Color(hex: 0xE7DDCD), location: 0.72),
                .init(color: Color(hex: 0xCFBEAA), location: 0.95),
                .init(color: Color(hex: 0xAD9B83), location: 1),
            ])
        case .blackened:
            return Gradient(stops: [
                .init(color: Color(hex: 0x211D19), location: 0),
                .init(color: Color(hex: 0x655B4E), location: 0.035),
                .init(color: Color(hex: 0x483F35), location: 0.22),
                .init(color: Color(hex: 0x302A24), location: 0.50),
                .init(color: Color(hex: 0x514538), location: 0.74),
                .init(color: Color(hex: 0x302821), location: 0.96),
                .init(color: Color(hex: 0x1F1916), location: 1),
            ])
        case .brass:
            return Gradient(stops: [
                .init(color: Color(hex: 0xD9B382), location: 0),
                .init(color: Color(hex: 0xF3D8B0), location: 0.12),
                .init(color: Color(hex: 0xD7B380), location: 0.44),
                .init(color: Color(hex: 0xE0BA85), location: 0.70),
                .init(color: Color(hex: 0xAE804D), location: 1),
            ])
        }
    }

    var edge: Color {
        switch self {
        case .aluminum: return Color(hex: 0x8A7C68)
        case .blackened: return Color(hex: 0x282019)
        case .brass: return Color(hex: 0x8D613D)
        }
    }
}

struct ShelfMetalFace: View {
    let finish: ShelfMetalFinish
    var radius: CGFloat = 5
    var recessed = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius)
        shape.fill(LinearGradient(gradient: finish.reflection, startPoint: .top, endPoint: .bottom))
            .overlay {
                BrushedMetalGrain(strength: finish == .blackened ? 0.9 : 0.76)
                    .clipShape(shape)
            }
            .overlay {
                LinearGradient(stops: [
                    .init(color: .clear, location: 0.09),
                    .init(color: .white.opacity(finish == .blackened ? 0.075 : 0.19), location: 0.43),
                    .init(color: .clear, location: 0.71),
                ], startPoint: .topLeading, endPoint: .bottomTrailing)
                .clipShape(shape)
            }
            .overlay {
                if recessed {
                    shape.fill(LinearGradient(colors: [.black.opacity(0.25), .black.opacity(0.06), .clear],
                                              startPoint: .top, endPoint: .bottom))
                }
            }
            .overlay { shape.strokeBorder(finish.edge) }
            .overlay {
                shape.inset(by: 1).strokeBorder(
                    LinearGradient(colors: recessed ? [.black.opacity(0.35), .white.opacity(0.46)]
                                                    : [.white.opacity(0.75), .clear, .black.opacity(0.33)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                )
            }
            .shadow(color: .black.opacity(recessed ? 0 : 0.21), radius: 1.3, y: 1.2)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }
}

private struct BrushedMetalGrain: View {
    let strength: Double

    var body: some View {
        Canvas { context, size in
            guard size.width > 0, size.height > 0 else { return }
            // Horizontal, irregular-length marks keep the finish anchored as the panel resizes.
            for line in 0..<Int(size.height * 1.85) {
                let y = Double(line) / 1.85 + tone(line, salt: 13) * 0.31
                let light = tone(line, salt: 41) < 0.49
                let weight = (0.017 + pow(tone(line, salt: 109), 2) * 0.22) * strength
                var scratch = Path()
                scratch.move(to: CGPoint(x: -1, y: y))
                scratch.addLine(to: CGPoint(x: size.width + 1, y: y))
                context.stroke(scratch, with: .color((light ? Color.white : Color.black).opacity(weight * 0.75)),
                               lineWidth: 0.47 + tone(line, salt: 67) * 0.40)

                if line.isMultiple(of: 3) {
                    let start = size.width * tone(line, salt: 7)
                    let length = size.width * (0.1 + tone(line, salt: 29) * 0.36)
                    var streak = Path()
                    streak.move(to: CGPoint(x: start, y: y + 0.25))
                    streak.addLine(to: CGPoint(x: start + length, y: y + 0.25))
                    context.stroke(streak, with: .color(.white.opacity(weight * 0.52)), lineWidth: 0.52)
                }
            }
        }
    }

    private func tone(_ line: Int, salt: Int) -> Double {
        var bits = UInt32(truncatingIfNeeded: line &* 7919 &+ salt)
        bits ^= bits >> 16
        bits = bits &* 0x7feb352d
        bits ^= bits >> 15
        bits = bits &* 0x846ca68b
        bits ^= bits >> 16
        return Double(bits & 1023) / 1023
    }
}

struct ShelfRecess: ViewModifier {
    let palette: ShelfPalette
    var radius: CGFloat = 5

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius)
        content
            .overlay(alignment: .top) {
                LinearGradient(colors: [.black.opacity(palette.dark ? 0.37 : 0.19), .clear],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: 6)
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
            }
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(LinearGradient(colors: [palette.bezel, palette.bezel, .white.opacity(palette.dark ? 0.21 : 0.69)],
                                                  startPoint: .top, endPoint: .bottom)).allowsHitTesting(false)
            }
    }
}
