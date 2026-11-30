import AppKit
import RackCore
import SwiftUI

struct LibraryView: View {
    @EnvironmentObject var m: Model
    @State private var editItem: CatalogItem?
    @State private var familyItem: CatalogItem?
    @State private var saveSearch = false
    @State private var searchName = ""
    @State private var searchHelp = false
    @State private var groupTargets = Set<String>()
    @State private var groupName = ""
    @State private var groupPrompt = false

    var body: some View {
        let rows = m.visibleCatalog
        let all = m.catalog
        let families = Dictionary(grouping: all, by: \.familyKey)
        let selected = rows.filter { m.selected.contains($0.id) }
        VStack(alignment: .leading, spacing: 0) {
            filterBar
            if let key = m.focusedFamily, let family = families[key]?.first {
                HStack {
                    Label(family.family, systemImage: "square.stack")
                    Spacer()
                    Button("退出系列") { m.focusedFamily = nil }
                }.font(.callout).padding(.horizontal, 15).padding(.bottom, 8)
            }
            Table(rows, selection: $m.selected) {
                TableColumn("插件名称") { item in
                    HStack {
                        Image(systemName: m.locked(item.id) ? "lock.fill" : item.favorite ? "star.fill" : item.plugin.link ? "link" : "waveform")
                            .foregroundStyle(accent)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.plugin.name).fontWeight(.medium)
                            if let variant = item.variant, families[item.familyKey, default: []].count > 1 {
                                Text(variant).font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                }.width(min: 158, ideal: 222)
                TableColumn("厂商") { item in Text(item.vendor).lineLimit(1).help(item.vendor) }.width(min: 80, ideal: 125)
                TableColumn("类型") { item in Text(item.kind.rawValue).lineLimit(1) }.width(min: 57, ideal: 64)
                TableColumn("格式") { item in
                    Text(item.plugin.format.rawValue).font(.system(.caption, design: .monospaced))
                }.width(52)
                TableColumn("版本") { item in Text(item.plugin.version).lineLimit(1) }.width(min: 42, ideal: 70)
                TableColumn("日期") { item in
                    Text(item.date?.formatted(date: .numeric, time: .omitted) ?? "—")
                        .font(.caption).help(item.dateSource)
                }.width(min: 73, ideal: 86)
            }.overlay {
                if rows.isEmpty {
                    ContentUnavailableView(m.inventoryReady ? "没有匹配的插件" : "正在读取插件", systemImage: "magnifyingglass")
                }
            }
            .contextMenu(forSelectionType: String.self) { ids in
                if !ids.isEmpty {
                    Button("在 Finder 中显示") { m.reveal(Array(ids)) }
                    Button(ids.isSubset(of: m.favorites) ? "取消收藏" : "加入收藏") { m.toggleFavorites(ids) }
                    Button("复制路径") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(ids.sorted().joined(separator: "\n"), forType: .string)
                    }
                    if ids.count == 1, let item = all.first(where: { ids.contains($0.id) }) {
                        Button("编辑分类…") { editItem = item }
                        Button("查看产品系列…") { familyItem = item }
                    }
                    if ids.count > 1 {
                        Button("归到同一产品系列…") { groupTargets = ids; groupName = ""; groupPrompt = true }
                    }
                    Divider()
                    Button("保护所选路径") { m.protect(Array(ids), add: true) }
                    Button("取消保护") { m.protect(Array(ids), add: false) }
                }
            } primaryAction: { ids in m.reveal(Array(ids)) }
            Divider()
            if let item = selected.first, selected.count == 1 { details(item, count: families[item.familyKey]?.count ?? 1) }
            HStack(spacing: 9) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(rows.count) 项 · 已选 \(selected.count) 项")
                    if m.scanningReceipts { Text("正在补全收据日期").font(.caption2) }
                }.font(.caption).foregroundStyle(.secondary)
                Spacer()
                Menu {
                    Section("在当前用户的格式目录中整理") {
                        ForEach(OrganizationRule.allCases) { rule in
                            Button("按" + rule.rawValue + "整理所选…") { m.previewOrganization(rule) }.disabled(selected.isEmpty)
                        }
                    }
                    Section("在 Finder 中查看标准目录") {
                        if let selectedFormat = m.format {
                            Button("打开 " + selectedFormat.rawValue + " 用户目录") { openRoot(selectedFormat, user: true) }
                            Button("打开 " + selectedFormat.rawValue + " 全机目录") { openRoot(selectedFormat, user: false) }
                        } else {
                            Button("打开用户 Audio/Plug-Ins") { openAudioFolder(user: true) }
                            Button("打开全机 Audio/Plug-Ins") { openAudioFolder(user: false) }
                        }
                    }
                } label: { Label("整理目录", systemImage: "folder") }.fixedSize()
                Button("安装…") { m.install() }.help("安装本地插件（⌘O）")
                Button("预览停用…") { m.previewLibrary() }.buttonStyle(.borderedProminent)
                    .disabled(!selected.contains { !m.locked($0.id) })
            }.padding(14)
        }
        .searchable(text: $m.query, placement: .toolbar, prompt: "搜索插件、厂商、类型、版本")
        .sheet(item: $editItem) { item in ClassificationSheet(item: item).environmentObject(m) }
        .sheet(item: $familyItem) { item in
            FamilySheet(item: item, rows: families[item.familyKey] ?? []).environmentObject(m)
        }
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
        .popover(isPresented: $searchHelp) {
            VStack(alignment: .leading, spacing: 8) {
                Text("检索语法").font(.headline)
                Text("空格分隔的词必须同时匹配。双引号匹配完整短语，减号排除结果。")
                Text(#"vendor:"Acustica Audio" format:vst3 -version:ZL"#).font(.system(.body, design: .monospaced)).textSelection(.enabled)
                Text("可用字段：厂商／vendor、类型／type、格式／format、版本／version、产品／family、路径／path、id。日期可用 date:2026-11-30、after: 或 before:。")
            }.padding(16).frame(width: 430)
        }
    }

    private var filterBar: some View {
        HStack(spacing: 8) {
            Picker("厂商", selection: $m.catalogFilter.vendor) {
                Text("所有厂商").tag(nil as String?)
                ForEach(Set(m.catalog.map(\.vendor)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }, id: \.self) {
                    Text($0).tag(Optional($0))
                }
            }.labelsHidden().accessibilityLabel("厂商")
            Picker("类型", selection: $m.catalogFilter.kind) {
                Text("所有类型").tag(nil as PluginKind?)
                ForEach(PluginKind.allCases, id: \.self) { Text($0.rawValue).tag(Optional($0)) }
            }.labelsHidden().accessibilityLabel("类型")
            Picker("格式", selection: $m.format) {
                Text("所有格式").tag(nil as Format?)
                ForEach(Format.allCases, id: \.self) { Text($0.rawValue).tag(Optional($0)) }
            }.labelsHidden().accessibilityLabel("插件格式")
            Menu {
                Picker("安装范围", selection: $m.scope) {
                    ForEach(["全部位置", "全机", "当前用户"], id: \.self) { Text($0) }
                }
                Picker("日期范围", selection: $m.catalogFilter.period) {
                    ForEach(CatalogPeriod.allCases, id: \.self) { Text($0.rawValue) }
                }
                Toggle("只显示有安装收据日期的插件", isOn: $m.catalogFilter.receiptOnly)
                Divider()
                Toggle("只看收藏", isOn: $m.catalogFilter.favoritesOnly)
                Toggle("只看有多个条目的系列", isOn: $m.catalogFilter.familiesOnly)
            } label: { Label("更多筛选", systemImage: "line.3.horizontal.decrease") }
            Menu {
                Picker("排序", selection: $m.catalogOrder) {
                    ForEach(CatalogOrder.allCases, id: \.self) { Text($0.rawValue) }
                }
            } label: { Label("排序", systemImage: "arrow.up.arrow.down") }
            Menu {
                Button("保存当前检索…") { searchName = ""; saveSearch = true }
                if !m.savedSearches.isEmpty {
                    Divider()
                    ForEach(m.savedSearches) { preset in Button(preset.name) { m.loadSearch(preset) } }
                    Menu("删除已存检索") {
                        ForEach(m.savedSearches) { preset in
                            Button(preset.name, role: .destructive) { m.removeSearch(preset.id) }
                        }
                    }
                }
            } label: { Label("已存检索", systemImage: "bookmark") }
            Button("重置") { m.clearSearch() }.help("清除所有筛选")
            Button { searchHelp.toggle() } label: { Image(systemName: "questionmark.circle") }.accessibilityLabel("检索帮助")
        }.controlSize(.small).padding(12)
    }

    private func details(_ item: CatalogItem, count: Int) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(item.id).lineLimit(1).truncationMode(.middle).help(item.id).textSelection(.enabled)
                Text([item.plugin.scope, item.dateSource, item.plugin.bundleID]
                    .filter { !$0.isEmpty }.joined(separator: "  ·  ")).foregroundStyle(.secondary).lineLimit(1)
                    .textSelection(.enabled)
            }
            Spacer(minLength: 1)
            if count > 1 { Button("查看系列（\(count)）") { familyItem = item } }
            Button("编辑分类") { editItem = item }
        }.font(.caption).padding(.horizontal, 14).padding(.top, 10)
    }

    private func openRoot(_ format: Format, user: Bool) {
        revealFolder(m.layout.root(format, user: user))
    }

    private func openAudioFolder(user: Bool) {
        revealFolder(m.layout.root(.vst3, user: user).deletingLastPathComponent())
    }

    private func revealFolder(_ url: URL) {
        if FileManager.default.fileExists(atPath: url.path) { NSWorkspace.shared.open(url) }
        else { m.message = "目录尚未建立：\n" + url.path }
    }
}

