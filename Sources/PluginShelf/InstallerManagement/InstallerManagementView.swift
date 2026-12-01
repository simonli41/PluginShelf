import AppKit
import InstallerShelfWorkflow
import SwiftUI

struct InstallerManagementView: View {
    @EnvironmentObject private var model: ShelfModel

    var body: some View {
        VStack(alignment: .leading, spacing: ShelfMetrics.gap) {
            HStack {
                ShelfChoices(selection: $model.page, label: "安装包页面",
                             choices: ShelfPage.allCases.map { ($0.rawValue, $0) })
                Spacer(minLength: 8)
                Button("一键识别插件安装包", systemImage: "waveform") {
                    model.startPluginRecognition()
                }
                .buttonStyle(ShelfButtonStyle(.filled))
                .disabled(model.busy != nil)
                .help("检查下载与归档中的所有安装包，包含磁盘映像")
            }
            if let message = model.loadError {
                VStack(spacing: 0) {
                    ShelfEmptyState(title: "无法读取下载文件夹", symbol: "folder.badge.questionmark", description: message)
                        .frame(maxHeight: 155)
                    Button("重新扫描", systemImage: "arrow.clockwise") { model.refresh() }
                        .buttonStyle(ShelfButtonStyle(.filled))
                        .disabled(model.busy != nil)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .modifier(ShelfCard())
            } else if model.page == .history {
                InstallerHistoryView()
            } else {
                InstallerFilesView(page: model.page)
                    .id(model.page)
            }
        }
        .task { model.start() }
        .sheet(item: $model.recognitionReport, onDismiss: model.stopPluginRecognition) { report in
            PluginRecognitionSheet(report: report)
                .environmentObject(model)
        }
        .sheet(item: $model.presentedIssues) { notice in
            InstallerIssueSheet(notice: notice)
        }
    }
}

struct InstallerFolderButtons: View {
    @EnvironmentObject private var model: ShelfModel

    var body: some View {
        Group {
            Button("打开下载", systemImage: "folder") { NSWorkspace.shared.open(model.locations.downloads) }
                .help("在 Finder 中打开下载文件夹")
            Button("打开归档", systemImage: "archivebox") { NSWorkspace.shared.open(model.locations.archive) }
                .help(model.archiveExists ? "在 Finder 中打开安装包归档" : "首次归档时创建文件夹")
                .disabled(!model.archiveExists)
        }
        .buttonStyle(ShelfButtonStyle(.quiet, compact: true))
    }
}
