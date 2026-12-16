import AppKit
import ExplorerDesign
import Foundation

/// The layout constants of MacExplorer's sheets (HIG: 20 pt window margins, 8 pt between
/// related controls, 12–16 pt between groups, 64 pt alert icons).
public nonisolated enum DialogMetrics {
    /// The inset of the content from the window edges.
    public static let margin: CGFloat = 20
    /// The spacing between related controls.
    public static let spacing: CGFloat = 8
    /// The spacing between groups.
    public static let groupSpacing: CGFloat = 16
    /// The spacing between buttons of the button row.
    public static let buttonSpacing: CGFloat = 12
    /// The minimum width of push buttons.
    public static let minimumButtonWidth: CGFloat = 80
    /// The width of alert-style sheets.
    public static let sheetWidth: CGFloat = 480
    /// The icon edge of alert-style sheets.
    public static let iconSize: CGFloat = 64
    /// The icon edge of item summaries (error and delete sheets).
    public static let itemIconSize: CGFloat = 48
    /// The height of the choice buttons of "Replace or Skip Files".
    public static let commandLinkHeight: CGFloat = 52
    /// The edge of icon-only buttons (list +/−, lock, reveal): 24 pt where the layout allows
    /// it, never below the 20-pt minimum hit target (A11Y-G066).
    public static let iconButtonEdge: CGFloat = 24
}

/// The role of a dialog button (drawing, key equivalents, order).
public nonisolated enum DialogButtonRole: Hashable, Sendable {
    /// The default button (↩, accent colour, rightmost).
    case `default`
    /// The cancel button (⎋, ⌘.; left of the default button).
    case cancel
    /// A destructive button (red on macOS 26; never the default key equivalent unless stated).
    case destructive
    /// Any other button of the trailing group.
    case normal
    /// A button that opens something and keeps the dialog open (leading edge: Open Disk
    /// Utility, Open Privacy Settings …).
    case auxiliary
}

/// One button of a dialog.
public nonisolated struct DialogButtonSpec: Hashable, Sendable, Identifiable {
    /// The identifier reported when the button is chosen.
    public var id: String
    /// The localized title.
    public var title: String
    /// The role.
    public var role: DialogButtonRole
    /// The key equivalent; `nil` = derived from the role (↩ for default, ⎋ for cancel).
    public var keyEquivalent: DialogKeyEquivalent?
    /// The SF Symbol shown before the title ("Continue as Administrator" shows a lock).
    public var symbolName: String?
    /// The accessibility help (tooltip).
    public var help: String?

    /// A button.
    public init(id: String, title: String, role: DialogButtonRole = .normal, keyEquivalent: DialogKeyEquivalent? = nil,
                symbolName: String? = nil, help: String? = nil) {
        self.id = id
        self.title = title
        self.role = role
        self.keyEquivalent = keyEquivalent
        self.symbolName = symbolName
        self.help = help
    }

    /// The effective key equivalent.
    public var effectiveKeyEquivalent: DialogKeyEquivalent {
        if let keyEquivalent { return keyEquivalent }
        switch role {
        case .default: return .defaultAction
        case .cancel: return .cancel
        case .destructive, .normal, .auxiliary: return .none
        }
    }

    /// The buttons in macOS order from the leading to the trailing edge: auxiliary buttons first
    /// (they are placed at the leading edge), then the others in their given order, then Cancel,
    /// then the default button at the trailing edge (HIG).
    public static func macOrder(_ buttons: [DialogButtonSpec]) -> [DialogButtonSpec] {
        let auxiliary = buttons.filter { $0.role == .auxiliary }
        let others = buttons.filter { $0.role == .normal || $0.role == .destructive }
        let cancel = buttons.filter { $0.role == .cancel }
        let primary = buttons.filter { $0.role == .default }
        return auxiliary + others + cancel + primary
    }
}

/// A button of a dialog: remembers its identifier and draws a destructive or default look.
public final class DialogButton: NSButton {
    /// The specification.
    public private(set) var spec: DialogButtonSpec

