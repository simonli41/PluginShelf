import AppKit
import RackCore
import SwiftUI

struct LibraryView: View {
    @EnvironmentObject private var m: Model
    @Environment(\.shelfColors) private var colors
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("shelfInspector") private var showInspector = true
    @FocusState private var searchFocused: Bool
    @State private var editItem: CatalogItem?
    @State private var familyItem: CatalogItem?
    @State private var saveSearch = false
    @State private var searchHelp = false
    @State private var groupTargets = Set<String>()
    @State private var groupPrompt = false

    var body: some View {
        let catalog = m.catalog
        let families = Dictionary(grouping: catalog, by: \.familyKey)
        let rows = m.visibleCatalog(in: catalog, families: families)
        let tokens = filterTokens(families: families)
        let selected = rows.filter { m.selected.contains($0.id) }
        GeometryReader { geometry in
            let width = geometry.size.width
            let inspectorWidth = min(270, max(226, width * 0.35))
            let tableWidth = width - (showInspector ? inspectorWidth + ShelfMetrics.gap : 0)
            VStack(alignment: .leading, spacing: ShelfMetrics.gap) {
                commandBar(catalog, stacked: width < 700)
                if !tokens.isEmpty { activeFilters(tokens) }
                HStack(spacing: ShelfMetrics.gap) {
                    catalogTable(rows, families: families, compact: tableWidth < 716)
                        .frame(minWidth: 0, maxWidth: .infinity)
                    if showInspector {
                        inspector(selected, families: families)
                            .frame(width: inspectorWidth)
                            .transition(.opacity.combined(with: .scale(scale: 0.985, anchor: .trailing)))
                    }
                }
                .frame(maxHeight: .infinity)
                .animation(reduceMotion ? nil : ShelfMotion.spatial, value: showInspector)
                footer(rows, selected: selected)
            }
        }
        .onChange(of: m.librarySearchRequest, initial: true) { _, request in
            if request != nil {
                searchFocused = true
                m.librarySearchRequest = nil
            }
        }
        .sheet(item: $editItem) { item in ClassificationSheet(item: item).environmentObject(m) }
        .sheet(item: $familyItem) { item in
            FamilySheet(item: item, rows: families[item.familyKey] ?? []).environmentObject(m)
        }
        .sheet(isPresented: $saveSearch) {
            NameEntrySheet(title: "保存当前检索", field: "名称") { m.saveSearch($0) }
        }
        .sheet(isPresented: $groupPrompt) {
            NameEntrySheet(title: "为 \(groupTargets.count) 个插件设置产品系列", field: "系列名称",
                           description: "同名系列仍按厂商区分。") { m.assignFamily($0, to: groupTargets) }
        }
        .popover(isPresented: $searchHelp) { searchReference }
    }

    private func commandBar(_ catalog: [CatalogItem], stacked: Bool) -> some View {
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                             : AnyLayout(HStackLayout(spacing: 8))
        return VStack(alignment: .leading, spacing: 9) {
            layout {
                searchField.frame(minWidth: 160)
                filterMenus(catalog)
            }
            HStack(spacing: 8) {
                ScrollView(.horizontal) {
                    ShelfChoices(selection: $m.format, label: "插件格式", choices:
                        [("全部格式", nil as Format?)] + Format.allCases.map { ($0.rawValue, Optional($0)) })
                    .padding(.vertical, 2)
                }
                .scrollIndicators(.hidden)
                Button(m.catalogFilter.favoritesOnly ? "仅收藏" : "收藏",
                       systemImage: m.catalogFilter.favoritesOnly ? "star.fill" : "star") {
                    m.catalogFilter.favoritesOnly.toggle()
                }
                .buttonStyle(ShelfButtonStyle(m.catalogFilter.favoritesOnly ? .tonal : .quiet, compact: true))
                .accessibilityAddTraits(m.catalogFilter.favoritesOnly ? .isSelected : [])
                .fixedSize()
                ShelfMenu(title: m.catalogOrder.rawValue, symbol: m.catalogSort.order == .forward ? "arrow.up" : "arrow.down") {
                    Picker("排序", selection: $m.catalogOrder) {
                        ForEach(CatalogOrder.allCases, id: \.self) { Text($0.rawValue) }
                    }
                }
                .fixedSize()
                .accessibilityLabel("排序").accessibilityValue(m.catalogOrder.rawValue)
                if m.hasCatalogFilters {
                    Button("清除筛选") { m.clearSearch() }
                        .buttonStyle(ShelfButtonStyle(.quiet, compact: true)).fixedSize()
                }
            }
        }
    }

    private var searchField: some View {
        ShelfSearchField(text: $m.query, prompt: "搜索名称、厂商、插件 ID", label: "搜索插件库",
                         shortcut: "⌘ F", focus: $searchFocused)
    }

