import AppKit
import ExplorerCore
import Foundation

/// The label, spoken alternatives, help and tooltip of an actionable element (A11Y-G060).
///
/// The accessibility label **starts with** the visible text, or with the tooltip title for
/// icon-only controls (WCAG 2.5.3), so "Click <name>" in Voice Control works and "Show names"
/// shows what the tooltip says. Tooltip and label come from the same catalog key.
public struct AccessibleControlLabel: Hashable, Sendable {
    /// The accessibility label (= the tooltip title).
    public var label: String
    /// Short spoken alternatives for Voice Control, most important first (label included).
    public var inputLabels: [String]
    /// The accessibility help ("Up to Users").
    public var help: String?

    /// A label; `inputLabels` default to the label alone.
    public init(label: String, inputLabels: [String]? = nil, help: String? = nil) {
        self.label = label
        var inputs = inputLabels ?? [label]
        if inputs.first != label { inputs.insert(label, at: 0) }
        var seen = Set<String>()
        self.inputLabels = inputs.filter { !$0.isEmpty && seen.insert($0).inserted }
        self.help = help
    }

    /// The label of a command-backed control: the catalog title without its ellipsis.
    public init(command: CommandID, title: CommandDescriptor.TitleSelection? = nil, inputLabels: [String] = [], help: String? = nil) {
        let text = CommandCatalog.descriptor(for: command)?.title(for: title ?? .standard) ?? command.rawValue
        self.init(label: Self.removingEllipsis(text), inputLabels: [Self.removingEllipsis(text)] + inputLabels, help: help)
    }

    /// The label of a command-bar button: its Appendix A command-bar label ("Sort", "View",
    /// "Details") without an ellipsis.
    public init(commandBarButton command: CommandID, inputLabels: [String] = []) {
        let text = Self.removingEllipsis(CommandBarLayout.label(for: command))
        self.init(label: text, inputLabels: [text] + inputLabels)
    }

    /// The tooltip "Label (shortcut)".
    public func toolTip(shortcut: KeyShortcut?, formatter: KeyEquivalentFormatter) -> String {
        formatter.tooltip(title: label, shortcut: shortcut)
    }

    /// Whether `label` satisfies label-in-name for an element showing `visibleText` (or, for
    /// icon-only controls, the tooltip title).
    public static func satisfiesLabelInName(label: String, visibleText: String) -> Bool {
        let visible = removingEllipsis(visibleText).trimmingCharacters(in: .whitespaces)
        guard !label.isEmpty else { return false }
        guard !visible.isEmpty else { return true }
        return label.lowercased().hasPrefix(visible.lowercased())
    }

    /// A title without a trailing "…" (and the no-break space German puts before it).
    public static func removingEllipsis(_ title: String) -> String {
        var text = title
        if text.hasSuffix("…") { text.removeLast() }
        while let last = text.last, last == " " || last == "\u{00A0}" { text.removeLast() }
        return text
    }

    // MARK: Standard icon-only controls (A11Y-G060)

