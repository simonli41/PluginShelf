import RackCore
import SwiftUI

enum ShelfAppearance: String, CaseIterable, Identifiable {
    case studio = "工作室深色"
    case light = "浅色"
    case system = "跟随系统"

    var id: Self { self }
    var scheme: ColorScheme? {
        switch self {
        case .studio: return .dark
        case .light: return .light
        case .system: return nil
        }
    }
}

struct ShelfPalette {
    let dark: Bool

    init(_ scheme: ColorScheme) { dark = scheme == .dark }

    var canvas: Color { dark ? Color(hex: 0x15181B) : Color(hex: 0xF0F1EE) }
    var panel: Color { dark ? Color(hex: 0x1D2227) : Color(hex: 0xFBFBF8) }
    var inset: Color { dark ? Color(hex: 0x181C20) : Color(hex: 0xF0F0EB) }
    var bezel: Color { dark ? Color(hex: 0x343B42) : Color(hex: 0xD9DBD3) }
    var ink: Color { dark ? Color(hex: 0xF0F2F3) : Color(hex: 0x23292C) }
    var muted: Color { dark ? Color(hex: 0xA7B0B7) : Color(hex: 0x525D61) }
    var accent: Color { dark ? Color(hex: 0xF1BD75) : Color(hex: 0x87521D) }
    var teal: Color { dark ? Color(hex: 0x83CFC0) : Color(hex: 0x246E64) }
    var violet: Color { dark ? Color(hex: 0xC2B4ED) : Color(hex: 0x675096) }
    var accentInk: Color { dark ? Color(hex: 0x281C0D) : .white }

    func kind(_ kind: PluginKind) -> Color {
        switch kind {
        case .effect: return accent
        case .instrument: return teal
        case .midi, .mixed: return violet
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

struct ShelfMark: View {
    private let heights = [6.0, 14.0, 20.0, 12.0, 7.0]

    var body: some View {
        HStack(alignment: .center, spacing: 2.5) {
            ForEach(heights.indices, id: \.self) { index in
                RoundedRectangle(cornerRadius: 0.8)
                    .fill(index == 2 ? Color(hex: 0xF4C486) : Color(hex: 0xBA8750))
                    .frame(width: 2.3, height: heights[index])
            }
        }
        .frame(width: 36, height: 36)
        .background(Color(hex: 0x24221E), in: .rect(cornerRadius: 9))
        .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(Color(hex: 0x695039), lineWidth: 1) }
        .accessibilityHidden(true)
    }
}

struct ShelfActionStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var scheme

    func makeBody(configuration: Configuration) -> some View {
        let palette = ShelfPalette(scheme)
        configuration.label.font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 13).frame(height: 31)
            .foregroundStyle(isEnabled ? palette.accentInk : palette.muted)
            .background(isEnabled ? palette.accent.opacity(configuration.isPressed ? 0.76 : 1) : palette.inset,
                        in: .rect(cornerRadius: 6))
            .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(palette.bezel.opacity(isEnabled ? 0 : 1)) }
    }
}

struct ShelfFormatBadge: View {
    @Environment(\.colorScheme) private var scheme
    let format: Format

    var body: some View {
        let palette = ShelfPalette(scheme)
        Text(format.rawValue)
            .font(.system(size: 10, weight: .semibold, design: .monospaced))
            .foregroundStyle(palette.muted).padding(.horizontal, 6).padding(.vertical, 4)
            .background(palette.inset, in: .rect(cornerRadius: 4))
            .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(palette.bezel) }
    }
}