    private func filterMenus(_ catalog: [CatalogItem]) -> some View {
        let vendorNames = Set(catalog.map(\.vendor)).union(m.catalogFilter.vendor.map { [$0] } ?? [])
        let inspectorAction = showInspector ? "隐藏插件详情" : "显示插件详情"
        return HStack(spacing: 7) {
            ShelfMenu(title: m.catalogFilter.vendor ?? "所有厂商", symbol: "building.2",
                      active: m.catalogFilter.vendor != nil) {
                Picker("厂商", selection: $m.catalogFilter.vendor) {
                    Text("所有厂商").tag(nil as String?)
                    ForEach(vendorNames.sorted { $0.localizedStandardCompare($1) == .orderedAscending }, id: \.self) {
                        Text($0).tag(Optional($0))
                    }
                }.pickerStyle(.inline)
            }
            .frame(maxWidth: 145).fixedSize()
            .accessibilityLabel("厂商").accessibilityValue(m.catalogFilter.vendor ?? "所有厂商")

            ShelfMenu(title: m.catalogFilter.kind?.rawValue ?? "所有类型", symbol: "square.grid.2x2",
                      active: m.catalogFilter.kind != nil) {
                Picker("类型", selection: $m.catalogFilter.kind) {
                    Text("所有类型").tag(nil as PluginKind?)
                    ForEach(PluginKind.allCases, id: \.self) { Text($0.rawValue).tag(Optional($0)) }
                }.pickerStyle(.inline)
            }
            .fixedSize().accessibilityLabel("类型").accessibilityValue(m.catalogFilter.kind?.rawValue ?? "所有类型")

            ShelfMenu(title: "筛选", symbol: "line.3.horizontal.decrease",
                      active: m.scope != "全部位置" || m.catalogFilter.period != .all || m.catalogFilter.receiptOnly || m.catalogFilter.familiesOnly) {
                Picker("安装范围", selection: $m.scope) {
                    ForEach(["全部位置", "全机", "当前用户"], id: \.self) { Text($0) }
                }
                Picker("日期范围", selection: $m.catalogFilter.period) {
                    ForEach(CatalogPeriod.allCases, id: \.self) { Text($0.rawValue) }
                }
                Toggle("只显示有安装收据日期的插件", isOn: $m.catalogFilter.receiptOnly)
                Toggle("只看有多个条目的系列", isOn: $m.catalogFilter.familiesOnly)
                Divider()
                Button("检索语法…") { searchHelp = true }
            }.fixedSize()

            ShelfMenu(title: "已存检索", symbol: "bookmark") {
                Button("保存当前检索…") { saveSearch = true }
                if !m.savedSearches.isEmpty {
                    Divider()
                    ForEach(m.savedSearches) { preset in Button(preset.name) { m.loadSearch(preset) } }
                    Menu("删除已存检索") {
                        ForEach(m.savedSearches) { preset in
                            Button(preset.name, role: .destructive) { m.removeSearch(preset.id) }
                        }
                    }
                }
            }.fixedSize()

            Button(inspectorAction, systemImage: "sidebar.trailing") { showInspector.toggle() }
                .labelStyle(.iconOnly)
                .buttonStyle(ShelfButtonStyle(showInspector ? .tonal : .outlined, compact: true, iconOnly: true))
                .help(inspectorAction)
                .accessibilityLabel(inspectorAction)
        }
    }

