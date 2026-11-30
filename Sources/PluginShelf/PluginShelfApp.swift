import SwiftUI
import RackCore

@main
enum Launcher {
    @MainActor static func main() {
        if CommandLine.arguments.contains("--check") {
            let catalog = scan(Layout())
            print("PluginShelf · " + ProcessInfo.processInfo.operatingSystemVersionString)
            print("Plugins: \(catalog.plugins.count), scan warnings: \(catalog.warnings.count)")
            for warning in catalog.warnings { print(warning) }
        } else {
            PluginShelfApp.main()
        }
    }
}

struct PluginShelfApp: App {
    @StateObject private var model = Model()
    var body: some Scene {
        Window("PluginShelf", id: "main") {
            MainView().environmentObject(model)
                .frame(minWidth: 890, minHeight: 560)
                .task { if !model.inventoryReady { model.start() } }
        }
        .defaultSize(width: 1120, height: 710)
        .commands {
            CommandMenu("插件") {
                Button("刷新插件库") { model.refresh() }.keyboardShortcut("r").disabled(model.busy != nil)
                Button("安装本地插件…") { model.install() }.keyboardShortcut("o").disabled(model.busy != nil)
                Button("导出插件清单…") { model.export() }.keyboardShortcut("e", modifiers: [.command, .shift])
            }
        }
    }
}

private let accent = Color(red: 0.08, green: 0.48, blue: 0.43)

struct MainView: View {
    @EnvironmentObject var m: Model
    @State private var finder = false
    @State private var warnings = false
    @State private var rules = false
    @State private var trashAfter = false
    var body: some View {
        NavigationSplitView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: "slider.vertical.3").font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(.white).frame(width: 42, height: 42).background(accent.gradient, in: RoundedRectangle(cornerRadius: 11))
                    VStack(alignment: .leading) { Text("PluginShelf").font(.headline); Text("音频插件管理").font(.caption).foregroundStyle(.secondary) }
                }.padding(.horizontal, 17).padding(.top, 20)
                List(Page.allCases, id: \.self, selection: $m.page) { page in
                    Label(page.rawValue, systemImage: page.symbol).tag(page)
                }.listStyle(.sidebar)
                if m.busy != nil {
                    ProgressView().controlSize(.small).padding(.horizontal, 18)
                    Text(m.busy ?? "").font(.caption).lineLimit(3).padding(.horizontal, 16)
                    if m.busy?.hasPrefix("正在核对或移动") == true { Button("停止后续项目") { m.cancelWork() }.padding(.horizontal, 14) }
                }
                Button { rules = true } label: {
                    Label("保护与忽略规则", systemImage: "lock.shield")
                }.buttonStyle(.plain).font(.caption).padding(.horizontal, 17)
                Button { finder.toggle() } label: {
                    Label("允许 Finder 协助移动", systemImage: finder ? "checkmark.square.fill" : "square")
                }.buttonStyle(.plain).font(.caption).padding(.horizontal, 17).padding(.bottom, 17)
                .help("普通移动被拒时，让 Finder 请求系统授权。仅在此次打开期间生效。")
            }.navigationSplitViewColumnWidth(min: 178, ideal: 194, max: 240)
        } detail: {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(m.page.rawValue).font(.system(size: 30, weight: .semibold))
                        Text(subtitle).font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { m.refresh() } label: { Image(systemName: "arrow.clockwise") }
                        .help("刷新（⌘R）").accessibilityLabel("刷新插件库").disabled(m.busy != nil)
                }.padding(22)
                Divider()
                Group {
                    switch m.page {
                    case .library: LibraryView()
                    case .receipts: ReceiptView()
                    case .vault: HistoryView(finder: finder)
                    case .snapshots: SnapshotView()
                    }
                }.disabled(m.busy != nil)
                if !m.warnings.isEmpty {
                    Divider()
                    Button("查看 \(m.warnings.count) 条扫描提示") { warnings = true }.padding(8)
                }
            }
        }
        .tint(accent)
        .onChange(of: m.page) { _, page in if page == .receipts { m.loadReceipts() } }
        .sheet(item: $m.plan) { plan in
            VStack(alignment: .leading, spacing: 14) {
                Text("停用预览 · \(plan.items.count) 项 · " + (plan.preview.partialSize ? "至少 " : "") + ByteCountFormatter.string(fromByteCount: plan.preview.bytes, countStyle: .file)).font(.title2.bold())
                Text(plan.receipt ? "执行时逐项核对收据。共享或归属不明的项目将被保留。" : "选中的插件将移入恢复区。关闭正在使用这些插件的音频宿主后再继续。")
                List {
                    ForEach(plan.items) { item in VStack(alignment: .leading) { Text(item.role.rawValue).font(.caption).foregroundStyle(.secondary); Text(item.path).textSelection(.enabled) } }
                    ForEach(plan.preview.retained, id: \.self) { Text("保留  " + $0).foregroundStyle(.secondary) }
                }.frame(minHeight: 180)
                Picker("处理方式", selection: $trashAfter) {
                    Text("停用，可恢复原位").tag(false); Text("卸载到废纸篓").tag(true)
                }.pickerStyle(.segmented)
                Text(trashAfter ? "成功暂存的项目将直接交给 Finder 废纸篓。清空后才能释放磁盘空间。" : "暂存占用原有磁盘空间。需要释放空间时，可在恢复区移至废纸篓。").font(.caption).foregroundStyle(.secondary)
                HStack { Spacer(); Button("取消") { m.plan = nil }.keyboardShortcut(.cancelAction)
                    Button(trashAfter ? "确认卸载到废纸篓" : "移入恢复区") { m.stage(plan, finder: finder, trashAfter: trashAfter) }.disabled(plan.items.isEmpty).buttonStyle(.borderedProminent) }
            }.padding(24).frame(width: 600, height: 430).onAppear { trashAfter = false }
        }
        .sheet(isPresented: $rules) { RulesView().environmentObject(m) }
        .sheet(isPresented: $warnings) { TextReport(title: "扫描提示", lines: m.warnings) }
        .alert("操作提示", isPresented: Binding(get: { m.message != nil }, set: { if !$0 { m.message = nil } })) {
            Button("好") { m.message = nil }
        } message: { Text(m.message ?? "") }
    }
    var subtitle: String {
        switch m.page {
        case .library: return "\(m.inventory.plugins.count) 个插件文件  ·  \(Set(m.inventory.plugins.map(\.format)).count) 种已安装格式"
        case .receipts: return "按安装包检查插件、独立程序和关联文件"
        case .vault: return "按批次恢复原位，或将暂存的文件移至废纸篓"
        case .snapshots: return "查看安装前后新增、移除和变化的插件"
        }
    }
}

