import Foundation
import RackCore

enum CatalogPeriod: String, CaseIterable, Codable {
    case all = "任意日期", week = "最近 7 天", month = "最近 30 天", quarter = "最近 90 天", unknown = "无日期"

    func dateMatcher(relativeTo now: Date) -> (Date?) -> Bool {
        switch self {
        case .all: return { _ in true }
        case .unknown: return { $0 == nil }
        case .week, .month, .quarter:
            let days = self == .week ? 7 : self == .month ? 30 : 90
            guard let start = Calendar.current.date(byAdding: .day, value: -days, to: now) else { return { _ in false } }
            return { date in
                guard let date else { return false }
                return date >= start && date <= now
            }
        }
    }
}

enum CatalogOrder: String, CaseIterable, Codable {
    case name = "名称", vendor = "厂商", type = "类型", newest = "日期（最新）", oldest = "日期（最早）",
         family = "产品系列", version = "版本", format = "格式"

    var comparator: KeyPathComparator<CatalogItem> {
        switch self {
        case .name: return KeyPathComparator(\.plugin.name, comparator: .localizedStandard)
        case .vendor: return KeyPathComparator(\.vendor, comparator: .localizedStandard)
        case .type: return KeyPathComparator(\.kind.rawValue, comparator: .localizedStandard)
        case .format: return KeyPathComparator(\.plugin.format.rawValue, comparator: .localizedStandard)
        case .family: return KeyPathComparator(\.family, comparator: .localizedStandard)
        case .version: return KeyPathComparator(\.plugin.version, comparator: .localizedStandard, order: .reverse)
        case .newest, .oldest: return KeyPathComparator(\.date, order: self == .newest ? .reverse : .forward)
        }
    }

    init(_ sort: KeyPathComparator<CatalogItem>) {
        if sort.keyPath == \CatalogItem.date {
            self = sort.order == .reverse ? .newest : .oldest
        } else {
            self = Self.allCases.first { $0.comparator.keyPath == sort.keyPath } ?? .name
        }
    }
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
    var descending: Bool?
    let familyKey: String?
}

extension Model {
    var catalogOrder: CatalogOrder {
        get { CatalogOrder(catalogSort) }
        set { catalogSort = newValue.comparator }
    }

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

    func visibleCatalog(in all: [CatalogItem], families: [String: [CatalogItem]]? = nil) -> [CatalogItem] {
        let familyGroups = families ?? (catalogFilter.familiesOnly ? Dictionary(grouping: all, by: \.familyKey) : [:])
        let search = CatalogQuery(query)
        let vendor = catalogFilter.vendor.map(VendorCatalog.canonicalName)
        let matchesDate = catalogFilter.period.dateMatcher(relativeTo: Date())
        let sort = catalogSort
        let sortingByDate = sort.keyPath == \CatalogItem.date
        let sortingByVersion = sort.keyPath == \CatalogItem.plugin.version
        return all.filter { item in
            (format == nil || format == item.plugin.format) &&
            (scope == "全部位置" || item.plugin.scope == scope) &&
            (vendor == nil || vendor == VendorCatalog.canonicalName(item.vendor)) &&
            (catalogFilter.kind.map { kind in
                item.kind == kind || (item.kind == .mixed && PluginKind.mixedFilterKinds.contains(kind))
            } ?? true) &&
            (!catalogFilter.receiptOnly || item.receiptDate != nil) &&
            (!catalogFilter.favoritesOnly || item.favorite) &&
            (!catalogFilter.familiesOnly || (familyGroups[item.familyKey]?.count ?? 0) > 1) &&
            (focusedFamily == nil || focusedFamily == item.familyKey) &&
            matchesDate(item.date) && search.matches(item)
        }.sorted { a, b in
            if sortingByDate, (a.date == nil) != (b.date == nil) {
                return a.date != nil
            }
            if sortingByVersion {
                let aHasVersion = a.plugin.version != Plugin.unknownVersion
                let bHasVersion = b.plugin.version != Plugin.unknownVersion
                if aHasVersion != bHasVersion { return aHasVersion }
            }
            let result = sort.compare(a, b)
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
        saveCatalogFavorites()
    }

    func applyOverride(_ override: CatalogOverride, path: String) {
        if override.isEmpty { overrides.removeValue(forKey: path) } else { overrides[path] = override }
        saveCatalogOverrides()
    }

    func assignFamily(_ name: String, to paths: Set<String>) {
        for path in paths {
            let previous = overrides[path]
            let value = CatalogOverride(vendor: previous?.vendor, kind: previous?.kind, family: name)
            if value.isEmpty { overrides.removeValue(forKey: path) } else { overrides[path] = value }
        }
        saveCatalogOverrides()
    }

    func transferCatalogSettings(_ paths: [(source: String, destination: String)]) {
        guard !paths.isEmpty else { return }
        var updatedOverrides = overrides
        var updatedFavorites = favorites
        for (source, destination) in paths {
            if let value = updatedOverrides.removeValue(forKey: source) {
                updatedOverrides[destination] = value.isEmpty ? nil : value
            }
            if updatedFavorites.remove(source) != nil {
                updatedFavorites.insert(destination)
            }
        }
        if updatedOverrides != overrides {
            overrides = updatedOverrides
            saveCatalogOverrides()
        }
        if updatedFavorites != favorites {
            favorites = updatedFavorites
            saveCatalogFavorites()
        }
    }

    private func saveCatalogOverrides() {
        defaults.set(try? JSONEncoder().encode(overrides), forKey: "catalogOverrides")
    }

    private func saveCatalogFavorites() {
        defaults.set(favorites.sorted(), forKey: "catalogFavorites")
    }

    func saveSearch(_ name: String) {
        let label = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !label.isEmpty else { return }
        let preset = SavedSearch(name: label, query: query, format: format, scope: scope, filter: catalogFilter, order: catalogOrder,
                                 descending: catalogSort.order == .reverse, familyKey: focusedFamily)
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
        catalogFilter = preset.filter
        var sort = preset.order.comparator
        if let descending = preset.descending { sort.order = descending ? .reverse : .forward }
        catalogSort = sort
        focusedFamily = preset.familyKey
    }
}
