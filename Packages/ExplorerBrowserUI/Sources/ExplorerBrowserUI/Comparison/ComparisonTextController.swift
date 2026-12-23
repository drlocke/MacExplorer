import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// Two texts side by side with aligned lines (CMP-006). Long lines wrap, so both sides stay
/// visible without scrolling sideways; the taller side decides the height of a row.
@MainActor
final class ComparisonTextController: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    let table = ComparisonTableView.make(identifier: "comparison.lines", label: loc("comparison.lines"))
    let ruler = ComparisonOverviewRuler(frame: .zero)
    private let context: BrowserContext
    private var style: ComparisonStyle
    private(set) var text = TextComparison(left: "", right: "")
    /// The wrapped lines per row at ``columnCount`` characters per line.
    private var lineCounts: [Int] = []
    private var columnCount = 0
    private var advance: CGFloat = 7
    private var lineHeight: CGFloat = 16
    private var numberWidth: CGFloat = 40

    /// Longer lines are cut: nobody reads the 5000th character of a line here.
    static let displayLimit = 4_000
    static let tabWidth = 4

    init(context: BrowserContext) {
        self.context = context
        style = ComparisonStyle(context: context)
        super.init()
        table.selectionHighlightStyle = .none
        table.dataSource = self
        table.delegate = self
        ruler.onScroll = { [weak self] fraction in self?.scroll(to: fraction) }
        measureFont()
    }

    // MARK: Updates

    func styleChanged() {
        style = ComparisonStyle(context: context)
        measureFont()
        columnCount = 0
        widthChanged()
        table.reloadKeepingSelection()
    }

    func show(_ text: TextComparison) {
        guard text != self.text || table.numberOfRows != text.rows.count else { return }
        self.text = text
        measureFont()
        columnCount = 0
        widthChanged()
        table.reloadData()
    }

    private func measureFont() {
        let font = style.codeFont
        advance = max(1, font.maximumAdvancement.width)
        lineHeight = (Typography.lineHeight(of: font) + 2).rounded()
        let digits = String(max(text.left.count, text.right.count, 100)).count
        numberWidth = ceil(CGFloat(digits) * advance) + 14
    }

    /// The width of the table changed: lines wrap at another place.
    func widthChanged() {
        let columns = max(8, Int((textWidth(tableWidth: table.bounds.width) / advance).rounded(.down)))
        guard columns != columnCount || lineCounts.count != text.rows.count else { return }
        columnCount = columns
        lineCounts = text.rows.map { row in
            max(row.left.map { wrappedLines(text.left[$0].text + endingMark(row, .left)) } ?? 1, row.right.map { wrappedLines(text.right[$0].text + endingMark(row, .right)) } ?? 1)
        }
        NSAnimationContext.runAnimationGroup { animation in
            animation.duration = 0
            table.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0 ..< table.numberOfRows))
        }
        updateRuler()
    }

    private func textWidth(tableWidth: CGFloat) -> CGFloat { max(0, (tableWidth / 2).rounded(.down) - numberWidth - 14) }

    /// The number of lines a text takes with ``columnCount`` characters per line.
    private func wrappedLines(_ text: String) -> Int {
        var columns = 0
        var isASCII = true
        for byte in text.utf8 {
            if byte >= 0x80 { isASCII = false }
            columns += byte == 9 ? Self.tabWidth - columns % Self.tabWidth : (byte & 0xC0) == 0x80 ? 0 : 1
            if columns >= Self.displayLimit { break }
        }
        if isASCII || columns * 2 <= columnCount { return max(1, (columns + columnCount - 1) / columnCount) }
        // Wide and combined characters: ask the text system.
        let shown = ComparisonLineText(text)
        let bounds = NSAttributedString(string: shown.text, attributes: attributes(color: Theme.primaryText))
            .boundingRect(with: NSSize(width: CGFloat(columnCount) * advance + 1, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin])
        return max(1, Int((bounds.height / lineHeight).rounded()))
    }

    private func attributes(color: NSColor) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byCharWrapping
        paragraph.minimumLineHeight = lineHeight
        paragraph.maximumLineHeight = lineHeight
        return [.font: style.codeFont, .foregroundColor: color, .paragraphStyle: paragraph]
    }

    /// The visible sign of a line ending where only the ending differs.
    private func endingMark(_ row: TextComparison.Row, _ side: ComparisonSide) -> String {
        guard !text.options.ignoresLineEndings, row.kind == .changed, let left = row.left, let right = row.right,
              text.left[left].ending != text.right[right].ending else { return "" }
        let ending = side == .left ? text.left[left].ending : text.right[right].ending
        return ending.name.map { " ⏎\($0)" } ?? ""
    }

    // MARK: Differences

    /// Marks and shows a difference the user jumped to.
    func reveal(row: Int) {
        guard let range = text.differences.first(where: { $0.contains(row) }) else { return }
        table.selectRowIndexes(IndexSet(integersIn: range), byExtendingSelection: false)
        table.reveal(row)
    }

    private func updateRuler() {
        var offsets: [CGFloat] = [0]
        offsets.reserveCapacity(lineCounts.count + 1)
        for count in lineCounts { offsets.append(offsets[offsets.count - 1] + CGFloat(count)) }
        let total = max(1, offsets[offsets.count - 1])
        ruler.marks = text.differences.map { range in
            let kinds = Set(text.rows[range].map(\.kind))
            let isOneSided = kinds == [.onlyLeft] || kinds == [.onlyRight]
            return ComparisonOverviewRuler.Mark(start: offsets[range.lowerBound] / total, end: offsets[range.upperBound] / total, isOneSided: isOneSided)
        }
        updateVisibleRange()
    }

    /// The visible part of the text moved.
    func updateVisibleRange() {
        guard let clip = table.enclosingScrollView?.contentView, table.bounds.height > 0 else { return }
        let visible = clip.documentVisibleRect
        // A short text ends above the bottom: the marks stay beside their lines.
        ruler.usedFraction = min(1, table.rect(ofRow: max(0, table.numberOfRows - 1)).maxY / max(1, visible.height))
        ruler.visibleRange = (max(0, visible.minY / table.bounds.height), min(1, visible.maxY / table.bounds.height))
    }

    private func scroll(to fraction: CGFloat) {
        guard let scrollView = table.enclosingScrollView else { return }
        let height = scrollView.contentView.bounds.height
        let y = min(max(0, table.bounds.height * fraction - height / 2), max(0, table.bounds.height - height))
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: y))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    /// The selected lines of a side.
    func selectedText(_ side: ComparisonSide) -> String? {
        let lines = table.selectedRowIndexes.compactMap { text.text(of: text.rows[$0], side: side) }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    // MARK: Table

    func numberOfRows(in tableView: NSTableView) -> Int { text.rows.count }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        CGFloat(lineCounts.indices.contains(row) ? lineCounts[row] : 1) * lineHeight
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let identifier = NSUserInterfaceItemIdentifier("line")
        let view = tableView.makeView(withIdentifier: identifier, owner: nil) as? ComparisonDrawingRow ?? ComparisonDrawingRow()
        view.identifier = identifier
        view.onDraw = { [weak self] view in self?.draw(row: row, in: view) }
        view.setAccessibilityLabel(spokenText(row: row))
        view.needsDisplay = true
        return view
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        table.enumerateAvailableRowViews { view, _ in view.view(atColumn: 0).map { ($0 as? NSView)?.needsDisplay = true } }
    }

    func spokenText(row index: Int) -> String {
        guard text.rows.indices.contains(index) else { return "" }
        let row = text.rows[index]
        func content(_ side: ComparisonSide) -> String {
            let line = text.text(of: row, side: side) ?? ""
            let isBlank = line.allSatisfy(\.isWhitespace)
            return (isBlank ? loc("comparison.line.blank") : String(line.prefix(500))) + endingMark(row, side)
        }
        switch row.kind {
        case .same: return loc("comparison.line.same \(Int64((row.left ?? 0) + 1)) \(content(.left))")
        case .changed: return loc("comparison.line.changed \(Int64((row.left ?? 0) + 1)) \(content(.left)) \(content(.right))")
        case .onlyLeft: return loc("comparison.line.onlyLeft \(Int64((row.left ?? 0) + 1)) \(content(.left))")
        case .onlyRight: return loc("comparison.line.onlyRight \(Int64((row.right ?? 0) + 1)) \(content(.right))")
        }
    }

    // MARK: Drawing

    private func draw(row index: Int, in view: NSView) {
        guard text.rows.indices.contains(index) else { return }
        let row = text.rows[index]
        let half = (view.bounds.width / 2).rounded(.down)
        let changes = text.changes(in: row)
        let isSelected = table.isRowSelected(index)
        for side in ComparisonSide.allCases {
            let area = NSRect(x: side == .left ? 0 : half, y: 0, width: side == .left ? half : view.bounds.width - half, height: view.bounds.height)
            guard let line = side == .left ? row.left : row.right else {
                Theme.comparisonGapFill.setFill()
                area.fill()
                continue
            }
            switch row.kind {
            case .same: break
            case .changed:
                Theme.comparisonDifferentFill.setFill()
                area.fill()
            case .onlyLeft, .onlyRight:
                Theme.comparisonOneSidedFill.setFill()
                area.fill()
            }
            let number = NSRect(x: area.minX + 4, y: 0, width: numberWidth - 12, height: lineHeight)
            ComparisonStyle.draw(String(line + 1), in: number, font: style.codeFont, color: row.kind == .same ? NSColor.tertiaryLabelColor : style.palette.secondaryText,
                                 alignment: .right, truncation: .byClipping)
            let shown = ComparisonLineText(side == .left ? text.left[line].text : text.right[line].text)
            let string = NSMutableAttributedString(string: shown.text, attributes: attributes(color: Theme.primaryText))
            for range in side == .left ? changes.left : changes.right {
                let mapped = shown.displayRange(range)
                if mapped.length > 0 { string.addAttribute(.backgroundColor, value: Theme.comparisonInlineFill, range: mapped) }
            }
            let mark = endingMark(row, side)
            if !mark.isEmpty { string.append(NSAttributedString(string: mark, attributes: attributes(color: Theme.comparisonDifferent))) }
            string.draw(with: NSRect(x: area.minX + numberWidth, y: 0, width: CGFloat(columnCount) * advance + 1, height: view.bounds.height), options: [.usesLineFragmentOrigin])
        }
        style.palette.separator.setFill()
        NSRect(x: half, y: 0, width: 1, height: view.bounds.height).fill()
        if isSelected { Self.drawSelection(in: view, isFocused: table.window?.firstResponder === table) }
    }

    /// Selected rows keep their colours; a bar at the edge marks them.
    static func drawSelection(in view: NSView, isFocused: Bool) {
        Theme.hoverFill.setFill()
        view.bounds.fill(using: .sourceOver)
        (isFocused ? Theme.selectionFill : NSColor.secondaryLabelColor).setFill()
        NSRect(x: 0, y: 0, width: 3, height: view.bounds.height).fill()
    }
}

