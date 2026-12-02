import Combine
import Foundation
import InstallerShelfCore
import InstallerShelfWorkflow
import Testing

@MainActor private func idlePlugins(_ model: ShelfModel) async throws {
    let end = ContinuousClock.now + .seconds(25)
    while model.busy != nil && ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(10)) }
    try #require(model.busy == nil && model.loadError == nil)
}

@MainActor @Test func audioCategoryFindsReviewItemsAndArchivesOnlyExplicitVisibleSelections() async throws {
    let f = try ShelfFixture()
    try f.zip("A.zip", entries: ["Delay.vst3/Contents/MacOS/Delay": "vst3"])
    try f.file("B.clap/Contents/MacOS/B")
    try f.file("Kept.clap/Contents/MacOS/Kept")
    try f.file("Ordinary.pkg")
    try f.file("FabFilter Pro-Q 4.pkg")
    try f.archiveFile("Earlier.vst3/Contents/MacOS/Earlier")
    let kept = try #require(try await f.store.snapshot().downloads.first { $0.name == "Kept.clap" })
    try await f.store.setRetained(true, item: kept)
    let model = ShelfModel(store: f.store)
    try #require(await model.readSnapshot())
    #expect(model.checkedItems.contains { $0.name == "Ordinary.pkg" })
    model.chooseCategory(.audioPlugins)
    try await idlePlugins(model)
    #expect(model.recognitionReport == nil)
    #expect(Set(model.visibleItems.map(\.name)) == ["A.zip", "B.clap", "Kept.clap"])
    #expect(model.checkedItems.isEmpty)
    var selectionUpdates = 0
    let subscription = model.objectWillChange.sink { _ in selectionUpdates += 1 }
    model.toggleAll([])
    model.toggleAll(model.visibleItems.filter(\.isRetained))
    #expect(selectionUpdates == 0)
    model.toggleAll(model.visibleItems)
    #expect(selectionUpdates == 1)
    subscription.cancel()
    #expect(Set(model.checkedItems.map(\.name)) == ["A.zip", "B.clap"])
    model.query = "B.clap"
    model.archiveChecked()
    try await idlePlugins(model)
    #expect(model.checkedItems.isEmpty && model.notice?.issues.isEmpty == true)
    let batch = try #require(model.notice?.batchID)
    #expect(model.snapshot?.history.first?.entries.map(\.originalName) == ["B.clap"])
    #expect(model.snapshot?.downloads.contains { $0.name == "Ordinary.pkg" } == true)
    model.query = ""
    #expect(model.checkedItems.map(\.name) == ["A.zip"])
    model.page = .archive
    #expect(model.format == .audioPlugins)
    try await idlePlugins(model)
    #expect(Set(model.visibleItems.map(\.name)) == ["B.clap", "Earlier.vst3"])
    model.restore(batchID: batch)
    try await idlePlugins(model)
    #expect(try f.contents("B.clap/Contents/MacOS/B") == "installer")
}

