import AppKit
import SwiftUI
import Testing
@testable import PluginShelf

@MainActor @Suite(.serialized)
struct AppearanceTests {
    @Test func appearanceOverridesNativeThemeAndReturnsToSystem() {
        let app = NSApplication.shared
        let previous = app.appearance
        defer { app.appearance = previous }

        ShelfAppearance.dark.apply()
        #expect(app.appearance?.name == .darkAqua)
        ShelfAppearance.light.apply()
        #expect(app.appearance?.name == .aqua)
        ShelfAppearance.system.apply()
        #expect(app.appearance == nil)
    }

    @Test func openWindowAndSheetTrackNativeAppearanceAfterReturningToSystem() async throws {
        let app = NSApplication.shared
        let previous = app.appearance
        defer { app.appearance = previous }
        app.appearance = nil
        let inheritedDark = app.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let settings = AppearanceFixture()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 280, height: 160),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: AppearanceRoot(settings: settings))
        window.orderFront(nil)
        defer { window.close() }
        let sheet = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 160, height: 80),
                             styleMask: [.titled], backing: .buffered, defer: false)
        sheet.isReleasedWhenClosed = false
        sheet.contentView = NSHostingView(rootView: PaletteProbe { settings.sheetDark = $0 })
        window.beginSheet(sheet, completionHandler: nil)
        defer { window.endSheet(sheet); sheet.orderOut(nil) }

        func check(_ dark: Bool, _ step: String) async throws {
            let deadline = ContinuousClock.now + .seconds(3)
            func matches() -> Bool {
                let name: NSAppearance.Name = dark ? .darkAqua : .aqua
                return settings.windowDark == dark && settings.sheetDark == dark
                    && [window, sheet].allSatisfy { $0.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == name }
            }
            while !matches() && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
            try #require(matches(), "外观切换失败：\(step)，窗口和浮层应为\(dark ? "深" : "浅")色")
        }
        try await check(inheritedDark, "启动时继承系统")
        settings.mode = inheritedDark ? .light : .dark
        try await check(!inheritedDark, "手动覆盖")
        settings.mode = .system
        try await check(inheritedDark, "切回系统")
        #expect(app.appearance == nil && window.appearance == nil && sheet.appearance == nil)

        // Change only this test process's upstream AppKit appearance, never the logged-in user's preference.
        app.appearance = NSAppearance(named: inheritedDark ? .aqua : .darkAqua)
        try await check(!inheritedDark, "窗口打开时原生外观变化")
        app.appearance = nil
        try await check(inheritedDark, "原生外观再次变化")
    }
}

@MainActor private final class AppearanceFixture: ObservableObject {
    @Published var mode = ShelfAppearance.system
    var windowDark: Bool?
    var sheetDark: Bool?
}

private struct AppearanceRoot: View {
    @ObservedObject var settings: AppearanceFixture

    var body: some View {
        PaletteProbe { settings.windowDark = $0 }.shelfAppearance(settings.mode)
    }
}

private struct PaletteProbe: View {
    @Environment(\.shelfColors) private var colors
    let observe: (Bool) -> Void

    var body: some View {
        colors.surface.onChange(of: colors.dark, initial: true) { _, dark in observe(dark) }
    }
}

@MainActor @Test func shelfPalettePreservesReadingContrast() throws {
    func luminance(_ color: Color) throws -> Double {
        let rgb = try #require(NSColor(color).usingColorSpace(.sRGB))
        func linear(_ channel: CGFloat) -> Double {
            channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(rgb.redComponent) + 0.7152 * linear(rgb.greenComponent) + 0.0722 * linear(rgb.blueComponent)
    }
    for dark in [false, true] {
        for contrast in [false, true] {
            let colors = ShelfColors(dark: dark, contrast: contrast, showBorders: contrast)
            for (name, ink, background) in [
                ("窗体正文", colors.ink, colors.surface), ("次要正文", colors.muted, colors.panel),
                ("侧栏文字", colors.muted, colors.container), ("主要按钮", colors.onPrimary, colors.primary),
                ("侧栏选中", colors.onSidebarSelection, colors.sidebarSelection),
                ("表格选中", colors.onRowSelection, colors.rowSelection), ("错误提示", colors.onErrorContainer, colors.errorContainer)
            ] {
                let a = try luminance(ink), b = try luminance(background)
                #expect((max(a, b) + 0.05) / (min(a, b) + 0.05) >= 4.5, "\(name) · dark=\(dark) · contrast=\(contrast)")
            }
        }
    }
}