struct LibraryView: View {
    @EnvironmentObject var m: Model
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                HStack { Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("搜索名称、标识或路径", text: $m.query).textFieldStyle(.plain)
                }.padding(7).background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 6))
                Picker("格式", selection: $m.format) { Text("所有格式").tag(nil as Format?)
                    ForEach(Format.allCases, id: \.self) { Text($0.rawValue).tag(Optional($0)) }
                }.fixedSize().labelsHidden()
                Picker("位置", selection: $m.scope) { ForEach(["全部位置", "全机", "当前用户"], id: \.self) { Text($0) } }.fixedSize().labelsHidden()
            }.padding(14)
            Table(m.visible, selection: $m.selected) {
                TableColumn("插件名称") { p in
                    HStack { Image(systemName: m.locked(p.path) ? "lock.fill" : p.link ? "link" : "waveform").foregroundStyle(accent)
                        Text(p.name).fontWeight(.medium) }
                }.width(min: 150, ideal: 290)
                TableColumn("格式") { p in Text(p.format.rawValue).font(.system(.caption, design: .monospaced)).fontWeight(.semibold) }.width(54)
                TableColumn("版本", value: \.version).width(min: 55, ideal: 90)
                TableColumn("位置", value: \.scope).width(70)
            }.overlay {
                if m.visible.isEmpty { ContentUnavailableView(m.inventoryReady ? "没有匹配的插件" : "正在读取插件", systemImage: "waveform",
                    description: Text("可调整筛选条件，或安装本地插件后刷新。")) }
            }
            .contextMenu(forSelectionType: String.self) { ids in
                if !ids.isEmpty {
                    Button("在 Finder 中显示") { m.reveal(Array(ids)) }
                    Button("保护所选路径") { m.protect(Array(ids), add: true) }
                    Button("取消保护") { m.protect(Array(ids), add: false) }
                }
            } primaryAction: { ids in m.reveal(Array(ids)) }
            Divider()
            if let item = m.chosen.first, m.chosen.count == 1 {
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.path).textSelection(.enabled)
                    if !item.bundleID.isEmpty { Text(item.bundleID).foregroundStyle(.secondary).textSelection(.enabled) }
                }.font(.caption).padding(.horizontal, 16).padding(.top, 10)
            }
            HStack {
                Text("显示 \(m.visible.count) 项  ·  已选 \(m.chosen.count) 项").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("安装本地插件…") { m.install() }
                Button("预览停用…") { m.previewLibrary() }.buttonStyle(.borderedProminent)
                    .disabled(!m.chosen.contains { !m.locked($0.path) })
            }.padding(14)
        }
    }
}

