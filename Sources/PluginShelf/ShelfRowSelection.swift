import AppKit
import SwiftUI

struct ShelfRowSelection: ViewModifier {
    @Environment(\.shelfColors) private var colors
    let selected: Bool

    func body(content: Content) -> some View {
        content
            .foregroundStyle(colors.rowInk(selected: selected))
            .background {
                RowSelectionAnchor(fill: selected ? NSColor(colors.rowSelection).cgColor : nil)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
    }
}

private struct RowSelectionAnchor: NSViewRepresentable {
    let fill: CGColor?

    func makeNSView(context: Context) -> Anchor { Anchor() }

    func updateNSView(_ view: Anchor, context: Context) {
        view.apply(fill)
    }

    static func dismantleNSView(_ view: Anchor, coordinator: ()) {
        view.detach()
    }

    final class Anchor: NSView {
        private var fill: CGColor?
        private weak var row: NSTableRowView?
        private var highlight: CALayer?

        func apply(_ fill: CGColor?) {
            let changed = self.fill != fill
            self.fill = fill
            if changed || fill != nil || row == nil { attach() }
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
            highlight?.removeFromSuperlayer()
            highlight = nil
            row = nil
        }

        private func attach() {
            var ancestor = superview
            while let view = ancestor, !(view is NSTableRowView) { ancestor = view.superview }
            guard window != nil, let containingRow = ancestor as? NSTableRowView else {
                detach()
                return
            }
            if row !== containingRow {
                detach()
                guard let table = containingRow.enclosingScrollView?.documentView as? NSTableView else { return }
                if table.selectionHighlightStyle != .none { table.selectionHighlightStyle = .none }
                row = containingRow
            }
            let frame = containingRow.bounds.insetBy(dx: 8, dy: 1)
            guard let fill, !frame.isEmpty else { removeHighlight(); return }
            if let highlight, highlight.superlayer === containingRow.layer,
               highlight.frame == frame, highlight.backgroundColor == fill { return }

            CATransaction.begin()
            CATransaction.setDisableActions(true)
            defer { CATransaction.commit() }
            let backdrop = highlight ?? CALayer()
            if backdrop.superlayer !== containingRow.layer || containingRow.layer == nil {
                containingRow.wantsLayer = true
                containingRow.layer?.insertSublayer(backdrop, at: 0)
                backdrop.cornerRadius = 7
                backdrop.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
                highlight = backdrop
            }
            if backdrop.frame != frame { backdrop.frame = frame }
            if backdrop.backgroundColor != fill { backdrop.backgroundColor = fill }
        }

        private func removeHighlight() {
            highlight?.removeFromSuperlayer()
            highlight = nil
        }
    }
}

extension View {
    /// Checkable rows already have their own selection control.
    func shelfCheckBackground(_ checked: Bool, colors: ShelfColors) -> some View {
        listRowBackground(
            RoundedRectangle(cornerRadius: 7)
                .fill(checked ? colors.rowSelection : .clear)
                .padding(.horizontal, 8).padding(.vertical, 1)
        )
    }
}
