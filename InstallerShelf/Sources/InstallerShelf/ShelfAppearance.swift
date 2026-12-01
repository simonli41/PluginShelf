import AppKit
import SwiftUI

enum ShelfAppearance: String, CaseIterable, Identifiable {
    case system, light, dark

    static let storageKey = "shelfAppearanceMode"
    var id: Self { self }

    var title: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }

    var symbol: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max"
        case .dark: return "moon"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    @MainActor func apply() {
        switch self {
        case .system: NSApplication.shared.appearance = nil
        case .light: NSApplication.shared.appearance = NSAppearance(named: .aqua)
        case .dark: NSApplication.shared.appearance = NSAppearance(named: .darkAqua)
        }
    }
}

struct ShelfAppearancePicker: View {
    @Binding var selection: ShelfAppearance

    var body: some View {
        Picker("外观", selection: $selection) {
            ForEach(ShelfAppearance.allCases) { appearance in
                Label(appearance.title, systemImage: appearance.symbol).tag(appearance)
            }
        }
        .pickerStyle(.inline)
    }
}
