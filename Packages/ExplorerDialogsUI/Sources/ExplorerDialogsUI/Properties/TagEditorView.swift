import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerPreview
import Foundation

/// The Tags field of Properties ▸ General (PANE-119, MAC-G026): one token per tag with its
/// colour, dashed tokens for tags only some of the selected items carry ("On 3 of 7 items"),
/// a menu per token (Add to All Items, Remove) and a field that adds a new tag on ↩.
///
/// Every token is an accessible button (label = the tag name, value = the mixed count, the
/// menu as its AX show-menu action); ⌫ on a focused token removes it. Nothing is written until
/// OK or Apply: the view reports edits through ``onAdd`` and ``onRemove``.
public final class TagEditorView: NSView, NSTextFieldDelegate, DialogTextScaleObserving {
    /// Called with a tag to add to every item.
    public var onAdd: ((FinderTag) -> Void)?
    /// Called with a tag name to remove from every item.
    public var onRemove: ((String) -> Void)?
    /// The known tags for completion and colours (the tag registry).
    public var knownTags: [FinderTag] = []
    /// The field for a new tag.
    public let inputField: NSTextField
    /// The token buttons in order.
    public private(set) var tokens: [TagTokenButton] = []
    /// The width at 100 %; the editor widens with the app text size like the form's values.
    private let designWidth: CGFloat
    private var width: CGFloat
    private var tags: [PropertiesTag] = []

