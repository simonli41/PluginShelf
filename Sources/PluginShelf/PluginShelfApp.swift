import InstallerShelfUI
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
}

struct PluginShelfApp: App {
    @StateObject private var model = Model()
    @StateObject private var installers = ShelfModel()
    @AppStorage(ShelfAppearance.storageKey) private var appearance: ShelfAppearance = .system

    var body: some Scene {
        Window("PluginShelf", id: "main") {
            MainView(appearance: $appearance).environmentObject(model).environmentObject(installers)
                .frame(minWidth: 890, minHeight: 560)
                .preferredColorScheme(appearance.colorScheme)
                .onChange(of: appearance, initial: true) { _, value in value.apply() }
                .task { if !model.inventoryReady { model.start() } }
        }
        .defaultSize(width: 1280, height: 760)
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(after: .sidebar) {
                Menu("外观") { ShelfAppearancePicker(selection: $appearance) }
            }
            CommandMenu("插件") {
                if model.page == .installers {
                    InstallerShelfActions(model: installers)
                } else {
                    Button("搜索插件库") { model.focusLibrarySearch() }.keyboardShortcut("f")
                    Button("刷新插件库") { model.refresh() }.keyboardShortcut("r").disabled(model.busy != nil)
                }
                Button("安装本地插件…") { model.install() }.keyboardShortcut("o").disabled(model.busy != nil)
                Button("导出插件清单…") { model.export() }.keyboardShortcut("e", modifiers: [.command, .shift])
            }
        }
    }
}

struct MainView: View {
    @EnvironmentObject private var m: Model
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
        Group {
            if m.page == .installers {
                InstallerShelfWorkspace()
                    .toolbar {
                        ToolbarItem(placement: .navigation) {
                            Button("返回 PluginShelf", systemImage: "chevron.backward") { m.page = m.installerReturnPage }
                                .labelStyle(.titleAndIcon)
                                .keyboardShortcut("[", modifiers: .command)
                                .help("返回 PluginShelf（⌘[）")
                        }
                    }
            } else {
                pluginWorkspace
            }
        }
        .onChange(of: m.page) { _, page in if page == .receipts { m.loadReceipts() } }
        .sheet(item: $m.plan) { plan in DeactivationSheet(plan: plan, finder: finder).environmentObject(m) }
        .sheet(item: $m.organizePlan) { plan in OrganizationSheet(plan: plan).environmentObject(m) }
        .sheet(isPresented: $rules) { RulesView().environmentObject(m) }
        .sheet(isPresented: $warnings) { TextReport(title: "扫描提示", lines: m.warnings) }
        .alert("操作提示", isPresented: Binding(get: { m.message != nil }, set: { if !$0 { m.message = nil } })) {
            Button("好") { m.message = nil }
        } message: { Text(m.message ?? "") }
    }

    private var pluginWorkspace: some View {
        NavigationSplitView {
            Group {
                if #available(macOS 26, *) { sidebar }
                else { sidebar.background(colors.container) }
            }
            .navigationSplitViewColumnWidth(min: 164, ideal: 198, max: 246)
        } detail: {
            VStack(alignment: .leading, spacing: 16) {
                ShelfHeading(title: m.page.rawValue, subtitle: subtitle)
                Group {
                    switch m.page {
                    case .library: LibraryView()
                    case .receipts: ReceiptView()
                    case .vault: HistoryView(finder: finder)
                    case .snapshots: SnapshotView()
                    case .installers: EmptyView() // This route presents the complete InstallerShelf workspace.
                    }
                }
                .frame(maxHeight: .infinity)
                .disabled(m.busy != nil)
                .transition(.opacity)
                if !m.warnings.isEmpty {
                    Button("查看 \(m.warnings.count) 条扫描提示", systemImage: "exclamationmark.triangle") {
                        warnings = true
                    }.buttonStyle(ShelfButtonStyle(.quiet, compact: true))
                }
            }
            .padding(.horizontal, ShelfMetrics.margin)
            .padding(.top, 16)
            .padding(.bottom, 16)
            .background(colors.surface)
            .animation(reduceMotion ? nil : ShelfMotion.effects, value: m.page)
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button("搜索", systemImage: "magnifyingglass") { m.focusLibrarySearch() }
                    .help("搜索插件库（⌘F）")
                Button("刷新", systemImage: "arrow.clockwise") { m.refresh() }
                    .help("刷新插件库（⌘R）")
                    .disabled(m.busy != nil)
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
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                ShelfMark()
                Text("PluginShelf")
                    .shelfType(.prominentTitle)
                    .foregroundStyle(colors.ink).lineLimit(1).minimumScaleFactor(0.76)
            }
            .padding(.horizontal, 17)
            .padding(.top, 18)

            if #available(macOS 26, *) { destinations }
            else { destinations.scrollContentBackground(.hidden) }

            if let busy = m.busy {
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

    private var destinations: some View {
        List(selection: $m.page) {
            Section("资源库") {
                ForEach([Page.library, .receipts, .installers], id: \.self, content: destination)
            }
            Section("维护") {
                ForEach([Page.vault, .snapshots], id: \.self, content: destination)
            }
        }
        .listStyle(.sidebar)
    }

    private func destination(_ page: Page) -> some View {
        Label(page.rawValue, systemImage: page.symbol)
            .shelfType(.control, weight: .medium)
            .padding(.vertical, 6)
            .modifier(ShelfRowSelection(selected: m.page == page, sidebar: true))
            .tag(page)
    }

    private var subtitle: String {
        switch m.page {
        case .library:
            if !m.inventoryReady { return "正在读取插件目录" }
            return "\(m.inventory.plugins.count) 个插件文件 · \(Set(m.inventory.plugins.map(\.format)).count) 种格式"
        case .receipts: return "按安装包检查插件、独立程序与关联文件"
        case .vault: return "恢复停用项、撤销目录整理或处理暂存文件"
        case .snapshots: return "查看安装前后新增、移除和变更的插件"
        case .installers: return "整理下载文件夹中的安装包，按批归档或恢复"
        }
    }
}
