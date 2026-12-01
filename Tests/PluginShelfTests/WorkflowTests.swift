import AppKit
import Foundation
import InstallerShelfCore
import InstallerShelfWorkflow
import SwiftUI
import Testing
@testable import RackCore
@testable import PluginShelf

@Test func prefersInstalledSmartisanFaces() {
    let names: Set<String> = ["SmartisanCompactCNS-Regular", "SmartisanCompactCNS-Medium", "SmartisanCompactCNS-Bold",
                              "PingFangSC-Regular", "PingFangSC-Medium", "PingFangSC-Semibold"]
    #expect(ShelfTypeface.postScriptName(for: .regular, in: names) == "SmartisanCompactCNS-Regular")
    #expect(ShelfTypeface.postScriptName(for: .medium, in: names) == "SmartisanCompactCNS-Medium")
    #expect(ShelfTypeface.postScriptName(for: .bold, in: names) == "SmartisanCompactCNS-Bold")
    #expect(ShelfTypeface.postScriptName(for: .bold, in: ["SmartisanCompact-Regular", "PingFangSC-Semibold"]) == "SmartisanCompact-Regular")
    #expect(ShelfTypeface.postScriptName(for: .bold, in: ["PingFangSC-Semibold"]) == "PingFangSC-Semibold")
    #expect(ShelfTypeface.postScriptName(for: .regular, in: []) == nil)
    if ProcessInfo.processInfo.environment["PLUGIN_SHELF_EXPECT_SMARTISAN"] == "1" {
        #expect(ShelfTypeface.postScriptName(for: .regular) == "SmartisanCompactCNS-Regular")
        #expect(ShelfTypeface.postScriptName(for: .medium) == "SmartisanCompactCNS-Medium")
        #expect(ShelfTypeface.postScriptName(for: .bold) == "SmartisanCompactCNS-Bold")
    }
}

