import AppKit
import ExplorerDesign
import Foundation

/// The sheet of work the user waits for ("Connecting to “nas”…", NAV-049, DEV-044): the message,
/// an indeterminate bar and [Cancel]. Cancel, ⎋ and ⌘. call `onCancel` exactly once and remove
/// the sheet; ``close()`` removes it when the work ends. VoiceOver reads the message as the
/// bar's label.
public final class ProgressSheet: NSObject {
    /// The window.
    public let window: DialogWindow
    /// The line above the bar.
    public let messageLabel: NSTextField
    /// The indeterminate bar.
    public let progressIndicator = NSProgressIndicator()
    /// [Cancel].
    public let cancelButton: DialogButton
    /// Whether the user cancelled.
    public private(set) var isCancelled = false
    /// Whether the sheet was removed.
    public private(set) var isClosed = false
    private let onCancel: @MainActor () -> Void
    private var host: (any DialogPresentationHost)?

    /// A sheet showing `message`; `onCancel` runs when the user cancels.
    public init(message: String, onCancel: @escaping @MainActor () -> Void) {
        self.onCancel = onCancel
        let width: CGFloat = 340
        messageLabel = FormGridView.note(message, width: width)
        messageLabel.textColor = .labelColor
        messageLabel.font = .systemFont(ofSize: NSFont.systemFontSize)
        messageLabel.setAccessibilityIdentifier("progressSheet.message")
        progressIndicator.style = .bar
        progressIndicator.isIndeterminate = true
        progressIndicator.controlSize = .regular
        progressIndicator.translatesAutoresizingMaskIntoConstraints = false
        progressIndicator.widthAnchor.constraint(equalToConstant: width).isActive = true
        progressIndicator.setAccessibleName(message)
        progressIndicator.setAccessibilityIdentifier("progressSheet.progress")
        cancelButton = DialogButton(spec: DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel), target: nil, action: nil)
        let buttons = SheetBuilder.buttonRow([cancelButton], width: width)
        let stack = SheetBuilder.content([messageLabel, progressIndicator, buttons])
        window = SheetBuilder.window(content: stack, title: message, cancelButton: cancelButton, initialFirstResponder: cancelButton)
        super.init()
        cancelButton.target = self
        cancelButton.action = #selector(cancelPressed(_:))
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    /// Shows the sheet at `placement`.
    public func present(host: any DialogPresentationHost, placement: DialogPlacement) {
        guard !isClosed, self.host == nil else { return }
        self.host = host
        progressIndicator.startAnimation(nil)
        host.present(window, placement: placement)
        window.makeFirstResponder(cancelButton)
    }

    /// Removes the sheet (the work ended); safe to call more than once.
    public func close() {
        guard !isClosed else { return }
        isClosed = true
        progressIndicator.stopAnimation(nil)
        host?.dismiss(window)
    }

    /// Cancels the work (the button, ⎋, ⌘. or tests): `onCancel` runs once, then the sheet
    /// goes away.
    public func cancel() {
        guard !isCancelled, !isClosed else { return }
        isCancelled = true
        onCancel()
        close()
    }

    @objc private func cancelPressed(_ sender: Any?) {
        cancel()
    }
}
