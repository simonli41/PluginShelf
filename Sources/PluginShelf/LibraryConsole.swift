import AppKit
import RackCore
import SwiftUI

struct LibraryView: View {
    @EnvironmentObject private var m: Model
    @Environment(\.colorScheme) private var scheme
    @AppStorage("shelfInspector") private var showInspector = true
    @FocusState private var searchFocused: Bool
    @State private var editItem: CatalogItem?
    @State private var familyItem: CatalogItem?
    @State private var saveSearch = false
    @State private var searchName = ""
    @State private var groupTargets = Set<String>()
    @State private var groupName = ""
    @State private var groupPrompt = false
    @State private var compactInspector = false
    @State private var searchHelp = false

    private var palette: ShelfPalette { ShelfPalette(scheme) }

    var body: some View {
        let catalog = m.catalog
        let rows = m.visibleCatalog(in: catalog)
        let families = Dictionary(grouping: catalog, by: \.familyKey)
        let selected = rows.filter { m.selected.contains($0.id) }
        GeometryReader { geometry in
            let roomForInspector = geometry.size.width >= 930
            VStack(spacing: 12) {
                header(catalog)
                commandDeck(catalog, roomForInspector: roomForInspector, selected: selected, families: families)
                HStack(alignment: .top, spacing: 12) {
                    catalogTable(rows, families: families)
                    if roomForInspector && showInspector {
                        inspector(selected, families: families)
                            .frame(width: 250)
                    }
                }.frame(maxHeight: .infinity)
                footer(rows, selected: selected)
            }.padding(.horizontal, 17).padding(.vertical, 13)
        }
        .background(palette.canvas)
        .onChange(of: m.librarySearchRequest, initial: true) { _, request in
            if request != nil {
                searchFocused = true
                m.librarySearchRequest = nil
            }
        }
        .sheet(item: $editItem) { item in ClassificationSheet(item: item).environmentObject(m) }
        .sheet(item: $familyItem) { item in FamilySheet(item: item, rows: families[item.familyKey] ?? []).environmentObject(m) }
        .alert("保存当前检索", isPresented: $saveSearch) {
            TextField("名称", text: $searchName)
            Button("保存") { m.saveSearch(searchName) }.disabled(searchName.trimmingCharacters(in: .whitespaces).isEmpty)
            Button("取消", role: .cancel) {}
        }
        .alert("设置 \(groupTargets.count) 个插件的产品系列", isPresented: $groupPrompt) {
            TextField("系列名称", text: $groupName)
            Button("保存") { m.assignFamily(groupName, to: groupTargets) }.disabled(groupName.trimmingCharacters(in: .whitespaces).isEmpty)
            Button("取消", role: .cancel) {}
        } message: { Text("系统仍按厂商区分同名系列。") }
    }

