import AppKit
import ExplorerCore
import ExplorerDesign
import Foundation

/// The content of a standard alert (`NSAlert`): the bold message, the informative text, the
/// buttons and an optional check box ("Don't ask again", "Do this for all current items").
public nonisolated struct AlertContent: Hashable, Sendable {
    /// The alert style.
    public enum Style: String, Hashable, Sendable {
        /// Information.
        case informational
        /// A warning (the app icon with a caution badge).
        case warning
        /// A critical problem (data loss).
        case critical
    }

    /// The bold first line.
    public var message: String
    /// The text below the message.
    public var informativeText: String?
    /// The style.
    public var style: Style
    /// The buttons: placed by role (``DialogButtonSpec/macOrder(_:)``), or trailing-first as given
    /// when ``keepsButtonOrder`` is set (generic alerts, `AlertRequest`).
    public var buttons: [DialogButtonSpec]
    /// Buttons are given in macOS order (the first is the trailing one).
    public var keepsButtonOrder: Bool
    /// The title of the check box, if the alert shows one.
    public var checkboxTitle: String?
    /// Whether the check box starts checked.
    public var checkboxInitiallyOn: Bool
    /// The window title VoiceOver reads ("Confirm Folder Replace"); the message by default.
    public var accessibilityTitle: String?
    /// The answer of ⎋, ⌘. and task cancellation when no button has the cancel role (the
    /// extension warning returns to the editor without a Cancel button, OPS-088).
    public var escapeResultID: String?
    /// Plays the user's alert sound when the alert appears (errors, A11Y-G121).
    public var playsAlertSound: Bool

    /// An alert.
    public init(message: String, informativeText: String? = nil, style: Style = .informational, buttons: [DialogButtonSpec],
                keepsButtonOrder: Bool = false, checkboxTitle: String? = nil, checkboxInitiallyOn: Bool = false,
                accessibilityTitle: String? = nil, escapeResultID: String? = nil, playsAlertSound: Bool = false) {
        self.message = message
        self.informativeText = informativeText
        self.style = style
        self.buttons = buttons
        self.keepsButtonOrder = keepsButtonOrder
        self.checkboxTitle = checkboxTitle
        self.checkboxInitiallyOn = checkboxInitiallyOn
        self.accessibilityTitle = accessibilityTitle
        self.escapeResultID = escapeResultID
        self.playsAlertSound = playsAlertSound
    }

    /// The buttons trailing-first (the order NSAlert adds them).
    public var trailingFirstButtons: [DialogButtonSpec] {
        keepsButtonOrder ? buttons : DialogButtonSpec.macOrder(buttons).reversed()
    }

    /// The answer of ⎋ and task cancellation: the explicit escape result, else the cancel
    /// button, else the default one, else the first.
    public var escapeID: String? {
        escapeResultID ?? buttons.first { $0.role == .cancel }?.id ?? buttons.first { $0.role == .default }?.id ?? buttons.first?.id
    }

    /// What VoiceOver hears when the alert appears.
    public var announcement: String {
        [message, informativeText].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

/// The answer to an alert.
public nonisolated struct AlertResult: Hashable, Sendable {
    /// The chosen button (or ``AlertContent/escapeID``).
    public var buttonID: String
    /// Whether the check box was checked.
    public var isCheckboxOn: Bool

    /// A result.
    public init(buttonID: String, isCheckboxOn: Bool = false) {
        self.buttonID = buttonID
        self.isCheckboxOn = isCheckboxOn
    }
}

/// A standard alert shown through a ``DialogPresentationHost``.
///
/// The alert's buttons are wired to the controller (instead of NSAlert's own modal handling), so
/// the alert works as a sheet, app-modal or off-screen in tests. Key equivalents are explicit:
/// ↩ for the default button, ⎋ for the cancel button, ⌘ letters where a button asks for one;
/// ⎋ and ⌘. are also routed by ``DialogKeyMonitor`` (NSAlert matches neither ⌘. nor ⎋ when the
/// cancel answer has no button, CMD-458).
public final class AlertDialog {
    /// The alert.
    public let alert: NSAlert
    /// The content.
    public let content: AlertContent
    /// The buttons in the order they were added (the first is the trailing one).
    public private(set) var buttons: [NSButton] = []
    private var specs: [Int: DialogButtonSpec] = [:]
    private var session: DialogSession<AlertResult>?
    private var pendingResult: AlertResult?
    /// Called when the alert appeared (announcement, alert sound); set by the owner.
    public var onPresented: (() -> Void)?
    /// Called with the chosen button before the alert closes.
    public var onChoice: ((String) -> Void)?

    /// An alert for `content` with an optional accessory view (item summaries).
    public init(content: AlertContent, accessoryView: NSView? = nil, icon: NSImage? = nil) {
        self.content = content
        alert = NSAlert()
        alert.messageText = content.message
        alert.informativeText = content.informativeText ?? ""
        switch content.style {
        case .informational: alert.alertStyle = .informational
        case .warning: alert.alertStyle = .warning
        case .critical: alert.alertStyle = .critical
        }
        if let icon { alert.icon = icon }
        for (index, spec) in content.trailingFirstButtons.enumerated() {
            let button = alert.addButton(withTitle: spec.title)
            button.tag = index
            button.target = self
            button.action = #selector(buttonPressed(_:))
            button.hasDestructiveAction = spec.role == .destructive
            spec.effectiveKeyEquivalent.apply(to: button)
            button.toolTip = spec.help
            button.setAccessibilityHelp(spec.help)
            button.setAccessibilityIdentifier("dialog.button.\(spec.id)")
            if let symbolName = spec.symbolName {
                button.image = SymbolCatalog.image(symbolName, accessibilityDescription: nil)
                button.imagePosition = .imageLeading
            }
            specs[index] = spec
            buttons.append(button)
        }
        if let title = content.checkboxTitle {
            alert.showsSuppressionButton = true
            alert.suppressionButton?.title = title
            alert.suppressionButton?.state = content.checkboxInitiallyOn ? .on : .off
            alert.suppressionButton?.setAccessibilityIdentifier("dialog.checkbox")
        }
        if let accessoryView {
            accessoryView.layoutSubtreeIfNeeded()
            accessoryView.frame = NSRect(origin: .zero, size: accessoryView.fittingSize)
            alert.accessoryView = accessoryView
        }
        alert.layout()
        let title = content.accessibilityTitle ?? content.message
        alert.window.title = title
        alert.window.setAccessibilityTitle(title)
    }

    /// The check box ("Don't ask again", "Do this for all current items").
    public var checkbox: NSButton? { content.checkboxTitle == nil ? nil : alert.suppressionButton }

    /// The button with an identifier.
    public func button(_ id: String) -> NSButton? {
        specs.first { $0.value.id == id }.map { buttons[$0.key] }
    }

    /// The button specification of a button.
    public func spec(of button: NSButton) -> DialogButtonSpec? { specs[button.tag] }

    /// The identifiers of the buttons from the leading to the trailing edge (as drawn).
    public var buttonIDsLeadingToTrailing: [String] { content.trailingFirstButtons.reversed().map(\.id) }

    /// Presents the alert and returns the chosen button (``AlertContent/escapeID`` when the task
    /// is cancelled).
    public func run(host: any DialogPresentationHost, placement: DialogPlacement) async -> AlertResult {
        if let pendingResult { return pendingResult }
        let session = DialogSession<AlertResult>(window: alert.window, host: host, placement: placement)
        self.session = session
        session.onPresented = { [weak self] in self?.onPresented?() }
        DialogKeyMonitor.shared.register(alert.window) { [weak self] event in self?.handleCancelKey(event) ?? false }
        defer { DialogKeyMonitor.shared.unregister(alert.window) }
        return await session.run(cancelResult: AlertResult(buttonID: content.escapeID ?? "", isCheckboxOn: false))
    }

    /// Chooses a button as if it was clicked.
    public func choose(_ id: String) {
        guard let button = button(id) else { return }
        buttonPressed(button)
    }

    /// Handles a key-down event like the key alert window: ⎋ and ⌘. give the escape answer, the
    /// others go to the buttons' key equivalents. Returns whether it was handled.
    public func handleKeyEquivalent(_ event: NSEvent) -> Bool {
        if handleCancelKey(event) { return true }
        return alert.window.performKeyEquivalent(with: event)
    }

    /// ⎋ and ⌘.: the escape answer.
    private func handleCancelKey(_ event: NSEvent) -> Bool {
        guard DialogKey(event) == .cancel, let id = content.escapeID else { return false }
        if let button = button(id) {
            buttonPressed(button)
        } else {
            finish(AlertResult(buttonID: id, isCheckboxOn: false))
        }
        return true
    }

    @objc private func buttonPressed(_ sender: NSButton) {
        guard let spec = specs[sender.tag] else { return }
        let checked = content.checkboxTitle != nil && alert.suppressionButton?.state == .on
        onChoice?(spec.id)
        finish(AlertResult(buttonID: spec.id, isCheckboxOn: checked))
    }

    private func finish(_ result: AlertResult) {
        if let session {
            session.finish(result)
        } else {
            pendingResult = result
        }
    }
}

/// Routes ⎋ and ⌘. to the alert windows MacExplorer presents. A local key-down monitor is
/// installed while at least one window is registered.
public final class DialogKeyMonitor {
    /// The shared monitor.
    public static let shared = DialogKeyMonitor()

    private var handlers: [ObjectIdentifier: (window: NSWindow, handler: (NSEvent) -> Bool)] = [:]
    private var monitor: Any?

    private init() {}

    /// Registers a handler for key-down events of `window`.
    public func register(_ window: NSWindow, handler: @escaping (NSEvent) -> Bool) {
        handlers[ObjectIdentifier(window)] = (window, handler)
        guard monitor == nil, NSApp != nil else { return }
        // The monitor runs on the main thread (AppKit event dispatch).
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            DialogKeyMonitor.shared.route(event)
        }
    }

    /// Removes the handler of `window`.
    public func unregister(_ window: NSWindow) {
        handlers[ObjectIdentifier(window)] = nil
        if handlers.isEmpty, let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }

    /// The number of registered windows (diagnostics and tests).
    public var registeredCount: Int { handlers.count }

    /// Returns `nil` when a registered handler consumed the event.
    func route(_ event: NSEvent) -> NSEvent? {
        guard let window = event.window ?? NSApp.keyWindow else { return event }
        return handle(event, in: window) ? nil : event
    }

    /// Gives a key-down event of `window` to its registered handler (the monitor's path, also
    /// for off-screen tests whose synthesized events have no window); returns whether it was
    /// consumed.
    public func handle(_ event: NSEvent, in window: NSWindow) -> Bool {
        guard let entry = handlers[ObjectIdentifier(window)] else { return false }
        return entry.handler(event)
    }
}

/// Builds and runs standard alerts with the environment's announcement and alert sound.
public enum AlertRunner {
    /// Shows `content` (with an optional accessory) and returns the answer.
    public static func run(_ content: AlertContent, accessoryView: NSView? = nil, environment: DialogEnvironment,
                           host: any DialogPresentationHost, placement: DialogPlacement,
                           onCreated: ((AlertDialog) -> Void)? = nil) async -> AlertResult {
        let dialog = AlertDialog(content: content, accessoryView: accessoryView)
        dialog.onPresented = {
            if content.playsAlertSound { environment.playAlertSound() }
            environment.announce(content.announcement, content.playsAlertSound ? .high : .medium)
        }
        onCreated?(dialog)
        return await dialog.run(host: host, placement: placement)
    }
}
