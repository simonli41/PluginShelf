import InstallerShelfCore
import InstallerShelfWorkflow
import SwiftUI

struct InstallerStorageWarning: View {
    @EnvironmentObject private var model: ShelfModel
    private let title: String
    private let message: String

    init?(_ snapshot: ShelfSnapshot?) {
        guard let snapshot else { return nil }
        if let warning = snapshot.journalWarning {
            title = "整理记录无法读取"
            message = warning
        } else if case let .unavailable(reason) = snapshot.availability {
            title = "归档文件夹不可用"
            message = reason
        } else if snapshot.isArchiveMissing {
            title = "找不到归档文件夹"
            message = "若已移走「\(ShelfLocations.archiveName)」，将它移回管理目录后刷新。"
        } else {
            return nil
        }
    }

    var body: some View {
        Button(title, systemImage: "exclamationmark.triangle") { model.showIssues(title, message: message) }
            .buttonStyle(ShelfButtonStyle(.quiet, compact: true))
    }
}

struct InstallerFeedback: View {
    @EnvironmentObject private var model: ShelfModel
    @Environment(\.shelfColors) private var colors

    var body: some View {
        if let notice = model.notice {
            HStack(spacing: 8) {
                let summary = notice.issues.isEmpty ? notice.title : "\(notice.title) · \(notice.issues.count) 项需处理"
                Label(summary, systemImage: notice.issues.isEmpty ? "checkmark.circle" : "exclamationmark.circle")
                    .shelfType(.label)
                    .foregroundStyle(notice.issues.isEmpty ? colors.onSecondaryContainer : colors.onRoseContainer)
                if let batchID = notice.batchID {
                    let hasRestorableItems = model.snapshot?.archived.contains { $0.origin?.batchID == batchID } == true
                    Button("撤销本次", systemImage: "arrow.uturn.backward") { model.restore(batchID: batchID) }
                        .buttonStyle(ShelfButtonStyle(.quiet, compact: true))
                        .disabled(model.busy != nil || model.snapshot?.journalWarning != nil || !hasRestorableItems)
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

struct InstallerIssueSheet: View {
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
