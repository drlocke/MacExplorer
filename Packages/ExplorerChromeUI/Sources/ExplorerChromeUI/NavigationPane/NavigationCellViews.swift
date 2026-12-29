import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// The sizes of a navigation-pane row for the system "Sidebar icon size" (A11Y-G082): the
/// table's effective row size style, at least the app's text scale.
nonisolated struct NavigationRowMetrics: Hashable, Sendable {
    /// The title font size.
    var fontSize: CGFloat
    /// The icon edge.
    var iconSize: CGFloat
    /// The SF Symbol point size of known locations.
    var symbolPointSize: CGFloat

    /// The metrics of a row size style and a text scale.
    static func metrics(for style: NSTableView.RowSizeStyle, textScale: Double = 1) -> NavigationRowMetrics {
        let base: NavigationRowMetrics = switch style {
        case .small: NavigationRowMetrics(fontSize: 12, iconSize: 16, symbolPointSize: 13)
        case .large: NavigationRowMetrics(fontSize: 15, iconSize: 22, symbolPointSize: 17)
        default: NavigationRowMetrics(fontSize: 13, iconSize: 18, symbolPointSize: 15)
        }
        let scale = max(1, textScale)
        return NavigationRowMetrics(fontSize: (base.fontSize * scale).rounded(), iconSize: (base.iconSize * scale).rounded(),
                                    symbolPointSize: (base.symbolPointSize * scale).rounded())
    }
}

/// How a cell presents its node (the pane's settings and the row's state).
@MainActor
struct NavigationCellContext {
    /// `navigation.pane.iconStyle`.
    var iconStyle: AppSettings.NavigationPaneIconStyle
    /// `navigation.pane.alwaysShowAvailabilityStatus`.
    var alwaysShowsAvailability: Bool
    /// Whether the pointer is over the row.
    var isHovered: Bool
    /// Whether the row is selected.
    var isSelected: Bool
    /// Whether the row is the tab's current location.
    var isCurrent: Bool
    /// Whether the volume is being ejected.
    var isEjecting: Bool
    /// Whether the volume is encrypted (lock overlay).
    var isEncrypted: Bool
    /// The eject button's label and state.
    var ejectLabel: String?
    var canEject: Bool
    /// The accessibility value of the row.
    var accessibilityValue: String?
    /// Differentiate Without Colour (tag shapes).
    var differentiatesWithoutColor: Bool
    /// The row metrics.
    var metrics: NavigationRowMetrics
    /// The node's folder is cut (pending move): its icon is ghosted like cut items (OPS-002).
    var isCut = false
    /// The shortcut of a workspace, shown at the trailing edge (TAB-085).
    var shortcut: String?
    /// The node's folder is shared over SMB from this Mac (the shared badge, PANE-016).
    var isSharedOnNetwork = false
}

/// The title of a node row. AppKit gives a table cell's `textField` the sidebar font of the
/// row size style whenever it sets the style or redisplays the row; the row keeps the font it
/// was configured with (the app's text size, the current location in semibold; A11Y-G081).
final class NavigationTitleField: NSTextField {
    /// The font the row shows; `nil` accepts any font.
    var rowFont: NSFont? {
        didSet { if let rowFont, super.font != rowFont { super.font = rowFont } }
    }

    override var font: NSFont? {
        get { super.font }
        set { super.font = rowFont ?? newValue }
    }
}

