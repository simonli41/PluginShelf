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
