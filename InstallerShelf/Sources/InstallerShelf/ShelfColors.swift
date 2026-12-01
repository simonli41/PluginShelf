import InstallerShelfCore
import SwiftUI

struct ShelfColors {
    let dark: Bool
    let contrast: Bool
    let showBorders: Bool

    private func tone(_ light: UInt32, _ dark: UInt32) -> Color {
        let rgb = self.dark ? dark : light
        return Color(red: Double((rgb >> 16) & 255) / 255,
                     green: Double((rgb >> 8) & 255) / 255,
                     blue: Double(rgb & 255) / 255)
    }

    var surface: Color { tone(0xF6F1F8, 0x211A27) }
    var panel: Color { tone(0xFFFCFE, 0x2A2132) }
    var container: Color { tone(0xEEE5F1, 0x34283D) }
    var containerHigh: Color { tone(0xE8DCED, 0x40304A) }
    var ink: Color { tone(0x2D2133, 0xFBEFFB) }
    var muted: Color { contrast ? tone(0x44364D, 0xF0E1F3) : tone(0x5F5068, 0xD6C3DB) }
    var outline: Color { tone(0x826D8D, 0xBCABC4) }
    var divider: Color { contrast ? outline : tone(0xC1AFC9, 0x6B5878) }
    var controlOutline: Color { showBorders ? outline : divider }
    var controlBorderWidth: CGFloat { showBorders ? ShelfMetrics.accessibleBorderWidth : ShelfMetrics.borderWidth }

    // The two main hues come from the plum and periwinkle swatches in the reference photo.
    var primary: Color { tone(0x69436F, 0xE8BDE9) }
    var onPrimary: Color { tone(0xFFFFFF, 0x39213E) }
    var primaryContainer: Color { tone(0xEAD4EE, 0x533858) }
    var onPrimaryContainer: Color { tone(0x492A50, 0xF4D6F6) }
    var secondaryContainer: Color { tone(0xE1E6FA, 0x3D4669) }
    var onSecondaryContainer: Color { tone(0x344472, 0xE4E9FF) }
    var roseContainer: Color { tone(0xF7DDE8, 0x573746) }
    var onRoseContainer: Color { tone(0x672D49, 0xF9D3E3) }
    var sidebarSelection: Color { primaryContainer }
    var onSidebarSelection: Color { onPrimaryContainer }
    var rowSelection: Color { tone(0xDFE5F9, 0x404B70) }
    var onRowSelection: Color { tone(0x29365F, 0xE8EEFF) }

    var brandBacking: Color { tone(0x69436F, 0x5A3960) }
    var brandTray: Color { tone(0xE8D6EA, 0xF2E0F2) }
    var brandArrow: Color { tone(0xB0BDEB, 0xB0BDEB) }

    func rowInk(selected: Bool, secondary: Bool = false) -> Color {
        if selected { return onRowSelection }
        return secondary ? muted : ink
    }

    func kind(_ kind: InstallerKind) -> (fill: Color, ink: Color) {
        switch kind {
        case .diskImage, .application: return (secondaryContainer, onSecondaryContainer)
        case .package, .folder: return (primaryContainer, onPrimaryContainer)
        case .compressed: return (roseContainer, onRoseContainer)
        case .other: return (containerHigh, muted)
        }
    }
}

extension EnvironmentValues {
    var shelfColors: ShelfColors {
        let highContrast = colorSchemeContrast == .increased
        var showBorders = highContrast
        #if SHELF_MACOS27_SDK
        if #available(macOS 27, *) { showBorders = showBorders || accessibilityShowBorders }
        #endif
        return ShelfColors(dark: colorScheme == .dark, contrast: highContrast, showBorders: showBorders)
    }
}

struct InstallerMark: View {
    @Environment(\.shelfColors) private var colors

    var body: some View {
        VStack(spacing: -2) {
            Image(systemName: "arrow.down").font(.system(size: 12, weight: .bold))
                .foregroundStyle(colors.brandArrow)
            Image(systemName: "tray.fill").font(.system(size: 17, weight: .medium))
                .foregroundStyle(colors.brandTray)
        }
        .frame(width: 38, height: 38)
        .background(colors.brandBacking, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityHidden(true)
    }
}
