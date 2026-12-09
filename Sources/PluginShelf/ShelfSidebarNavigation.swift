import AppKit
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
            .backgroundPreferenceValue(SidebarRowBounds.self) { rows in
                GeometryReader { geometry in
                    SidebarHighlight(page: selected, bounds: rows[selected].map { geometry[$0] },
                                     canvasSize: geometry.size, color: NSColor(colors.sidebarSelection).cgColor,
                                     reduceMotion: reduceMotion)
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
        .anchorPreference(key: SidebarRowBounds.self, value: .bounds) { [page: $0] }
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

private struct SidebarRowBounds: PreferenceKey {
    static var defaultValue: [Page: Anchor<CGRect>] { [:] }

    static func reduce(value: inout [Page: Anchor<CGRect>], nextValue: () -> [Page: Anchor<CGRect>]) {
        value.merge(nextValue(), uniquingKeysWith: { _, bounds in bounds })
    }
}

private struct SidebarHighlight: NSViewRepresentable {
    let page: Page
    let bounds: CGRect?
    let canvasSize: CGSize
    let color: CGColor
    let reduceMotion: Bool

    func makeNSView(context: Context) -> SidebarHighlightView {
        SidebarHighlightView(frame: .zero)
    }

    func updateNSView(_ view: SidebarHighlightView, context: Context) {
        view.place(at: bounds, on: page, in: canvasSize, fill: color, reduceMotion: reduceMotion)
    }
}

final class SidebarHighlightView: NSView {
    static let animationKey = "sidebarSelectionPosition"
    let selectionLayer = CALayer()
    private var destination: Page?
    private var canvasSize = CGSize.zero

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        selectionLayer.cornerRadius = 8
        selectionLayer.isHidden = true
        layer?.addSublayer(selectionLayer)
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { selectionLayer.removeAnimation(forKey: Self.animationKey) }
    }

    func place(at bounds: CGRect?, on page: Page, in size: CGSize, fill: CGColor, reduceMotion: Bool) {
        if reduceMotion || canvasSize != size { selectionLayer.removeAnimation(forKey: Self.animationKey) }
        guard let bounds, !bounds.isEmpty, let layer else {
            selectionLayer.isHidden = true
            destination = nil
            selectionLayer.removeAnimation(forKey: Self.animationKey)
            return
        }
        // SwiftUI anchors use a top-left origin. The backing layer can use either orientation.
        let target = CGPoint(x: bounds.midX, y: layer.isGeometryFlipped ? bounds.midY : size.height - bounds.midY)
        let move = selectionLayer.position != target
        let resize = selectionLayer.bounds.size != bounds.size
        let recolor = selectionLayer.backgroundColor != fill
        let animate = move && destination != nil && destination != page && canvasSize == size
            && window != nil && !reduceMotion
        let start = animate ? selectionLayer.presentation()?.position ?? selectionLayer.position : target
        destination = page
        canvasSize = size
        guard move || resize || recolor || selectionLayer.isHidden else { return }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        selectionLayer.isHidden = false
        if resize {
            selectionLayer.bounds = CGRect(origin: .zero, size: bounds.size)
        }
        if recolor { selectionLayer.backgroundColor = fill }
        guard move else { return }
        selectionLayer.removeAnimation(forKey: Self.animationKey)
        selectionLayer.position = target
        if animate && start != target {
            let slide = CABasicAnimation(keyPath: #keyPath(CALayer.position))
            slide.fromValue = NSValue(point: start)
            slide.toValue = NSValue(point: target)
            slide.duration = 0.19
            slide.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 0.66, 0.31, 1)
            selectionLayer.add(slide, forKey: Self.animationKey)
        }
    }
}
