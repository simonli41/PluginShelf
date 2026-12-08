import AppKit
import SwiftUI

struct ShelfRowSelection: ViewModifier {
    @Environment(\.shelfColors) private var colors
    let selected: Bool

    func body(content: Content) -> some View {
        content
            .foregroundStyle(colors.rowInk(selected: selected))
            .shelfCheckBackground(selected, colors: colors)
    }
}

private struct RowSelectionAnchor: NSViewRepresentable {
    let fill: CGColor?
    let reduceMotion: Bool

    func makeNSView(context: Context) -> Anchor { Anchor() }

    func updateNSView(_ view: Anchor, context: Context) {
        view.apply(fill, reduceMotion: reduceMotion)
    }

    static func dismantleNSView(_ view: Anchor, coordinator: ()) {
        view.detach()
    }

    final class Anchor: NSView {
        private static let pendingStyleUpdates = NSHashTable<NSTableView>(options: [.weakMemory, .objectPointerPersonality])

        private var fill: CGColor?
        private weak var row: NSTableRowView?
        private var highlight = ShelfRowHighlight()

        func apply(_ fill: CGColor?, reduceMotion: Bool) {
            let changed = self.fill != fill
            let newlySelected = self.fill == nil && fill != nil && row != nil
            self.fill = fill
            if reduceMotion { highlight.settle() }
            if changed || fill != nil || row == nil { attach(animate: newlySelected && !reduceMotion) }
        }

        override func viewWillMove(toSuperview newSuperview: NSView?) {
            detach()
            super.viewWillMove(toSuperview: newSuperview)
        }

        override func viewDidMoveToSuperview() {
            super.viewDidMoveToSuperview()
            attach()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil { detach() }
            else { attach() }
        }

        override func layout() {
            super.layout()
            if row == nil || fill != nil { attach() }
        }

        func detach() {
            highlight.remove()
            row = nil
        }

        private func attach(animate: Bool = false) {
            var ancestor = superview
            while let view = ancestor, !(view is NSTableRowView) { ancestor = view.superview }
            guard window != nil, let containingRow = ancestor as? NSTableRowView else {
                detach()
                return
            }
            let sameRow = row === containingRow
            if !sameRow {
                detach()
                guard let table = containingRow.enclosingScrollView?.documentView as? NSTableView else { return }
                Self.scheduleHighlightStyle(for: table)
                row = containingRow
            }
            if let fill {
                highlight.show(in: containingRow, fill: fill, inset: 8, animate: animate && sameRow)
            } else {
                highlight.remove()
            }
        }

        private static func scheduleHighlightStyle(for table: NSTableView) {
            guard table.selectionHighlightStyle != .none, !pendingStyleUpdates.contains(table) else { return }
            pendingStyleUpdates.add(table)
            // AppKit can attach a row while its table delegate is still creating cells.
            DispatchQueue.main.async { [weak table] in
                guard let table else { return }
                pendingStyleUpdates.remove(table)
                if table.selectionHighlightStyle != .none { table.selectionHighlightStyle = .none }
            }
        }
    }
}

/// A row owns its own background layer, so the compositor can fade selection
/// independently of row layout and the table can reuse rows immediately.
@MainActor
struct ShelfRowHighlight {
    static let animationKey = "selectionOpacity"
    private var layer: CALayer?

    mutating func show(in row: NSTableRowView, fill: CGColor, inset: CGFloat, animate: Bool) {
        let frame = row.bounds.insetBy(dx: inset, dy: 1)
        guard !frame.isEmpty else { remove(); return }
        if let layer, layer.superlayer === row.layer,
           layer.frame == frame, layer.backgroundColor == fill { return }

        let needsAttachment = layer == nil || row.layer == nil || layer?.superlayer !== row.layer
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let backdrop = layer ?? CALayer()
        if needsAttachment {
            if row.layer == nil { row.wantsLayer = true }
            row.layer?.insertSublayer(backdrop, at: 0)
            backdrop.cornerRadius = 7
            backdrop.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
            layer = backdrop
        }
        if backdrop.frame != frame { backdrop.frame = frame }
        if backdrop.backgroundColor != fill { backdrop.backgroundColor = fill }
        if needsAttachment && animate {
            let fade = CABasicAnimation(keyPath: #keyPath(CALayer.opacity))
            fade.fromValue = 0.58
            fade.toValue = 1.0
            fade.duration = ShelfMotion.rowDuration
            fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            backdrop.add(fade, forKey: Self.animationKey)
        }
    }

    func settle() {
        layer?.removeAnimation(forKey: Self.animationKey)
    }

    mutating func remove() {
        settle()
        layer?.removeFromSuperlayer()
        layer = nil
    }
}

extension View {
    func shelfCheckBackground(_ checked: Bool, colors: ShelfColors) -> some View {
        modifier(ShelfSelectionBackground(fill: checked ? colors.rowSelection : nil))
    }
}

private struct ShelfSelectionBackground: ViewModifier {
    @Environment(\.shelfReduceMotion) private var reduceMotion
    let fill: Color?

    func body(content: Content) -> some View {
        content.background {
            RowSelectionAnchor(fill: fill.map { NSColor($0).cgColor }, reduceMotion: reduceMotion)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}