@MainActor @Test func appearanceOverridesNativeThemeAndReturnsToSystem() {
    let app = NSApplication.shared
    let previous = app.appearance
    defer { app.appearance = previous }

    ShelfAppearance.dark.apply()
    #expect(app.appearance?.name == .darkAqua && ShelfAppearance.dark.colorScheme == .dark)
    ShelfAppearance.light.apply()
    #expect(app.appearance?.name == .aqua && ShelfAppearance.light.colorScheme == .light)
    ShelfAppearance.system.apply()
    #expect(app.appearance == nil && ShelfAppearance.system.colorScheme == nil)
}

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
    let baselineURL = layout.store.appendingPathComponent("baseline.json")
    #expect(!model.canExportSnapshot && !model.canRecordSnapshot)
    model.record()
    #expect(!FileManager.default.fileExists(atPath: baselineURL.path))
    model.start()
    #expect(!model.canExportSnapshot && !model.canRecordSnapshot)
    try await settle(model)
    #expect(model.canExportSnapshot && model.canRecordSnapshot)
    #expect(model.visible.count == 8)
    model.query = "vendor:\"Desk Audio\" type:fx"
    #expect(model.visible.count == 2)
    model.saveSearch("延迟效果")
    model.clearSearch()
    model.loadSearch(try #require(model.savedSearches.first))
    #expect(model.visible.count == 2)
    model.clearSearch()
    model.page = .snapshots
    model.focusLibrarySearch()
    #expect(model.page == .library && model.librarySearchRequest != nil)
    model.librarySearchRequest = nil
    let environment = ProcessInfo.processInfo.environment
    let previews = environment["PLUGIN_SHELF_PREVIEW_DIRECTORY"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    if previews != nil || environment["PLUGIN_SHELF_SCREENSHOT"] != nil {
        try await renderLibraryPreviews(from: model, defaults: defaults, directory: previews, legacyPath: environment["PLUGIN_SHELF_SCREENSHOT"])
    }
    model.record()
    let baselineData = try Data(contentsOf: baselineURL)
    model.refresh()
    #expect(!model.canExportSnapshot && !model.canRecordSnapshot)
    model.record()
    #expect(try Data(contentsOf: baselineURL) == baselineData)
    try await settle(model)
    #expect(model.canExportSnapshot && model.canRecordSnapshot)

    let auRoot = layout.root(.au, user: true)
    let savedAUs = auRoot.deletingLastPathComponent().appendingPathComponent("Components Backup")
    try FileManager.default.moveItem(at: auRoot, to: savedAUs)
    try Data().write(to: auRoot)
    model.refresh()
    try await settle(model)
    #expect(!model.inventory.warnings.isEmpty)
    #expect(!model.inventory.plugins.contains { $0.format == .au })
    #expect(model.canExportSnapshot && !model.canRecordSnapshot)
    #expect(model.differences.isEmpty)
    model.record()
    #expect(try Data(contentsOf: baselineURL) == baselineData)
    if let previews {
        try await render(SnapshotView().environmentObject(model), defaults: defaults,
                         in: previews.appendingPathComponent("snapshot-warning.png"))
    }
    try FileManager.default.removeItem(at: auRoot)
    try FileManager.default.moveItem(at: savedAUs, to: auRoot)
    model.refresh()
    try await settle(model)
    #expect(model.canExportSnapshot && model.canRecordSnapshot)
    #expect(model.inventory.plugins.count == 8 && model.differences.isEmpty)

    model.query = "Copper"; model.format = .vst3
    let plugin = try #require(model.visible.first)
    model.selected = [plugin.path]
    model.protect([plugin.path], add: true); model.previewLibrary()
    #expect(model.plan == nil)
    model.protect([plugin.path], add: false); model.previewLibrary(); try await settle(model)
    let plan = try #require(model.plan)
    #expect(plan.items.count == 1)
    if let previews {
        try await render(DeactivationSheet(plan: plan, finder: false).environmentObject(model), defaults: defaults,
                         in: previews.appendingPathComponent("deactivate.png"), width: 670, height: 508)
    }
    model.stage(plan, finder: false); try await settle(model)
    let batch = try #require(model.history.first)
    #expect(model.page == .vault && model.differences.count == 1)
    if let previews {
        try await render(MainView().environmentObject(model), defaults: defaults, in: previews.appendingPathComponent("vault.png"))
        model.page = .snapshots
        try await render(MainView().environmentObject(model), defaults: defaults, in: previews.appendingPathComponent("snapshots.png"))
        model.page = .vault
    }
    model.finish(batch, ids: Set(batch.entries.map(\.id)), trash: false, finder: false)
    try await settle(model)
    #expect(model.visible.count == 1 && model.differences.isEmpty)
}

@MainActor
private func renderLibraryPreviews(from model: Model, defaults: UserDefaults, directory: URL?, legacyPath: String?) async throws {
    let preview = Model(layout: model.layout, defaults: defaults)
    preview.inventory = model.inventory
    preview.inventoryReady = true
    preview.receiptReady = true
    defaults.set(true, forKey: "shelfInspector")
    let delays = preview.catalog.filter { $0.plugin.name == "Copper Delay" }
    let selected = try #require(delays.first { $0.plugin.format == .vst3 })
    preview.selected = [selected.id]
    preview.favorites.insert(selected.id)

    if let legacyPath {
        try await render(MainView().environmentObject(preview), defaults: defaults, in: URL(fileURLWithPath: legacyPath))
    }
    if let directory {
        try await render(MainView().environmentObject(preview), defaults: defaults, in: directory.appendingPathComponent("library.png"))
        try await render(MainView().environmentObject(preview), defaults: defaults, in: directory.appendingPathComponent("dark.png"), dark: true)
        try await render(MainView().environmentObject(preview), defaults: defaults, in: directory.appendingPathComponent("compact.png"),
                         width: 890, height: 560)

        let date = Date()
        let desk = Receipt(id: "example.deskaudio.delay", version: "1.2.0", date: date, base: "/", plugins: delays.map(\.id))
        let harbor = Receipt(id: "example.harbordsp.effects", version: "1.2.0", date: date, base: "/",
                             plugins: preview.catalog.filter { $0.vendor == "Harbor DSP" }.map(\.id))
        preview.receipts = [desk, harbor]
        preview.selectedPackage = desk.id
        preview.details.candidates = try delays.map { try Candidate($0.id) }
        preview.packageSelection = Set(delays.map(\.id))
        preview.page = .receipts
        try await render(MainView().environmentObject(preview), defaults: defaults, in: directory.appendingPathComponent("receipts.png"))
    }
}

@MainActor
private func render<Content: View>(_ content: Content, defaults: UserDefaults, in location: URL, dark: Bool = false,
                                  width: CGFloat = 1280, height: CGFloat = 740, installers: ShelfModel? = nil) async throws {
    _ = NSApplication.shared
    let host = NSHostingView(rootView: content.environmentObject(installers ?? ShelfModel()).defaultAppStorage(defaults)
        .environment(\.controlActiveState, .key)
        .environment(\.locale, Locale(identifier: "zh_CN")))
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                          styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    window.title = "PluginShelf"
    window.contentView = host
    window.makeKeyAndOrderFront(nil)
    defer { window.orderOut(nil) }
    try await Task.sleep(nanoseconds: 650_000_000)
    host.layoutSubtreeIfNeeded()
    let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
    host.cacheDisplay(in: host.bounds, to: bitmap)
    let data = try #require(bitmap.representation(using: .png, properties: [:]))
    try data.write(to: location)
}

@MainActor @Test func installerWorkspaceReadsExistingJournalAndRestoresVisibleSelection() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let downloads = root.appendingPathComponent("Downloads")
    let locations = ShelfLocations(downloads: downloads, stateDirectory: root.appendingPathComponent("InstallerShelf"))
    try fm.createDirectory(at: downloads, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    for name in ["Aurora Synth.dmg", "Harbor Strings.dmg", "Studio Sounds.iso"] {
        try Data(name.utf8).write(to: downloads.appendingPathComponent(name))
    }
    for (name, kilobytes) in [("Copper Tools.pkg", 768), ("Echo Space.dmg", 1280), ("Orbit Keys.mpkg", 384)] {
        try Data(repeating: 0, count: kilobytes * 1024).write(to: downloads.appendingPathComponent(name))
    }
    try fm.createDirectory(at: downloads.appendingPathComponent("Tape Console.app/Contents"), withIntermediateDirectories: true)

    // Seed a batch and a retained identity through the standalone application's store.
    let oldStore = ShelfStore(locations: locations)
    let original = try await oldStore.snapshot()
    let oldItem = try #require(original.downloads.first { $0.name == "Aurora Synth.dmg" })
    let kept = try #require(original.downloads.first { $0.name == "Harbor Strings.dmg" })
    let oldBatch = try #require(try await oldStore.archive([oldItem]).batchID)
    try await oldStore.setRetained(true, item: kept)

    let installers = ShelfModel(store: ShelfStore(locations: locations))
    #expect(installers.snapshot == nil)
    installers.start()
    try await settleInstaller(installers)
    #expect(installers.count(in: .kept) == 1 && installers.count(in: .review) == 1)
    #expect(installers.checkedItems.map(\.name) == ["Copper Tools.pkg", "Echo Space.dmg", "Orbit Keys.mpkg", "Tape Console.app"])

    let previews = ProcessInfo.processInfo.environment["PLUGIN_SHELF_PREVIEW_DIRECTORY"].map { URL(fileURLWithPath: $0) }
    let suite = "test.PluginShelf.installers." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let plugins = Model(defaults: defaults)
    plugins.page = .installers
    if let previews {
        installers.selectedItemID = "Copper Tools.pkg"
        try await render(MainView().environmentObject(plugins), defaults: defaults,
                         in: previews.appendingPathComponent("installers.png"), installers: installers)
        try await render(MainView().environmentObject(plugins), defaults: defaults,
                         in: previews.appendingPathComponent("installers-compact.png"), width: 890, height: 560, installers: installers)
    }

    installers.query = "Copper"
    installers.archiveChecked()
    try await settleInstaller(installers)
    let newBatch = try #require(installers.notice?.batchID)
    #expect(installers.snapshot?.archived.count == 2)
    #expect(fm.fileExists(atPath: downloads.appendingPathComponent("Echo Space.dmg").path))
    installers.page = .archive
    let origin = try #require(installers.visibleItems.first(where: { $0.name == oldItem.name })?.origin)
    #expect(origin.batchID == oldBatch)
    installers.restore(batchID: origin.batchID, entryID: origin.entryID)
    try await settleInstaller(installers)
    #expect(try Data(contentsOf: downloads.appendingPathComponent(oldItem.name)) == Data(oldItem.name.utf8))
    installers.page = .history
    installers.selectedBatchID = newBatch
    if let previews {
        try await render(MainView().environmentObject(plugins), defaults: defaults,
                         in: previews.appendingPathComponent("installer-history.png"), dark: true, installers: installers)
    }
    installers.restore(batchID: newBatch)
    try await settleInstaller(installers)
    #expect(installers.snapshot?.archived.isEmpty == true)
    #expect(try await oldStore.snapshot().history.allSatisfy { $0.entries.allSatisfy(\.isRestored) })
}

@MainActor private func settleInstaller(_ model: ShelfModel) async throws {
    let deadline = Date().addingTimeInterval(10)
    while model.busy != nil && Date() < deadline { try await Task.sleep(for: .milliseconds(20)) }
    try #require(model.busy == nil && model.snapshot != nil)
    #expect(model.loadError == nil && model.snapshot?.journalWarning == nil && model.notice?.issues.isEmpty != false)
}
