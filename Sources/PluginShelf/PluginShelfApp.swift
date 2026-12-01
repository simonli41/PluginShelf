import SwiftUI
import RackCore

@main
enum Launcher {
    @MainActor static func main() {
        if CommandLine.arguments.contains("--check") {
            let catalog = scan(Layout())
            print("PluginShelf · " + ProcessInfo.processInfo.operatingSystemVersionString)
            print("Plugins: \(catalog.plugins.count), scan warnings: \(catalog.warnings.count)")
            print("Vendor metadata: \(catalog.plugins.filter { $0.metadata?.vendor != nil }.count)")
            print("Type metadata: \(catalog.plugins.filter { ($0.metadata?.kind ?? .unknown) != .unknown }.count)")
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
        .defaultSize(width: 1260, height: 760)
        .commands {
            CommandMenu("插件") {
                Button("搜索插件库") { model.focusLibrarySearch() }.keyboardShortcut("f")
                Divider()
                Button("刷新插件库") { model.refresh() }.keyboardShortcut("r").disabled(model.busy != nil)
                Button("安装本地插件…") { model.install() }.keyboardShortcut("o").disabled(model.busy != nil)
                Button("导出插件清单…") { model.export() }.keyboardShortcut("e", modifiers: [.command, .shift])
                    .disabled(!model.canSaveSnapshot)
            }
        }
    }
}

struct MainView: View {
    @EnvironmentObject var m: Model
    @State private var finder = false
    @State private var warnings = false
    @State private var rules = false
    @State private var trashAfter = false
    @AppStorage("shelfAppearance") private var appearance = ShelfAppearance.light
    @Environment(\.colorScheme) private var systemScheme

