import AppKit
import ExplorerCore
import Foundation

/// The options of the text preview's bar; they persist while the app runs (PANE-083).
@MainActor
public enum TextPreviewOptions {
    /// Show line numbers.
    public static var showsLineNumbers = false
    /// Wrap long lines.
    public static var wrapsLines = true
}

/// The read-only text view of the text preview (TextKit 2).
///
/// Tab and ⇧Tab move to the next and previous key view instead of inserting a tab, and ⎋
/// returns focus to the item list (A11Y-G049, PANE-098).
@MainActor
final class PreviewTextView: NSTextView {
    override func insertTab(_ sender: Any?) { window?.selectNextKeyView(self) }
    override func insertBacktab(_ sender: Any?) { window?.selectPreviousKeyView(self) }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 48 { // Tab
            if event.modifierFlags.contains(.shift) { window?.selectPreviousKeyView(self) } else { window?.selectNextKeyView(self) }
            return
        }
        super.keyDown(with: event)
    }

    override func cancelOperation(_ sender: Any?) { returnFocus(sender) }
    override func complete(_ sender: Any?) { returnFocus(sender) }

    private func returnFocus(_ sender: Any?) {
        _ = nextResponder?.tryToPerform(#selector(NSResponder.cancelOperation(_:)), with: sender)
    }

    override var acceptsFirstResponder: Bool { true }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted { enclosingScrollView?.focusRingType = .exterior }
        return accepted
    }
}

/// Line numbers for a TextKit 2 text view: each layout fragment is one paragraph (line).
@MainActor
final class LineNumberRulerView: NSRulerView {
    weak var textView: NSTextView?
    /// UTF-16 offsets of the line starts.
    var lineStarts: [Int] = [0] {
        didSet { updateThickness() }
    }

    init(textView: NSTextView, scrollView: NSScrollView) {
        self.textView = textView
        super.init(scrollView: scrollView, orientation: .verticalRuler)
        clientView = textView
        updateThickness()
    }

    required init(coder: NSCoder) {
        super.init(coder: coder)
    }

    static func lineStarts(of text: String) -> [Int] {
        var starts = [0]
        var offset = 0
        for unit in text.utf16 {
            offset += 1
            if unit == 0x0A { starts.append(offset) }
        }
        return starts
    }

    /// The app text scale (A11Y-G081): the numbers grow with the text.
    var textScale: Double = 1 {
        didSet {
            guard textScale != oldValue else { return }
            updateThickness()
            needsDisplay = true
        }
    }

    /// The design size of the line numbers.
    static let designSize: CGFloat = 10

    var font: NSFont { .monospacedDigitSystemFont(ofSize: PreviewTextScaling.scaledSize(Self.designSize, factor: textScale), weight: .regular) }

    private func updateThickness() {
        let digits = max(2, String(lineStarts.count).count)
        let width = CGFloat(digits) * (font.maximumAdvancement.width > 0 ? font.maximumAdvancement.width : 7) + 12
        ruleThickness = ceil(width)
    }

    /// The 1-based line of a UTF-16 offset.
    func line(forOffset offset: Int) -> Int {
        var low = 0, high = lineStarts.count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if lineStarts[middle] <= offset { low = middle } else { high = middle - 1 }
        }
        return low + 1
    }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        guard let textView, let layoutManager = textView.textLayoutManager, let contentManager = layoutManager.textContentManager else { return }
        NSColor.textBackgroundColor.setFill()
        rect.fill()
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.tertiaryLabelColor]
        let visible = textView.visibleRect
        let inset = textView.textContainerOrigin
        let start = layoutManager.textLayoutFragment(for: CGPoint(x: 0, y: max(0, visible.minY - inset.y)))?.rangeInElement.location
            ?? contentManager.documentRange.location
        layoutManager.enumerateTextLayoutFragments(from: start, options: [.ensuresLayout]) { fragment in
            let frame = fragment.layoutFragmentFrame
            if frame.minY + inset.y > visible.maxY { return false }
            let offset = contentManager.offset(from: contentManager.documentRange.location, to: fragment.rangeInElement.location)
            let number = String(self.line(forOffset: offset)) as NSString
            let size = number.size(withAttributes: attributes)
            let origin = self.convert(NSPoint(x: 0, y: frame.minY + inset.y), from: textView)
            number.draw(at: NSPoint(x: self.ruleThickness - size.width - 6, y: origin.y + 1), withAttributes: attributes)
            return true
        }
    }
}

@MainActor
final class TextPreviewViewController: PreviewContentViewController {
    private(set) var content: TextPreviewContent
    private(set) var textView: PreviewTextView!
    private(set) var scrollView: NSScrollView!
    private(set) var headerLabel: NSTextField!
    private(set) var lineNumbersToggle: NSButton!
    private(set) var wrapToggle: NSButton!
    private(set) var formatToggle: NSButton?
    private(set) var ruler: LineNumberRulerView?
    private var originalText: String
    /// The text and tokens shown now (original or formatted), re-applied when the text size changes.
    private var shownText: String
    private var shownTokens: [SyntaxToken]
    private var formatTask: Task<Void, Never>?
    private var scrollObserver: (any NSObjectProtocol)?

