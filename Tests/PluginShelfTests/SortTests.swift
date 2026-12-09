import Foundation
import Testing
@testable import PluginShelf
@testable import RackCore

@MainActor @Test func catalogSortIsNaturalAndSavedSearchesKeepTheirDirection() throws {
    let suite = "test.PluginShelf.sort." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let model = Model(defaults: defaults)
    for (index, version) in ["2.10", "2.2", "1.0"].enumerated() {
        let id = String(index)
        model.inventory.plugins.append(Plugin(path: id, name: "Plugin " + ["10", "2", "1"][index], format: .vst3,
            scope: "当前用户", version: version, bundleID: id, modified: Date(), link: false))
    }
    model.receiptDates = ["0": Date(timeIntervalSince1970: 20), "1": Date(timeIntervalSince1970: 10)]
    #expect(model.visibleCatalog.map(\.id) == ["2", "1", "0"])
    model.catalogOrder = .version
    #expect(model.visibleCatalog.map(\.id) == ["0", "1", "2"])
    model.catalogSort.order = .forward
    #expect(model.visibleCatalog.map(\.id) == ["2", "1", "0"])
    model.saveSearch("Versions")
    let preset = try #require(model.savedSearches.first)
    model.catalogOrder = .newest
    #expect(model.visibleCatalog.map(\.id) == ["0", "1", "2"])
    model.catalogSort.order = .forward
    #expect(model.catalogOrder == .oldest && model.visibleCatalog.map(\.id) == ["1", "0", "2"])
    model.loadSearch(preset)
    #expect(model.catalogOrder == .version && model.catalogSort.order == .forward)
    let data = try JSONEncoder().encode(preset)
    var old = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    old.removeValue(forKey: "descending")
    model.loadSearch(try JSONDecoder().decode(SavedSearch.self, from: JSONSerialization.data(withJSONObject: old)))
    #expect(model.catalogOrder == .version && model.catalogSort.order == .reverse)
}
