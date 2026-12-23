import AppKit
import ExplorerCore
import ExplorerModel
import Foundation

/// The help topics the "?" buttons of Settings panes, Properties tabs and dialogs open
/// (MAC-G084): anchors of the bundled help (`App/Help/<language>/topics.json`). The buttons run
/// `help.macExplorerHelp` with the anchor as `.string` payload; the help window shows that topic
/// and falls back to its start page for an anchor it does not know.
public nonisolated enum ContextHelp {
    /// The topic of a Settings pane: `settings-general` … `settings-advanced`.
    public static func anchor(for tab: SettingsTab) -> String {
        "settings-" + tab.rawValue
    }

    /// The topic of a Properties tab: `properties` (General), `properties-security`,
    /// `properties-details`, `properties-previous-versions`, `properties-customize`,
    /// `properties-alias`, `properties-sharing`, `properties-signature` and `properties-drives`
    /// (Tools and Hardware of a drive).
    public static func anchor(for tab: PropertiesTabID) -> String {
        switch tab {
        case .general: "properties"
        case .tools, .hardware: "properties-drives"
        case .sharing: "properties-sharing"
        case .security: "properties-security"
        case .details: "properties-details"
        case .previousVersions: "properties-previous-versions"
        case .customize: "properties-customize"
        case .alias: "properties-alias"
        case .signature: "properties-signature"
        }
    }

    /// Replace or Skip Files, File Conflicts and the File Operations window (existing topic).
    public static let fileOperations = "copy-move"
    /// Batch Rename (existing topic).
    public static let rename = "rename"
    /// Choose Details and the View Options panel (existing topic).
    public static let views = "views"
    /// The Automatic Rules window (RULE-001).
    public static let automaticRules = "automatic-rules"

    /// Every anchor a "?" button can open (the help must provide each of them).
    public static var allAnchors: [String] {
        var anchors = SettingsTab.allCases.map(anchor(for:))
        for tab in PropertiesTabID.allCases where !anchors.contains(anchor(for: tab)) { anchors.append(anchor(for: tab)) }
        return anchors + [fileOperations, rename, views, automaticRules]
    }

    /// The payload of `help.macExplorerHelp` for an anchor.
    public static func payload(for anchor: String) -> CommandPayload { .string(anchor) }

    /// Opens a help topic through the app's `help.macExplorerHelp` (the command shows the bundled
    /// help window at the anchor).
    @MainActor
    public static func open(_ anchor: String, app: AppModel) {
        let context = CommandContext(app: app, surface: .dialog, items: [], payload: payload(for: anchor))
        Task { _ = await app.dispatcher.perform(.helpMacExplorerHelp, in: context) }
    }
}

/// The "?" button of a pane, tab or dialog (MAC-G084): the round help button of macOS
/// (`.helpButton` bezel) with "Help" as its VoiceOver label and the topic as tooltip; a click,
/// or Space while it has keyboard focus, opens its help topic.
public final class ContextHelpButton: NSButton {
    /// The anchor of the topic the button opens (Properties follows the selected tab).
    public var anchor: String {
        didSet { updateIdentifier() }
    }
    private let open: (String) -> Void

    /// A button that hands `anchor` to `open` (``DialogEnvironment/showHelp`` or
    /// ``ContextHelp/open(_:app:)``).
    public init(anchor: String, open: @escaping (String) -> Void) {
        self.anchor = anchor
        self.open = open
        super.init(frame: .zero)
        bezelStyle = .helpButton
        title = ""
        target = self
        action = #selector(showHelp(_:))
        toolTip = loc("dialog.help.hint")
        setAccessibleName(loc("dialog.help"))
        setAccessibilityHelp(loc("dialog.help.hint"))
        updateIdentifier()
    }

    /// A button over the environment's help, `nil` when the environment opens no help.
    public static func make(anchor: String, environment: DialogEnvironment) -> ContextHelpButton? {
        guard environment.showHelp != nil else { return nil }
        return ContextHelpButton(anchor: anchor) { [weak environment] anchor in environment?.showHelp?(anchor) }
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    private func updateIdentifier() {
        setAccessibilityIdentifier("help.\(anchor)")
    }

    @objc private func showHelp(_ sender: Any?) {
        open(anchor)
    }
}

extension NSStackView {
    /// Puts a "?" button first at the leading edge of a dialog's button row (MAC-G084).
    func insertHelpButton(_ button: ContextHelpButton?) {
        guard let button else { return }
        insertView(button, at: 0, in: .leading)
    }
}