    private var searchReference: some View {
        ShelfSheet(title: "检索语法", subtitle: "空格分隔的词必须同时匹配。双引号匹配完整短语，减号排除结果。") {
            Text(#"vendor:"Acustica Audio" format:vst3 -version:ZL"#)
                .shelfType(.body).textSelection(.enabled)
                .padding(11).frame(maxWidth: .infinity, alignment: .leading)
                .modifier(ShelfCard(toned: true, radius: ShelfMetrics.insetRadius))
            Text("可用字段：厂商／vendor、类型／type、格式／format、版本／version、产品／family、路径／path、id。日期可用 date:2026-11-30 或 日期:2026/4/2，也支持 after: 和 before:。")
                .shelfType(.body).foregroundStyle(colors.muted)
        }.frame(width: 458)
    }

    private struct FilterToken: Identifiable {
        let id: String
        let title: String
        let clear: () -> Void
    }

    private func filterTokens(families: [String: [CatalogItem]]) -> [FilterToken] {
        var tokens: [FilterToken] = []
        if let vendor = m.catalogFilter.vendor { tokens.append(.init(id: "vendor", title: vendor) { m.catalogFilter.vendor = nil }) }
        if let kind = m.catalogFilter.kind { tokens.append(.init(id: "kind", title: kind.rawValue) { m.catalogFilter.kind = nil }) }
        if m.scope != "全部位置" { tokens.append(.init(id: "scope", title: m.scope) { m.scope = "全部位置" }) }
        if m.catalogFilter.period != .all {
            tokens.append(.init(id: "date", title: m.catalogFilter.period.rawValue) { m.catalogFilter.period = .all })
        }
        if m.catalogFilter.receiptOnly {
            tokens.append(.init(id: "receipt", title: "有收据日期") { m.catalogFilter.receiptOnly = false })
        }
        if m.catalogFilter.familiesOnly {
            tokens.append(.init(id: "family-count", title: "多条目系列") { m.catalogFilter.familiesOnly = false })
        }
        if let key = m.focusedFamily {
            let title = families[key]?.first?.family ?? "产品系列"
            tokens.append(.init(id: "family", title: title) { m.focusedFamily = nil })
        }
        return tokens
    }

    private func activeFilters(_ tokens: [FilterToken]) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(tokens) { token in
                    Button(action: token.clear) {
                        HStack(spacing: 6) {
                            Text(token.title)
                            Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
                        }
                    }
                    .buttonStyle(ShelfButtonStyle(.tonal, compact: true))
                    .accessibilityLabel("移除筛选 \(token.title)")
                }
            }
        }.scrollIndicators(.hidden)
    }

    private func catalogTable(_ rows: [CatalogItem], families: [String: [CatalogItem]], compact: Bool) -> some View {
        Table(rows, selection: $m.selected, sortOrder: $m.catalogSort.tableSortOrder) {
            TableColumn(Text("插件").shelfType(.label), sortUsing: CatalogOrder.name.comparator) { item in
                let kind = colors.kind(item.kind)
                let selected = m.selected.contains(item.id)
                let symbol = m.locked(item.id) ? "lock.fill" : item.favorite ? "star.fill" : item.plugin.link ? "link" : kind.symbol
                HStack(spacing: 9) {
                    ShelfSymbol(name: symbol, fill: kind.fill, ink: kind.ink, size: 26)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.plugin.name).shelfType(.body, weight: .medium).lineLimit(1)
                        if let variant = item.variant, (families[item.familyKey]?.count ?? 0) > 1 {
                            Text(variant).shelfType(.supporting)
                                .foregroundStyle(colors.rowInk(selected: selected, secondary: true)).lineLimit(1)
                        }
                    }
                }
                .padding(.vertical, 2)
                .help(item.plugin.name)
                .modifier(ShelfRowSelection(selected: selected))
            }.width(min: 130, ideal: compact ? 148 : 210)
            TableColumn(Text("厂商").shelfType(.label), sortUsing: CatalogOrder.vendor.comparator) { item in
                Text(item.vendor).shelfType(.body).lineLimit(1)
                    .help([item.vendor, item.vendorSource?.label].compactMap { $0 }.joined(separator: " · "))
                    .foregroundStyle(colors.rowInk(selected: m.selected.contains(item.id), secondary: true))
            }.width(min: 65, ideal: compact ? 82 : 112)
            TableColumn(Text("类型").shelfType(.label), sortUsing: CatalogOrder.type.comparator) { item in
                Text(item.kind.rawValue).shelfType(.label).lineLimit(1).help(item.kind.rawValue)
                    .foregroundStyle(colors.rowInk(selected: m.selected.contains(item.id)))
            }.width(min: 52, ideal: compact ? 54 : 64)
            TableColumn(Text("格式").shelfType(.label), sortUsing: CatalogOrder.format.comparator) { item in
                Text(item.plugin.format.rawValue).shelfType(.data, weight: .medium)
                    .foregroundStyle(colors.rowInk(selected: m.selected.contains(item.id), secondary: true))
            }.width(compact ? 59 : 66)
            TableColumn(Text("版本").shelfType(.label), sortUsing: CatalogOrder.version.comparator) { item in
                Text(item.plugin.version).shelfType(.label).monospacedDigit().lineLimit(1).help(item.plugin.version)
                    .foregroundStyle(colors.rowInk(selected: m.selected.contains(item.id)))
            }.width(min: 55, ideal: compact ? 59 : 69)
            TableColumn(Text("日期").shelfType(.label), sortUsing: CatalogOrder.newest.comparator) { item in
                Text(item.date?.formatted(date: .numeric, time: .omitted) ?? "—")
                    .shelfType(.label).monospacedDigit().help(item.dateSource)
                    .foregroundStyle(colors.rowInk(selected: m.selected.contains(item.id), secondary: true))
            }.width(min: 74, ideal: 83)
        }
        .tableStyle(.inset)
        .alternatingRowBackgrounds(.disabled)
        .scrollContentBackground(.hidden)
        .overlay {
            if rows.isEmpty {
                if !m.inventoryReady {
                    ProgressView("正在读取插件目录").padding(16)
                } else {
                    VStack(spacing: 0) {
                        ShelfEmptyState(title: m.hasCatalogFilters ? "没有匹配的插件" : "插件库为空",
                                        symbol: "magnifyingglass")
                            .frame(maxHeight: 108)
                        if m.hasCatalogFilters {
                            Button("清除筛选") { m.clearSearch() }.buttonStyle(ShelfButtonStyle())
                        } else {
                            Button("安装本地插件…") { m.install() }.buttonStyle(ShelfButtonStyle())
                        }
                    }
                }
            }
        }
        .modifier(ShelfCard())
        .contextMenu(forSelectionType: String.self) { ids in
            if !ids.isEmpty {
                Button("在 Finder 中显示") { m.reveal(Array(ids)) }
                Button(ids.isSubset(of: m.favorites) ? "取消收藏" : "加入收藏") { m.toggleFavorites(ids) }
                Button("复制路径") { copyPaths(ids) }
                if ids.count == 1, let item = rows.first(where: { ids.contains($0.id) }) {
                    Button("编辑分类…") { editItem = item }
                    Button("查看产品系列…") { familyItem = item }
                }
                if ids.count > 1 {
                    Button("归到同一产品系列…") { configureGroup(ids) }
                }
                Divider()
                Button("保护所选路径") { m.protect(Array(ids), add: true) }
                Button("取消保护") { m.protect(Array(ids), add: false) }
            }
        } primaryAction: { ids in m.reveal(Array(ids)) }
    }

    private func footer(_ rows: [CatalogItem], selected: [CatalogItem]) -> some View {
        let allSelected = selected.count == rows.count
        return HStack(spacing: 8) {
            Text("\(rows.count) 项结果").shelfType(.label).foregroundStyle(colors.muted)
            if !selected.isEmpty {
                ShelfBadge(title: "已选 \(selected.count)", fill: colors.roseContainer, ink: colors.onRoseContainer)
            }
            Spacer(minLength: 4)
            if !rows.isEmpty {
                Button(allSelected ? "取消全选" : "全选结果") {
                    m.selected = allSelected ? [] : Set(rows.map(\.id))
                }
                .buttonStyle(ShelfButtonStyle(.quiet, compact: true))
                .help(allSelected ? "清除插件库的选择" : "只选择当前筛选结果")
            }
            organizationMenu(selected: selected)
            Button("安装…", systemImage: "plus") { m.install() }
                .buttonStyle(ShelfButtonStyle(.tonal, compact: true))
                .help("安装本地插件（⌘O）")
            Button("预览停用…", systemImage: "pause.circle") { m.previewLibrary() }
                .buttonStyle(ShelfButtonStyle(.filled))
                .disabled(!selected.contains { !m.locked($0.id) })
        }
        .padding(.leading, 14).padding(.trailing, 7).padding(.vertical, 6)
        .modifier(ShelfCard(toned: true))
    }

    private func organizationMenu(selected: [CatalogItem]) -> some View {
        ShelfMenu(title: "整理目录", symbol: "folder") {
            Section("在当前用户的格式目录中整理") {
                ForEach(OrganizationRule.allCases) { rule in
                    Button("按" + rule.rawValue + "整理所选…") { m.previewOrganization(rule) }.disabled(selected.isEmpty)
                }
            }
            Section("在 Finder 中查看标准目录") {
                Button("打开用户目录") { openRoot(user: true) }
                Button("打开全机目录") { openRoot(user: false) }
            }
        }.fixedSize()
    }

    private func inspector(_ selected: [CatalogItem], families: [String: [CatalogItem]]) -> some View {
        LibraryInspector(selected: selected, familyCount: selected.first.map { families[$0.familyKey]?.count ?? 1 } ?? 0,
                         edit: { editItem = $0 }, family: { familyItem = $0 },
                         group: configureGroup, copy: copyPaths)
            .environmentObject(m)
    }

    private func configureGroup(_ ids: Set<String>) {
        groupTargets = ids
        groupPrompt = true
    }

    private func copyPaths(_ ids: Set<String>) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(ids.sorted().joined(separator: "\n"), forType: .string)
    }

    private func openRoot(user: Bool) {
        let url = m.format.map { m.layout.root($0, user: user) }
            ?? m.layout.root(.vst3, user: user).deletingLastPathComponent()
        if FileManager.default.fileExists(atPath: url.path) { NSWorkspace.shared.open(url) }
        else { m.message = "目录尚未建立：\n" + url.path }
    }
}
