import AppKit
import Combine
import InstallerShelfWorkflow
import Foundation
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

@MainActor
private func settle(_ model: Model) async throws {
    let deadline = Date().addingTimeInterval(15)
    while model.busy != nil && Date() < deadline { try await Task.sleep(nanoseconds: 20_000_000) }
    #expect(model.busy == nil)
    #expect(model.message == nil)
}

@MainActor @Test func batchOrganizationPersistsCatalogSettingsOncePerChange() async throws {
    let fm = FileManager.default
    let physical = try #require(realpath(fm.temporaryDirectory.path, nil))
    defer { free(physical) }
    let root = URL(fileURLWithPath: String(cString: physical)).appendingPathComponent(UUID().uuidString)
    let layout = Layout(user: root.appendingPathComponent("User Library"), system: root.appendingPathComponent("Library"),
                        applications: root.appendingPathComponent("Applications"), store: root.appendingPathComponent("State"))
    let suite = "test.PluginShelf.organization." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer {
        try? fm.removeItem(at: root)
        defaults.removePersistentDomain(forName: suite)
    }

    var initialOverrides: [String: CatalogOverride] = [:]
    let pluginRoot = layout.root(.vst3, user: true)
    let info = try PropertyListSerialization.data(fromPropertyList: ["CFBundleExecutable": "Fixture"], format: .xml, options: 0)
    for index in 1...12 {
        let bundle = pluginRoot.appendingPathComponent("Fixture\(index).vst3")
        let contents = bundle.appendingPathComponent("Contents")
        let executable = contents.appendingPathComponent("MacOS/Fixture")
        try fm.createDirectory(at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: executable)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        try info.write(to: contents.appendingPathComponent("Info.plist"))
        initialOverrides[bundle.path] = CatalogOverride(vendor: "Desk Audio", kind: .effect, family: "Fixture \(index)")
    }
    let selected = Set(initialOverrides.keys)
    let unselected = pluginRoot.appendingPathComponent("Unselected.vst3").path
    initialOverrides[unselected] = CatalogOverride(vendor: "Other Audio")
    defaults.set(try JSONEncoder().encode(initialOverrides), forKey: "catalogOverrides")
    defaults.set(Array(initialOverrides.keys), forKey: "catalogFavorites")

    let model = Model(layout: layout, defaults: defaults)
    model.inventory = scan(layout)
    model.selected = selected
    model.previewOrganization(.vendor)
    try await settle(model)
    let plan = try #require(model.organizePlan)
    try #require(Set(plan.moves.map(\.original)) == selected, "\(plan.skipped)")

    var overrideUpdates = 0
    var favoriteUpdates = 0
    let overrideSubscription = model.$overrides.dropFirst().sink { _ in overrideUpdates += 1 }
    let favoriteSubscription = model.$favorites.dropFirst().sink { _ in favoriteUpdates += 1 }
    defer {
        overrideSubscription.cancel()
        favoriteSubscription.cancel()
    }

    model.organize(plan)
    try await settle(model)
    let batch = try #require(model.history.first)
    try #require(batch.entries.count == 12 && batch.entries.allSatisfy { $0.state == .organized })
    #expect(overrideUpdates == 1)
    #expect(favoriteUpdates == 1)
    var expectedOverrides = initialOverrides
    for move in plan.moves {
        expectedOverrides[move.destination] = expectedOverrides.removeValue(forKey: move.original)
        #expect(fm.fileExists(atPath: move.destination) && !fm.fileExists(atPath: move.original))
    }
    #expect(model.overrides == expectedOverrides)
    #expect(model.favorites == Set(expectedOverrides.keys))
    let organized = Model(layout: layout, defaults: try #require(UserDefaults(suiteName: suite)))
    #expect(organized.overrides == expectedOverrides)
    #expect(organized.favorites == Set(expectedOverrides.keys))

    overrideUpdates = 0
    favoriteUpdates = 0
    let toRestore = batch.entries.prefix(6)
    let ids = Set(toRestore.map(\.id))
    model.finish(batch, ids: ids, trash: false, finder: false)
    try await settle(model)
    #expect(overrideUpdates == 1)
    #expect(favoriteUpdates == 1)
    for entry in toRestore {
        let source = try #require(entry.organizedPath)
        expectedOverrides[entry.original] = expectedOverrides.removeValue(forKey: source)
        #expect(fm.fileExists(atPath: entry.original) && !fm.fileExists(atPath: source))
    }
    for entry in batch.entries.dropFirst(6) {
        let location = try #require(entry.organizedPath)
        #expect(fm.fileExists(atPath: location) && !fm.fileExists(atPath: entry.original))
    }
    #expect(model.overrides == expectedOverrides)
    #expect(model.favorites == Set(expectedOverrides.keys))
    let partiallyRestored = Model(layout: layout, defaults: try #require(UserDefaults(suiteName: suite)))
    #expect(partiallyRestored.overrides == expectedOverrides)
    #expect(partiallyRestored.favorites == Set(expectedOverrides.keys))

    model.finish(batch, ids: ids, trash: false, finder: false)
    try await settle(model)
    #expect(overrideUpdates == 1)
    #expect(favoriteUpdates == 1)
}

@MainActor @Test func replacingUnreadableBaselineRequiresConfirmation() async throws {
    let physical = try #require(realpath(FileManager.default.temporaryDirectory.path, nil))
    defer { free(physical) }
    let root = URL(fileURLWithPath: String(cString: physical)).appendingPathComponent(UUID().uuidString)
    let layout = Layout(user: root.appendingPathComponent("User Library"), system: root.appendingPathComponent("Library"),
                        applications: root.appendingPathComponent("Applications"), store: root.appendingPathComponent("State"))
    let suite = "test.PluginShelf.baseline." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer {
        try? FileManager.default.removeItem(at: root)
        defaults.removePersistentDomain(forName: suite)
    }
    try FileManager.default.createDirectory(at: layout.store, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: layout.root(.vst3, user: true).appendingPathComponent("Echo.vst3"),
                                            withIntermediateDirectories: true)
    let baselineURL = layout.store.appendingPathComponent("baseline.json")
    let broken = Data("{".utf8)
    try broken.write(to: baselineURL)

    let model = Model(layout: layout, defaults: defaults)
    model.start()
    #expect(model.message != nil)
    model.message = nil
    try await settle(model)
    #expect(model.canExportSnapshot && model.canRecordSnapshot)
    #expect(model.baseline == nil && model.baselineReadError != nil && model.differences.isEmpty)

    model.record()
    #expect(try Data(contentsOf: baselineURL) == broken)
    #expect(model.baselineReadError != nil)

    model.record(replacingUnreadable: true)
    let recorded = try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: baselineURL))
    #expect(recorded.plugins.map(\.name) == ["Echo"])
    #expect(model.baseline != nil && model.baselineReadError == nil && model.differences.isEmpty)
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
    let datedPlugin = try #require(model.catalog.first)
    model.receiptDates = [datedPlugin.id: Date(timeIntervalSince1970: 100)]
    model.catalogFilter.receiptOnly = true
    #expect(model.visibleCatalog.map(\.id) == [datedPlugin.id])
    model.refresh()
    #expect(!model.canExportSnapshot && !model.canRecordSnapshot)
    #expect(model.visibleCatalog.isEmpty)
    let refreshingPlugin = try #require(model.catalog.first { $0.id == datedPlugin.id })
    #expect(refreshingPlugin.receiptDate == nil && refreshingPlugin.date == datedPlugin.plugin.metadata?.fileCreated)
    model.catalogFilter.receiptOnly = false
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

    model.clearSearch()
    let missing = try #require(model.inventory.plugins.first { $0.name == "Glass Chorus" })
    let present = try #require(model.inventory.plugins.first { $0.name == "Copper Delay" && $0.format == .vst3 })
    let protectedChild = URL(fileURLWithPath: present.path).appendingPathComponent("Contents/Info.plist").path
    model.details.candidates = try [Candidate(present.path), Candidate(missing.path)]
    model.packageSelection = [present.path, missing.path]
    model.protect([protectedChild], add: true)
    #expect(model.packageSelection == [missing.path])
    model.previewPackage()
    try await settle(model)
    let receiptPreview = try #require(model.plan)
    #expect(receiptPreview.receipt && receiptPreview.items.map(\.path) == [missing.path])
    model.plan = nil
    model.protect([missing.path], add: true)
    #expect(model.packageSelection.isEmpty)
    model.previewPackage()
    #expect(model.plan == nil && model.busy == nil)
    model.protect([protectedChild, missing.path], add: false)
    #expect(model.packageSelection.isEmpty)
    model.details = PackageDetails()

    let missingURL = URL(fileURLWithPath: missing.path)
    let parked = dir.appendingPathComponent("Moved Chorus.vst3")
    try FileManager.default.moveItem(at: missingURL, to: parked)
    model.selected = [missing.path, present.path]
    model.previewLibrary()
    try await settle(model)
    let partial = try #require(model.plan)
    #expect(partial.items.map(\.path) == [present.path])
    #expect(partial.preview.retained == [missing.path + " · 找不到插件，请刷新插件库"])
    model.plan = nil

    model.selected = [missing.path]
    model.previewLibrary()
    try await settle(model)
    let unavailable = try #require(model.plan)
    #expect(unavailable.items.isEmpty && unavailable.preview.retained == partial.preview.retained)
    model.plan = nil
    try FileManager.default.moveItem(at: parked, to: missingURL)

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
func render<Content: View>(_ content: Content, defaults: UserDefaults, in location: URL, dark: Bool = false,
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