@MainActor @Test func viewingRecognitionResultsReusesUnchangedFilesAndRechecksChangedContent() async throws {
    let f = try ShelfFixture()
    try f.zip("A.zip", entries: ["sample.wav": "sample"])
    let replaced = try f.zip("B.zip", entries: ["old.wav": "sample"])
    try f.file("C.pkg/Contents/Payload/readme.txt")
    let removed = try f.file("Removed.pkg")
    let model = ShelfModel(store: f.store)
    try #require(await model.readSnapshot())
    model.chooseCategory(.audioPlugins)
    try await idlePlugins(model)
    let unchanged = try #require(model.snapshot?.downloads.first { $0.name == "A.zip" })
    let directory = try #require(model.snapshot?.downloads.first { $0.name == "C.pkg" })
    #expect(model.recognitionReport == nil && model.visibleItems.isEmpty)
    #expect(model.audioResult(unchanged, on: .inbox).verdict == .notFound)

    try FileManager.default.removeItem(at: replaced)
    try f.zip("B.zip", entries: ["Delay.vst3/Contents/MacOS/Delay": "vst3"])
    try f.file("C.pkg/Contents/Payload/Delay.clap/Contents/MacOS/Delay")
    try FileManager.default.removeItem(at: removed)
    model.showPluginRecognitionResults()
    let report = try #require(model.recognitionReport)
    var cachedVerdict: AudioPluginVerdict?
    let observed = report.$currentName.sink { name in
        if name == unchanged.name { cachedVerdict = model.audioResult(unchanged, on: .inbox).verdict }
    }
    try await idlePlugins(model)
    observed.cancel()
    #expect(cachedVerdict == .notFound)
    #expect(report.phase == .complete && report.total == 3 && report.completed == 3)
    let confirmed = try #require(report.groups[.confirmed])
    #expect(confirmed.map(\.item.name) == ["B.zip", "C.pkg"])
    #expect(confirmed.last?.item.modified == directory.modified)
    #expect(report.groups[.notFound]?.map(\.item.name) == [unchanged.name])

    model.startPluginRecognition()
    let refreshed = try #require(model.recognitionReport)
    var refreshedVerdict: AudioPluginVerdict?
    let observedRefresh = refreshed.$currentName.sink { name in
        if name == unchanged.name { refreshedVerdict = model.audioResult(unchanged, on: .inbox).verdict }
    }
    try await idlePlugins(model)
    observedRefresh.cancel()
    #expect(refreshedVerdict == AudioPluginInspection.initial(for: unchanged).verdict)
    #expect(refreshed.groups[.notFound]?.map(\.item.name) == [unchanged.name])
}

@MainActor @Test func reportSelectionSeparatesLocationsAndSuspectsAndRechecksFileIdentityBeforeMoving() async throws {
    let f = try ShelfFixture()
    try f.file("A.clap/Contents/MacOS/A")
    try f.archiveFile("A.clap/Contents/MacOS/A")
    try f.file("Serum 2.pkg", contents: "opaque first")
    try f.file("Impossible.pkg", contents: "other")
    let model = ShelfModel(store: f.store)
    model.startPluginRecognition()
    try await idlePlugins(model)
    let report = try #require(model.recognitionReport)
    let confirmed = try #require(report.groups[.confirmed])
    #expect(confirmed.count == 2 && confirmed.filter(\.canSelect).count == 1)
    #expect(report.groups[.unknown]?.first?.canSelect == false && model.selectedPlugins(in: report).isEmpty)
    model.togglePluginSelection(confirmed.filter(\.canSelect).map(\.item))
    #expect(model.selectedPlugins(in: report).map(\.name) == ["A.clap"])
    let possible = try #require(report.groups[.possible]?.first)
    #expect(possible.canSelect)
    model.setPluginSelected(true, for: possible.item)
    #expect(model.selectedPlugins(in: report).count == 2)
    try #require(await model.readSnapshot(preservingAudio: true))
    #expect(model.selectedPlugins(in: report).count == 2)
    // Replace a checked file before pressing Archive. Its replacement must stay in the source.
    try f.file("Serum 2.pkg", contents: "opaque replacement")
    model.archivePlugins(in: report)
    model.archivePlugins(in: report)
    try await idlePlugins(model)
    #expect(model.recognitionReport == nil && model.format == .audioPlugins)
    #expect(model.snapshot?.history.count == 1 && model.snapshot?.history.first?.entries.count == 1)
    #expect(model.snapshot?.history.first?.entries.first?.originalName == "A.clap")
    #expect(model.notice?.issues.first?.item == "Serum 2.pkg")
    #expect(try f.contents("Serum 2.pkg") == "opaque replacement")
    #expect(try f.contents("A.clap/Contents/MacOS/A", archived: true) == "installer")
    #expect(model.snapshot?.archived.count == 2)
    let id = try #require(model.notice?.batchID)
    model.restore(batchID: id)
    try await idlePlugins(model)
    #expect(model.visibleItems.map(\.name) == ["A.clap"] && model.checkedItems.isEmpty)
    model.startPluginRecognition()
    try await idlePlugins(model)
    let fresh = try #require(model.recognitionReport)
    let suspect = try #require(fresh.groups[.possible]?.first)
    model.setPluginSelected(true, for: suspect.item)
    model.archivePlugins(in: fresh)
    try await idlePlugins(model)
    #expect(try f.contents("Serum 2.pkg", archived: true) == "opaque replacement")
    #expect(try f.contents("Impossible.pkg") == "other")
}