    /// Back / Zurück.
    public static var back: AccessibleControlLabel { AccessibleControlLabel(command: .goBack) }
    /// Forward / Vorwärts.
    public static var forward: AccessibleControlLabel { AccessibleControlLabel(command: .goForward) }
    /// Up / Nach oben, help "Up to Users" / „Nach oben zu Benutzer“; alternatives ["Up", "Parent Folder"].
    public static func up(parentName: String?) -> AccessibleControlLabel {
        AccessibleControlLabel(command: .goUp, inputLabels: [loc("design.control.parentFolder")],
                               help: parentName.map { loc("design.control.up.help \($0)") })
    }
    /// Refresh / Aktualisieren.
    public static var refresh: AccessibleControlLabel { AccessibleControlLabel(command: .viewRefresh) }
    /// "…" See more / Mehr anzeigen; alternatives ["See More", "More"].
    public static var seeMore: AccessibleControlLabel {
        AccessibleControlLabel(command: .viewSeeMore, inputLabels: [loc("design.control.more")])
    }
    /// "+" New Tab / Neuer Tab.
    public static var newTab: AccessibleControlLabel { AccessibleControlLabel(command: .tabNew) }
    /// "×" Close Tab / Tab schließen, help "Close Downloads" / „„Downloads“ schließen“;
    /// alternatives ["Close Tab", "Close"].
    public static func closeTab(tabName: String) -> AccessibleControlLabel {
        AccessibleControlLabel(command: .tabClose, inputLabels: [loc("design.control.close")], help: loc("design.control.closeTab.help \(tabName)"))
    }
    /// Scroll Tabs Left / Tabs nach links blättern.
    public static var scrollTabsLeft: AccessibleControlLabel { AccessibleControlLabel(label: loc("design.control.scrollTabsLeft")) }
    /// Scroll Tabs Right / Tabs nach rechts blättern.
    public static var scrollTabsRight: AccessibleControlLabel { AccessibleControlLabel(label: loc("design.control.scrollTabsRight")) }
    /// Eject / Auswerfen.
    public static var eject: AccessibleControlLabel { AccessibleControlLabel(command: .driveEject) }
    /// Preview Pane / Vorschaubereich.
    public static var previewPane: AccessibleControlLabel { AccessibleControlLabel(command: .viewPreviewPane) }
    /// Details Pane / Detailbereich.
    public static var detailsPane: AccessibleControlLabel { AccessibleControlLabel(command: .viewDetailsPane) }
    /// Breadcrumb chevron "Subfolders of Users" / „Unterordner von Benutzer“.
    public static func subfolders(of name: String) -> AccessibleControlLabel {
        AccessibleControlLabel(label: loc("design.control.subfolders \(name)"))
    }
    /// Breadcrumb overflow "Show hidden path components" / „Ausgeblendete Pfadelemente anzeigen“.
    public static var hiddenPathComponents: AccessibleControlLabel { AccessibleControlLabel(label: loc("design.control.hiddenPathComponents")) }
    /// A breadcrumb segment: the segment name.
    public static func breadcrumbSegment(_ name: String) -> AccessibleControlLabel { AccessibleControlLabel(label: name) }
    /// The search field "Search Downloads" / „Downloads durchsuchen“.
    public static func search(scopeName: String) -> AccessibleControlLabel { AccessibleControlLabel(label: loc("design.control.search \(scopeName)")) }
    /// Clear search "Clear" / „Löschen“.
    public static var clearSearch: AccessibleControlLabel { AccessibleControlLabel(label: loc("design.control.clearSearch")) }
    /// Home section chevron "Collapse Recent" / „Zuletzt verwendet reduzieren“.
    public static func collapseSection(_ name: String) -> AccessibleControlLabel { AccessibleControlLabel(label: loc("design.control.collapseSection \(name)")) }
    /// Home section chevron "Expand Recent" / „Zuletzt verwendet erweitern“.
    public static func expandSection(_ name: String) -> AccessibleControlLabel { AccessibleControlLabel(label: loc("design.control.expandSection \(name)")) }
    /// A command-bar button: the Appendix A command-bar label.
    public static func commandBar(_ command: CommandID) -> AccessibleControlLabel { AccessibleControlLabel(commandBarButton: command) }
}

/// An icon-only (or icon-and-label) button with label-in-name, minimum hit area, hover
/// highlight, keyboard focus ring, Show Borders and Increase Contrast support (A11Y-G046,
/// A11Y-G048, A11Y-G060, A11Y-G066, A11Y-G091).
///
/// - The accessibility label and the tooltip title come from one ``AccessibleControlLabel``;
///   `accessibilityUserInputLabels` gets the short alternatives.
/// - The hit area and the accessibility frame are at least 20 × 20 pt
///   (``Metrics/minimumHitTarget``) even when the glyph is smaller.
/// - With Show Borders (macOS 26.1+) a 1-pt border is drawn; hover and the pressed state draw
///   ``Theme/buttonHoverFill`` and ``Theme/buttonPressedFill``.
/// - Keyboard focus follows the system rules: ⇥ reaches the button only with Keyboard
///   navigation on (A11Y-G047). ``takesFocusWithoutKeyboardNavigation`` lets F6 and arrow keys
///   focus it in every mode (chrome buttons that are F6 stops) while ⇥ still skips it with
///   Keyboard navigation off; subclasses that override `acceptsFirstResponder` get the same
///   ⇥ rule from ``canBecomeKeyView``.
@MainActor
open class AccessibleButton: NSButton {
    /// The label, alternatives and help.
    public var controlLabel: AccessibleControlLabel {
        didSet { applyLabel() }
    }

    /// The binding shown in the tooltip ("Cut (⌘X)").
    public var shortcut: KeyShortcut? {
        didSet { applyLabel() }
    }

    /// Formats the tooltip shortcut (fn prefix).
    public var shortcutFormatter = KeyEquivalentFormatter(usesStandardFunctionKeys: false) {
        didSet { applyLabel() }
    }

    /// Draw a 1-pt border (Show Borders).
    public var showsBorder = false {
        didSet { if showsBorder != oldValue { needsDisplay = true } }
    }

    /// The smallest hit area edge.
    public var minimumHitTarget: CGFloat = Metrics.minimumHitTarget {
        didSet { invalidateIntrinsicContentSize() }
    }

    /// Whether the pointer is over the button.
    public private(set) var isHovered = false

    /// Whether the button accepts first responder even with Keyboard navigation off (F6 stops,
    /// arrow-key focus in bars); ⇥ still follows Keyboard navigation (``canBecomeKeyView``).
    public var takesFocusWithoutKeyboardNavigation = false

