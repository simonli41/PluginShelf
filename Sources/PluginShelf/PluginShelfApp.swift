import InstallerShelfWorkflow
import RackCore
import SwiftUI

@main
enum Launcher {
    @MainActor static func main() {
        if CommandLine.arguments.contains("--check") {
            let catalog = scan(Layout())
            print("PluginShelf · " + ProcessInfo.processInfo.operatingSystemVersionString)
            print("Plugins: \(catalog.plugins.count), scan warnings: \(catalog.warnings.count)")
            print("Vendor metadata: \(catalog.plugins.filter { $0.metadata?.vendor != nil }.count)")
            let vendorsFromFolders = catalog.plugins.count {
                if case .folder? = $0.metadata?.vendorSource { return true }
                return false
            }
            let vendorsFromBundleIDs = catalog.plugins.count { $0.metadata?.vendorSource == .bundleIdentifier }
            print("Vendor sources: \(vendorsFromFolders) from folders, \(vendorsFromBundleIDs) from bundle identifiers")
            print("Type metadata: \(catalog.plugins.filter { ($0.metadata?.kind ?? .unknown) != .unknown }.count)")
            for warning in catalog.warnings { print(warning) }
        } else {
            PluginShelfApp.main()
        }
    }
    /// Exercise the packaged Window scene without touching the user's libraries.
    @MainActor static func checkWindow() async {
        let buttons: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
        for _ in 0..<100 {
            if let window = NSApp.windows.first(where: { $0.isVisible && $0.toolbar != nil }),
               buttons.allSatisfy({ type in
                   guard let button = window.standardWindowButton(type) else { return false }
                   return button.window === window && !button.isHidden && button.isEnabled
               }) {
                print("Window: visible, native toolbar, close/minimize/zoom enabled")
                exit(EXIT_SUCCESS)
            }
            try? await Task.sleep(for: .milliseconds(75))
        }
        FileHandle.standardError.write(Data("Main window, toolbar or standard buttons unavailable\n".utf8))
        exit(EXIT_FAILURE)
    }
}

struct PluginShelfApp: App {
    @StateObject private var model = Model()
    @StateObject private var installers = ShelfModel()
    @AppStorage(ShelfAppearance.storageKey) private var appearance: ShelfAppearance = .system

    var body: some Scene {
        Window("PluginShelf", id: "main") {
            MainView(appearance: $appearance).environmentObject(model).environmentObject(installers)
                .environment(\.locale, Locale(identifier: "zh_CN"))
                .frame(minWidth: 890, minHeight: 560)
                .preferredColorScheme(appearance.colorScheme)
                .onChange(of: appearance, initial: true) { _, value in value.apply() }
                .task {
                    if CommandLine.arguments.contains("--check-window") {
                        await Launcher.checkWindow()
                    } else if !model.inventoryReady {
                        model.start()
                    }
                }
        }
        .defaultSize(width: 1280, height: 760)
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(after: .sidebar) {
                Menu("外观") { ShelfAppearancePicker(selection: $appearance) }
            }
            CommandMenu("插件") {
                Button(model.page == .installers ? "搜索安装包" : "搜索插件库") {
                    if model.page == .installers { installers.focusSearch() } else { model.focusLibrarySearch() }
                }.keyboardShortcut("f")
                Button(model.page == .installers ? "刷新下载文件夹" : "刷新插件库") {
                    if model.page == .installers { installers.refresh() } else { model.refresh() }
                }.keyboardShortcut("r").disabled(model.page == .installers ? installers.busy != nil : model.busy != nil)
                if model.page == .installers {
                    Button("归档已勾选项目") { installers.archiveChecked() }
                        .keyboardShortcut("a", modifiers: [.command, .shift])
                        .disabled(!installers.canArchive || installers.checkedItems.isEmpty)
                }
                Button("安装本地插件…") { model.install() }.keyboardShortcut("o").disabled(model.busy != nil)
                Button("导出插件清单…") { model.export() }.keyboardShortcut("e", modifiers: [.command, .shift])
            }
        }
    }
}

struct MainView: View {
    @EnvironmentObject private var m: Model
    @EnvironmentObject private var installers: ShelfModel
    @Environment(\.shelfColors) private var colors
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var finder = false
    @State private var warnings = false
    @State private var rules = false
    @Binding private var appearance: ShelfAppearance

