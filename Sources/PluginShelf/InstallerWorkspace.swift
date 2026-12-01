import AppKit
import InstallerShelfCore
import InstallerShelfWorkflow
import SwiftUI

struct InstallerWorkspace: View {
    @ObservedObject var model: ShelfModel
    @Environment(\.shelfColors) private var colors
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("showInstallerInspector") private var showInspector = true
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: ShelfMetrics.gap) {
            HStack {
                ShelfChoices(selection: $model.page, label: "安装包页面",
                             choices: ShelfPage.allCases.map { ($0.rawValue, $0) })
                Spacer()
                Menu {
                    Button("在 Finder 中打开下载") { NSWorkspace.shared.open(model.locations.downloads) }
                    Button("在 Finder 中打开归档") { NSWorkspace.shared.open(model.locations.archive) }
                        .disabled(!model.archiveExists)
                } label: { Label("打开位置", systemImage: "folder") }
                .fixedSize()
            }
            if let error = model.loadError {
                VStack {
                    ShelfEmptyState(title: "无法读取下载文件夹", symbol: "folder.badge.questionmark", description: error)
                    Button("重新扫描") { model.refresh() }.buttonStyle(ShelfButtonStyle(.filled))
                        .disabled(model.busy != nil)
                }
                .padding().modifier(ShelfCard())
            } else if model.snapshot == nil {
                ProgressView("正在扫描下载文件夹")
                    .frame(maxWidth: .infinity, maxHeight: .infinity).modifier(ShelfCard())
            } else {
                if model.page == .history {
                    history
                } else {
                    files
                }
                if let warning = model.snapshot?.journalWarning {
                    warningButton("整理记录无法读取", warning)
                } else if case .unavailable(let warning)? = model.snapshot?.availability {
                    warningButton("归档位置不可用", warning)
                }
                if let notice = model.notice { feedback(notice) }
            }
        }
        .onAppear { model.start() }
        .onChange(of: model.searchRequest, initial: true) { _, request in
            if request != nil { searchFocused = true; model.searchRequest = nil }
        }
        .sheet(item: $model.presentedIssues) { notice in
            TextReport(title: notice.title, lines: notice.issues.map { issue in
                issue.item.isEmpty ? issue.message : issue.item + " · " + issue.message
            })
        }
    }

    private var files: some View {
        let items = model.visibleItems
        let selected = items.first { $0.id == model.selectedItemID }
        return VStack(alignment: .leading, spacing: ShelfMetrics.gap) {
            HStack(spacing: 8) { search.frame(minWidth: 110); filters }
            GeometryReader { geometry in
                let width = min(270, max(212, geometry.size.width * 0.30))
                let tableWidth = geometry.size.width - (showInspector ? width + ShelfMetrics.gap : 0)
                HStack(spacing: ShelfMetrics.gap) {
                    fileTable(items, wide: tableWidth > 525)
                    if showInspector {
                        fileInspector(selected).frame(width: width)
                            .transition(.opacity.combined(with: .move(edge: .trailing)))
                    }
                }
                .animation(reduceMotion ? nil : ShelfMotion.spatial, value: showInspector)
            }
            actionBar(items)
        }
        .onChange(of: items.map(\.id), initial: true) { _, ids in
            if model.selectedItemID.map(ids.contains) != true { model.selectedItemID = ids.first }
        }
    }

    private var search: some View {
        ShelfSearchField(text: $model.query, prompt: "搜索安装包名称", label: "搜索安装包", shortcut: "⌘ F", focus: $searchFocused)
    }

    private var filters: some View {
        HStack(spacing: 7) {
            if model.page == .inbox {
                ShelfMenu(title: model.scope.rawValue, symbol: model.scope.symbol, active: model.scope != .ready) {
                    Picker("显示范围", selection: $model.scope) {
                        ForEach(ShelfScope.allCases) { scope in Text("\(scope.rawValue)（\(model.count(in: scope))）").tag(scope) }
                    }
                }
            }
            ShelfMenu(title: model.format.rawValue, symbol: "line.3.horizontal.decrease", active: model.format != .all) {
                Picker("文件格式", selection: $model.format) {
                    ForEach(ShelfFormat.categories + ShelfFormat.compressionFormats, id: \.self) { Text($0.rawValue).tag($0) }
                }
            }
            ShelfMenu(title: model.order.rawValue, symbol: "arrow.up.arrow.down") {
                Picker("排序", selection: $model.order) { ForEach(ShelfOrder.allCases, id: \.self) { Text($0.rawValue) } }
            }
            Button(showInspector ? "隐藏详情" : "显示详情", systemImage: "sidebar.trailing") { showInspector.toggle() }
                .labelStyle(.iconOnly)
                .buttonStyle(ShelfButtonStyle(.tonal, compact: true, iconOnly: true))
                .help(showInspector ? "隐藏详情" : "显示详情")
        }
        .fixedSize()
    }

    private func fileTable(_ items: [InstallerItem], wide: Bool) -> some View {
        Table(items, selection: $model.selectedItemID) {
            if model.page == .inbox && model.scope != .kept {
                TableColumn("勾选") { item in
                    Toggle("归档 " + item.name, isOn: Binding(get: { model.isChecked(item) },
                                                            set: { model.setChecked($0, for: item) }))
                        .labelsHidden().toggleStyle(.checkbox).disabled(model.busy != nil)
                }.width(35)
            }
            TableColumn("名称") { item in
                HStack(spacing: 8) {
                    ShelfSymbol(name: item.symbol, fill: colors.primaryContainer, ink: colors.onPrimaryContainer, size: 25)
                    Text(item.name).shelfType(.control).lineLimit(1).truncationMode(.middle).help(item.name)
                }
                .padding(.vertical, 3)
                .modifier(ShelfRowSelection(selected: item.id == model.selectedItemID))
            }.width(min: 104, ideal: 260)
            TableColumn("格式") { item in rowValue(item.format, for: item) }.width(min: 44, ideal: 56)
            if wide {
                TableColumn("大小") { item in rowValue(item.displaySize, for: item) }.width(min: 62, ideal: 77)
                TableColumn("修改日期") { item in rowValue(item.modified.formatted(.dateTime.month().day()), for: item) }
                    .width(min: 64, ideal: 78)
            }
        }
        .tableStyle(.inset).alternatingRowBackgrounds(.disabled).scrollContentBackground(.hidden)
        .overlay { if items.isEmpty { fileEmptyState } }
        .modifier(ShelfCard())
        .contextMenu(forSelectionType: String.self) { selection in
            if let item = items.first(where: { selection.contains($0.id) }) {
                Button("在 Finder 中显示") { model.reveal(item, on: model.page) }
                Button("复制路径") { model.copyPath(item, on: model.page) }
                Divider()
                itemAction(item)
            }
        } primaryAction: { selection in
            if let item = items.first(where: { selection.contains($0.id) }) { model.reveal(item, on: model.page) }
        }
    }

    private func rowValue(_ value: String, for item: InstallerItem) -> some View {
        Text(value).shelfType(.label).monospacedDigit()
            .foregroundStyle(colors.rowInk(selected: item.id == model.selectedItemID, secondary: true))
    }

    private var fileEmptyState: some View {
        let filtered = !model.query.isEmpty || model.format != .all
        let title = filtered ? "没有匹配的安装包" : model.page == .archive ? "归档为空" : "没有" + model.scope.rawValue + "的项目"
        return VStack {
            ShelfEmptyState(title: title, symbol: filtered ? "magnifyingglass" : "tray").frame(maxHeight: 105)
            if filtered {
                Button("清除筛选") { model.query = ""; model.format = .all }
                    .buttonStyle(ShelfButtonStyle(.tonal, compact: true))
            } else if model.page == .inbox && model.scope == .ready && model.count(in: .review) > 0 {
                Button("查看待确认项目") { model.scope = .review }.buttonStyle(ShelfButtonStyle(.tonal, compact: true))
            }
        }
    }

    private func fileInspector(_ item: InstallerItem?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Label("安装包详情", systemImage: "sidebar.trailing").shelfType(.label)
                .accessibilityAddTraits(.isHeader).padding(.horizontal, 15).frame(height: 40)
            Divider()
            if let item {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ShelfSymbol(name: item.symbol, fill: colors.primaryContainer, ink: colors.onPrimaryContainer, size: 40)
                        Text(item.name).shelfType(.title).textSelection(.enabled)
                        ShelfBadge(title: item.format, fill: colors.secondaryContainer, ink: colors.onSecondaryContainer)
                        if model.page == .inbox { attribute("识别依据", item.reasonText) }
                        if let origin = item.origin { attribute("归档来源", origin.originalName) }
                        if item.bytes != nil { attribute("大小", item.displaySize) }
                        attribute("修改日期", item.modified.formatted(date: .abbreviated, time: .shortened))
                        Divider()
                        HStack(spacing: 5) {
                            Button("Finder", systemImage: "folder") { model.reveal(item, on: model.page) }
                            Button("复制路径") { model.copyPath(item, on: model.page) }
                        }.buttonStyle(ShelfButtonStyle(.outlined, compact: true))
                        itemAction(item).buttonStyle(ShelfButtonStyle(.tonal, compact: true))
                    }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                ShelfEmptyState(title: "选择安装包", symbol: "shippingbox", description: "选择一项查看文件信息。")
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).modifier(ShelfCard(toned: true))
    }

    private func attribute(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).shelfType(.supporting).foregroundStyle(colors.muted)
            Text(value).shelfType(.body).textSelection(.enabled)
        }
    }

    @ViewBuilder private func itemAction(_ item: InstallerItem) -> some View {
        if model.page == .inbox {
            Button(item.isRetained ? "重新纳入待整理" : "留在下载", systemImage: item.isRetained ? "pin.slash" : "pin") {
                model.toggleRetained(item)
            }.disabled(model.busy != nil || model.snapshot?.journalWarning != nil)
        } else if let origin = item.origin {
            Button("恢复到下载", systemImage: "arrow.uturn.backward") {
                model.restore(batchID: origin.batchID, entryID: origin.entryID)
            }.disabled(model.busy != nil || model.snapshot?.journalWarning != nil)
        }
    }

    private func actionBar(_ items: [InstallerItem]) -> some View {
        let count = model.checkedItems.count
        return HStack(spacing: 8) {
            Text("\(items.count) 项结果").shelfType(.label).monospacedDigit()
            if model.page == .inbox, let skipped = model.snapshot?.pendingDownloads, skipped > 0 {
                Label("跳过 \(skipped) 项未完成下载", systemImage: "hourglass").shelfType(.supporting).lineLimit(1)
            }
            Spacer(minLength: 2)
            if model.page == .inbox && model.scope != .kept {
                Button(count == items.count && count > 0 ? "取消全选" : "全选结果") { model.toggleAll(items) }
                    .buttonStyle(ShelfButtonStyle(.quiet, compact: true)).disabled(items.isEmpty || model.busy != nil)
                Button("归档 \(count) 项", systemImage: "archivebox") { model.archiveChecked() }
                    .buttonStyle(ShelfButtonStyle(.filled)).disabled(count == 0 || !model.canArchive)
                    .help("将当前勾选的项目移到下载文件夹内的安装包归档（⇧⌘A）")
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 6).modifier(ShelfCard(toned: true))
    }

    private var history: some View {
        let batches = model.snapshot?.history ?? []
        let selected = batches.first { $0.id == model.selectedBatchID }
        return HStack(spacing: ShelfMetrics.gap) {
            List(batches, selection: $model.selectedBatchID) { batch in
                VStack(alignment: .leading, spacing: 4) {
                    Text(batch.date.formatted(date: .abbreviated, time: .shortened)).shelfType(.control)
                    Text("\(batch.entries.count) 项 · 已恢复 \(batch.entries.filter(\.isRestored).count) 项")
                        .shelfType(.supporting).foregroundStyle(colors.rowInk(selected: model.selectedBatchID == batch.id, secondary: true))
                }
                .padding(.vertical, 4)
                .modifier(ShelfRowSelection(selected: model.selectedBatchID == batch.id))
                .tag(batch.id)
            }
            .overlay { if batches.isEmpty { ShelfEmptyState(title: "暂无整理记录", symbol: "clock.arrow.circlepath") } }
            .shelfList()
            VStack(alignment: .leading, spacing: 8) {
                Text("本批项目").shelfType(.title).accessibilityAddTraits(.isHeader)
                if let selected {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 9) {
                            ForEach(selected.entries) { entry in
                                let available = model.snapshot?.canRestore(entry) == true
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(entry.originalName).shelfType(.control).textSelection(.enabled)
                                    Text(entry.isRestored ? "已恢复" : available ? "在归档中" : "当前位置不可用")
                                        .shelfType(.supporting).foregroundStyle(colors.muted)
                                }
                                Divider()
                            }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    Button("撤销本批", systemImage: "arrow.uturn.backward") { model.restore(batchID: selected.id) }
                        .buttonStyle(ShelfButtonStyle(.filled))
                        .disabled(model.busy != nil || model.snapshot?.journalWarning != nil ||
                                  !selected.entries.contains(where: { model.snapshot?.canRestore($0) == true }))
                } else {
                    ShelfEmptyState(title: "选择一批记录", symbol: "archivebox")
                }
            }.padding(15).frame(minWidth: 200, maxWidth: 280, maxHeight: .infinity, alignment: .topLeading)
                .modifier(ShelfCard(toned: true))
        }
        .onChange(of: batches.map(\.id), initial: true) { _, ids in
            if model.selectedBatchID.map(ids.contains) != true { model.selectedBatchID = ids.first }
        }
    }

    private func feedback(_ notice: ShelfNotice) -> some View {
        HStack(spacing: 8) {
            Label(notice.title, systemImage: notice.issues.isEmpty ? "checkmark.circle" : "exclamationmark.triangle")
                .shelfType(.label)
            if let id = notice.batchID {
                Button("撤销本次") { model.restore(batchID: id) }.disabled(model.busy != nil || model.snapshot?.journalWarning != nil)
            }
            if !notice.issues.isEmpty { Button("查看详情") { model.presentedIssues = notice } }
            Spacer()
            Button("关闭提示", systemImage: "xmark") { model.dismissNotice() }.labelStyle(.iconOnly)
        }
        .buttonStyle(ShelfButtonStyle(.quiet, compact: true)).padding(.horizontal, 10)
        .modifier(ShelfCard(toned: true, radius: ShelfMetrics.insetRadius))
    }

    private func warningButton(_ title: String, _ message: String) -> some View {
        Button(title, systemImage: "exclamationmark.triangle") { model.showIssues(title, message: message) }
            .buttonStyle(ShelfButtonStyle(.tonal, compact: true))
    }
}

private extension InstallerItem {
    var symbol: String {
        switch kind {
        case .diskImage: return "opticaldisc"
        case .package: return "shippingbox"
        case .folder: return "folder"
        case .application: return "app.dashed"
        case .compressed: return "doc.zipper"
        case .other: return "doc"
        }
    }
    var displaySize: String { bytes.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "—" }
    var reasonText: String {
        switch reason {
        case .fileExtension: return "." + format.lowercased()
        case .containsInstaller(let path, _): return "包含 " + path
        case .reviewArchive: return format + "，需确认内容"
        case .existingArchiveItem: return "已归档"
        }
    }
}