    private var palette: ShelfPalette { ShelfPalette(appearance.scheme ?? systemScheme) }
    var body: some View {
        NavigationSplitView {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    ShelfMark()
                    Text("PluginShelf").font(.system(size: 19, weight: .semibold, design: .serif)).tracking(-0.25)
                        .foregroundStyle(palette.walnutInk)
                }.padding(.horizontal, 17).padding(.top, 18).padding(.bottom, 7)
                List(selection: $m.page) {
                    ForEach(Page.allCases, id: \.self) { page in
                        Label {
                            Text(page.rawValue).foregroundStyle(m.page == page && !palette.dark ? palette.ink : palette.walnutInk)
                        } icon: {
                            Image(systemName: page.symbol)
                                .foregroundStyle(m.page == page ? (palette.dark ? palette.walnutInk : palette.accent) : palette.walnutMuted)
                        }.font(.system(size: 13, weight: m.page == page ? .semibold : .regular))
                            .padding(.vertical, 3).tag(page)
                    }
                }.listStyle(.sidebar).scrollContentBackground(.hidden).tint(palette.walnutMuted)
                if let busy = m.busy {
                    HStack(alignment: .top, spacing: 7) {
                        ProgressView().controlSize(.small)
                        Text(busy).font(.caption).lineLimit(3)
                    }.padding(.horizontal, 16).accessibilityElement(children: .combine)
                    if busy.hasPrefix("正在核对或移动") {
                        Button("停止后续项目") { m.cancelWork() }.padding(.horizontal, 16)
                    }
                }
                Rectangle().fill(palette.walnutMuted.opacity(0.35)).frame(height: 1).padding(.horizontal, 13)
                VStack(alignment: .leading, spacing: 9) {
                    Button { rules = true } label: { Label("保护与忽略规则", systemImage: "lock.shield") }
                        .buttonStyle(.plain)
                    Toggle("Finder 协助移动", isOn: $finder)
                        .toggleStyle(.checkbox)
                        .help("普通移动被拒时，让 Finder 请求系统授权。仅在此次打开期间生效。")
                    Menu {
                        Picker("外观", selection: $appearance) {
                            ForEach(ShelfAppearance.allCases) { style in Text(style.title).tag(style) }
                        }
                    } label: { Label(appearance.title, systemImage: "circle.lefthalf.filled") }
                    .menuStyle(.borderlessButton).fixedSize()
                    .accessibilityLabel("外观")
                }.font(.system(size: 11)).foregroundStyle(palette.walnutMuted).tint(palette.walnutMuted)
                    .padding(.horizontal, 16).padding(.bottom, 14)
            }.foregroundStyle(palette.walnutInk)
                .background { ShelfWalnut() }
                .navigationSplitViewColumnWidth(min: 162, ideal: 182, max: 230)
        } detail: {
            VStack(alignment: .leading, spacing: 0) {
                if m.page != .library {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(m.page.rawValue).font(.system(size: 29, weight: .semibold)).tracking(-0.6)
                        Text(subtitle).font(.callout).foregroundStyle(palette.muted)
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 18).padding(.vertical, 14)
                        .background { ShelfMetalFace(finish: palette.metal) }
                        .padding(.horizontal, 17).padding(.top, 13).padding(.bottom, 5)
                }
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
                    Button("查看 \(m.warnings.count) 条扫描提示", systemImage: "exclamationmark.triangle") { warnings = true }
                        .buttonStyle(.plain).font(.caption).padding(.horizontal, 18).padding(.vertical, 8)
                }
            }.background(palette.canvas)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("刷新", systemImage: "arrow.clockwise") { m.refresh() }
                    .help("刷新（⌘R）").disabled(m.busy != nil)
            }
        }
        .tint(palette.accent)
        .preferredColorScheme(appearance.scheme)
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
                    Button(trashAfter ? "确认卸载到废纸篓" : "移入恢复区") { m.stage(plan, finder: finder, trashAfter: trashAfter) }.disabled(plan.items.isEmpty).buttonStyle(ShelfKeyStyle(prominent: true)) }
            }.padding(24).frame(width: 600, height: 430).onAppear { trashAfter = false }
        }
        .sheet(item: $m.organizePlan) { plan in OrganizationSheet(plan: plan).environmentObject(m) }
        .sheet(isPresented: $rules) { RulesView().environmentObject(m) }
        .sheet(isPresented: $warnings) { TextReport(title: "扫描提示", lines: m.warnings) }
        .alert("操作提示", isPresented: Binding(get: { m.message != nil }, set: { if !$0 { m.message = nil } })) {
            Button("好") { m.message = nil }
        } message: { Text(m.message ?? "") }
    }
    var subtitle: String {
        switch m.page {
        case .library: return ""
        case .receipts: return "按安装包检查插件、独立程序和关联文件"
        case .vault: return "恢复停用项、撤销目录整理或将暂存文件移至废纸篓"
        case .snapshots: return "查看安装前后新增、移除和变化的插件"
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
                            Button("预览 \(m.packageSelection.count) 项…") { m.previewPackage() }.disabled(m.packageSelection.isEmpty).buttonStyle(ShelfKeyStyle(prominent: true)) }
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
                        if let path = e.organizedPath, e.state == .organized {
                            Text("→ " + path).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                        }
                        if !e.note.isEmpty { Text(e.note).font(.caption).foregroundStyle(.orange).textSelection(.enabled) }
                    }.padding(.vertical, 4).tag(e.id).contextMenu {
                        if e.state == .organized, let path = e.organizedPath {
                            Button("查看整理后的位置") { m.reveal([path]) }
                        } else if e.state == .stored {
                            Button("查看暂存文件") { m.reveal([Vault(m.layout).payload(batch.id, e).path]) }
                        } else if e.state == .trashed, let path = e.trashPath {
                            Button("在废纸篓中显示") { m.reveal([path]) }
                        } else if e.state == .restored {
                            Button("查看已恢复文件") { m.reveal([e.original]) }
                        }
                    }
                }
                HStack {
                    Button("全选可恢复项") { ids = Set(batch.entries.filter { [.stored, .organized].contains($0.state) }.map(\.id)) }
                    Spacer()
                    Button("移至废纸篓…", role: .destructive) { confirm = true }.disabled(stored(batch).isEmpty)
                    Button("恢复原位") { m.finish(batch, ids: restorable(batch), trash: false, finder: finder) }
                        .buttonStyle(ShelfKeyStyle(prominent: true)).disabled(restorable(batch).isEmpty)
                }
            }.padding(14)
            .confirmationDialog("将选中的 \(stored(batch).count) 项移至 Finder 废纸篓？", isPresented: $confirm) {
                Button("移至废纸篓", role: .destructive) { m.finish(batch, ids: stored(batch), trash: true, finder: false) }
            } message: { Text("此后由 Finder 管理这些文件。清空废纸篓后才能释放磁盘空间。") }
        } else { ContentUnavailableView("恢复区是空的", systemImage: "archivebox", description: Text("停用后的插件会按操作批次显示在这里。")) }
    }
    func restorable(_ b: Batch) -> Set<UUID> {
        Set(b.entries.filter { ids.contains($0.id) && [.stored, .organized].contains($0.state) }.map(\.id))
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
                    .disabled(!m.canSaveSnapshot)
                Button("导出当前清单…") { m.export() }
                    .disabled(!m.canSaveSnapshot)
                Spacer()
                if let b = m.baseline { Text("基准 · " + b.date.formatted()).font(.caption).foregroundStyle(.secondary) }
            }
            if !m.inventoryReady {
                ProgressView("正在扫描插件目录")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if m.baseline == nil {
                ContentUnavailableView("先记录安装前的清单", systemImage: "square.stack.3d.up", description: Text("装好插件后按 ⌘R 刷新，即可查看变化。"))
            } else if m.differences.isEmpty {
                ContentUnavailableView("相对基准没有变化", systemImage: "equal.circle")
            } else { List(m.differences, id: \.self) { Text($0).textSelection(.enabled) } }
            Spacer(minLength: 0)
        }.padding(16).confirmationDialog("用当前扫描覆盖旧基准？", isPresented: $replace) {
            Button("更新基准") { m.record() }
                .disabled(!m.canSaveSnapshot)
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