/// The cell of a node row (PANE-016, PANE-038, DEV-009, DEV-103, MAC-G020): icon with lock or
/// warning overlay, the name (truncating, the outline shows expansion tooltips), and at the
/// trailing edge the dimmed pin glyph, the cloud status glyph and the ⏏ button.
@MainActor
final class NavigationCellView: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("navigationPane.node")

    let iconView = NSImageView()
    let badgeView = NSImageView()
    let titleField = NavigationTitleField(labelWithString: "")
    let pinGlyph = NSImageView()
    let shortcutLabel = NSTextField(labelWithString: "")
    let statusGlyph = NSImageView()
    let ejectButton: AccessibleButton
    let spinner = NSProgressIndicator()
    /// The node shown.
    private(set) var node: NavigationNode?
    /// The eject button's action.
    var onEject: ((NavigationNode) -> Void)?
    /// The custom actions of the row (VoiceOver).
    var accessibilityActions: [NSAccessibilityCustomAction] = []
    /// The icon load in flight.
    private var iconTask: Task<Void, Never>?
    private var iconGeneration = 0
    private var metrics = NavigationRowMetrics.metrics(for: .medium)
    private var showsStatus = false
    /// Whether the ejection spinner runs.
    private(set) var isSpinning = false
    /// The symbol of the overlay badge shown (`nil`: none).
    private(set) var badgeSymbol: String?

    /// What the loaded icon was made for.
    private struct IconKey: Equatable {
        var nodeID: String
        var symbolName: String?
        var url: URL
        var tagColor: TagColor?
        var style: AppSettings.NavigationPaneIconStyle
        var size: CGFloat
        var differentiatesWithoutColor: Bool
    }

    private var loadedIconKey: IconKey?

    override init(frame frameRect: NSRect) {
        ejectButton = AccessibleButton(symbolName: "eject.fill", label: .eject)
        super.init(frame: frameRect)
        identifier = Self.identifier
        imageView = iconView
        textField = titleField
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.setAccessibilityElement(false)
        badgeView.imageScaling = .scaleProportionallyUpOrDown
        badgeView.setAccessibilityElement(false)
        titleField.lineBreakMode = .byTruncatingTail
        titleField.cell?.truncatesLastVisibleLine = true
        titleField.setAccessibilityElement(false)
        pinGlyph.image = SymbolCatalog.image("pin.fill", pointSize: 10)
        pinGlyph.contentTintColor = .tertiaryLabelColor
        pinGlyph.setAccessibilityElement(false)
        shortcutLabel.textColor = .tertiaryLabelColor
        shortcutLabel.isHidden = true
        shortcutLabel.setAccessibilityElement(false)
        statusGlyph.contentTintColor = .secondaryLabelColor
        statusGlyph.setAccessibilityElement(false)
        ejectButton.contentTintColor = .secondaryLabelColor
        ejectButton.image = SymbolCatalog.image("eject.fill", accessibilityDescription: nil, pointSize: 11)
        ejectButton.target = self
        ejectButton.action = #selector(eject(_:))
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        spinner.setAccessibilityElement(false)
        for view in [iconView, badgeView, titleField, shortcutLabel, pinGlyph, statusGlyph, ejectButton, spinner] { addSubview(view) }
        setAccessibilityElement(true)
        setAccessibilityRole(.cell)
    }

    required init?(coder: NSCoder) {
        return nil
    }

    isolated deinit {
        iconTask?.cancel()
    }

    override var rowSizeStyle: NSTableView.RowSizeStyle {
        didSet { if rowSizeStyle != oldValue { needsLayout = true } }
    }

    /// Shows a node.
    func configure(_ node: NavigationNode, context: NavigationCellContext, icons: any LocationIconProviding) {
        // The icon depends on the node, the icon style, the row size and Differentiate Without
        // Colour (tag shapes): any change loads it again (PANE-016, A11Y-G082).
        let iconKey = IconKey(nodeID: node.id, symbolName: node.symbolName, url: node.item.url, tagColor: node.tagColor, style: context.iconStyle,
                              size: context.metrics.iconSize, differentiatesWithoutColor: context.differentiatesWithoutColor)
        let changedNode = iconKey != loadedIconKey
        loadedIconKey = iconKey
        self.node = node
        metrics = context.metrics
        let titleFont = context.isCurrent ? NSFont.systemFont(ofSize: metrics.fontSize, weight: .semibold) : NSFont.systemFont(ofSize: metrics.fontSize)
        let titleColor: NSColor = node.isAvailable && node.status != .disconnected && node.kind != .saveWorkspace && node.kind != .newServer ? .labelColor : .secondaryLabelColor
        titleField.rowFont = titleFont
        titleField.font = titleFont
        titleField.textColor = titleColor
        titleField.attributedStringValue = Self.title(node, font: titleFont, color: titleColor)
        iconView.alphaValue = node.isAvailable && node.status != .disconnected && !context.isCut ? 1 : 0.5
        if changedNode || iconView.image == nil { loadIcon(for: node, context: context, icons: icons) }
        applyTint(for: node, context: context)
        // Overlays: warning for missing pins, lock for encrypted volumes, the shared badge of
        // folders shared over SMB from this Mac (PANE-016).
        let badge: (symbol: String, pointSize: CGFloat, color: NSColor)? = if !node.isAvailable {
            ("exclamationmark.triangle.fill", 9, .systemYellow)
        } else if context.isEncrypted {
            ("lock.fill", 8, .secondaryLabelColor)
        } else if node.status == .disconnected {
            ("xmark.circle.fill", 9, .systemRed)
        } else if context.isSharedOnNetwork {
            (Self.sharedBadgeSymbol, 8, .secondaryLabelColor)
        } else {
            nil
        }
        badgeSymbol = badge?.symbol
        if let badge {
            badgeView.image = SymbolCatalog.image(badge.symbol, pointSize: badge.pointSize)
            badgeView.contentTintColor = badge.color
        }
        badgeView.isHidden = badge == nil
        pinGlyph.isHidden = !node.isPinned
        shortcutLabel.isHidden = context.shortcut == nil
        shortcutLabel.stringValue = context.shortcut ?? ""
        shortcutLabel.font = NSFont.systemFont(ofSize: max(10, metrics.fontSize - 2))
        statusGlyph.contentTintColor = .secondaryLabelColor
        if let reachability = node.reachability {
            // The symbols differ in shape; the color only repeats them (SRV-008).
            statusGlyph.image = SymbolCatalog.image(reachability.symbolName, pointSize: 11)
            statusGlyph.contentTintColor = Theme.reachability(reachability)
            showsStatus = true
        } else if let symbol = NavigationNodeFacts.cloudStatusSymbol(of: node) {
            statusGlyph.image = SymbolCatalog.image(symbol, pointSize: 11)
            showsStatus = NavigationNodeFacts.showsStatusWithoutHover(node, alwaysShows: context.alwaysShowsAvailability) || context.isHovered
        } else {
            showsStatus = false
        }
        statusGlyph.isHidden = !showsStatus
        // The ⏏ button shows on hover and on the selected row; it stays an accessibility element.
        let ejectable = node.isEjectable
        ejectButton.isHidden = !ejectable || context.isEjecting
        ejectButton.alphaValue = (context.isHovered || context.isSelected || context.isEjecting) ? 1 : 0.001
        ejectButton.isEnabled = context.canEject
        if let label = context.ejectLabel {
            ejectButton.controlLabel = AccessibleControlLabel(label: label, inputLabels: [label, AccessibleControlLabel.eject.label])
        }
        ejectButton.setAccessibilityIdentifier("navigationPane.eject.\(AccessibilityIdentifier.stableHash(node.id))")
        isSpinning = context.isEjecting
        if isSpinning { spinner.startAnimation(nil) } else { spinner.stopAnimation(nil) }
        // The path of folders, the capacity of volumes, the path of a missing pin (PANE-038).
        toolTip = node.toolTip
        setAccessibilityLabel(node.title)
        setAccessibilityValue(context.accessibilityValue)
        setAccessibilityHelp(node.toolTip)
        setAccessibilityIdentifier(AccessibilityIdentifier.navigationPaneNode(pathHash: AccessibilityIdentifier.stableHash(node.id)))
        setAccessibilityCustomActions(accessibilityActions)
        needsLayout = true
    }

    /// The badge of folders shared over SMB from this Mac (PANE-016).
    static let sharedBadgeSymbol = "person.2.fill"

    /// The row's name: a localized system name ("Schreibtisch" for Desktop) carries the UI
    /// language as its accessibility language so VoiceOver speaks it in that language; file
    /// names keep the voice's own language (A11Y-G019).
    static func title(_ node: NavigationNode, font: NSFont, color: NSColor) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: paragraph]
        if node.title == node.item.displayName, let language = ItemSpeechFormatter.nameLanguage(of: node.item) {
            attributes[.accessibilityLanguage] = language
        }
        return NSAttributedString(string: node.title, attributes: attributes)
    }

    /// The accessibility language of the shown name (`nil`: the voice's own, tests).
    var titleLanguage: String? {
        let title = titleField.attributedStringValue
        guard title.length > 0 else { return nil }
        return title.attribute(.accessibilityLanguage, at: 0, effectiveRange: nil) as? String
    }


    private func applyTint(for node: NavigationNode, context: NavigationCellContext) {
        let usesSymbol = Self.usesSymbol(node, style: context.iconStyle)
        iconView.contentTintColor = usesSymbol && node.tagColor == nil && node.kind != .tag ? .controlAccentColor : nil
    }

    /// Whether a node draws an SF Symbol (known locations with the `symbols` style, tags) rather
    /// than its file-system icon.
    static func usesSymbol(_ node: NavigationNode, style: AppSettings.NavigationPaneIconStyle) -> Bool {
        switch node.kind {
        case .server, .serverGroup, .serverWay, .newServer, .tag, .allTags, .tags, .workspace, .saveWorkspace, .home, .gallery, .network, .networkHost, .networkShare, .thisMac, .trash, .libraries, .library,
             .quickAccessGroup, .systemSettings, .device:
            return true
        default:
            return style == .symbols
        }
    }

    private func loadIcon(for node: NavigationNode, context: NavigationCellContext, icons: any LocationIconProviding) {
        iconTask?.cancel()
        iconGeneration += 1
        let generation = iconGeneration
        let size = metrics.iconSize
        if node.kind == .tag || (node.kind == .pin && node.tagColor != nil) {
            iconView.image = Self.tagImage(color: node.tagColor ?? .none, diameter: (size * 0.62).rounded(), canvas: size,
                                           differentiatesWithoutColor: context.differentiatesWithoutColor)
            return
        }
        let symbol = node.symbolName ?? (node.item.kind == .volume ? "externaldrive" : "folder")
        let symbolImage = SymbolCatalog.image(symbol, accessibilityDescription: nil, pointSize: metrics.symbolPointSize)
        symbolImage.isTemplate = true
        iconView.image = symbolImage
        guard !Self.usesSymbol(node, style: context.iconStyle), node.item.kind != .virtual, !VirtualItems.isVirtual(node.item) else { return }
        let url = node.item.url
        let appearance = effectiveAppearance
        iconTask = Task { [weak self] in
            let image = await icons.folderIcon(for: url, pointSize: size, appearance: appearance, badges: [])
            guard let self, !Task.isCancelled, generation == self.iconGeneration, let image else { return }
            self.iconView.image = image
            self.iconView.contentTintColor = nil
        }
    }

    /// A tag dot: filled in the tag's colour, an outline for colourless tags, one shape per
    /// colour with Differentiate Without Colour (A11Y-G092).
    static func tagImage(color: TagColor, diameter: CGFloat, canvas: CGFloat, differentiatesWithoutColor: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: canvas, height: canvas), flipped: false) { rect in
            let dot = NSRect(x: (rect.width - diameter) / 2, y: (rect.height - diameter) / 2, width: diameter, height: diameter)
            if color == .none {
                NSColor.secondaryLabelColor.setStroke()
                let ring = NSBezierPath(ovalIn: dot.insetBy(dx: 0.75, dy: 0.75))
                ring.lineWidth = 1.5
                ring.stroke()
                return true
            }
            let path = differentiatesWithoutColor ? TagDotShape(color).path(in: dot) : NSBezierPath(ovalIn: dot)
            (color.systemColor ?? .secondaryLabelColor).setFill()
            path.fill()
            return true
        }
        image.isTemplate = false
        return image
    }

    override func layout() {
        super.layout()
        let height = bounds.height
        let icon = metrics.iconSize
        let iconFrame = NSRect(x: 2, y: ((height - icon) / 2).rounded(), width: icon, height: icon)
        iconView.frame = mirroredIfNeeded(iconFrame)
        let badge = (icon * 0.55).rounded()
        badgeView.frame = mirroredIfNeeded(NSRect(x: iconFrame.maxX - badge * 0.7, y: iconFrame.minY - 1, width: badge, height: badge))
        var trailing = bounds.width - 2
        func placeTrailing(_ view: NSView, width: CGFloat, height viewHeight: CGFloat) {
            guard !view.isHidden else { return }
            trailing -= width
            view.frame = mirroredIfNeeded(NSRect(x: trailing, y: ((height - viewHeight) / 2).rounded(), width: width, height: viewHeight))
            trailing -= 4
        }
        placeTrailing(ejectButton, width: 20, height: 20)
        if isSpinning { placeTrailing(spinner, width: 14, height: 14) }
        placeTrailing(statusGlyph, width: 14, height: 14)
        placeTrailing(pinGlyph, width: 12, height: 12)
        let shortcutSize = shortcutLabel.intrinsicContentSize
        // A narrow pane shows the name rather than the shortcut.
        if !shortcutLabel.isHidden, trailing > 150 { placeTrailing(shortcutLabel, width: ceil(shortcutLabel.fittingTextWidth) + 4, height: ceil(shortcutSize.height)) } else { shortcutLabel.frame = .zero }
        let titleX = iconFrame.maxX + 6
        let titleHeight = ceil(titleField.intrinsicContentSize.height)
        titleField.frame = mirroredIfNeeded(NSRect(x: titleX, y: ((height - titleHeight) / 2).rounded(), width: max(0, trailing - titleX), height: titleHeight))
    }

    /// Whether the title is truncated (the outline shows the full name as tooltip).
    var isTitleTruncated: Bool {
        titleField.fittingTextWidth > titleField.bounds.width + 0.5
    }

    @objc private func eject(_ sender: Any?) {
        guard let node else { return }
        onEject?(node)
    }

    /// The eject button as a separate accessibility child (PANE-038).
    override func accessibilityChildren() -> [Any]? {
        ejectButton.isHidden ? [] : [ejectButton]
    }
}

