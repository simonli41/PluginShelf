import Foundation
import InstallerShelfCore
import InstallerShelfWorkflow
import Testing

@MainActor private func waitForFolder(_ model: ShelfModel) async throws {
    let end = ContinuousClock.now + .seconds(25)
    while model.busy != nil && ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(10)) }
    try #require(model.busy == nil)
}

@MainActor @Test func selectedRootsKeepTheirOwnHistoryAudioResultsAndRestoreTargetsAcrossRelaunch() async throws {
    let f = try ShelfFixture(), fm = FileManager.default
    let suite = "PluginShelf.folder." + UUID().uuidString
    let prefs = try #require(UserDefaults(suiteName: suite))
    defer { prefs.removePersistentDomain(forName: suite) }
    let prior = try f.file("Shared.pkg", contents: "Downloads")
    let model = ShelfModel(store: f.store, defaults: prefs)
    try #require(model.isDefaultFolder && model.locations.downloads == f.downloads)
    try #require(await model.readSnapshot())
    model.archiveChecked()
    try await waitForFolder(model)
    let originalBatch = try #require(model.notice?.batchID)

    let a = f.base.appendingPathComponent("Disk A/音乐 安装包", isDirectory: true)
    let b = f.base.appendingPathComponent("Disk B/音乐 安装包", isDirectory: true)
    for folder in [a, b] { try fm.createDirectory(at: folder, withIntermediateDirectories: true) }
    for (folder, contents) in [(a, "A"), (b, "B")] {
        try Data(contents.utf8).write(to: folder.appendingPathComponent("Shared.pkg"))
    }
    let loose = a.appendingPathComponent("Delay.vst3/Contents/MacOS")
    try fm.createDirectory(at: loose, withIntermediateDirectories: true)
    try Data("fixture".utf8).write(to: loose.appendingPathComponent("Delay"))
    model.page = .history
    model.query = "old query"
    model.selectedBatchID = originalBatch
    model.chooseFolder(a)
    try await waitForFolder(model)
    #expect(!model.isDefaultFolder && model.folderName == a.lastPathComponent)
    #expect(model.snapshot?.history.isEmpty == true && model.query.isEmpty && model.page == .inbox && model.selectedBatchID == nil)
    let recordsA = model.locations.stateDirectory
    model.archiveChecked()
    try await waitForFolder(model)
    let batchA = try #require(model.notice?.batchID)
    let plug = try #require(model.snapshot?.downloads.first)
    model.toggleRetained(plug)
    try await waitForFolder(model)
    model.startPluginRecognition()
    try await waitForFolder(model)
    let report = try #require(model.recognitionReport)
    let match = try #require(report.groups[.confirmed]?.first)
    #expect(match.page == .inbox && match.url.deletingLastPathComponent().standardizedFileURL.path == a.resolvingSymlinksInPath().path)
    #expect(report.total == 2 && report.groups[.unknown]?.first?.page == .archive)
    #expect(try String(contentsOf: a.appendingPathComponent("安装包归档/Shared.pkg"), encoding: .utf8) == "A")
    #expect(!fm.fileExists(atPath: prior.path))

    // Simulate a remount assigning a different BSD device number to the same APFS volume.
    let state = recordsA.appendingPathComponent("State.json")
    var json = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: state)) as? [String: Any])
    var retainedIDs = try #require(json["retained"] as? [[String: Any]])
    var batches = try #require(json["batches"] as? [[String: Any]])
    var entries = try #require(batches[0]["entries"] as? [[String: Any]])
    var identity = try #require(entries[0]["identity"] as? [String: Any])
    identity["device"] = -97
    entries[0]["identity"] = identity
    batches[0]["entries"] = entries
    retainedIDs[0]["device"] = -97
    json["batches"] = batches
    json["retained"] = retainedIDs
    try JSONSerialization.data(withJSONObject: json).write(to: state, options: .atomic)
    let reopened = ShelfModel(store: f.store, defaults: prefs)
    try #require(await reopened.readSnapshot())
    #expect(reopened.locations.stateDirectory == recordsA && reopened.snapshot?.downloads.first?.isRetained == true)
    reopened.chooseFolder(b)
    try await waitForFolder(reopened)
    #expect(reopened.locations.stateDirectory != recordsA && reopened.snapshot?.history.isEmpty == true)
    #expect(reopened.snapshot?.downloads.map(\.name) == ["Shared.pkg"] && reopened.recognitionReport == nil)
    reopened.restore(batchID: batchA)
    try await waitForFolder(reopened)
    #expect(try String(contentsOf: b.appendingPathComponent("Shared.pkg"), encoding: .utf8) == "B")
    #expect(try String(contentsOf: a.appendingPathComponent("安装包归档/Shared.pkg"), encoding: .utf8) == "A")

    reopened.chooseFolder(a)
    try await waitForFolder(reopened)
    #expect(reopened.locations.stateDirectory == recordsA && reopened.snapshot?.history.map(\.id) == [batchA])
    reopened.restore(batchID: batchA)
    try await waitForFolder(reopened)
    #expect(try String(contentsOf: a.appendingPathComponent("Shared.pkg"), encoding: .utf8) == "A")
    reopened.restoreDefaultFolder()
    try await waitForFolder(reopened)
    #expect(reopened.isDefaultFolder && reopened.locations.stateDirectory == f.stateDirectory)
    #expect(reopened.snapshot?.history.map(\.id) == [originalBatch])
    reopened.restore(batchID: originalBatch)
    try await waitForFolder(reopened)
    #expect(try String(contentsOf: prior, encoding: .utf8) == "Downloads")
    #expect(ShelfModel(store: f.store, defaults: prefs).isDefaultFolder)
}

