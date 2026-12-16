import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerPreview
import Foundation

/// Size Column to Fit / Size All Columns to Fit (VIEW-026): a column becomes as wide as its
/// widest formatted value or its header (title, sort indicator and filter ▾), whichever is
/// wider, within 20–2,000 pt. The Name column adds the indentation and disclosure slot of each
/// row, the icon, check box, tag dots and padding. The first 2,000 rows are measured; the result
/// is stored per folder.
@MainActor
final class ColumnSizer {
    /// The number of rows measured.
    static let measuredRows = 2_000
    /// The horizontal padding of a value cell (4 pt on each side plus the label inset).
    static let cellPadding: CGFloat = 12

    private unowned let controller: DetailsViewController

    init(controller: DetailsViewController) {
        self.controller = controller
    }

    /// The fitting width of a column.
    func fittingWidth(of column: NSTableColumn) -> CGFloat {
        guard let context = controller.context else { return column.width }
        let key = PropertyKey(rawValue: column.identifier.rawValue)
        let headerWidth = (column.headerCell as? DetailsHeaderCell)?.cellSize.width ?? column.headerCell.cellSize.width
        let fontSize = context.environment.typography.itemNameSize(for: .details, textSizePerLayout: context.setting(AppSettings.Keys.viewTextSizePerLayout))
        var widest: CGFloat = 0
        if key == .name {
            let font = NSFont.systemFont(ofSize: fontSize)
            let formatter = context.nameFormatter
            let attributes: [NSAttributedString.Key: Any] = [.font: font]
            let checkBoxes = context.setting(AppSettings.Keys.viewItemCheckBoxes)
            let iconSize = max(CGFloat(context.tab.viewSettings.detailsIconSize), 16)
            let dots = context.setting(AppSettings.Keys.viewIconsTagDots)
            // The rows as shown: with disclosure triangles every row has the chevron slot and
            // the rows of expanded folders their level's indentation (VIEWS-G230).
            let tree = controller.tree
            var measured = 0
            for row in 0..<tree.rowCount where measured < Self.measuredRows {
                guard let node = tree.node(at: row), node.groupID == nil, let item = tree.item(of: node) else { continue }
                measured += 1
                var width = NSAttributedString(string: formatter.displayName(for: item), attributes: attributes).size().width
                if dots, !item.tags.isEmpty {
                    width += TagDotsLayout.size(dotCount: TagDotsLayout.colors(of: item.tags).count, diameter: Metrics.tagDotDiameter(forFontSize: fontSize)).width + 6
                }
                widest = max(widest, NameCellView.leadingOffset(depth: node.depth, showsDisclosure: node.disclosure != .none) + width)
            }
            widest += iconSize + 6 + (checkBoxes ? CheckboxOverlay.edge + 4 : 0) + 8
        } else {
            let font = NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .regular)
            let attributes: [NSAttributedString.Key: Any] = [.font: font]
            let formatter = context.valueFormatter
            let valueContext = context.valueContext
            let directory = context.tab.directory
            let snapshot = controller.tree.snapshot
            for row in 0..<min(snapshot.count, Self.measuredRows) {
                let item = snapshot[row]
                let value = directory?.extendedValue(of: item.id, key: key) ?? item.propertyValue(for: key, context: valueContext)
                let text = formatter.string(for: value, key: key, surface: .column, context: valueContext)
                guard !text.isEmpty else { continue }
                widest = max(widest, NSAttributedString(string: text, attributes: attributes).size().width)
            }
            widest += Self.cellPadding
        }
        let width = max(headerWidth, ceil(widest))
        return min(max(width, CGFloat(ColumnSetting.widthRange.lowerBound)), CGFloat(ColumnSetting.widthRange.upperBound))
    }

    /// Sizes one column and stores the width.
    func sizeColumnToFit(_ key: PropertyKey) {
        guard let context = controller.context, let column = controller.tableColumn(for: key) else { return }
        let width = fittingWidth(of: column)
        column.width = width
        context.tab.updateView { $0.setWidth(Double(width), forColumn: key) }
    }

    /// Sizes every column and stores the widths.
    func sizeAllColumnsToFit() {
        guard let context = controller.context else { return }
        var widths: [PropertyKey: Double] = [:]
        for column in controller.outlineView.tableColumns {
            let width = fittingWidth(of: column)
            column.width = width
            widths[PropertyKey(rawValue: column.identifier.rawValue)] = Double(width)
        }
        context.tab.updateView { settings in
            for (key, width) in widths { settings.setWidth(width, forColumn: key) }
        }
    }
}
