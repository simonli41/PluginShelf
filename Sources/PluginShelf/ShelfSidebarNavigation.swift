import SwiftUI

struct ShelfSidebarNavigation: View {
    @Environment(\.shelfColors) private var colors
    @Environment(\.shelfReduceMotion) private var reduceMotion
    @FocusState private var focused: Page?
    let selected: Page
    let navigate: (Page) -> Void

    private static let library = [Page.library, .receipts, .installers]
    private static let maintenance = [Page.vault, .snapshots]
    private static let order = library + maintenance

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                group("资源库", Self.library)
                group("维护", Self.maintenance)
            }
            .backgroundPreferenceValue(ShelfSelectionBounds.self) { anchor in
                GeometryReader { geometry in
                    if let anchor {
                        let bounds = geometry[anchor]
                        RoundedRectangle(cornerRadius: 8)
                            .fill(colors.sidebarSelection)
                            .frame(width: bounds.width, height: bounds.height)
                            .position(x: bounds.midX, y: bounds.midY)
                            .animation(reduceMotion ? nil : ShelfMotion.selection, value: selected)
                    }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .padding(.horizontal, 8)
            .padding(.top, 2)
        }
        .accessibilityLabel("侧栏导航")
        .focusEffectDisabled()
    }

    private func group(_ title: String, _ destinations: [Page]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .shelfType(.label)
                .foregroundStyle(colors.muted.opacity(0.78))
                .padding(.horizontal, 7)
                .accessibilityAddTraits(.isHeader)
            ForEach(destinations, id: \.self) { page in
                destination(page)
            }
        }
    }

    private func destination(_ page: Page) -> some View {
        let isCurrent = selected == page
        return Button {
            focused = page
            navigate(page)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: page.symbol)
                    .frame(width: 18)
                    .accessibilityHidden(true)
                Text(page.rawValue)
            }
            .shelfType(.control, weight: .medium)
            .foregroundStyle(isCurrent ? colors.onSidebarSelection : colors.muted)
            .animation(reduceMotion ? nil : ShelfMotion.effects, value: isCurrent)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 35, alignment: .leading)
            .overlay(alignment: .leading) {
                if focused == page && !isCurrent {
                    Capsule().fill(colors.primary)
                        .frame(width: 2, height: 13)
                        .padding(.leading, 4)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .anchorPreference(key: ShelfSelectionBounds.self, value: .bounds) { isCurrent ? $0 : nil }
        .focusable(interactions: .edit)
        .focused($focused, equals: page)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .onKeyPress(keys: [.upArrow, .downArrow]) { press in
            let offset = press.key == .upArrow ? -1 : 1
            guard let index = Self.order.firstIndex(of: page), Self.order.indices.contains(index + offset) else {
                return .handled
            }
            let next = Self.order[index + offset]
            focused = next
            navigate(next)
            return .handled
        }
    }
}
