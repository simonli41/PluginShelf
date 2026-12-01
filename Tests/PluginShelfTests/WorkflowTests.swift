import Foundation
import SwiftUI
import Testing
import RackCore
@testable import PluginShelf

@MainActor
private func settle(_ model: Model) async throws {
    let deadline = Date().addingTimeInterval(15)
    while model.busy != nil && Date() < deadline { try await Task.sleep(nanoseconds: 20_000_000) }
    #expect(model.busy == nil)
    #expect(model.message == nil)
}

@MainActor @Test func libraryPreviewStageRestoreThroughModel() async throws {
    let physical = try #require(realpath(FileManager.default.temporaryDirectory.path, nil))
    defer { free(physical) }
    let dir = URL(fileURLWithPath: String(cString: physical)).appendingPathComponent(UUID().uuidString)
    let layout = RackCore.Layout(user: dir.appendingPathComponent("User Library"), system: dir.appendingPathComponent("Library"),
        applications: dir.appendingPathComponent("Applications"), store: dir.appendingPathComponent("State"))
    let suite = "test.PluginShelf." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { try? FileManager.default.removeItem(at: dir); defaults.removePersistentDomain(forName: suite) }
    let model = Model(layout: layout, defaults: defaults)
    for (name, format) in [("Amber Plate", Format.au), ("Copper Delay", .vst3), ("Copper Delay", .au), ("Felt Keys", .clap),
                           ("Glass Chorus", .vst3), ("Harbor EQ", .aax), ("Night Echo", .au), ("Room Tone", .vst2)] {
        let bundle = layout.root(format, user: true).appendingPathComponent(name + "." + format.suffix).appendingPathComponent("Contents")
        try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: true)
        let vendor = name == "Copper Delay" ? "Desk Audio" : "Harbor DSP"
        var info: [String: Any] = ["CFBundleIdentifier": "example." + name.replacingOccurrences(of: " ", with: ""),
            "CFBundleShortVersionString": "1.2.0", "CFBundleVendor": vendor]
        if format == .au {
            info["AudioComponents"] = [["name": vendor + ": " + name, "type": name == "Night Echo" ? "aumu" : "aufx"]]
        }
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: bundle.appendingPathComponent("Info.plist"))
    }
    #expect(!model.canSaveSnapshot)
    model.record()
    #expect(model.baseline == nil)
    model.start()
    #expect(!model.canSaveSnapshot)
    try await settle(model)
    #expect(model.canSaveSnapshot)
    #expect(model.visible.count == 8)
    model.query = "vendor:\"Desk Audio\" type:fx"
    #expect(model.visible.count == 2)
    model.saveSearch("延迟效果")
    model.clearSearch()
    model.loadSearch(try #require(model.savedSearches.first))
    #expect(model.visible.count == 2)
    model.clearSearch()
    model.page = .receipts
    model.focusLibrarySearch()
    #expect(model.page == .library && model.librarySearchRequest != nil)
    model.librarySearchRequest = nil
    model.format = .vst3
    #expect(model.hasCatalogFilters && model.visibleCatalog.allSatisfy { $0.plugin.format == .vst3 })
    model.clearSearch()
    #expect(!model.hasCatalogFilters && model.visible.count == 8)
    if let output = ProcessInfo.processInfo.environment["PLUGIN_SHELF_SCREENSHOT"] {
        let dark = ProcessInfo.processInfo.environment["PLUGIN_SHELF_DARK_PREVIEW"] == "1"
        let compact = ProcessInfo.processInfo.environment["PLUGIN_SHELF_COMPACT_PREVIEW"] == "1"
        let previewStyle = dark ? ShelfAppearance.studio : .light
        let active = try #require(model.catalog.first { $0.plugin.name == "Copper Delay" && $0.plugin.format == .vst3 })
        model.selected = [active.id]
        model.toggleFavorites([active.id])
        try await renderWorkbench(model, defaults: defaults, output: output, style: previewStyle,
                                  width: compact ? 900 : 1240, height: compact ? 565 : 727)
        model.toggleFavorites([active.id])
        model.selected.removeAll()
    }
    model.record()
    let baselineURL = layout.store.appendingPathComponent("baseline.json")
    let baselineData = try Data(contentsOf: baselineURL)
    model.refresh()
    #expect(!model.canSaveSnapshot)
    model.record()
    #expect(try Data(contentsOf: baselineURL) == baselineData)
    try await settle(model)
    #expect(model.canSaveSnapshot)
    model.query = "Copper"; model.format = .vst3
    let plugin = try #require(model.visible.first)
    model.selected = [plugin.path]
    model.protect([plugin.path], add: true); model.previewLibrary()
    #expect(model.plan == nil)
    model.protect([plugin.path], add: false); model.previewLibrary(); try await settle(model)
    let plan = try #require(model.plan)
    #expect(plan.items.count == 1)
    model.stage(plan, finder: false); try await settle(model)
    let batch = try #require(model.history.first)
    #expect(model.page == .vault && model.differences.count == 1)
    model.finish(batch, ids: Set(batch.entries.map(\.id)), trash: false, finder: false)
    try await settle(model)
    #expect(model.visible.count == 1 && model.differences.isEmpty)
}


@MainActor
private func renderWorkbench(_ model: Model, defaults: UserDefaults, output: String, style: ShelfAppearance,
                             width: Double, height: Double) async throws {
    _ = NSApplication.shared
    defaults.set(style.rawValue, forKey: "shelfAppearance")
    defaults.set(true, forKey: "shelfInspector")
    let host = NSHostingView(rootView: MainView().environmentObject(model)
        .defaultAppStorage(defaults)
        .environment(\.controlActiveState, .key)
        .environment(\.locale, Locale(identifier: "zh_CN")))
    let rect = NSRect(x: 0, y: 0, width: width, height: height)
    let window = NSWindow(contentRect: rect, styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: style == .light ? .aqua : .darkAqua)
    window.title = "PluginShelf"
    window.contentView = host
    window.makeKeyAndOrderFront(nil)
    defer { window.orderOut(nil) }
    try await Task.sleep(nanoseconds: 750_000_000)
    host.layoutSubtreeIfNeeded()
    let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
    host.cacheDisplay(in: host.bounds, to: bitmap)
    let data = try #require(bitmap.representation(using: .png, properties: [:]))
    try data.write(to: URL(fileURLWithPath: output))
}