/// A separator row (PANE-002): a thin line with space above and below; never selectable.
@MainActor
final class NavigationSeparatorView: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("navigationPane.separator")
    private let line = NSBox()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        identifier = Self.identifier
        line.boxType = .separator
        addSubview(line)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) {
        return nil
    }

    override func layout() {
        super.layout()
        line.frame = NSRect(x: 4, y: (bounds.height / 2).rounded(), width: max(0, bounds.width - 8), height: 1)
    }
}

/// A section heading ("Cloud", "Quick access", "Locations", "Tags"; headings style): a level-1
/// accessibility heading that expands and collapses its section (PANE-002, A11Y-G007). The
/// heading of the servers has a + button (SRV-001).
@MainActor
final class NavigationHeadingView: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("navigationPane.heading")
    /// `NSAccessibilityHeadingRole`.
    static let headingRole = NSAccessibility.Role(rawValue: "AXHeading")
    /// `NSAccessibilityHeadingLevelAttribute`.
    nonisolated static let headingLevelAttribute = "AXHeadingLevel"
    /// Navigation-pane sections are level-1 headings.
    nonisolated static let headingLevel = 1

    let titleField = NSTextField(labelWithString: "")
    /// Adds an entry to the section; hidden without ``onAdd``.
    let addButton = AccessibleButton(symbolName: "plus", label: AccessibleControlLabel(command: .serverNew))
    /// Folds and unfolds the section. AppKit's own button of group rows shows only under the
    /// pointer, so a folded section would look empty, and it would lie on the + button.
    let disclosureButton = NSButton()
    /// What the disclosure button does.
    var onToggle: (() -> Void)?
    /// What the + button does.
    var onAdd: (() -> Void)? {
        didSet {
            addButton.isHidden = onAdd == nil
            needsLayout = true
        }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        identifier = Self.identifier
        // Not the `textField` outlet: AppKit dims that one in group rows as soon as they are inserted
        // later, and the headings would differ.
        addButton.image = SymbolCatalog.image("plus", accessibilityDescription: nil, pointSize: 11)
        addButton.contentTintColor = .secondaryLabelColor
        addButton.toolTip = addButton.controlLabel.label
        addButton.target = self
        addButton.action = #selector(add(_:))
        addButton.isHidden = true
        addSubview(addButton)
        disclosureButton.isBordered = false
        disclosureButton.imagePosition = .imageOnly
        disclosureButton.contentTintColor = .secondaryLabelColor
        disclosureButton.refusesFirstResponder = true
        disclosureButton.target = self
        disclosureButton.action = #selector(toggle(_:))
        // The heading itself says whether it is expanded.
        disclosureButton.setAccessibilityElement(false)
        addSubview(disclosureButton)
        titleField.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
        titleField.textColor = .secondaryLabelColor
        titleField.lineBreakMode = .byTruncatingTail
        titleField.setAccessibilityElement(false)
        addSubview(titleField)
        setAccessibilityElement(true)
        setAccessibilityRole(Self.headingRole)
    }

    required init?(coder: NSCoder) {
        return nil
    }

    /// The custom actions of the heading (VoiceOver).
    var accessibilityActions: [NSAccessibilityCustomAction] = [] {
        didSet { setAccessibilityCustomActions(accessibilityActions) }
    }

    /// Shows a heading.
    func configure(title: String, isExpanded: Bool) {
        titleField.stringValue = title
        disclosureButton.image = SymbolCatalog.image(isExpanded ? "chevron.down" : "chevron.forward", accessibilityDescription: nil, pointSize: 10)
        setAccessibilityLabel(title)
        setAccessibilityExpanded(isExpanded)
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let height = ceil(titleField.intrinsicContentSize.height)
        let button: CGFloat = 20, y = ((bounds.height - button) / 2).rounded()
        // The chevron stands below the pins of Quick access, the + button before it.
        let disclosure = bounds.width - button - 11
        let trailing = addButton.isHidden ? disclosure : disclosure - button
        titleField.frame = mirroredIfNeeded(NSRect(x: 2, y: ((bounds.height - height) / 2).rounded(), width: max(0, trailing - 2), height: height))
        // A long title in a narrow pane shows in full under the pointer (PANE-165).
        titleField.toolTip = titleField.intrinsicContentSize.width > titleField.frame.width ? titleField.stringValue : nil
        disclosureButton.frame = mirroredIfNeeded(NSRect(x: disclosure, y: y, width: button, height: button))
        addButton.frame = mirroredIfNeeded(NSRect(x: disclosure - button, y: y, width: button, height: button))
    }

    @objc private func add(_ sender: Any?) { onAdd?() }

    @objc private func toggle(_ sender: Any?) { onToggle?() }

    override func accessibilityChildren() -> [Any]? { addButton.isHidden ? [] : [addButton] }

    /// The heading level (`NSAccessibilityHeadingLevelAttribute`); AppKit has no protocol method.
    @available(macOS, deprecated: 10.10)
    nonisolated override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if attribute.rawValue == Self.headingLevelAttribute { return Self.headingLevel }
        return super.accessibilityAttributeValue(attribute)
    }
}

/// The "Loading…" and access-denied rows under a folder (PANE-018).
@MainActor
final class NavigationPlaceholderView: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("navigationPane.placeholder")
    let titleField = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        identifier = Self.identifier
        textField = titleField
        titleField.textColor = .secondaryLabelColor
        titleField.lineBreakMode = .byTruncatingTail
        addSubview(titleField)
    }

    required init?(coder: NSCoder) {
        return nil
    }

    /// Shows a text.
    func configure(text: String, fontSize: CGFloat) {
        titleField.stringValue = text
        titleField.font = NSFontManager.shared.convert(NSFont.systemFont(ofSize: fontSize), toHaveTrait: .italicFontMask)
        setAccessibilityLabel(text)
    }

    override func layout() {
        super.layout()
        let height = ceil(titleField.intrinsicContentSize.height)
        titleField.frame = mirroredIfNeeded(NSRect(x: 2, y: ((bounds.height - height) / 2).rounded(), width: max(0, bounds.width - 4), height: height))
    }
}
