import AppKit
import InstallerShelfCore
import InstallerShelfWorkflow
import SwiftUI
import Testing
@testable import InstallerShelf

@MainActor @Test func visibleChecksAndReviewDriveTheArchiveAction() async throws {
    let fixture = try ShelfFixture()
    try fixture.file("Alpha.dmg")
    try fixture.file("Beta.pkg")
    try fixture.file("Release/Installer.pkg")
    try fixture.zip("Desk Installer.zip", entries: ["Desk.pkg": "installer"])
    try fixture.rar("Desk Installer.rar", contents: .legacyInstaller)
    try fixture.sevenZip("Desk Installer.7z", entries: ["Desk.dmg": "installer"])
    try fixture.zip("Sound Library.zip", entries: ["Clip.wav": "audio"])
    try fixture.file("Signed Tools.xip")
    try fixture.file("System Image.iso")
    let model = ShelfModel(store: fixture.store)
    #expect(await model.readSnapshot())
    #expect(model.checkedItems.count == 6)
    model.format = .compressed
    #expect(Set(model.checkedItems.map(\.name)) == ["Desk Installer.zip", "Desk Installer.rar", "Desk Installer.7z"])
    for (format, name) in [(ShelfFormat.zip, "Desk Installer.zip"), (.rar, "Desk Installer.rar"), (.sevenZip, "Desk Installer.7z")] {
        model.format = format
        #expect(model.format.category == .compressed)
        #expect(model.checkedItems.map(\.name) == [name])
    }
    model.format = .all

    model.query = "Alpha"
    #expect(model.checkedItems.map(\.name) == ["Alpha.dmg"])
    model.archiveChecked()
    try await waitForWork(model)
    #expect(model.snapshot?.archived.map(\.name) == ["Alpha.dmg"])

    model.query = ""
    model.format = .compressed
    model.scope = .review
    #expect(model.format == .compressed)
    #expect(Set(model.visibleItems.map(\.name)) == ["Sound Library.zip", "Signed Tools.xip"])
    #expect(model.checkedItems.isEmpty)
    model.format = .other
    #expect(model.visibleItems.map(\.name) == ["System Image.iso"])
    model.format = .zip
    let manual = try #require(model.visibleItems.first)
    model.setChecked(true, for: manual)
    model.archiveChecked()
    try await waitForWork(model)
    #expect(Set(model.snapshot?.archived.map(\.name) ?? []) == ["Alpha.dmg", "Sound Library.zip"])

    let batch = try #require(model.notice?.batchID)
    model.page = .archive
    model.format = .compressed
    #expect(model.visibleItems.map(\.name) == ["Sound Library.zip"])
    model.page = .inbox
    model.format = .zip
    model.restore(batchID: batch)
    try await waitForWork(model)
    #expect(model.snapshot?.archived.map(\.name) == ["Alpha.dmg"])
    #expect(model.visibleItems.map(\.name) == ["Sound Library.zip"])
    #expect(model.checkedItems.isEmpty)
}

