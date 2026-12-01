import AppKit
import InstallerShelfCore
import InstallerShelfWorkflow
import SwiftUI

public struct InstallerShelfScene: Scene {
    public init() {}

    @StateObject private var model = ShelfModel()
    @AppStorage(ShelfAppearance.storageKey) private var appearance: ShelfAppearance = .system

    public var body: some Scene {
        Window("InstallerShelf", id: "main") {
            InstallerShelfWorkspace()
                .environmentObject(model)
                .environment(\.locale, Locale(identifier: "zh_CN"))
                .frame(minWidth: 900, minHeight: 570)
                .preferredColorScheme(appearance.colorScheme)
                .onChange(of: appearance, initial: true) { _, value in value.apply() }
        }
        .defaultSize(width: 1280, height: 760)
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(after: .sidebar) {
                Menu("外观") { ShelfAppearancePicker(selection: $appearance) }
            }
            CommandMenu("整理") {
                InstallerShelfActions(model: model)
            }
        }
    }
}

public struct InstallerShelfActions: View {
    @ObservedObject private var model: ShelfModel
    public init(model: ShelfModel) { self.model = model }

    public var body: some View {
        Button("搜索安装包") { model.focusSearch() }.keyboardShortcut("f")
        Button("刷新下载文件夹") { model.refresh() }.keyboardShortcut("r")
            .disabled(model.busy != nil)
        Button("归档已勾选项目") { model.archiveChecked() }.keyboardShortcut("a", modifiers: [.command, .shift])
            .disabled(!model.canArchive || model.checkedItems.isEmpty)
    }
}

public struct InstallerShelfWorkspace: View {
    public init() {}

    @EnvironmentObject private var model: ShelfModel
    @Environment(\.shelfColors) private var colors
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(ShelfAppearance.storageKey) private var appearance: ShelfAppearance = .system

    public var body: some View {
        NavigationSplitView {
            sidebar.navigationSplitViewColumnWidth(min: 176, ideal: 202, max: 228)
        } detail: {
            VStack(alignment: .leading, spacing: ShelfMetrics.gap) {
                ShelfHeading(title: model.page.rawValue, subtitle: subtitle)
                Group {
                    if let error = model.loadError {
                        scanError(error)
                    } else if model.page == .history {
                        HistoryView()
                    } else {
                        FileLibrary(page: model.page)
                            .id(model.page)
                    }
                }
                .frame(maxHeight: .infinity)
                .transition(.opacity)
            }
            .padding(.horizontal, ShelfMetrics.margin)
            .padding(.vertical, 16)
            .background(colors.surface)
            .animation(reduceMotion ? nil : ShelfMotion.effects, value: model.page)
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button("搜索", systemImage: "magnifyingglass") { model.focusSearch() }
                    .help("搜索安装包（⌘F）")
                Button("刷新", systemImage: "arrow.clockwise") { model.refresh() }
                    .help("刷新下载文件夹（⌘R）")
                    .disabled(model.busy != nil)
                Menu {
                    ShelfAppearancePicker(selection: $appearance)
                } label: {
                    Label("外观", systemImage: appearance.symbol).labelStyle(.iconOnly)
                }
                .help("外观 · " + appearance.title)
                .accessibilityLabel("外观").accessibilityValue(appearance.title)
            }
        }
        .shelfType(.body)
        .tint(colors.primary)
        .environment(\.locale, Locale(identifier: "zh_CN"))
        .task { model.start() }
        .sheet(item: $model.presentedIssues) { notice in
            IssueSheet(notice: notice)
        }
    }

    private var subtitle: String {
        switch model.page {
        case .inbox: return "将勾选的安装包移到「下载」里的「安装包归档」。"
        case .archive: return "下载 / " + ShelfLocations.archiveName
        case .history: return "按批次查看归档记录，或恢复到下载文件夹。"
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                InstallerMark()
                Text("InstallerShelf")
                    .shelfType(.prominentTitle)
                    .foregroundStyle(colors.ink)
                    .lineLimit(1).minimumScaleFactor(0.74)
            }
            .padding(.horizontal, 16)
            .padding(.top, 18)

            if #available(macOS 26, *) {
                destinations
            } else {
                destinations.scrollContentBackground(.hidden)
            }

            if let busy = model.busy {
                HStack(spacing: 7) {
                    ProgressView().controlSize(.small)
                    Text(busy).shelfType(.supporting).foregroundStyle(colors.muted)
                }
                .padding(.horizontal, 16)
                .accessibilityElement(children: .combine)
            }

            VStack(alignment: .leading, spacing: 4) {
                Button("打开下载", systemImage: "folder") {
                    NSWorkspace.shared.open(model.locations.downloads)
                }
                .help("在 Finder 中打开下载文件夹")
                Button("打开归档", systemImage: "archivebox") {
                    NSWorkspace.shared.open(model.locations.archive)
                }
                .disabled(!model.archiveExists)
                .help(model.archiveExists ? "在 Finder 中打开安装包归档" : "首次归档时创建文件夹")
            }
            .buttonStyle(ShelfButtonStyle(.quiet, compact: true))
            .padding(.horizontal, 9)
            .padding(.bottom, 14)
        }
        .background {
            if #unavailable(macOS 26) { colors.container }
        }
    }

    private var destinations: some View {
        List(ShelfPage.allCases, selection: $model.page) { page in
            Label(page.rawValue, systemImage: page.symbol)
                .shelfType(.control, weight: .medium)
                .padding(.vertical, 6)
                .modifier(ShelfRowSelection(selected: model.page == page, sidebar: true))
                .tag(page)
        }
        .listStyle(.sidebar)
    }

    private func scanError(_ message: String) -> some View {
        VStack(spacing: 0) {
            ShelfEmptyState(title: "无法读取下载文件夹", symbol: "folder.badge.questionmark", description: message)
                .frame(maxHeight: 155)
            Button("重新扫描", systemImage: "arrow.clockwise") { model.refresh() }
                .buttonStyle(ShelfButtonStyle(.filled))
                .disabled(model.busy != nil)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .modifier(ShelfCard())
    }
}