    /// Whether System Settings ▸ Keyboard ▸ Keyboard navigation is on: the ``environment``'s
    /// value, else the system's.
    public var isKeyboardNavigationEnabled: Bool {
        environment?.snapshot.fullKeyboardAccessEnabled ?? NSApp?.isFullKeyboardAccessEnabled ?? false
    }

    private(set) var hoverTracker: HoverTracker?
    private var environmentTracker: ObservationTracker?

    /// The accessibility environment (Show Borders).
    public var environment: AccessibilityEnvironment? {
        didSet { observeEnvironment() }
    }

    /// An icon-only button with an SF Symbol.
    public init(symbolName: String, label: AccessibleControlLabel, target: AnyObject? = nil, action: Selector? = nil) {
        controlLabel = label
        super.init(frame: NSRect(x: 0, y: 0, width: Metrics.preferredHitTarget, height: Metrics.preferredHitTarget))
        image = SymbolCatalog.image(symbolName, accessibilityDescription: label.label)
        imagePosition = .imageOnly
        title = ""
        self.target = target
        self.action = action
        configure()
    }

    /// A button with an SF Symbol and a visible title.
    public init(symbolName: String?, title: String, label: AccessibleControlLabel? = nil, target: AnyObject? = nil, action: Selector? = nil) {
        controlLabel = label ?? AccessibleControlLabel(label: title)
        super.init(frame: NSRect(x: 0, y: 0, width: Metrics.preferredHitTarget, height: Metrics.preferredHitTarget))
        if let symbolName {
            image = SymbolCatalog.image(symbolName)
            imagePosition = .imageLeading
        }
        self.title = title
        self.target = target
        self.action = action
        configure()
    }

    public required init?(coder: NSCoder) {
        controlLabel = AccessibleControlLabel(label: "")
        super.init(coder: coder)
        configure()
    }

    private func configure() {
        isBordered = false
        bezelStyle = .toolbar
        focusRingType = .default
        setButtonType(.momentaryChange)
        // An explicit role: macOS 26 buttons draw through a hosted control whose role AppKit
        // reports as unknown until the window is on screen (subclasses set their own roles).
        setAccessibilityRole(.button)
        hoverTracker = HoverTracker(view: self)
        hoverTracker?.onChange = { [weak self] hovered in
            self?.isHovered = hovered
            self?.needsDisplay = true
        }
        applyLabel()
    }

    private func applyLabel() {
        setAccessibilityLabel(controlLabel.label)
        setAccessibilityUserInputLabels(controlLabel.inputLabels)
        setAccessibilityHelp(controlLabel.help)
        toolTip = controlLabel.toolTip(shortcut: shortcut, formatter: shortcutFormatter)
    }

    open override var acceptsFirstResponder: Bool {
        takesFocusWithoutKeyboardNavigation ? isEnabled : super.acceptsFirstResponder
    }

    /// ⇥ and ⇧⇥ stop at the button only with Keyboard navigation on (A11Y-G047), also when it
    /// accepts first responder for F6 and arrow keys.
    open override var canBecomeKeyView: Bool {
        guard isKeyboardNavigationEnabled else { return false }
        return super.canBecomeKeyView
    }

    open override var intrinsicContentSize: NSSize {
        let size = super.intrinsicContentSize
        return NSSize(width: max(size.width, minimumHitTarget), height: max(size.height, minimumHitTarget))
    }

    /// The hit area: the bounds grown to the minimum target, centred.
    public var hitRect: NSRect { Metrics.hitRect(for: bounds, minimum: minimumHitTarget) }

    open override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, let superview else { return super.hitTest(point) }
        let local = convert(point, from: superview)
        return hitRect.contains(local) ? self : nil
    }

    open override func accessibilityFrame() -> NSRect {
        guard let window else { return super.accessibilityFrame() }
        return window.convertToScreen(convert(hitRect, to: nil))
    }

    open override func updateTrackingAreas() {
        super.updateTrackingAreas()
        hoverTracker?.install()
    }

    open override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 5, yRadius: 5)
        if isEnabled, isHighlighted || isHovered {
            (isHighlighted ? Theme.buttonPressedFill : Theme.buttonHoverFill).setFill()
            shape.fill()
        }
        super.draw(dirtyRect)
        if showsBorder {
            Theme.buttonBorder.setStroke()
            shape.lineWidth = Metrics.buttonBorderWidth
            shape.stroke()
        }
    }

    private func observeEnvironment() {
        environmentTracker?.invalidate()
        guard let environment else { return }
        environmentTracker = ObservationTracker.track { [weak self] in
            self?.showsBorder = environment.showsButtonBorders
        }
    }
}
