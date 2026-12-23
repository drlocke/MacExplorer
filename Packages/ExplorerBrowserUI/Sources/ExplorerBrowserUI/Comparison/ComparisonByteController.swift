import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// The differing places of two files byte by byte (CMP-010): offset, bytes and characters of
/// both sides. Narrow windows wrap a row of 16 bytes into two or four lines.
@MainActor
final class ComparisonByteController: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    let table = ComparisonTableView.make(identifier: "comparison.bytes", label: loc("comparison.bytes"))
    private let context: BrowserContext
    private var style: ComparisonStyle
    private(set) var bytes = ByteComparison(leftSize: 0, rightSize: 0)
    private var bytesPerLine = 16
    private var advance: CGFloat = 7
    private var lineHeight: CGFloat = 16

    init(context: BrowserContext) {
        self.context = context
        style = ComparisonStyle(context: context)
        super.init()
        table.selectionHighlightStyle = .none
        table.dataSource = self
        table.delegate = self
        measureFont()
    }

    func styleChanged() {
        style = ComparisonStyle(context: context)
        measureFont()
        widthChanged()
        table.reloadKeepingSelection()
    }

    func show(_ bytes: ByteComparison) {
        guard bytes != self.bytes || table.numberOfRows != bytes.rows.count else { return }
        self.bytes = bytes
        widthChanged()
        table.reloadData()
    }

    private func measureFont() {
        advance = max(1, style.codeFont.maximumAdvancement.width)
        lineHeight = (Typography.lineHeight(of: style.codeFont) + 2).rounded()
    }

    private static let offsetCharacters = 12
    private func characters(_ count: Int) -> Int { Self.offsetCharacters + 2 * (4 * count + 3) }

    func widthChanged() {
        let room = Int(table.bounds.width / advance) - 2
        let count = [16, 8].first { characters($0) <= room } ?? 4
        guard count != bytesPerLine else { return }
        bytesPerLine = count
        table.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0 ..< table.numberOfRows))
    }

    func reveal(row: Int) {
        guard row < bytes.rows.count else { return }
        table.selectRowIndexes([row], byExtendingSelection: false)
        table.reveal(row)
    }

    // MARK: Table

    func numberOfRows(in tableView: NSTableView) -> Int { bytes.rows.count + (bytes.hasMoreRows ? 1 : 0) }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        row < bytes.rows.count ? CGFloat(ByteComparison.bytesPerRow / bytesPerLine) * lineHeight + 4 : lineHeight + 12
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let identifier = NSUserInterfaceItemIdentifier("bytes")
        let view = tableView.makeView(withIdentifier: identifier, owner: nil) as? ComparisonDrawingRow ?? ComparisonDrawingRow()
        view.identifier = identifier
        view.onDraw = { [weak self] view in self?.draw(row: row, in: view) }
        view.setAccessibilityLabel(spokenText(row: row))
        view.needsDisplay = true
        return view
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        table.enumerateAvailableRowViews { view, _ in (view.view(atColumn: 0) as? NSView)?.needsDisplay = true }
    }

    private static func hex(_ byte: UInt8) -> String { (byte < 16 ? "0" : "") + String(byte, radix: 16, uppercase: true) }
    private static func offset(_ value: Int64) -> String {
        let text = String(value, radix: 16, uppercase: true)
        return String(repeating: "0", count: max(0, 8 - text.count)) + text
    }

    func spokenText(row index: Int) -> String {
        guard index < bytes.rows.count else { return loc("comparison.bytes.more") }
        let row = bytes.rows[index]
        let differing = (0 ..< ByteComparison.bytesPerRow).filter(row.differs(at:))
        func values(_ side: [UInt8]) -> String {
            let shown = differing.filter { $0 < side.count }.map { Self.hex(side[$0]) }
            return shown.isEmpty ? loc("comparison.bytes.none") : shown.joined(separator: " ")
        }
        return loc("comparison.bytes.row \(Int64(row.offset) + Int64(differing.first ?? 0)) \(values(row.left)) \(values(row.right))")
    }

    private func draw(row index: Int, in view: NSView) {
        guard index < bytes.rows.count else {
            ComparisonStyle.draw(loc("comparison.bytes.more"), in: view.bounds.insetBy(dx: ComparisonColumns.padding, dy: 0), font: style.typography.font(.secondary),
                                 color: style.palette.secondaryText)
            return
        }
        let row = bytes.rows[index]
        let font = style.codeFont
        for line in 0 ..< ByteComparison.bytesPerRow / bytesPerLine {
            let y = 2 + CGFloat(line) * lineHeight
            func cell(_ column: CGFloat, _ width: CGFloat) -> NSRect { NSRect(x: ComparisonColumns.padding + column * advance, y: y, width: width * advance, height: lineHeight) }
            ComparisonStyle.draw(Self.offset(row.offset + Int64(line * bytesPerLine)), in: cell(0, CGFloat(Self.offsetCharacters) - 1), font: font,
                                 color: style.palette.secondaryText, truncation: .byClipping)
            for (sideIndex, side) in [row.left, row.right].enumerated() {
                let start = CGFloat(Self.offsetCharacters + sideIndex * (4 * bytesPerLine + 3))
                for position in 0 ..< bytesPerLine {
                    let byteIndex = line * bytesPerLine + position
                    let differs = row.differs(at: byteIndex)
                    let hexCell = cell(start + CGFloat(position * 3), 3), textCell = cell(start + CGFloat(bytesPerLine * 3 + 1 + position), 1)
                    guard byteIndex < side.count else {
                        if differs {
                            Theme.comparisonGapFill.setFill()
                            hexCell.fill()
                            textCell.fill()
                        }
                        continue
                    }
                    if differs {
                        Theme.comparisonInlineFill.setFill()
                        NSRect(x: hexCell.minX - advance * 0.25, y: y, width: advance * 2.5, height: lineHeight).fill()
                        textCell.fill()
                    }
                    let byte = side[byteIndex]
                    drawCharacters(Self.hex(byte), at: hexCell, font: font, color: Theme.primaryText)
                    drawCharacters(byte >= 0x20 && byte < 0x7F ? String(UnicodeScalar(byte)) : "·", at: textCell, font: font,
                                   color: differs ? Theme.primaryText : style.palette.secondaryText)
                }
            }
        }
        if table.isRowSelected(index) { ComparisonTextController.drawSelection(in: view, isFocused: table.window?.firstResponder === table) }
    }

    private func drawCharacters(_ text: String, at rect: NSRect, font: NSFont, color: NSColor) {
        (text as NSString).draw(at: NSPoint(x: rect.minX, y: rect.minY + 1), withAttributes: [.font: font, .foregroundColor: color])
    }
}