private struct ClassificationSheet: View {
    @EnvironmentObject var m: Model
    @Environment(\.dismiss) private var dismiss
    let item: CatalogItem
    @State private var vendor = ""
    @State private var type: PluginKind?
    @State private var family = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(item.plugin.name).font(.title2.bold())
            Form {
                TextField("厂商（默认：\(item.plugin.metadata?.detectedVendor ?? "未识别")）", text: $vendor)
                Picker("类型", selection: $type) {
                    Text("自动（\(item.plugin.metadata?.detectedKind.rawValue ?? "未识别")）").tag(nil as PluginKind?)
                    ForEach(PluginKind.allCases, id: \.self) { Text($0.rawValue).tag(Optional($0)) }
                }
                TextField("产品系列（默认：\(item.plugin.metadata?.family ?? item.plugin.name)）", text: $family)
            }
            HStack {
                Button("恢复自动分类") { m.applyOverride(CatalogOverride(), path: item.id); dismiss() }
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存") { m.applyOverride(CatalogOverride(vendor: vendor, kind: type, family: family), path: item.id); dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width: 470)
        .onAppear {
            let value = m.overrides[item.id]
            vendor = value?.vendor ?? ""; type = value?.kind; family = value?.family ?? ""
        }
    }
}

private struct FamilySheet: View {
    @EnvironmentObject var m: Model
    @Environment(\.dismiss) private var dismiss
    let item: CatalogItem
    let rows: [CatalogItem]
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(item.family).font(.title2.bold())
            Text(item.vendor + " · \(rows.count) 个文件").foregroundStyle(.secondary)
            List(rows.sorted { $0.plugin.name.localizedStandardCompare($1.plugin.name) == .orderedAscending }) { row in
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(row.plugin.name).fontWeight(.medium)
                        Text([row.plugin.format.rawValue, row.plugin.version, row.variant, row.plugin.scope].compactMap { $0 }
                            .joined(separator: " · ")).foregroundStyle(.secondary)
                        Text(row.id).lineLimit(1).truncationMode(.middle).font(.caption).textSelection(.enabled)
                    }
                    Spacer()
                    Button("Finder") { m.reveal([row.id]) }
                }
            }
            HStack {
                Spacer()
                Button("只看这个系列") { m.clearSearch(); m.focusedFamily = item.familyKey; dismiss() }
                Button("选择整组") {
                    m.clearSearch(); m.focusedFamily = item.familyKey
                    m.selected = Set(rows.map(\.id))
                    dismiss()
                }
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }.padding(20).frame(width: 650, height: 420)
    }
}

struct OrganizationSheet: View {
    @EnvironmentObject var m: Model
    @Environment(\.dismiss) private var dismiss
    let plan: OrganizationPlan
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("整理主机插件目录").font(.title2.bold())
            Text("目标仍在当前用户的同一个格式目录内。请先退出音频宿主，移动后重扫并检查旧工程。恢复区可撤销移动。")
            List {
                Section("可移动 · \(plan.moves.count)") {
                    ForEach(plan.moves) { move in
                        VStack(alignment: .leading) {
                            Text(move.original)
                            Text("→ " + move.destination).foregroundStyle(.secondary)
                        }.font(.caption).textSelection(.enabled)
                    }
                }
                Section("保留原位 · \(plan.skipped.count)") {
                    ForEach(plan.skipped, id: \.self) { Text($0).font(.caption).textSelection(.enabled) }
                }
            }
            HStack {
                Spacer()
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("确认移动 \(plan.moves.count) 项") { m.organize(plan) }
                    .buttonStyle(.borderedProminent).disabled(plan.moves.isEmpty)
            }
        }.padding(20).frame(width: 760, height: 470)
    }
}