@MainActor @Test func unavailableDirectoryAndInvalidSelectionAllowRecoveryWithoutScanningDownloads() async throws {
    let f = try ShelfFixture(), fm = FileManager.default
    let suite = "PluginShelf.offline." + UUID().uuidString
    let prefs = try #require(UserDefaults(suiteName: suite))
    defer { prefs.removePersistentDomain(forName: suite) }
    let model = ShelfModel(store: f.store, defaults: prefs)
    let folder = f.base.appendingPathComponent("Portable", isDirectory: true)
    try fm.createDirectory(at: folder, withIntermediateDirectories: false)
    model.chooseFolder(folder)
    try await waitForFolder(model)
    let journal = model.locations.stateDirectory
    let bad = try f.file("not-a-directory.pkg")
    model.chooseFolder(bad)
    try await waitForFolder(model)
    #expect(model.presentedIssues != nil && model.locations.stateDirectory == journal)
    // Deleting an empty fixture simulates a selected volume being unavailable on next launch.
    try fm.removeItem(at: folder)
    let reopened = ShelfModel(store: f.store, defaults: prefs)
    #expect(!reopened.isDefaultFolder)
    #expect(await reopened.readSnapshot() == false && reopened.loadError != nil && reopened.snapshot == nil)
    reopened.startPluginRecognition()
    try await waitForFolder(reopened)
    if case .failed? = reopened.recognitionReport?.phase {} else { Issue.record("不可用的自选目录应报告读取失败") }
    #expect(reopened.recognitionReport?.completed == 0)
    try fm.createDirectory(at: folder, withIntermediateDirectories: false)
    try Data("other folder".utf8).write(to: folder.appendingPathComponent("Foreign.pkg"))
    #expect(await reopened.readSnapshot() == false && reopened.snapshot == nil)
    reopened.restoreDefaultFolder()
    try await waitForFolder(reopened)
    #expect(reopened.loadError == nil && reopened.isDefaultFolder && reopened.snapshot?.downloads.first?.name == bad.lastPathComponent)
}

@MainActor @Test func selectionFollowsRenamedFolderAndFindsItsJournalWhenSelectedAgain() async throws {
    let f = try ShelfFixture(), fm = FileManager.default
    let original = f.base.appendingPathComponent("Original", isDirectory: true)
    let renamed = f.base.appendingPathComponent("New Name", isDirectory: true)
    try fm.createDirectory(at: original, withIntermediateDirectories: false)
    let suite = "PluginShelf.renamed." + UUID().uuidString
    let prefs = try #require(UserDefaults(suiteName: suite))
    defer { prefs.removePersistentDomain(forName: suite) }
    let model = ShelfModel(store: f.store, defaults: prefs)
    model.chooseFolder(original)
    try await waitForFolder(model)
    let journal = model.locations.stateDirectory
    try fm.moveItem(at: original, to: renamed)
    let reopened = ShelfModel(store: f.store, defaults: prefs)
    try #require(await reopened.readSnapshot())
    #expect(reopened.locations.stateDirectory == journal && reopened.folderName == "New Name")
    reopened.restoreDefaultFolder()
    try await waitForFolder(reopened)
    reopened.chooseFolder(renamed)
    try await waitForFolder(reopened)
    #expect(reopened.locations.stateDirectory == journal)
}
