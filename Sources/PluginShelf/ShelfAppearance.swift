import RackCore
import SwiftUI

enum ShelfAppearance: String, CaseIterable, Identifiable {
    // Preserve saved choices from the preceding interface.
    case light = "浅色"
    case studio = "工作室深色"
    case system = "跟随系统"

    var id: Self { self }
    var title: String {
        switch self {
        case .light: return "象牙白"
        case .studio: return "黑面板"
        case .system: return rawValue
        }
    }
    var scheme: ColorScheme? {
        switch self {
        case .light: return .light
        case .studio: return .dark
        case .system: return nil
        }
    }
}

struct ShelfPalette {
    let dark: Bool

    init(_ scheme: ColorScheme) { dark = scheme == .dark }

    var canvas: Color { dark ? Color(hex: 0x26221E) : Color(hex: 0xE2D9CB) }
    var panel: Color { dark ? Color(hex: 0x302A25) : Color(hex: 0xF7F1E6) }
    var inset: Color { dark ? Color(hex: 0x211D1A) : Color(hex: 0xE9DFCE) }
    var plateTop: Color { dark ? Color(hex: 0x3D3630) : Color(hex: 0xF9F3E8) }
    var plateBottom: Color { dark ? Color(hex: 0x2B2521) : Color(hex: 0xE7DBCA) }
    var bezel: Color { dark ? Color(hex: 0x575044) : Color(hex: 0xB6A58C) }
    var ink: Color { dark ? Color(hex: 0xF0E5D4) : Color(hex: 0x30271F) }
    var muted: Color { dark ? Color(hex: 0xBDB2A3) : Color(hex: 0x675A4C) }
    var accent: Color { dark ? Color(hex: 0xD7B284) : Color(hex: 0x725031) }
    var green: Color { dark ? Color(hex: 0xB3BF9B) : Color(hex: 0x425C47) }
    var oxblood: Color { dark ? Color(hex: 0xDDB29F) : Color(hex: 0x75453A) }
    var walnutInk: Color { Color(hex: 0xF2E4D2) }
    var walnutMuted: Color { Color(hex: 0xD6C3AB) }
    var brassInk: Color { Color(hex: 0x302318) }

    func kind(_ kind: PluginKind) -> Color {
        switch kind {
        case .effect: return accent
        case .instrument: return green
        case .midi, .mixed: return oxblood
        case .unknown: return muted
        }
    }

    func kindSymbol(_ kind: PluginKind) -> String {
        switch kind {
        case .effect: return "dial.medium"
        case .instrument: return "pianokeys"
        case .midi: return "music.note.list"
        case .mixed: return "square.stack"
        case .unknown: return "waveform"
        }
    }
}

private extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
    }
}

struct ShelfPlate: View {
    let palette: ShelfPalette

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 5)
        shape.fill(LinearGradient(colors: [palette.plateTop, palette.plateBottom], startPoint: .top, endPoint: .bottom))
            .overlay {
                shape.strokeBorder(palette.bezel)
            }
            .overlay {
                shape.inset(by: 1).strokeBorder(.white.opacity(palette.dark ? 0.09 : 0.48))
            }
            .shadow(color: .black.opacity(0.10), radius: 1, y: 1)
    }
}

struct ShelfWalnut: View {
    var body: some View {
        LinearGradient(colors: [Color(hex: 0x533A2D), Color(hex: 0x382922)], startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay {
                Canvas { context, size in
                    guard size.width > 0 && size.height > 0 else { return }
                    for index in 0..<38 {
                        let x = size.width * Double(index) / 37
                        let offset = Double(index % 5 - 2) * 2.2
                        var grain = Path()
                        grain.move(to: CGPoint(x: x, y: 0))
                        grain.addCurve(to: CGPoint(x: x + offset, y: size.height),
                                       control1: CGPoint(x: x - offset, y: size.height * 0.34),
                                       control2: CGPoint(x: x + offset * 2, y: size.height * 0.72))
                        context.stroke(grain, with: .color(index.isMultiple(of: 3) ? .white.opacity(0.035) : .black.opacity(0.09)),
                                       lineWidth: index.isMultiple(of: 4) ? 2 : 0.6)
                    }
                }
            }
            .overlay(alignment: .trailing) {
                Rectangle().fill(.black.opacity(0.48)).frame(width: 2)
            }
            .accessibilityHidden(true)
    }
}

struct ShelfMark: View {
    private let heights = [6.0, 13.0, 19.0, 12.0, 7.0]

    var body: some View {
        HStack(spacing: 2.5) {
            ForEach(heights.indices, id: \.self) { index in
                RoundedRectangle(cornerRadius: 0.6)
                    .fill(Color(hex: 0x493525))
                    .frame(width: 2.3, height: heights[index])
            }
        }
        .frame(width: 33, height: 33)
        .background {
            RoundedRectangle(cornerRadius: 5).fill(LinearGradient(colors: [Color(hex: 0xE5C697), Color(hex: 0xB58F62)],
                                                                    startPoint: .top, endPoint: .bottom))
        }
        .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(Color(hex: 0xF2D7AA).opacity(0.5)) }
        .shadow(color: .black.opacity(0.35), radius: 1, y: 1)
        .accessibilityHidden(true)
    }
}

struct ShelfKeyStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var scheme

    var active = false
    var prominent = false

    func makeBody(configuration: Configuration) -> some View {
        let palette = ShelfPalette(scheme)
        let locked = !isEnabled
        let pressed = configuration.isPressed || active
        let brass = prominent && !locked
        let fill = face(palette, pressed: pressed, brass: brass)
        let shape = RoundedRectangle(cornerRadius: 4)
        configuration.label
            .font(.system(size: prominent ? 12 : 11, weight: prominent ? .semibold : .medium))
            .foregroundStyle(locked ? palette.muted : brass ? palette.brassInk : palette.ink)
            .padding(.horizontal, prominent ? 13 : 8)
            .frame(height: prominent ? 31 : 25)
            .background {
                shape.fill(fill)
                    .overlay { shape.strokeBorder(brass ? Color(hex: 0xA57F55) : palette.bezel) }
                    .overlay { shape.inset(by: 1).strokeBorder(.white.opacity(pressed ? 0.06 : 0.27)) }
                    .shadow(color: .black.opacity(pressed || locked ? 0 : 0.16), radius: 1, y: 1)
            }
            .opacity(locked ? 0.62 : 1)
    }

    private func face(_ palette: ShelfPalette, pressed: Bool, brass: Bool) -> LinearGradient {
        let colors: [Color]
        if brass {
            colors = [Color(hex: 0xE3C49A), Color(hex: 0xB89163)]
        } else if pressed {
            colors = [palette.inset, palette.plateBottom]
        } else {
            colors = [palette.plateTop, palette.plateBottom]
        }
        return LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)
    }
}

struct ShelfFormatBadge: View {
    @Environment(\.colorScheme) private var scheme
    let format: Format

    var body: some View {
        let palette = ShelfPalette(scheme)
        Text(format.rawValue).font(.system(size: 10, weight: .semibold))
            .foregroundStyle(palette.muted)
    }
}