/// A line as it is drawn: tabs become spaces, very long lines are cut.
struct ComparisonLineText {
    private(set) var text: String
    /// The positions of the original UTF-16 units in the drawn text; empty = the same positions.
    private var positions: [Int] = []

    init(_ line: String) {
        guard line.utf8.contains(9) || line.utf16.count > ComparisonTextController.displayLimit else {
            text = line
            return
        }
        var result = "", column = 0, length = 0
        for character in line {
            positions += repeatElement(length, count: character.utf16.count)
            if column >= ComparisonTextController.displayLimit { continue }
            if character == "\t" {
                let width = ComparisonTextController.tabWidth - column % ComparisonTextController.tabWidth
                result += String(repeating: " ", count: width)
                column += width
                length += width
            } else {
                result.append(character)
                column += 1
                length += character.utf16.count
            }
            if column >= ComparisonTextController.displayLimit { result += "…" }
        }
        positions.append(length)
        text = result
    }

    /// The drawn range of a range of the original line.
    func displayRange(_ range: NSRange) -> NSRange {
        let length = text.utf16.count
        guard !positions.isEmpty else { return NSIntersectionRange(range, NSRange(location: 0, length: length)) }
        let start = positions[min(range.location, positions.count - 1)], end = positions[min(NSMaxRange(range), positions.count - 1)]
        return NSRange(location: start, length: max(0, end - start))
    }
}

