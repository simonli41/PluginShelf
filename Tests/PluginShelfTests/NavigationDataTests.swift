import Foundation
import Testing
@testable import PluginShelf
@testable import RackCore

@MainActor @Test
func snapshotPreparationPublishesOnlyTheCurrentComparison() async throws {
    let model = Model()
    let original = navigationPlugin(path: "/Fixture/original.vst3")
    let newest = navigationPlugin(path: "/Fixture/newest.vst3")
    let olderInventory = (0..<6_000).map { navigationPlugin(path: "/Fixture/Old \($0).vst3") }

    model.inventory.plugins = olderInventory
    model.baseline = Snapshot([original])
    model.baseline = Snapshot(olderInventory)
    model.inventory.plugins = [newest]
    model.baseline = Snapshot([original])

    // Synchronous workflow consumers can still read the current comparison.
    let expected = [newest.path, original.path].sorted()
    #expect(model.differences.map(\.path) == expected)
    try await waitForNavigationData("The snapshot comparison did not finish.") {
        model.preparedSnapshotDifferences != nil
    }
    #expect(model.preparedSnapshotDifferences?.map(\.path) == expected)

    model.inventory.plugins = olderInventory
    model.baseline = nil
    try await Task.sleep(for: .milliseconds(40))
    #expect(model.preparedSnapshotDifferences?.isEmpty == true)
}

@MainActor @Test
func receiptDiscoveryPublishesAReadyCatalogWithReceiptDates() async throws {
    let user = URL(fileURLWithPath: "/PluginShelf/Test/Library")
    let layout = Layout(user: user)
    let path = layout.root(.vst3, user: true).appendingPathComponent("Echo.vst3").path
    let date = Date(timeIntervalSince1970: 1_795_824_000)
    let reader = Receipts(query: { arguments in
        let plist: Any
        switch arguments.first {
        case "--pkgs-plist": plist = ["org.pluginshelf.test.echo"]
        case "--pkg-info-plist":
            plist = ["volume": "/", "install-location": user.path, "install-time": date.timeIntervalSince1970]
        case "--files": return Data("Audio/Plug-Ins/VST3/Echo.vst3/Contents/Info.plist".utf8)
        default: throw CocoaError(.fileReadUnknown)
        }
        return try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
    })
    let model = Model(layout: layout, receiptReader: reader)
    model.inventory.plugins = [navigationPlugin(path: path)]
    model.catalogOrder = .newest
    let previous = model.catalogIndex
    #expect(model.visibleCatalog.first?.receiptDate == nil)

    model.loadReceipts()
    try #require(model.scanningReceipts)
    try await waitForNavigationData("Receipt discovery did not finish.") { !model.scanningReceipts }
    try #require(model.receiptReady, "Receipt discovery failed. \(model.message ?? "No error message")")
    let prepared = try #require(model.cachedCatalog)
    #expect(prepared !== previous)
    #expect(model.receiptDates == [path: date])
    #expect(model.visibleCatalog.first?.receiptDate == date)
}

@MainActor
private func waitForNavigationData(_ timeout: Comment, _ ready: () -> Bool) async throws {
    let deadline = ContinuousClock.now + .seconds(20)
    while !ready() && ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(10))
    }
    try #require(ready(), timeout)
}

private func navigationPlugin(path: String) -> Plugin {
    Plugin(path: path, name: (path as NSString).lastPathComponent, format: .vst3, scope: "当前用户",
           version: "1.0", bundleID: "org.pluginshelf.fixture", modified: .distantPast, link: false)
}
