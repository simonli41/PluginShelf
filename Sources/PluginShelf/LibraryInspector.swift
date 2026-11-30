import RackCore
import SwiftUI

struct LibraryInspector: View {
    @EnvironmentObject private var m: Model
    @Environment(\.colorScheme) private var scheme
    let selected: [CatalogItem]
    let familyCount: Int
    let edits: (CatalogItem) -> Void
    let family: (CatalogItem) -> Void
    let group: (Set<String>) -> Void
    let copy: (Set<String>) -> Void

    private var palette: ShelfPalette { ShelfPalette(scheme) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Label("插件详情", systemImage: "sidebar.trailing")
                    .font(.system(size: 12, weight: .semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                if selected.count == 1, let item = selected.first {
                    Button {
                        m.toggleFavorites([item.id])
                    } label: {
                        Image(systemName: item.favorite ? "star.fill" : "star").foregroundStyle(palette.accent)
                    }.buttonStyle(.plain).accessibilityLabel(item.favorite ? "取消收藏" : "加入收藏")
                }
            }.foregroundStyle(palette.muted).padding(.horizontal, 12).frame(height: 34)
            Divider()
            if selected.isEmpty {
                ContentUnavailableView("选择插件查看详情", systemImage: "slider.horizontal.3")
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 13) {
                        if selected.count == 1, let item = selected.first { individual(item) }
                        else { multiple }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(12)
                }.scrollIndicators(.automatic)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(palette.panel, in: .rect(cornerRadius: 8))
        .clipShape(.rect(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(palette.bezel).allowsHitTesting(false) }
    }

    @ViewBuilder private func individual(_ item: CatalogItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: palette.kindSymbol(item.kind))
                .font(.system(size: 18, weight: .medium)).foregroundStyle(palette.kind(item.kind))
                .frame(width: 37, height: 37)
                .background(palette.kind(item.kind).opacity(0.12), in: .rect(cornerRadius: 7))
                .accessibilityHidden(true)
            Text(item.plugin.name).font(.system(size: 20, weight: .semibold)).tracking(-0.35)
                .fixedSize(horizontal: false, vertical: true)
            Text(item.vendor).font(.system(size: 12)).foregroundStyle(palette.muted).textSelection(.enabled)
            HStack(spacing: 7) {
                ShelfFormatBadge(format: item.plugin.format)
                Text(item.kind.rawValue).font(.system(size: 11, weight: .semibold)).foregroundStyle(palette.kind(item.kind))
                if m.locked(item.id) {
                    Label("受保护", systemImage: "lock.fill").font(.system(size: 10)).foregroundStyle(palette.accent)
                }
            }
        }
        VStack(alignment: .leading, spacing: 8) {
            detail("版本", item.plugin.version)
            detail("位置", item.plugin.scope)
            detail("日期", item.date?.formatted(date: .numeric, time: .omitted) ?? "—")
            detail("日期来源", item.dateSource)
            if let variant = item.variant { detail("变体", variant) }
            if familyCount > 1 {
                Button("查看系列（\(familyCount)）", systemImage: "square.stack") { family(item) }
                    .buttonStyle(.plain).font(.system(size: 11, weight: .semibold)).foregroundStyle(palette.accent)
            }
        }.padding(9).frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.inset, in: .rect(cornerRadius: 6))
        VStack(alignment: .leading, spacing: 6) {
            if !item.plugin.bundleID.isEmpty {
                Text(item.plugin.bundleID).font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(palette.muted).textSelection(.enabled)
            }
            Text(displayPath(item.id)).font(.system(size: 10, design: .monospaced))
                .foregroundStyle(palette.muted).textSelection(.enabled)
                .lineLimit(3).truncationMode(.middle).help(item.id)
            HStack {
                Button("Finder", systemImage: "folder") { m.reveal([item.id]) }
                Button("复制路径", systemImage: "document.on.document") { copy([item.id]) }
            }.controlSize(.small)
        }
        Button("编辑分类…", systemImage: "tag") { edits(item) }.controlSize(.small)
    }

    private var multiple: some View {
        let ids = Set(selected.map(\.id))
        let protected = selected.filter { m.locked($0.id) }.count
        return VStack(alignment: .leading, spacing: 12) {
            Text("已选 \(selected.count) 个插件").font(.system(size: 19, weight: .semibold))
            if protected > 0 {
                Label("\(protected) 个受保护", systemImage: "lock.fill")
                    .font(.caption).foregroundStyle(palette.accent)
            }
            Button("在 Finder 中显示", systemImage: "folder") { m.reveal(Array(ids)) }
            Button("复制路径", systemImage: "document.on.document") { copy(ids) }
            Button(ids.isSubset(of: m.favorites) ? "取消收藏" : "批量收藏", systemImage: "star") { m.toggleFavorites(ids) }
            Button("归到同一产品系列…", systemImage: "square.stack") { group(ids) }
        }.controlSize(.small)
    }

    private func displayPath(_ path: String) -> String {
        let userLibrary = m.layout.libraries[0].path
        if path.hasPrefix(userLibrary + "/") { return "~/Library" + path.dropFirst(userLibrary.count) }
        return path
    }

    private func detail(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(palette.muted)
            Spacer(minLength: 6)
            Text(value).fontWeight(.medium).multilineTextAlignment(.trailing).textSelection(.enabled)
        }.font(.system(size: 11))
    }
}