    /// An editor `width` points wide.
    public init(width: CGFloat) {
        designWidth = width
        self.width = width
        inputField = NSTextField()
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 24))
        translatesAutoresizingMaskIntoConstraints = false
        let cell = FileNameTextFieldCell(textCell: "")
        cell.isEditable = true
        cell.isBezeled = true
        cell.isScrollable = true
        cell.wraps = false
        cell.inputPolicy = .search
        inputField.cell = cell
        inputField.bezelStyle = .roundedBezel
        inputField.placeholderString = loc("properties.tags.placeholder")
        inputField.setAccessibleName(loc("properties.tags.add"))
        inputField.setAccessibilityIdentifier("properties.tags.input")
        inputField.delegate = self
        inputField.target = self
        inputField.action = #selector(commitInput(_:))
        addSubview(inputField)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibleName(loc("properties.tags.label"))
        setAccessibilityIdentifier("properties.tags")
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    nonisolated public override var isFlipped: Bool { true }

    /// Shows `tags` (with their counts).
    public func show(_ tags: [PropertiesTag]) {
        guard tags != self.tags else { return }
        self.tags = tags
        tokens.forEach { $0.removeFromSuperview() }
        tokens = tags.map { tag in
            let token = TagTokenButton(tag: tag)
            token.target = self
            token.action = #selector(tokenPressed(_:))
            token.onDelete = { [weak self] in self?.remove(tag.tag.name) }
            token.menuProvider = { [weak self] in self?.menu(for: tag) }
            addSubview(token, positioned: .below, relativeTo: inputField)
            return token
        }
        needsLayout = true
        invalidateIntrinsicContentSize()
        updateKeyViewLoop()
    }

    private func updateKeyViewLoop() {
        var previous: NSView?
        for view in tokens as [NSView] + [inputField] {
            previous?.nextKeyView = view
            previous = view
        }
    }

    /// The height of a row: the field's and the tokens' heights at their fonts (they grow with
    /// the app text size, A11Y-G083), at least 24 pt.
    private var rowHeight: CGFloat {
        let tokenHeight = tokens.map(\.intrinsicContentSize.height).max() ?? 0
        return max(24, ceil(inputField.intrinsicContentSize.height), tokenHeight)
    }

    /// The narrowest the field gets next to tokens: 120 pt, or its placeholder at its font.
    private var minimumFieldWidth: CGFloat {
        let placeholder = (inputField.placeholderString ?? "") as NSString
        let text = ceil(placeholder.size(withAttributes: [.font: inputField.font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize)]).width)
        return min(width, max(120, text + 16))
    }

    /// The layout: tokens flow in rows, the field takes the rest of the last row (at least
    /// ``minimumFieldWidth``).
    private func frames() -> (tokens: [NSRect], field: NSRect, height: CGFloat) {
        var x: CGFloat = 0
        var y: CGFloat = 0
        let rowHeight = rowHeight
        let minimumFieldWidth = minimumFieldWidth
        var result: [NSRect] = []
        for token in tokens {
            let size = token.intrinsicContentSize
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + 4
            }
            result.append(NSRect(x: x, y: y + (rowHeight - size.height) / 2, width: size.width, height: size.height))
            x += size.width + 4
        }
        if x > 0, width - x < minimumFieldWidth {
            x = 0
            y += rowHeight + 4
        }
        let field = NSRect(x: x, y: y, width: width - x, height: rowHeight)
        return (result, field, y + rowHeight)
    }

    public override func layout() {
        super.layout()
        let layout = frames()
        for (token, frame) in zip(tokens, layout.tokens) { token.frame = frame }
        inputField.frame = layout.field
    }

    public override var intrinsicContentSize: NSSize { NSSize(width: width, height: frames().height) }

    /// The field and the tokens got the app text size: the rows take their new heights.
    public func dialogTextScaleDidChange(to factor: Double) {
        width = (designWidth * CGFloat(max(1, factor))).rounded()
        for token in tokens { token.invalidateIntrinsicContentSize() }
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    // MARK: Editing

    @objc private func commitInput(_ sender: NSTextField) {
        let name = sender.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        sender.stringValue = ""
        add(named: name)
    }

    /// Adds a tag by name (the registry's colour when it is known).
    public func add(named name: String) {
        let key = TagRef(name: name).normalizedName
        let known = knownTags.first { TagRef(name: $0.name).normalizedName == key }
            ?? tags.first { $0.id == key }?.tag
        onAdd?(known ?? FinderTag(name: name))
    }

    /// Removes a tag from every item.
    public func remove(_ name: String) {
        onRemove?(name)
    }

    @objc private func tokenPressed(_ sender: TagTokenButton) {
        guard let menu = menu(for: sender.tag_) else { return }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 2), in: sender)
    }

    /// The token menu: Add to All Items (mixed tokens) and Remove; with several items Remove
    /// reads "Remove from All Items" (MAC-G026).
    func menu(for tag: PropertiesTag) -> NSMenu? {
        let menu = NSMenu()
        if tag.isMixed {
            let add = NSMenuItem(title: loc("properties.tags.addToAll"), action: #selector(addToAll(_:)), keyEquivalent: "")
            add.target = self
            add.representedObject = tag.tag.name
            menu.addItem(add)
        }
        let removeTitle = tag.total > 1 ? loc("properties.tags.removeFromAll") : loc("properties.tags.remove")
        let remove = NSMenuItem(title: removeTitle, action: #selector(removeFromMenu(_:)), keyEquivalent: "")
        remove.target = self
        remove.representedObject = tag.tag.name
        menu.addItem(remove)
        return menu
    }

    @objc private func addToAll(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String, let tag = tags.first(where: { $0.tag.name == name }) else { return }
        onAdd?(tag.tag)
    }

    @objc private func removeFromMenu(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        remove(name)
    }

    public func control(_ control: NSControl, textView: NSTextView, completions words: [String], forPartialWordRange charRange: NSRange,
                        indexOfSelectedItem index: UnsafeMutablePointer<Int>) -> [String] {
        let typed = (textView.string as NSString).substring(with: charRange).lowercased()
        let present = Set(tags.map(\.id))
        return knownTags.map(\.name).filter { $0.lowercased().hasPrefix(typed) && !present.contains(TagRef(name: $0).normalizedName) }
    }
}

/// One tag token: a colour dot and the name in a capsule; dashed when only some items carry it.
public final class TagTokenButton: NSButton {
    /// The tag with its count.
    public let tag_: PropertiesTag
    /// Called by ⌫ / ⌦ while the token has the focus.
    var onDelete: (() -> Void)?
    /// The token's menu (the AX show-menu action).
    var menuProvider: (() -> NSMenu?)?

    init(tag: PropertiesTag) {
        tag_ = tag
        super.init(frame: .zero)
        title = tag.tag.name
        isBordered = false
        setButtonType(.momentaryChange)
        font = .systemFont(ofSize: NSFont.smallSystemFontSize + 1)
        focusRingType = .default
        setAccessibilityRole(.button)
        setAccessibleName(tag.tag.name)
        let countText = loc("properties.tags.mixed \(tag.count) \(tag.total)")
        if tag.isMixed {
            setAccessibilityValue(countText)
            toolTip = countText
        }
        setAccessibilityHelp(loc("properties.tags.tokenHelp"))
        setAccessibilityIdentifier("properties.tag.\(tag.tag.name)")
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    public override var intrinsicContentSize: NSSize {
        let text = (title as NSString).size(withAttributes: [.font: font ?? NSFont.systemFont(ofSize: NSFont.smallSystemFontSize + 1)])
        let dot: CGFloat = tag_.tag.color == .none ? 0 : 12
        // 20 pt at the design size; taller when the app text size grows the title (A11Y-G083).
        return NSSize(width: ceil(text.width) + 16 + dot, height: max(20, ceil(text.height) + 4))
    }

    public override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2)
        if tag_.isMixed {
            NSColor.secondaryLabelColor.setStroke()
            path.lineWidth = 1
            path.setLineDash([3, 2], count: 2, phase: 0)
            path.stroke()
        } else {
            NSColor.quaternaryLabelColor.setFill()
            path.fill()
        }
        var x: CGFloat = 8
        if tag_.tag.color != .none {
            let dot = NSRect(x: x, y: (bounds.height - 8) / 2, width: 8, height: 8)
            (tag_.tag.color.systemColor ?? .systemGray).setFill()
            NSBezierPath(ovalIn: dot).fill()
            x += 12
        }
        let attributes: [NSAttributedString.Key: Any] = [.font: font ?? NSFont.systemFont(ofSize: NSFont.smallSystemFontSize + 1), .foregroundColor: NSColor.labelColor]
        let size = (title as NSString).size(withAttributes: attributes)
        (title as NSString).draw(at: NSPoint(x: x, y: (bounds.height - size.height) / 2), withAttributes: attributes)
    }

    public override func drawFocusRingMask() {
        NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()
    }

    public override var focusRingMaskBounds: NSRect { bounds }

    public override func keyDown(with event: NSEvent) {
        if event.keyCode == 51 || event.keyCode == 117 {
            onDelete?()
            return
        }
        super.keyDown(with: event)
    }

    public override func accessibilityPerformShowMenu() -> Bool {
        guard let menu = menuProvider?() else { return false }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: bounds.height + 2), in: self)
        return true
    }
}