    /// A push button for `spec`; `action` is called with the identifier.
    public init(spec: DialogButtonSpec, target: AnyObject?, action: Selector?) {
        self.spec = spec
        super.init(frame: .zero)
        bezelStyle = .push
        controlSize = .regular
        setButtonType(.momentaryPushIn)
        self.target = target
        self.action = action
        apply(spec)
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(greaterThanOrEqualToConstant: DialogMetrics.minimumButtonWidth).isActive = true
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    /// Updates the title, symbol, key equivalent and help.
    public func apply(_ spec: DialogButtonSpec) {
        self.spec = spec
        title = spec.title
        if let symbolName = spec.symbolName {
            image = SymbolCatalog.image(symbolName, accessibilityDescription: nil)
            imagePosition = .imageLeading
        } else {
            image = nil
            imagePosition = .noImage
        }
        hasDestructiveAction = spec.role == .destructive
        spec.effectiveKeyEquivalent.apply(to: self)
        toolTip = spec.help
        setAccessibilityHelp(spec.help)
        setAccessibilityIdentifier("dialog.button.\(spec.id)")
    }
}

/// The window of MacExplorer's own sheets and dialogs.
///
/// - Key equivalents first go to ``keyHandler`` (dialog-specific keys: "Replace or Skip Files"
///   swallows ↩, the File Operations window uses ⎋ and Space), then to the buttons (↩, ⎋, ⌘R …),
///   and ⌘. finally presses ``cancelButton`` (AppKit buttons match ⎋ but not ⌘., CMD-458).
/// - Name fields use `FileNameTextFieldCell`, which installs the window's verbatim
///   `FileNameFieldEditor` itself (OPS-G001). The window does not override `fieldEditor(_:for:)`:
///   AppKit asks for the field editor while a window deallocates, when no weak reference to it
///   may be formed (INSIGHTS).
public class DialogWindow: NSPanel {
    /// Dialog-specific keys; returns whether the key was handled.
    public var keyHandler: ((DialogKey) -> Bool)?
    /// The button pressed by ⎋, ⌘. and `cancelOperation(_:)`.
    public weak var cancelButton: NSButton?

    /// A dialog window with `contentView` (titled; optionally resizable).
    public convenience init(contentView: NSView, title: String, resizable: Bool = false) {
        var style: NSWindow.StyleMask = [.titled]
        if resizable { style.insert(.resizable) }
        self.init(contentView: contentView, title: title, styleMask: style)
    }

    /// A window with `contentView` and an explicit style.
    public init(contentView: NSView, title: String, styleMask style: NSWindow.StyleMask) {
        // A stack as the content keeps its views inside its insets (the window is sized from
        // the fitting size, which otherwise left out the trailing margin).
        if let stack = contentView as? NSStackView { SheetBuilder.keepInsideEdgeInsets(stack) }
        super.init(contentRect: NSRect(origin: .zero, size: contentView.fittingSize), styleMask: style, backing: .buffered, defer: true)
        self.contentView = contentView
        self.title = title
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isFloatingPanel = false
        becomesKeyOnlyIfNeeded = false
        animationBehavior = .alertPanel
        setAccessibilityTitle(title)
        setAccessibilitySubrole(.dialog)
    }

    public override var canBecomeKey: Bool { true }
    public override var canBecomeMain: Bool { false }

    public override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let key = DialogKey(event)
        if let key, let keyHandler, keyHandler(key) { return true }
        if super.performKeyEquivalent(with: event) { return true }
        if key == .cancel, let cancelButton, cancelButton.isEnabled {
            cancelButton.performClick(nil)
            return true
        }
        return false
    }

    public override func cancelOperation(_ sender: Any?) {
        if let keyHandler, keyHandler(.cancel) { return }
        if let cancelButton, cancelButton.isEnabled {
            cancelButton.performClick(nil)
        } else {
            super.cancelOperation(sender)
        }
    }
}
