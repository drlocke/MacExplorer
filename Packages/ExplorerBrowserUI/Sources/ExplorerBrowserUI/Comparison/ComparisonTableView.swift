import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// The table of every comparison body: pairs, text rows and byte rows. It routes the keys of the
/// comparison and leaves moving and selecting to the system table.
@MainActor
final class ComparisonTableView: NSTableView {
    /// Handles a key; `false` leaves it to the table.
    var onKey: ((KeyChord, NSEvent) -> Bool)?
    /// Asks for the context menu of a row.
    var onMenu: ((Int, NSEvent?) -> Void)?

    override func keyDown(with event: NSEvent) {
        if let chord = KeyChordTranslation.chord(for: event) {
            if chord.key == .tab, chord.modifiers.isSubset(of: [.shift]) {
                if chord.modifiers.contains(.shift) { window?.selectPreviousKeyView(self) } else { window?.selectNextKeyView(self) }
                return
            }
            if onKey?(chord, event) == true { return }
        }
        super.keyDown(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        guard let event = NSApp.currentEvent, event.type == .keyDown, let chord = KeyChordTranslation.chord(for: event) else { return }
        _ = onKey?(chord, event)
    }

    override func rightMouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let row = row(at: convert(event.locationInWindow, from: nil))
        if row >= 0, !isRowSelected(row) { selectRowIndexes([row], byExtendingSelection: false) }
        onMenu?(row, event)
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { rightMouseDown(with: event) } else { super.mouseDown(with: event) }
    }

    override func menu(for event: NSEvent) -> NSMenu? { nil }

    override func accessibilityPerformShowMenu() -> Bool {
        onMenu?(selectedRow, nil)
        return true
    }

    /// Draws every row again with the same rows selected (a reload alone clears the selection, and
    /// with it the mark of the current difference).
    func reloadKeepingSelection() {
        let selected = selectedRowIndexes
        reloadData()
        selectRowIndexes(selected.filteredIndexSet { $0 < numberOfRows }, byExtendingSelection: false)
    }

    /// Scrolls a row to the middle unless it is visible with some rows around it.
    func reveal(_ row: Int) {
        guard row >= 0, row < numberOfRows, let clip = enclosingScrollView?.contentView else { return }
        let frame = rect(ofRow: row)
        let visible = clip.documentVisibleRect
        if visible.insetBy(dx: 0, dy: min(visible.height / 4, 2 * frame.height)).contains(NSRect(x: visible.midX, y: frame.minY, width: 1, height: min(frame.height, visible.height / 2))) { return }
        let top = min(max(0, frame.midY - visible.height / 2), max(0, bounds.height - visible.height))
        clip.scroll(to: NSPoint(x: 0, y: top))
        enclosingScrollView?.reflectScrolledClipView(clip)
    }

    /// A table with one column over the whole width.
    static func make(identifier: String, label: String) -> ComparisonTableView {
        let table = ComparisonTableView(frame: .zero)
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(identifier))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        table.style = .plain
        table.intercellSpacing = .zero
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.allowsMultipleSelection = true
        table.allowsEmptySelection = true
        table.backgroundColor = Theme.contentBackground
        table.setAccessibilityIdentifier(identifier)
        table.setAccessibilityLabel(label)
        return table
    }
}