    init(appearance: Binding<ShelfAppearance> = .constant(.system)) {
        _appearance = appearance
    }

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 168, ideal: 202, max: 240)
        } detail: {
            GeometryReader { geometry in
                let compact = geometry.size.height < 600
                VStack(alignment: .leading, spacing: compact ? 8 : 13) {
                    ShelfPageHeader(page: m.page, subtitle: subtitle, compact: compact)
                    pageContent
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .disabled(m.page != .installers && m.busy != nil)
                        .transition(.opacity)
                    if !m.warnings.isEmpty && m.page != .installers {
                        Button("查看 \(m.warnings.count) 条扫描提示", systemImage: "exclamationmark.triangle") {
                            warnings = true
                        }.buttonStyle(ShelfButtonStyle(.quiet, compact: true))
                    }
                }
                .padding(.horizontal, compact ? 14 : ShelfMetrics.margin)
                .padding(.vertical, compact ? 9 : 14)
                .background { ShelfBackdrop() }
                .animation(reduceMotion ? nil : ShelfMotion.effects, value: m.page)
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button("搜索", systemImage: "magnifyingglass") {
                    if m.page == .installers { installers.focusSearch() } else { m.focusLibrarySearch() }
                }
                .help(m.page == .installers ? "搜索安装包（⌘F）" : "搜索插件库（⌘F）")
                Button("刷新", systemImage: "arrow.clockwise") {
                    if m.page == .installers { installers.refresh() } else { m.refresh() }
                }
                .help(m.page == .installers ? "刷新下载文件夹（⌘R）" : "刷新插件库（⌘R）")
                .disabled(m.page == .installers ? installers.busy != nil : m.busy != nil)
            }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    ShelfAppearancePicker(selection: $appearance)
                } label: {
                    Label("外观", systemImage: appearance.symbol)
                }
                .labelStyle(.iconOnly)
                .help("外观 · " + appearance.title)
                .accessibilityLabel("外观")
                .accessibilityValue(appearance.title)
            }
        }
        .shelfType(.body)
        .tint(colors.primary)
        .onChange(of: m.page) { _, page in if page == .receipts { m.loadReceipts() } }
        .sheet(item: $m.plan) { plan in DeactivationSheet(plan: plan, finder: finder).environmentObject(m) }
        .sheet(item: $m.organizePlan) { plan in OrganizationSheet(plan: plan).environmentObject(m) }
        .sheet(isPresented: $rules) { RulesView().environmentObject(m) }
        .sheet(isPresented: $warnings) { TextReport(title: "扫描提示", lines: m.warnings) }
        .alert("操作提示", isPresented: Binding(get: { m.message != nil }, set: { if !$0 { m.message = nil } })) {
            Button("好") { m.message = nil }
        } message: { Text(m.message ?? "") }
    }

    @ViewBuilder private var pageContent: some View {
        switch m.page {
        case .library: LibraryView()
        case .receipts: ReceiptView()
        case .installers: InstallerWorkspace(model: installers)
        case .vault: HistoryView(finder: finder)
        case .snapshots: SnapshotView()
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 9) {
                ShelfMark()
                Text("PluginShelf")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(colors.ink).lineLimit(1).minimumScaleFactor(0.78)
            }
            .padding(.horizontal, 15)
            .padding(.top, 16)
            .padding(.bottom, 6)

            List(selection: $m.page) {
                Section("资源库") {
                    ForEach([Page.library, .receipts, .installers], id: \.self) { destination($0) }
                }
                Section("维护") {
                    ForEach([Page.vault, .snapshots], id: \.self) { destination($0) }
                }
            }
            .listStyle(.sidebar)

            if let busy = m.page == .installers ? installers.busy : m.busy {
                HStack(alignment: .top, spacing: 7) {
                    ProgressView().controlSize(.small)
                    Text(busy).shelfType(.supporting).foregroundStyle(colors.muted)
                }
                .padding(.horizontal, 16)
                .accessibilityElement(children: .combine)
                if busy.hasPrefix("正在核对或移动") {
                    Button("停止后续项目") { m.cancelWork() }
                        .buttonStyle(ShelfButtonStyle(.tonal, compact: true)).padding(.horizontal, 10)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Button("保护与忽略规则", systemImage: "lock.shield") { rules = true }
                    .buttonStyle(ShelfButtonStyle(.quiet, compact: true))
                Toggle("Finder 协助移动", isOn: $finder)
                    .toggleStyle(.checkbox).controlSize(.small)
                    .shelfType(.label).foregroundStyle(colors.muted)
                    .padding(.horizontal, 11)
                    .help("普通移动被拒时，让 Finder 请求系统授权。仅在此次打开期间生效。")
            }
            .padding(.horizontal, 9)
            .padding(.bottom, 14)
        }
    }

    private func destination(_ page: Page) -> some View {
        Label {
            Text(page.rawValue)
        } icon: {
            Image(systemName: page.symbol).foregroundStyle(colors.primary)
        }
            .font(.system(size: 14, weight: m.page == page ? .semibold : .regular))
            .padding(.vertical, 5)
            .tag(page)
    }

    private var subtitle: String {
        switch m.page {
        case .library:
            if !m.inventoryReady { return "正在读取插件目录" }
            return "\(m.inventory.plugins.count) 个插件文件 · \(Set(m.inventory.plugins.map(\.format)).count) 种格式"
        case .receipts: return "按安装包检查插件、独立程序与关联文件"
        case .installers: return "整理「下载」中的安装文件，按批次归档或恢复"
        case .vault: return "恢复停用项、撤销目录整理或处理暂存文件"
        case .snapshots: return "查看安装前后新增、移除和变更的插件"
        }
    }
}