    private func header(_ catalog: [CatalogItem]) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text("插件库").font(.system(size: 31, weight: .semibold)).tracking(-0.8)
                    .foregroundStyle(palette.ink).accessibilityAddTraits(.isHeader)
                Text(m.inventoryReady ? "\(Set(catalog.map(\.vendor).filter { $0 != "未识别" }).count) 家厂商  /  \(Set(catalog.map { $0.plugin.format }).count) 种格式" : "正在扫描插件目录")
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(palette.muted)
            }
            Spacer(minLength: 12)
            readout("全部插件", count: catalog.count, symbol: "square.grid.2x2", active: !m.hasCatalogFilters) { m.clearSearch() }
            readout("收藏", count: catalog.filter(\.favorite).count, symbol: "star",
                    active: m.catalogFilter.favoritesOnly) { m.catalogFilter.favoritesOnly.toggle() }
            readout("待分类", count: catalog.filter { $0.kind == .unknown }.count, symbol: "tag",
                    active: m.catalogFilter.kind == .unknown) {
                m.catalogFilter.kind = m.catalogFilter.kind == .unknown ? nil : .unknown
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 13)
        .background {
            RoundedRectangle(cornerRadius: 10).fill(palette.panel)
                .overlay(alignment: .leading) {
                    Rectangle().fill(palette.accent).frame(width: 2).padding(.vertical, 13)
                }.overlay {
                    RoundedRectangle(cornerRadius: 10).strokeBorder(palette.bezel)
                }
        }
    }

    private func readout(_ title: String, count: Int, symbol: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                Text(count.formatted()).font(.system(size: 20, weight: .semibold, design: .monospaced))
                    .monospacedDigit().foregroundStyle(active ? palette.accent : palette.ink)
                Label(title, systemImage: symbol).font(.system(size: 10, weight: .medium)).foregroundStyle(palette.muted)
            }.frame(minWidth: 63, alignment: .leading).padding(.horizontal, 10).padding(.vertical, 7)
                .background(active ? palette.accent.opacity(0.08) : palette.inset, in: .rect(cornerRadius: 6))
                .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(active ? palette.accent.opacity(0.54) : palette.bezel) }
        }.buttonStyle(.plain).accessibilityLabel(title + "，\(count) 项").accessibilityAddTraits(active ? .isSelected : [])
    }

    private func commandDeck(_ catalog: [CatalogItem], roomForInspector: Bool, selected: [CatalogItem],
                             families: [String: [CatalogItem]]) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 9) {
                searchField
                vendorPicker(catalog).fixedSize()
                typePicker.fixedSize()
                filterMenu
                savedMenu
                Button {
                    if roomForInspector { showInspector.toggle() } else { compactInspector = true }
                } label: { Image(systemName: "sidebar.trailing") }
                .accessibilityLabel(roomForInspector && showInspector ? "隐藏详情" : "显示详情")
                .help("插件详情").disabled(!roomForInspector && selected.isEmpty)
                .popover(isPresented: $compactInspector, arrowEdge: .bottom) {
                    inspector(selected, families: families).padding(8).frame(width: 295, height: 428)
                }
            }
            HStack(spacing: 8) {
                formatRail(catalog)
                Spacer(minLength: 2)
                sortMenu
                if m.hasCatalogFilters {
                    Button("清除筛选", systemImage: "xmark.circle") { m.clearSearch() }
                        .buttonStyle(.plain).foregroundStyle(palette.accent)
                        .font(.system(size: 11, weight: .medium)).fixedSize()
                }
            }
            if !filterTokens.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 5) {
                        ForEach(filterTokens) { token in
                            Button(action: token.remove) {
                                Label(token.title, systemImage: "xmark").labelStyle(.titleAndIcon)
                                    .font(.system(size: 10, weight: .medium))
                                    .padding(.horizontal, 6).padding(.vertical, 3)
                                    .background(palette.accent.opacity(0.10), in: .rect(cornerRadius: 4))
                            }.buttonStyle(.plain).foregroundStyle(palette.accent)
                                .accessibilityLabel("移除筛选 " + token.title)
                        }
                    }
                }.scrollIndicators(.hidden).frame(height: 21)
            }
        }.controlSize(.small)
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(palette.accent).accessibilityHidden(true)
            TextField("名称、厂商、插件 ID…", text: $m.query)
                .textFieldStyle(.plain).font(.system(size: 13))
                .focused($searchFocused).accessibilityLabel("搜索插件库")
            if !m.query.isEmpty {
                Button { m.query = ""; searchFocused = true } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).foregroundStyle(palette.muted).accessibilityLabel("清除搜索文字")
            } else {
                Text("⌘F").font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.muted).accessibilityHidden(true)
            }
        }.frame(minWidth: 150).padding(.horizontal, 10).frame(height: 32)
            .background(palette.inset, in: .rect(cornerRadius: 6))
            .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(searchFocused ? palette.accent : palette.bezel) }
    }

    private func formatRail(_ catalog: [CatalogItem]) -> some View {
        let counts = Dictionary(grouping: catalog, by: { $0.plugin.format }).mapValues(\.count)
        return ScrollView(.horizontal) {
            HStack(spacing: 4) {
                formatKey("全部格式", count: nil, active: m.format == nil) { m.format = nil }
                ForEach(Format.allCases, id: \.self) { format in
                    formatKey(format.rawValue, count: counts[format, default: 0], active: m.format == format) {
                        m.format = m.format == format ? nil : format
                    }
                }
            }
        }.scrollIndicators(.hidden).frame(height: 25)
    }

    private func formatKey(_ label: String, count: Int?, active: Bool, select: @escaping () -> Void) -> some View {
        Button(action: select) {
            HStack(spacing: 5) {
                Text(label).font(.system(size: 11, weight: .semibold, design: count == nil ? .default : .monospaced))
                if let count {
                    Text(count.formatted()).font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(active ? palette.accentInk : palette.muted)
                }
            }.foregroundStyle(active ? palette.accentInk : palette.ink)
                .padding(.horizontal, 7).frame(height: 24)
                .background(active ? palette.accent : palette.panel, in: .rect(cornerRadius: 4))
                .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(active ? .clear : palette.bezel) }
        }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
            .accessibilityLabel(count.map { label + "，\($0) 项" } ?? label)
    }

    private func vendorPicker(_ catalog: [CatalogItem]) -> some View {
        let vendorNames = Set(catalog.map(\.vendor)).union(m.catalogFilter.vendor.map { [$0] } ?? [])
        return Picker("厂商", selection: $m.catalogFilter.vendor) {
            Text("所有厂商").tag(nil as String?)
            ForEach(vendorNames.sorted { $0.localizedStandardCompare($1) == .orderedAscending }, id: \.self) {
                Text($0).tag(Optional($0))
            }
        }.labelsHidden().accessibilityLabel("厂商").frame(maxWidth: 130)
    }

    private var typePicker: some View {
        Picker("类型", selection: $m.catalogFilter.kind) {
            Text("所有类型").tag(nil as PluginKind?)
            ForEach(PluginKind.allCases, id: \.self) { Text($0.rawValue).tag(Optional($0)) }
        }.labelsHidden().accessibilityLabel("类型")
    }

    private var filterMenu: some View {
        Menu {
            Picker("安装范围", selection: $m.scope) {
                ForEach(["全部位置", "全机", "当前用户"], id: \.self) { Text($0) }
            }
            Picker("日期范围", selection: $m.catalogFilter.period) {
                ForEach(CatalogPeriod.allCases, id: \.self) { Text($0.rawValue) }
            }
            Toggle("只显示有安装收据日期的插件", isOn: $m.catalogFilter.receiptOnly)
            Toggle("只看有多个条目的系列", isOn: $m.catalogFilter.familiesOnly)
            Divider()
            Button("检索语法…", systemImage: "questionmark.circle") { searchHelp = true }
        } label: { Label("筛选", systemImage: "line.3.horizontal.decrease") }.fixedSize()
            .popover(isPresented: $searchHelp) { searchReference }
    }

    private var searchReference: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("检索语法").font(.headline)
            Text("空格分隔的词必须同时匹配。双引号匹配短语，减号排除结果。")
            Text(#"vendor:"Acustica Audio" format:vst3 -version:ZL"#)
                .font(.system(.body, design: .monospaced)).textSelection(.enabled)
            Text("可用字段：vendor、type、format、version、family、path、id。日期可用 date:2026-11-30、after: 或 before:。")
        }.padding(15).frame(width: 420)
    }

    private var savedMenu: some View {
        Menu {
            Button("保存当前检索…") { searchName = ""; saveSearch = true }
            if !m.savedSearches.isEmpty {
                Section("快速切换") {
                    ForEach(m.savedSearches) { preset in Button(preset.name) { m.loadSearch(preset) } }
                }
                Menu("删除已存检索") {
                    ForEach(m.savedSearches) { preset in
                        Button(preset.name, role: .destructive) { m.removeSearch(preset.id) }
                    }
                }
            }
        } label: { Label("已存检索", systemImage: "bookmark") }.fixedSize()
    }

    private var sortMenu: some View {
        Menu {
            Picker("排序", selection: $m.catalogOrder) {
                ForEach(CatalogOrder.allCases, id: \.self) { Text($0.rawValue) }
            }
        } label: { Label(m.catalogOrder.rawValue, systemImage: "arrow.up.arrow.down") }
            .fixedSize().accessibilityLabel("排序：" + m.catalogOrder.rawValue)
    }

    private struct FilterToken: Identifiable {
        let id: String
        let title: String
        let remove: () -> Void
    }

    private var filterTokens: [FilterToken] {
        var tokens: [FilterToken] = []
        if let vendor = m.catalogFilter.vendor { tokens.append(.init(id: "vendor", title: vendor) { m.catalogFilter.vendor = nil }) }
        if let kind = m.catalogFilter.kind { tokens.append(.init(id: "kind", title: kind.rawValue) { m.catalogFilter.kind = nil }) }
        if m.scope != "全部位置" { tokens.append(.init(id: "scope", title: m.scope) { m.scope = "全部位置" }) }
        if m.catalogFilter.period != .all { tokens.append(.init(id: "date", title: m.catalogFilter.period.rawValue) { m.catalogFilter.period = .all }) }
        if m.catalogFilter.receiptOnly { tokens.append(.init(id: "receipt", title: "有收据日期") { m.catalogFilter.receiptOnly = false }) }
        if m.catalogFilter.favoritesOnly { tokens.append(.init(id: "star", title: "收藏") { m.catalogFilter.favoritesOnly = false }) }
        if m.catalogFilter.familiesOnly { tokens.append(.init(id: "series", title: "多条目系列") { m.catalogFilter.familiesOnly = false }) }
        if let key = m.focusedFamily, let family = m.catalog.first(where: { $0.familyKey == key }) {
            tokens.append(.init(id: "family", title: family.family) { m.focusedFamily = nil })
        }
        return tokens
    }

    private func catalogTable(_ rows: [CatalogItem], families: [String: [CatalogItem]]) -> some View {
        Table(rows, selection: $m.selected) {
            TableColumn("插件") { item in
                HStack(spacing: 8) {
                    Image(systemName: m.locked(item.id) ? "lock.fill" : item.favorite ? "star.fill" : item.plugin.link ? "link" : palette.kindSymbol(item.kind))
                        .font(.system(size: 12)).foregroundStyle(m.locked(item.id) || item.favorite ? palette.accent : palette.kind(item.kind))
                        .frame(width: 18).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.plugin.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        if let variant = item.variant {
                            Text(variant).font(.system(size: 10)).foregroundStyle(palette.muted).lineLimit(1)
                        }
                    }
                }.padding(.vertical, 4).help(item.plugin.name)
            }.width(min: 136, ideal: 211)
            TableColumn("厂商") { item in
                Text(item.vendor).font(.system(size: 12)).foregroundStyle(palette.muted).lineLimit(1).help(item.vendor)
            }.width(min: 68, ideal: 115)
            TableColumn("类型") { item in
                Text(item.kind.rawValue).font(.system(size: 11, weight: .medium)).foregroundStyle(palette.kind(item.kind))
                    .lineLimit(1).help(item.kind.rawValue)
            }.width(min: 58, ideal: 65)
            TableColumn("格式") { item in ShelfFormatBadge(format: item.plugin.format) }.width(52)
            TableColumn("版本") { item in
                Text(item.plugin.version).font(.system(size: 11, design: .monospaced))
                    .lineLimit(1).help(item.plugin.version)
            }.width(min: 42, ideal: 58)
            TableColumn("日期") { item in
                Text(item.date?.formatted(date: .numeric, time: .omitted) ?? "—")
                    .font(.system(size: 11, design: .monospaced)).foregroundStyle(palette.muted).help(item.dateSource)
            }.width(min: 76, ideal: 86)
        }
        .tableStyle(.inset)
        .alternatingRowBackgrounds(.disabled)
        .scrollContentBackground(.hidden)
        .background(palette.panel, in: .rect(cornerRadius: 8))
        .clipShape(.rect(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(palette.bezel).allowsHitTesting(false) }
        .overlay {
            if rows.isEmpty {
                if !m.inventoryReady {
                    ProgressView("正在扫描插件库")
                } else {
                    ContentUnavailableView {
                        Label(m.hasCatalogFilters ? "没有匹配的插件" : "插件库为空", systemImage: "waveform")
                    } actions: {
                        if m.hasCatalogFilters { Button("清除筛选") { m.clearSearch() } }
                        else { Button("安装本地插件…") { m.install() } }
                    }
                }
            }
        }
        .contextMenu(forSelectionType: String.self) { ids in
            if !ids.isEmpty {
                Button("在 Finder 中显示") { m.reveal(Array(ids)) }
                Button(ids.isSubset(of: m.favorites) ? "取消收藏" : "加入收藏") { m.toggleFavorites(ids) }
                Button("复制路径") { copyPaths(ids) }
                if ids.count == 1, let item = rows.first(where: { ids.contains($0.id) }) {
                    Button("编辑分类…") { editItem = item }
                    if (families[item.familyKey]?.count ?? 0) > 1 { Button("查看产品系列…") { familyItem = item } }
                }
                if ids.count > 1 { Button("归到同一产品系列…") { configureGroup(ids) } }
                Divider()
                Button("保护所选路径") { m.protect(Array(ids), add: true) }
                Button("取消保护") { m.protect(Array(ids), add: false) }
            }
        } primaryAction: { ids in m.reveal(Array(ids)) }
    }

    private func footer(_ rows: [CatalogItem], selected: [CatalogItem]) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 7) {
                Circle().fill(m.scanningReceipts ? palette.accent : palette.teal)
                    .frame(width: 6, height: 6).accessibilityHidden(true)
                Text("\(rows.count) 项结果")
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(palette.muted)
                if !selected.isEmpty {
                    Text("已选 \(selected.count)").font(.system(size: 11, weight: .semibold)).foregroundStyle(palette.accent)
                }
                if m.scanningReceipts { Text("读取收据中").font(.system(size: 10)).foregroundStyle(palette.muted) }
            }.accessibilityElement(children: .combine)
            Spacer()
            if rows.count > 1 && selected.count < rows.count {
                Button("全选结果") { m.selected = Set(rows.map(\.id)) }.controlSize(.small)
                    .help("只选择当前筛选结果")
            }
            organizationMenu(disabled: selected.isEmpty)
            Button("安装…", systemImage: "plus") { m.install() }.help("安装本地插件（⌘O）")
            Button("预览停用…", systemImage: "pause.circle") { m.previewLibrary() }
                .buttonStyle(ShelfActionStyle()).disabled(!selected.contains { !m.locked($0.id) })
        }.fixedSize(horizontal: false, vertical: true)
    }

    private func organizationMenu(disabled: Bool) -> some View {
        Menu {
            Section("在当前用户的格式目录中整理") {
                ForEach(OrganizationRule.allCases) { rule in
                    Button("按" + rule.rawValue + "整理所选…") { m.previewOrganization(rule) }.disabled(disabled)
                }
            }
            Section("在 Finder 中查看标准目录") {
                Button("打开用户目录") { openRoot(user: true) }
                Button("打开全机目录") { openRoot(user: false) }
            }
        } label: { Label("整理目录", systemImage: "folder") }.fixedSize()
    }

    private func inspector(_ selected: [CatalogItem], families: [String: [CatalogItem]]) -> some View {
        LibraryInspector(selected: selected, familyCount: selected.first.map { families[$0.familyKey]?.count ?? 1 } ?? 0,
                         edits: { compactInspector = false; editItem = $0 },
                         family: { compactInspector = false; familyItem = $0 }, group: configureGroup,
                         copy: copyPaths).environmentObject(m)
    }

    private func configureGroup(_ ids: Set<String>) {
        compactInspector = false; groupTargets = ids; groupName = ""; groupPrompt = true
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