/// A table row that its controller draws.
@MainActor
final class ComparisonDrawingRow: NSTableCellView {
    var onDraw: ((NSView) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    nonisolated override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) { onDraw?(self) }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsDisplay = true
    }
}

/// The strip beside the text that shows where the differences are. VoiceOver uses Next and
/// Previous Difference instead.
@MainActor
final class ComparisonOverviewRuler: NSView {
    struct Mark: Equatable {
        var start: CGFloat
        var end: CGFloat
        var isOneSided: Bool
    }

    static let width: CGFloat = 14
    var marks: [Mark] = [] { didSet { needsDisplay = true } }
    var visibleRange: (CGFloat, CGFloat) = (0, 1) { didSet { needsDisplay = true } }
    /// The part of the strip the text takes; less than 1 when it is shorter than the view.
    var usedFraction: CGFloat = 1 { didSet { needsDisplay = true } }
    /// A click or drag at a fraction of the text.
    var onScroll: ((CGFloat) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(false)
        toolTip = loc("comparison.ruler")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    nonisolated override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        Theme.contentBackground.setFill()
        bounds.fill()
        Theme.separator.setFill()
        NSRect(x: 0, y: 0, width: 1, height: bounds.height).fill()
        let height = bounds.height * usedFraction
        if visibleRange.1 - visibleRange.0 < 0.999 {
            Theme.buttonHoverFill.setFill()
            NSRect(x: 1, y: height * visibleRange.0, width: bounds.width - 1, height: max(8, height * (visibleRange.1 - visibleRange.0))).fill(using: .sourceOver)
        }
        for mark in marks {
            (mark.isOneSided ? Theme.comparisonOneSided : Theme.comparisonDifferent).setFill()
            NSRect(x: 4, y: (height * mark.start).rounded(.down), width: bounds.width - 7, height: max(2, height * (mark.end - mark.start))).fill()
        }
    }

    override func mouseDown(with event: NSEvent) { scroll(event) }
    override func mouseDragged(with event: NSEvent) { scroll(event) }

    private func scroll(_ event: NSEvent) {
        guard bounds.height > 0, usedFraction > 0 else { return }
        onScroll?(min(max(0, convert(event.locationInWindow, from: nil).y / (bounds.height * usedFraction)), 1))
    }
}
