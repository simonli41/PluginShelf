import AppKit
import RackCore
import SwiftUI

struct ClassificationSheet: View {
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

struct FamilySheet: View {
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
                    .buttonStyle(ShelfKeyStyle(prominent: true)).disabled(plan.moves.isEmpty)
            }
        }.padding(20).frame(width: 760, height: 470)
    }
}