struct ReceiptView: View {
    @EnvironmentObject var m: Model
    @State private var find = ""
    @State private var report = false
    var body: some View {
        if m.scanningReceipts {
            VStack(spacing: 12) { ProgressView(); Text(m.receiptProgress).foregroundStyle(.secondary) }.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if m.receipts.isEmpty {
            ContentUnavailableView("没有识别到音频安装收据", systemImage: "doc.text.magnifyingglass", description: Text("拖放安装的插件可在插件库中管理。"))
        } else {
            HSplitView {
                VStack(alignment: .leading) {
                    TextField("查找安装包", text: $find).textFieldStyle(.roundedBorder).padding(8)
                    List(m.receipts.filter { !m.ignored.contains($0.id) && (find.isEmpty || $0.id.localizedCaseInsensitiveContains(find)) }, selection: $m.selectedPackage) { r in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(r.id).font(.callout).lineLimit(2)
                            Text([r.version, r.date?.formatted(date: .numeric, time: .omitted) ?? "", "\(r.plugins.count) 个插件"].joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary)
                        }.padding(.vertical, 3).tag(r.id).contextMenu { Button("忽略这张收据") { m.ignore(r.id, value: true) } }
                    }
                }.frame(minWidth: 190, idealWidth: 240)
                VStack(alignment: .leading) {
                    if let id = m.selectedPackage {
                        Text(id).font(.headline).textSelection(.enabled)
                        Text("默认勾选插件。预设、设置与独立程序可逐项加入。").font(.caption).foregroundStyle(.secondary)
                        List(m.details.candidates) { c in
                            Toggle(isOn: Binding(get: { m.packageSelection.contains(c.path) }, set: { value in
                                if value { m.packageSelection.insert(c.path) } else { m.packageSelection.remove(c.path) }
                            })) {
                                VStack(alignment: .leading) { Text(c.role.rawValue + " · " + URL(fileURLWithPath: c.path).lastPathComponent)
                                    Text(c.path).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                            }.toggleStyle(.checkbox).disabled(m.locked(c.path))
                        }
                        HStack { Menu("收据操作") {
                            Button("文件明细") { report = true }
                            Button("核查并移除收据…") { m.prepareForget() }
                        }; Spacer()
                            Button("预览 \(m.packageSelection.count) 项…") { m.previewPackage() }.disabled(m.packageSelection.isEmpty).buttonStyle(.borderedProminent) }
                    } else { ContentUnavailableView("选择一张安装收据", systemImage: "doc.text") }
                }.padding(12).frame(minWidth: 290, maxWidth: .infinity, maxHeight: .infinity)
            }.onChange(of: m.selectedPackage) { _, id in m.showPackage(id) }
            .confirmationDialog("移除系统安装收据？", isPresented: Binding(get: { m.forgetConfirm != nil }, set: { if !$0 { m.forgetConfirm = nil } }), presenting: m.forgetConfirm) { r in
                Button("请求管理员授权", role: .destructive) { m.forget(r) }
            } message: { r in Text(r.id + "\n这会永久移除 Installer 对此包的登记。重新运行原安装器可以创建新的收据。") }
            .sheet(isPresented: $report) { TextReport(title: "安装包文件明细", lines: m.details.retained + m.details.files.map { "收据记录  " + $0 }) }
        }
    }
}

struct HistoryView: View {
    @EnvironmentObject var m: Model
    let finder: Bool
    @State private var batchID: UUID?
    @State private var ids = Set<UUID>()
    @State private var confirm = false
    private var batch: Batch? { m.history.first { $0.id == batchID } ?? m.history.first }
    var body: some View {
        if let batch {
            VStack(alignment: .leading, spacing: 12) {
                Picker("操作批次", selection: Binding(get: { batch.id }, set: { batchID = $0; ids = [] })) {
                    ForEach(m.history) { b in Text(b.date.formatted(date: .abbreviated, time: .standard) + "  ·  \(b.entries.count) 项").tag(b.id) }
                }
                List(batch.entries, selection: $ids) { e in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack { Text(URL(fileURLWithPath: e.original).lastPathComponent).bold(); Spacer(); Text(e.state.rawValue).foregroundStyle(.secondary) }
                        Text(e.original).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                        if !e.note.isEmpty { Text(e.note).font(.caption).foregroundStyle(.orange).textSelection(.enabled) }
                    }.padding(.vertical, 4).tag(e.id).contextMenu {
                        if e.state == .stored {
                            Button("查看暂存文件") { m.reveal([Vault(m.layout).payload(batch.id, e).path]) }
                        } else if e.state == .trashed, let path = e.trashPath {
                            Button("在废纸篓中显示") { m.reveal([path]) }
                        } else if e.state == .restored {
                            Button("查看已恢复文件") { m.reveal([e.original]) }
                        }
                    }
                }
                HStack {
                    Button("全选可恢复项") { ids = Set(batch.entries.filter { $0.state == .stored }.map(\.id)) }
                    Spacer()
                    Button("移至废纸篓…", role: .destructive) { confirm = true }.disabled(stored(batch).isEmpty)
                    Button("恢复原位") { m.finish(batch, ids: stored(batch), trash: false, finder: finder) }
                        .buttonStyle(.borderedProminent).disabled(stored(batch).isEmpty)
                }
            }.padding(14)
            .confirmationDialog("将选中的 \(stored(batch).count) 项移至 Finder 废纸篓？", isPresented: $confirm) {
                Button("移至废纸篓", role: .destructive) { m.finish(batch, ids: stored(batch), trash: true, finder: false) }
            } message: { Text("此后由 Finder 管理这些文件。清空废纸篓后才能释放磁盘空间。") }
        } else { ContentUnavailableView("恢复区是空的", systemImage: "archivebox", description: Text("停用后的插件会按操作批次显示在这里。")) }
    }
    func stored(_ b: Batch) -> Set<UUID> { Set(b.entries.filter { ids.contains($0.id) && $0.state == .stored }.map(\.id)) }
}

