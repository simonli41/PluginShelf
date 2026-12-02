import Foundation
import Testing
@testable import PluginShelf
@testable import RackCore

@MainActor @Test func catalogSortIsNaturalAndSavedSearchesKeepTheirDirection() throws {
    let suite = "test.PluginShelf.sort." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let model = Model(defaults: defaults)
    for (index, version) in ["2.10", "2.2", "1.0", "—", "—"].enumerated() {
        let id = String(index)
        model.inventory.plugins.append(Plugin(path: id, name: "Plugin " + ["10", "2", "1", "4", "3"][index], format: .vst3,
            scope: "当前用户", version: version, bundleID: id, modified: Date(), link: false))
    }
    model.receiptDates = ["0": Date(timeIntervalSince1970: 20), "1": Date(timeIntervalSince1970: 10)]
    #expect(model.visibleCatalog.map(\.id) == ["2", "1", "4", "3", "0"])
    model.catalogOrder = .version
    #expect(model.visibleCatalog.map(\.id) == ["0", "1", "2", "4", "3"])
    model.catalogSort.order = .forward
    #expect(model.visibleCatalog.map(\.id) == ["2", "1", "0", "4", "3"])
    model.saveSearch("Versions")
    let preset = try #require(model.savedSearches.first)
    model.catalogOrder = .newest
    #expect(model.visibleCatalog.map(\.id) == ["0", "1", "2", "4", "3"])
    model.catalogSort.order = .forward
    #expect(model.catalogOrder == .oldest && model.visibleCatalog.map(\.id) == ["1", "0", "2", "4", "3"])
    model.loadSearch(preset)
    #expect(model.catalogOrder == .version && model.catalogSort.order == .forward)
    #expect(model.visibleCatalog.map(\.id) == ["2", "1", "0", "4", "3"])
    let data = try JSONEncoder().encode(preset)
    var old = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    old.removeValue(forKey: "descending")
    model.loadSearch(try JSONDecoder().decode(SavedSearch.self, from: JSONSerialization.data(withJSONObject: old)))
    #expect(model.catalogOrder == .version && model.catalogSort.order == .reverse)

    model.receiptDates["0"] = Date(timeIntervalSinceNow: -300)
    model.catalogFilter.period = .week
    #expect(model.visibleCatalog.map(\.id) == ["0"])
    model.catalogFilter.period = .unknown
    #expect(model.visibleCatalog.map(\.id) == ["2", "4", "3"])
}

@Test func catalogPeriodMatchesInclusiveDateBoundaries() throws {
    let now = Date(timeIntervalSince1970: 1_774_224_000)
    let cases: [(CatalogPeriod, Int)] = [(.week, 7), (.month, 30), (.quarter, 90)]
    for (period, days) in cases {
        let start = try #require(Calendar.current.date(byAdding: .day, value: -days, to: now))
        let matches = period.dateMatcher(relativeTo: now)
        #expect(matches(start) && matches(now))
        #expect(!matches(start.addingTimeInterval(-1)) && !matches(now.addingTimeInterval(1)))
        #expect(!matches(nil))
    }
    let all = CatalogPeriod.all.dateMatcher(relativeTo: now)
    let unknown = CatalogPeriod.unknown.dateMatcher(relativeTo: now)
    #expect(all(nil) && all(now.addingTimeInterval(1)))
    #expect(unknown(nil) && !unknown(now))
}

@MainActor @Test func savedSearchRestoresTheExactProductFamilyAfterRelaunch() throws {
    let suite = "test.PluginShelf.familySearch." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let model = Model(defaults: defaults)
    let fixtures: [(id: String, vendor: String, format: Format)] = [
        ("desk-au", "Desk Audio", .au),
        ("desk-vst3", "Desk Audio", .vst3),
        ("harbor-vst3", "Harbor DSP", .vst3),
    ]
    for fixture in fixtures {
        model.inventory.plugins.append(Plugin(path: fixture.id, name: "Copper Delay", format: fixture.format,
            scope: "当前用户", version: "1.0", bundleID: fixture.id, modified: Date(), link: false))
        model.applyOverride(CatalogOverride(vendor: fixture.vendor, family: "Copper Delay"), path: fixture.id)
    }
    let family = try #require(model.catalog.first { $0.id == "desk-au" })
    model.focusedFamily = family.familyKey
    let expected: Set<String> = ["desk-au", "desk-vst3"]
    #expect(Set(model.visibleCatalog.map(\.id)) == expected)
    model.saveSearch("Copper Delay")

    let reopened = Model(defaults: defaults)
    reopened.inventory = model.inventory
    #expect(reopened.visibleCatalog.count == fixtures.count)
    let preset = try #require(reopened.savedSearches.first)
    reopened.loadSearch(preset)
    #expect(reopened.focusedFamily == family.familyKey)
    #expect(Set(reopened.visibleCatalog.map(\.id)) == expected)

    let encoded = try JSONEncoder().encode(preset)
    var legacy = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
    legacy.removeValue(forKey: "familyKey")
    reopened.loadSearch(try JSONDecoder().decode(SavedSearch.self, from: JSONSerialization.data(withJSONObject: legacy)))
    #expect(reopened.focusedFamily == nil && reopened.visibleCatalog.count == fixtures.count)

    reopened.catalogFilter.familiesOnly = true
    reopened.format = .vst3
    let catalog = reopened.catalog
    let families = Dictionary(grouping: catalog, by: \.familyKey)
    #expect(reopened.visibleCatalog(in: catalog, families: families).map(\.id) == ["desk-vst3"])
    #expect(reopened.visibleCatalog.map(\.id) == ["desk-vst3"])
}

@MainActor @Test func typeSearchIncludesTheSameMixedPluginsAsTheTypeFilter() throws {
    let suite = "test.PluginShelf.typeSearch." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let model = Model(defaults: defaults)
    for (name, categories) in [("effect", ["Fx"]), ("instrument", ["Instrument"]), ("mixed", ["Fx", "Instrument"])] {
        let metadata = CatalogMetadata(name: name, format: .vst3, info: [:], module: [
            "Classes": [["Category": "Audio Module Class", "Sub Categories": categories]],
        ], fileCreated: nil)
        model.inventory.plugins.append(Plugin(path: name, name: name, format: .vst3, scope: "当前用户",
            version: "1.0", bundleID: name, modified: Date(), link: false, metadata: metadata))
    }

    let cases: [(kind: PluginKind, query: String, expected: Set<String>)] = [
        (.effect, "type:fx", ["effect", "mixed"]),
        (.instrument, "类型:乐器", ["instrument", "mixed"]),
        (.mixed, "type:hybrid", ["mixed"]),
    ]
    for sample in cases {
        model.catalogFilter.kind = sample.kind
        #expect(Set(model.visibleCatalog.map(\.id)) == sample.expected)
        model.catalogFilter.kind = nil
        model.query = sample.query
        #expect(Set(model.visibleCatalog.map(\.id)) == sample.expected)
        model.query = ""
    }
    model.query = "type:fx type:instrument"
    #expect(model.visibleCatalog.map(\.id) == ["mixed"])
    model.query = "-类型:效果器"
    #expect(model.visibleCatalog.map(\.id) == ["instrument"])
}
