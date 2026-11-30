import Foundation
import RackCore

enum CatalogPeriod: String, CaseIterable, Codable {
    case all = "任意日期", week = "最近 7 天", month = "最近 30 天", quarter = "最近 90 天", unknown = "无日期"
    func includes(_ date: Date?, now: Date = Date()) -> Bool {
        switch self {
        case .all: return true
        case .unknown: return date == nil
        case .week, .month, .quarter:
            let days = self == .week ? 7 : self == .month ? 30 : 90
            guard let date, let start = Calendar.current.date(byAdding: .day, value: -days, to: now) else { return false }
            return date >= start && date <= now
        }
    }
}

enum CatalogOrder: String, CaseIterable, Codable {
    case name = "名称", vendor = "厂商", type = "类型", newest = "日期（最新）", oldest = "日期（最早）",
         family = "产品系列", version = "版本"
}

struct CatalogFilter: Equatable, Codable {
    var vendor: String?
    var kind: PluginKind?
    var period = CatalogPeriod.all
    var receiptOnly = false
    var favoritesOnly = false
    var familiesOnly = false
}

struct SavedSearch: Identifiable, Codable, Equatable {
    var id = UUID()
    let name: String
    let query: String
    let format: Format?
    let scope: String
    let filter: CatalogFilter
    let order: CatalogOrder
}

extension Model {
    var catalog: [CatalogItem] {
        let names = Dictionary(grouping: inventory.plugins.filter { $0.metadata?.vendor != nil }) { plugin in
            (plugin.metadata?.vendor ?? "") + "\u{1f}" + plugin.name.lowercased()
        }
        return inventory.plugins.map { plugin in
            let kin = names[(plugin.metadata?.vendor ?? "") + "\u{1f}" + plugin.name.lowercased(), default: []]
            let types = Set(kin.compactMap { $0.format != plugin.format ? $0.metadata?.kind : nil }.filter { $0 != .unknown })
            return CatalogItem(plugin, receiptDate: receiptDates[plugin.id], override: overrides[plugin.id],
                               favorite: favorites.contains(plugin.id), relatedKind: types.count == 1 ? types.first : nil)
        }
    }

    var visibleCatalog: [CatalogItem] { visibleCatalog(in: catalog) }

    var hasCatalogFilters: Bool {
        !query.isEmpty || format != nil || scope != "全部位置" || catalogFilter != CatalogFilter() || focusedFamily != nil
    }

    func focusLibrarySearch() {
        page = .library
        librarySearchRequest = UUID()
    }

    func visibleCatalog(in all: [CatalogItem]) -> [CatalogItem] {
        let counts = Dictionary(grouping: all, by: \.familyKey).mapValues(\.count)
        let search = CatalogQuery(query)
        let vendor = catalogFilter.vendor.map(VendorCatalog.canonicalName)
        let now = Date()
        return all.filter { item in
            (format == nil || format == item.plugin.format) &&
            (scope == "全部位置" || item.plugin.scope == scope) &&
            (vendor == nil || vendor == VendorCatalog.canonicalName(item.vendor)) &&
            (catalogFilter.kind == nil || catalogFilter.kind == item.kind ||
                (item.kind == .mixed && [.effect, .instrument].contains(catalogFilter.kind))) &&
            (!catalogFilter.receiptOnly || item.receiptDate != nil) &&
            (!catalogFilter.favoritesOnly || item.favorite) &&
            (!catalogFilter.familiesOnly || counts[item.familyKey, default: 0] > 1) &&
            (focusedFamily == nil || focusedFamily == item.familyKey) &&
            catalogFilter.period.includes(item.date, now: now) && search.matches(item)
        }.sorted { a, b in
            let result: ComparisonResult
            switch catalogOrder {
            case .name: result = a.plugin.name.localizedStandardCompare(b.plugin.name)
            case .vendor: result = a.vendor.localizedStandardCompare(b.vendor)
            case .type: result = a.kind.rawValue.localizedStandardCompare(b.kind.rawValue)
            case .family: result = a.family.localizedStandardCompare(b.family)
            case .version: result = b.plugin.version.localizedStandardCompare(a.plugin.version)
            case .newest, .oldest:
                if let first = a.date, let second = b.date {
                    result = catalogOrder == .newest ? second.compare(first) : first.compare(second)
                } else {
                    result = a.date != nil ? .orderedAscending : b.date != nil ? .orderedDescending : .orderedSame
                }
            }
            if result != .orderedSame { return result == .orderedAscending }
            let names = a.plugin.name.localizedStandardCompare(b.plugin.name)
            return names == .orderedSame ? a.id < b.id : names == .orderedAscending
        }
    }

    func clearSearch() {
        query = ""; format = nil; scope = "全部位置"; catalogFilter = CatalogFilter(); focusedFamily = nil
    }

    func toggleFavorites(_ ids: Set<String>) {
        if ids.isSubset(of: favorites) { favorites.subtract(ids) } else { favorites.formUnion(ids) }
        defaults.set(favorites.sorted(), forKey: "catalogFavorites")
    }

    func applyOverride(_ override: CatalogOverride, path: String) {
        if override.isEmpty { overrides.removeValue(forKey: path) } else { overrides[path] = override }
        defaults.set(try? JSONEncoder().encode(overrides), forKey: "catalogOverrides")
    }

    func assignFamily(_ name: String, to paths: Set<String>) {
        for path in paths {
            let previous = overrides[path]
            let value = CatalogOverride(vendor: previous?.vendor, kind: previous?.kind, family: name)
            if value.isEmpty { overrides.removeValue(forKey: path) } else { overrides[path] = value }
        }
        defaults.set(try? JSONEncoder().encode(overrides), forKey: "catalogOverrides")
    }

    func saveSearch(_ name: String) {
        let label = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !label.isEmpty else { return }
        let preset = SavedSearch(name: label, query: query, format: format, scope: scope, filter: catalogFilter, order: catalogOrder)
        savedSearches.removeAll { $0.name.localizedCaseInsensitiveCompare(label) == .orderedSame }
        savedSearches.append(preset)
        defaults.set(try? JSONEncoder().encode(savedSearches), forKey: "catalogSavedSearches")
    }

    func removeSearch(_ id: UUID) {
        savedSearches.removeAll { $0.id == id }
        defaults.set(try? JSONEncoder().encode(savedSearches), forKey: "catalogSavedSearches")
    }

    func loadSearch(_ preset: SavedSearch) {
        query = preset.query; format = preset.format; scope = preset.scope
        catalogFilter = preset.filter; catalogOrder = preset.order; focusedFamily = nil
    }
}