struct ShelfFeedback: View {
    @EnvironmentObject private var model: ShelfModel
    @Environment(\.shelfColors) private var colors

    var body: some View {
        if let notice = model.notice {
            HStack(spacing: 8) {
                Label(notice.title, systemImage: notice.issues.isEmpty ? "checkmark.circle" : "exclamationmark.circle")
                    .shelfType(.label)
                    .foregroundStyle(notice.issues.isEmpty ? colors.onSecondaryContainer : colors.onRoseContainer)
                if let batchID = notice.batchID {
                    Button("撤销本次", systemImage: "arrow.uturn.backward") { model.restore(batchID: batchID) }
                        .buttonStyle(ShelfButtonStyle(.quiet, compact: true))
                        .disabled(model.busy != nil)
                }
                if !notice.issues.isEmpty {
                    Button("查看详情") { model.presentedIssues = notice }
                        .buttonStyle(ShelfButtonStyle(.quiet, compact: true))
                }
                Spacer(minLength: 0)
                Button("关闭提示", systemImage: "xmark") { model.dismissNotice() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(ShelfButtonStyle(.quiet, compact: true, iconOnly: true))
            }
            .padding(.leading, 12).padding(.trailing, 4)
            .background(notice.issues.isEmpty ? colors.secondaryContainer : colors.roseContainer,
                        in: RoundedRectangle(cornerRadius: ShelfMetrics.insetRadius))
        }
    }
}

private struct IssueSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.shelfColors) private var colors
    let notice: ShelfNotice

    var body: some View {
        ShelfSheet(title: notice.title) {
            ScrollView {
                VStack(alignment: .leading, spacing: 11) {
                    ForEach(notice.issues) { issue in
                        VStack(alignment: .leading, spacing: 3) {
                            if !issue.item.isEmpty { Text(issue.item).shelfType(.control) }
                            Text(issue.message).shelfType(.body).foregroundStyle(colors.muted)
                        }
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .modifier(ShelfCard(radius: ShelfMetrics.insetRadius))
                    }
                }
            }
            .frame(maxHeight: min(320, CGFloat(100 * notice.issues.count)))
            HStack {
                Spacer()
                Button("完成") { dismiss() }.buttonStyle(ShelfButtonStyle(.filled))
                    .keyboardShortcut(.defaultAction)
            }
        }
        .frame(width: 498)
    }
}
