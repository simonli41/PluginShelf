import Combine
import Foundation
import InstallerShelfCore
import InstallerShelfWorkflow
import Testing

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

@MainActor
private func waitForWork(_ model: ShelfModel) async throws {
    for _ in 0..<100 {
        guard model.busy != nil else { return }
        try await Task.sleep(for: .milliseconds(20))
    }
    #expect(model.busy == nil)
}

@MainActor @Test func bulkChecksPublishOnceAndKeepFilteredOutItems() async throws {
    let fixture = try ShelfFixture()
    for number in 1...64 { try fixture.file("Scoped Package \(number).pkg") }
    try fixture.file("Other.pkg")
    let model = ShelfModel(store: fixture.store)
    try #require(await model.readSnapshot())
    let other = try #require(model.visibleItems.first { $0.name == "Other.pkg" })
    model.query = "Scoped Package"
    let visible = model.visibleItems
    try #require(visible.count == 64 && model.checkedItems.count == 64)

    var updates = 0
    let subscription = model.objectWillChange.sink { _ in updates += 1 }
    defer { subscription.cancel() }
    model.toggleAll(visible)
    #expect(updates == 1 && model.checkedItems.isEmpty && model.isChecked(other))
    model.toggleAll(visible)
    #expect(updates == 2 && model.checkedItems.count == 64 && model.isChecked(other))
    model.toggleAll([])
    #expect(updates == 2)
}

@MainActor @Test func installerSortUsesBytesAndDatesAndKeepsCheckedIdentities() async throws {
    let f = try ShelfFixture()
    let small = try f.file("Kit 2.pkg", contents: "small")
    let large = try f.file("Kit 10.pkg", contents: String(repeating: "x", count: 2000))
    try f.file("Folder/Setup.pkg")
    for (url, time) in [(small, 200.0), (large, 100.0)] {
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: time)], ofItemAtPath: url.path)
    }
    let model = ShelfModel(store: f.store)
    try #require(await model.readSnapshot())
    let item = try #require(model.visibleItems.first { $0.id == large.lastPathComponent })
    model.selectedItemID = item.id
    model.setChecked(false, for: item)
    model.order = .largest
    #expect(model.visibleItems.map(\.name) == ["Kit 10.pkg", "Kit 2.pkg", "Folder"])
    model.fileSort.order = .forward
    #expect(model.visibleItems.map(\.name) == ["Kit 2.pkg", "Kit 10.pkg", "Folder"])
    model.order = .recent
    #expect(model.visibleItems.filter { $0.bytes != nil }.map(\.name) == ["Kit 2.pkg", "Kit 10.pkg"])
    model.order = .checked
    #expect(model.visibleItems.last?.id == item.id)
    model.fileSort.order = .forward
    #expect(model.visibleItems.first?.id == item.id && model.selectedItemID == item.id)
    #expect(!model.checkedItems.contains { $0.id == item.id })
    #expect(model.checkedItems.map(\.id) == model.visibleRows.filter(\.isChecked).map(\.id))
    model.query = "Kit"
    #expect(model.checkedItems.map(\.id) == [small.lastPathComponent])
    model.query = ""

    try #require(await model.readSnapshot(preservingAudio: true))
    #expect(model.visibleItems.first?.id == item.id && !model.checkedItems.contains { $0.id == item.id })
    try FileManager.default.moveItem(at: large, to: f.base.appendingPathComponent("Previous.pkg"))
    try f.file(large.lastPathComponent, contents: "replacement")
    try #require(await model.readSnapshot(preservingAudio: true))
    let replacement = try #require(model.visibleItems.first { $0.id == item.id })
    #expect(replacement.identity != item.identity && model.isChecked(replacement))
}
