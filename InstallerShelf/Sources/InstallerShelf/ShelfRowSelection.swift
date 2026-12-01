import AppKit
import SwiftUI

struct ShelfRowSelection: ViewModifier {
    @Environment(\.shelfColors) private var colors
    let selected: Bool
    var sidebar = false

    func body(content: Content) -> some View {
        let ink = sidebar ? (selected ? colors.onSidebarSelection : colors.muted) : colors.rowInk(selected: selected)
        content
            .foregroundStyle(ink)
            .background {
                RowSelectionAnchor(fill: NSColor(sidebar ? colors.sidebarSelection : colors.rowSelection).cgColor)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
    }
}

private struct RowSelectionAnchor: NSViewRepresentable {
    let fill: CGColor

    func makeNSView(context: Context) -> Anchor { Anchor() }

    func updateNSView(_ view: Anchor, context: Context) {
        view.fill = fill
        view.attachToTable()
    }

    final class Anchor: NSView {
        var fill: CGColor?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            attachToTable()
        }

        override func viewDidMoveToSuperview() {
            super.viewDidMoveToSuperview()
            attachToTable()
        }

        func attachToTable() {
            guard window != nil, let fill else { return }
            // A cell anchor can only style the table that contains that cell.
            var ancestor = superview
            while let view = ancestor, !(view is NSTableRowView) { ancestor = view.superview }
            guard let row = ancestor as? NSTableRowView,
                  let table = row.enclosingScrollView?.documentView as? NSTableView else { return }

            TableSelectionDrawing.attach(to: table, fill: fill)
        }
    }
}

@MainActor
private final class TableSelectionDrawing: NSObject {
    private static var associationKey: UInt8 = 0
    private weak var table: NSTableView?
    private var fill: CGColor
    private var updatePending = false

    static func attach(to table: NSTableView, fill: CGColor) {
        let drawing: TableSelectionDrawing
        if let existing = objc_getAssociatedObject(table, &associationKey) as? TableSelectionDrawing {
            drawing = existing
            drawing.fill = fill
        } else {
            drawing = TableSelectionDrawing(table: table, fill: fill)
            objc_setAssociatedObject(table, &associationKey, drawing, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
        drawing.scheduleUpdate()
    }

    private init(table: NSTableView, fill: CGColor) {
        self.table = table
        self.fill = fill
        super.init()

        let notifications = NotificationCenter.default
        notifications.addObserver(self, selector: #selector(tableDidChange),
                                  name: NSTableView.selectionDidChangeNotification, object: table)
        if let clip = table.enclosingScrollView?.contentView {
            clip.postsBoundsChangedNotifications = true
            notifications.addObserver(self, selector: #selector(tableDidChange),
                                      name: NSView.boundsDidChangeNotification, object: clip)
        }
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func tableDidChange(_ notification: Notification) {
        scheduleUpdate()
    }

    private func scheduleUpdate() {
        guard !updatePending else { return }
        updatePending = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            updatePending = false
            updateSelection()
        }
    }

    private func updateSelection() {
        guard let table, table.window != nil else { return }
        if table.selectionHighlightStyle != .none { table.selectionHighlightStyle = .none }

        let selected = table.selectedRowIndexes
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        table.enumerateAvailableRowViews { row, index in
            let existing = row.layer?.sublayers?.first { $0 is SelectionBackdropLayer }
            guard selected.contains(index) else {
                existing?.removeFromSuperlayer()
                return
            }
            let frame = row.bounds.insetBy(dx: 8, dy: 1)
            if let existing {
                if existing.frame != frame { existing.frame = frame }
                if existing.backgroundColor != self.fill { existing.backgroundColor = self.fill }
            } else {
                row.wantsLayer = true
                let layer = SelectionBackdropLayer()
                layer.frame = frame
                layer.cornerRadius = 7
                layer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
                layer.backgroundColor = self.fill
                row.layer?.insertSublayer(layer, at: 0)
            }
        }
    }
}

private final class SelectionBackdropLayer: CALayer {}