struct SnapshotView: View {
    @EnvironmentObject var m: Model
    @State private var replace = false
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button(m.baseline == nil ? "记录当前清单" : "更新基准…") { if m.baseline == nil { m.record() } else { replace = true } }
                Button("导出当前清单…") { m.export() }
                Spacer()
                if let b = m.baseline { Text("基准 · " + b.date.formatted()).font(.caption).foregroundStyle(.secondary) }
            }
            if m.baseline == nil {
                ContentUnavailableView("先记录安装前的清单", systemImage: "square.stack.3d.up", description: Text("装好插件后按 ⌘R 刷新，即可查看变化。"))
            } else if m.differences.isEmpty {
                ContentUnavailableView("相对基准没有变化", systemImage: "equal.circle")
            } else { List(m.differences, id: \.self) { Text($0).textSelection(.enabled) } }
            Spacer(minLength: 0)
        }.padding(16).confirmationDialog("用当前扫描覆盖旧基准？", isPresented: $replace) {
            Button("更新基准") { m.record() }
        }
    }
}

struct TextReport: View {
    let title: String
    let lines: [String]
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    var body: some View {
        VStack(alignment: .leading) {
            Text(title).font(.title2.bold())
            TextField("过滤路径或说明", text: $query).textFieldStyle(.roundedBorder)
            let filtered = lines.filter { query.isEmpty || $0.localizedCaseInsensitiveContains(query) }
            List(filtered.indices, id: \.self) { i in Text(filtered[i]).font(.caption).textSelection(.enabled) }
            HStack { Text("\(filtered.count) 项").foregroundStyle(.secondary); Spacer(); Button("完成") { dismiss() }.keyboardShortcut(.cancelAction) }
        }.padding(20).frame(width: 690, height: 450)
    }
}

struct RulesView: View {
    @EnvironmentObject var m: Model
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("保护与忽略规则").font(.title2.bold())
            Text("受保护的路径及其内容会从停用计划中排除。忽略收据只影响收据列表。").foregroundStyle(.secondary)
            List {
                Section("保护路径 · \(m.filters.count)") {
                    ForEach(m.filters.sorted(), id: \.self) { path in
                        HStack { Text(path); Spacer(); Button("取消保护") { m.protect([path], add: false) } }
                    }
                }
                Section("忽略收据 · \(m.ignored.count)") {
                    ForEach(m.ignored.sorted(), id: \.self) { id in
                        HStack { Text(id); Spacer(); Button("重新显示") { m.ignore(id, value: false) } }
                    }
                }
            }
            HStack { Button("添加保护路径…") { m.chooseProtection() }; Spacer(); Button("完成") { dismiss() }.keyboardShortcut(.cancelAction) }
        }.padding(20).frame(width: 640, height: 400)
    }
}