    init(content: TextPreviewContent, context: PreviewViewContext) {
        self.content = content
        originalText = content.text
        shownText = content.text
        shownTokens = content.tokens
        super.init(context: context)
    }

    /// The text font at 100 %.
    static let font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)

    /// The text font at a text scale (A11Y-G081: 11 pt × scale, never below 10 pt).
    static func font(textScale: Double) -> NSFont {
        let size = PreviewTextScaling.scaledSize(font.pointSize, factor: textScale)
        return abs(size - font.pointSize) < 0.01 ? font : NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
    }

    override func loadView() {
        headerLabel = PreviewUI.label(content.headerSegments.joined(separator: " · "))
        headerLabel.setAccessibilityLabel(content.headerSegments.joined(separator: ", "))
        lineNumbersToggle = NSButton(checkboxWithTitle: loc("preview.text.lineNumbers"), target: self, action: #selector(toggleLineNumbers(_:)))
        wrapToggle = NSButton(checkboxWithTitle: loc("preview.text.wrap"), target: self, action: #selector(toggleWrap(_:)))
        for toggle in [lineNumbersToggle!, wrapToggle!] { toggle.controlSize = .small; toggle.font = .systemFont(ofSize: NSFont.smallSystemFontSize) }
        lineNumbersToggle.state = TextPreviewOptions.showsLineNumbers ? .on : .off
        wrapToggle.state = TextPreviewOptions.wrapsLines ? .on : .off
        var barViews: [NSView] = [headerLabel, PreviewUI.spacer()]
        if content.formatKind != nil {
            let toggle = NSButton(checkboxWithTitle: loc("preview.text.format"), target: self, action: #selector(toggleFormat(_:)))
            toggle.controlSize = .small
            toggle.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            formatToggle = toggle
            barViews.append(toggle)
        }
        barViews += [lineNumbersToggle, wrapToggle]
        var top: [NSView] = [PreviewUI.bar(barViews)]
        if let message = content.truncationMessage() {
            top.append(PreviewBannerView(symbol: "scissors", message: message, buttons: [
                PreviewUI.button(loc("preview.action.open")) { [weak self] in
                    guard let self else { return }
                    self.context.open(self.content.item.url)
                },
            ]))
        }

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.drawsBackground = true
        let text = PreviewTextView(usingTextLayoutManager: true)
        text.isEditable = false
        text.isSelectable = true
        text.isRichText = false
        text.usesFontPanel = false
        text.importsGraphics = false
        text.allowsUndo = false
        text.drawsBackground = true
        text.backgroundColor = .textBackgroundColor
        text.textContainerInset = NSSize(width: 6, height: 6)
        text.isVerticallyResizable = true
        text.minSize = .zero
        text.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        text.autoresizingMask = [.width]
        text.setAccessibilityLabel(loc("preview.text.accessibility \(content.item.displayName)"))
        scroll.documentView = text
        textView = text
        scrollView = scroll
        let ruler = LineNumberRulerView(textView: text, scrollView: scroll)
        ruler.textScale = context.textScale
        scroll.verticalRulerView = ruler
        scroll.hasVerticalRuler = true
        self.ruler = ruler
        scroll.contentView.postsBoundsChangedNotifications = true
        scrollObserver = NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: scroll.contentView, queue: .main) { [weak ruler] _ in
            MainActor.assumeIsolated { ruler?.needsDisplay = true }
        }
        apply(text: content.text, tokens: content.tokens)
        applyWrapping()
        scroll.rulersVisible = TextPreviewOptions.showsLineNumbers
        view = PreviewUI.column(top, content: scroll)
    }

    override var preferredFocusView: NSView? { textView }

    override func tearDown() {
        formatTask?.cancel()
        if let scrollObserver { NotificationCenter.default.removeObserver(scrollObserver) }
        scrollObserver = nil
    }

    /// The displayed text (tests).
    var displayedText: String { textView.string }

    override func textScaleDidChange() {
        ruler?.textScale = context.textScale
        apply(text: shownText, tokens: shownTokens)
        if TextPreviewOptions.wrapsLines { applyWrapping() }
    }

    private func apply(text: String, tokens: [SyntaxToken]) {
        shownText = text
        shownTokens = tokens
        let attributed = SyntaxHighlighter.attributedString(text, tokens: tokens, font: Self.font(textScale: context.textScale))
        textView.textStorage?.setAttributedString(attributed)
        ruler?.lineStarts = LineNumberRulerView.lineStarts(of: text)
        ruler?.needsDisplay = true
    }

    private func applyWrapping() {
        let wraps = TextPreviewOptions.wrapsLines
        scrollView.hasHorizontalScroller = !wraps
        textView.isHorizontallyResizable = !wraps
        textView.textContainer?.widthTracksTextView = wraps
        if wraps {
            textView.autoresizingMask = [.width]
            textView.textContainer?.containerSize = NSSize(width: scrollView.contentSize.width, height: CGFloat.greatestFiniteMagnitude)
            textView.frame.size.width = scrollView.contentSize.width
        } else {
            textView.autoresizingMask = []
            textView.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        }
    }

    @objc func toggleLineNumbers(_ sender: NSButton) {
        TextPreviewOptions.showsLineNumbers = sender.state == .on
        scrollView.rulersVisible = TextPreviewOptions.showsLineNumbers
    }

    @objc func toggleWrap(_ sender: NSButton) {
        TextPreviewOptions.wrapsLines = sender.state == .on
        applyWrapping()
    }

    @objc func toggleFormat(_ sender: NSButton) {
        setFormatted(sender.state == .on)
    }

    /// Pretty-prints JSON or XML, or restores the original text (PANE-083).
    func setFormatted(_ formatted: Bool, completion: (@MainActor () -> Void)? = nil) {
        formatTask?.cancel()
        guard formatted, let kind = content.formatKind else {
            apply(text: originalText, tokens: content.tokens)
            formatToggle?.state = .off
            completion?()
            return
        }
        let source = originalText
        let language = content.language
        formatTask = Task { [weak self] in
            let result = await PreviewWork.shared.probe { _ -> (String, [SyntaxToken])? in
                guard let pretty = TextPreviewContent.formatted(source, kind: kind) else { return nil }
                return (pretty, SyntaxHighlighter.tokens(in: pretty, language: language))
            }
            guard let self, !Task.isCancelled else { return }
            if let (pretty, tokens) = result {
                self.apply(text: pretty, tokens: tokens)
                self.formatToggle?.state = .on
            } else {
                self.formatToggle?.state = .off
                // Shown in the preview and reported through the app's feedback (A11Y-G121).
                self.showFailure(loc("preview.text.formatFailed"))
            }
            completion?()
        }
    }
}

/// The hex dump (PANE-083) in a table: offset, bytes, ASCII.
@MainActor
final class HexPreviewViewController: PreviewContentViewController, NSTableViewDataSource, NSTableViewDelegate {
    let content: HexPreviewContent
    private(set) var tableView: NSTableView!

    init(content: HexPreviewContent, context: PreviewViewContext) {
        self.content = content
        super.init(context: context)
    }

    override func loadView() {
        let sizes = SizeFormatter(locale: LocalizationOverride.formattingLocale)
        var header = [loc("preview.hex.title"), sizes.string(fromByteCount: content.totalBytes)]
        if content.isTruncated {
            header.append(loc("preview.hex.truncated \(sizes.string(fromByteCount: Int64(content.data.count)))"))
        }
        let label = PreviewUI.label(header.joined(separator: " · "))
        let table = NSTableView()
        table.usesAlternatingRowBackgroundColors = true
        table.rowHeight = 16
        table.intercellSpacing = NSSize(width: 8, height: 0)
        table.headerView = nil
        table.allowsMultipleSelection = true
        table.style = .plain
        for (identifier, width) in Self.columnWidths {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(identifier))
            column.width = width * CGFloat(context.textScale)
            column.minWidth = 40
            table.addTableColumn(column)
        }
        table.dataSource = self
        table.delegate = self
        table.setAccessibilityLabel(loc("preview.hex.accessibility \(content.item.displayName)"))
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        tableView = table
        view = PreviewUI.column([PreviewUI.bar([label, PreviewUI.spacer()])], content: scroll)
    }

    override var preferredFocusView: NSView? { tableView }

    /// The column widths at 100 %; they grow with the text (A11Y-G081).
    static let columnWidths: [(String, CGFloat)] = [("offset", 70), ("hex", 340), ("ascii", 140)]

    override func textScaleDidChange() {
        for (identifier, width) in Self.columnWidths {
            tableView.tableColumn(withIdentifier: NSUserInterfaceItemIdentifier(identifier))?.width = width * CGFloat(context.textScale)
        }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { content.rowCount }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let identifier = tableColumn?.identifier else { return nil }
        let field = (tableView.makeView(withIdentifier: identifier, owner: self) as? NSTextField) ?? {
            let field = NSTextField(labelWithString: "")
            field.identifier = identifier
            field.lineBreakMode = .byClipping
            return field
        }()
        PreviewTextScaling.setFont(.monospacedSystemFont(ofSize: 11, weight: .regular), of: field, factor: context.textScale)
        switch identifier.rawValue {
        case "offset":
            field.stringValue = HexDump.offset(ofRow: row)
            field.textColor = .secondaryLabelColor
        case "hex":
            field.stringValue = HexDump.hex(content.data, row: row)
            field.textColor = .labelColor
        default:
            field.stringValue = HexDump.ascii(content.data, row: row)
            field.textColor = .labelColor
        }
        return field
    }

    /// ⌘C copies the selected rows as dump lines.
    @objc func copy(_ sender: Any?) {
        copySelection(to: .general)
    }

    /// Writes the selected rows as dump lines to a pasteboard; `false` when no row is selected.
    @discardableResult
    func copySelection(to pasteboard: NSPasteboard) -> Bool {
        let lines = tableView.selectedRowIndexes.map { HexDump.line(content.data, row: $0) }
        guard !lines.isEmpty else { return false }
        pasteboard.clearContents()
        return pasteboard.setString(lines.joined(separator: "\n"), forType: .string)
    }
}