@MainActor @Test func renderInstallerShelfPreviews() async throws {
    guard let path = ProcessInfo.processInfo.environment["INSTALLER_SHELF_PREVIEWS"] else { return }
    let output = URL(fileURLWithPath: path, isDirectory: true)
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    let fixture = try ShelfFixture()
    let date = try #require(ISO8601DateFormatter().date(from: "2026-12-01T02:12:47+08:00"))
    let items: [(String, UInt64)] = [
        ("Aurora Studio 2.4.dmg", 478_560_000),
        ("Canvas Tools.pkg", 28_750_000),
        ("Drift Synth 1.5/Drift Synth.pkg", 215_560_000),
        ("Field Recorder.app/Contents/Info.plist", 2_048),
        ("Glass EQ 3.2.dmg", 165_940_000),
        ("Northline Kit/Setup.mpkg", 318_450_000),
        ("Paper Reader.pkg", 8_610_000),
        ("Room Notes 2.1/Release/macOS/Room Notes.pkg", 17_100_000),
        ("Trail Maps.dmg.crdownload", 1_000_000),
        ("Old Setup.pkg", 13_400_000),
        ("Studio Lab 1.2.dmg", 88_560_000)
    ]
    for (path, size) in items {
        let file = try fixture.file(path)
        let handle = try FileHandle(forWritingTo: file)
        try handle.truncate(atOffset: size)
        try handle.close()
        let name = String(path.prefix { $0 != "/" })
        for url in [file, fixture.downloads.appendingPathComponent(name)] {
            try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
        }
    }
    try fixture.file("Drift Synth 1.5/安装说明.txt")
    try fixture.file("Northline Kit/Read Me.txt")
    let installerZip = try fixture.zip("Mastering Tools.zip", entries: ["macOS/Setup.pkg": "installer"])
    let genericZip = try fixture.zip("Signal Packs.zip", entries: ["Sound Files/Readme.txt": "audio material"])
    let installerRAR = try fixture.rar("Workshop Tools.rar", contents: .modernInstaller)
    let installer7z = try fixture.sevenZip("Patch Studio.7z", entries: ["macOS/Recorder.app/Contents/Info.plist": "fixture"])
    let signedArchive = try fixture.file("Signed Tools.xip")
    for file in [installerZip, genericZip, installerRAR, installer7z, signedArchive] {
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: file.path)
    }
    try FileManager.default.setAttributes([.modificationDate: date],
        ofItemAtPath: fixture.downloads.appendingPathComponent("Drift Synth 1.5").path)

    let initial = try await fixture.store.snapshot()
    let oldItems = initial.downloads.filter { ["Old Setup.pkg", "Studio Lab 1.2.dmg"].contains($0.name) }
    let archived = try await fixture.store.archive(oldItems)
    #expect(archived.count == 2)
    let model = ShelfModel(store: fixture.store)
    #expect(await model.readSnapshot())
    let suite = "InstallerShelf.Preview." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    defaults.set(true, forKey: "showInstallerInspector")

    model.format = .compressed
    model.selectedItemID = "Workshop Tools.rar"
    try await render(model, defaults, output.appendingPathComponent("downloads.png"))
    try await render(model, defaults, output.appendingPathComponent("dark.png"), dark: true)
    model.format = .sevenZip
    model.selectedItemID = "Patch Studio.7z"
    try await render(model, defaults, output.appendingPathComponent("compact.png"), size: CGSize(width: 900, height: 570))
    model.scope = .review
    model.format = .compressed
    model.selectedItemID = "Signal Packs.zip"
    try await render(model, defaults, output.appendingPathComponent("review.png"))
    model.page = .archive
    model.selectedItemID = "Studio Lab 1.2.dmg"
    try await render(model, defaults, output.appendingPathComponent("archive.png"))
    model.page = .history
    model.selectedBatchID = archived.batchID
    try await render(model, defaults, output.appendingPathComponent("history.png"))
}

@MainActor
private func waitForWork(_ model: ShelfModel) async throws {
    for _ in 0..<100 {
        guard model.busy != nil else { return }
        try await Task.sleep(for: .milliseconds(20))
    }
    #expect(model.busy == nil)
}

@MainActor
private func render(_ model: ShelfModel, _ defaults: UserDefaults, _ output: URL, dark: Bool = false,
                    size: CGSize = CGSize(width: 1280, height: 760)) async throws {
    _ = NSApplication.shared
    let host = NSHostingView(rootView: MainView(appearance: .constant(dark ? .dark : .light))
        .environmentObject(model)
        .defaultAppStorage(defaults)
        .environment(\.controlActiveState, .key)
        .environment(\.locale, Locale(identifier: "zh_CN")))
    let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                          styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    window.title = "InstallerShelf"
    window.contentView = host
    window.makeKeyAndOrderFront(nil)
    defer { window.orderOut(nil) }
    try await Task.sleep(for: .milliseconds(450))
    host.layoutSubtreeIfNeeded()
    let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
    host.cacheDisplay(in: host.bounds, to: bitmap)
    let data = try #require(bitmap.representation(using: .png, properties: [:]))
    try data.write(to: output)
}
