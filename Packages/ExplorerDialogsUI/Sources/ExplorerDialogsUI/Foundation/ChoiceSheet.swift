import AppKit
import ExplorerDesign
import Foundation

/// What a one-question choice sheet shows: a title, the label of the radio group, the choices
/// (each with an optional detail line that appears under the group while it is selected, such as
/// the estimated size of the Attach Files sheet, DEV-141) and the confirm button.
public struct ChoiceSheetContent: Hashable, Sendable {
    /// One choice.
    public struct Choice: Hashable, Sendable, Identifiable {
        /// The identifier returned when the choice is confirmed.
        public var id: String
        /// The radio button title ("Medium: 1024 × 768").
        public var title: String
        /// The line shown while the choice is selected ("Total estimated size: 1.2 MB").
        public var detail: String?

        /// A choice.
        public init(id: String, title: String, detail: String? = nil) {
            self.id = id
            self.title = title
            self.detail = detail
        }
    }

    /// The sheet's title ("Attach Files").
    public var title: String
    /// The label of the group ("Picture size:").
    public var label: String
    /// The choices in order.
    public var choices: [Choice]
    /// The preselected choice.
    public var selectedID: String
    /// The confirm button ("Attach").
    public var confirmTitle: String

    /// Content.
    public init(title: String, label: String, choices: [Choice], selectedID: String, confirmTitle: String) {
        self.title = title
        self.label = label
        self.choices = choices
        self.selectedID = selectedID
        self.confirmTitle = confirmTitle
    }
}

/// A sheet that asks one question with radio buttons (the Attach Files sheet of Mail Recipient,
/// DEV-141, and other panels of the command handlers): ↑/↓ change the choice with Keyboard
/// navigation (CMD-457), ↩ confirms, ⎋ and ⌘. cancel.
public final class ChoiceSheet: NSObject {
    /// The content.
    public let content: ChoiceSheetContent
    /// The window.
    public let window: DialogWindow
    /// The radio buttons in order.
    public let radioButtons: [NSButton]
    /// The detail line of the selected choice.
    public let detailLabel: NSTextField
    /// The confirm button.
    public let confirmButton: DialogButton
    /// [Cancel].
    public let cancelButton: DialogButton
    /// The selected choice.
    public private(set) var selectedID: String
    private var session: DialogSession<String?>?

    /// A sheet for `content`.
    public init(content: ChoiceSheetContent) {
        self.content = content
        selectedID = content.choices.contains { $0.id == content.selectedID } ? content.selectedID : (content.choices.first?.id ?? "")
        let width: CGFloat = 380
        radioButtons = content.choices.map { choice in
            let button = NSButton(radioButtonWithTitle: choice.title, target: nil, action: nil)
            button.setAccessibilityIdentifier("choice.\(choice.id)")
            return button
        }
        detailLabel = FormGridView.note("", width: width)
        detailLabel.setAccessibilityIdentifier("choice.detail")
        confirmButton = DialogButton(spec: DialogButtonSpec(id: "confirm", title: content.confirmTitle, role: .default), target: nil, action: nil)
        cancelButton = DialogButton(spec: DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel), target: nil, action: nil)
        let heading = FormGridView.heading(content.title)
        let label = NSTextField(labelWithString: content.label)
        let group = FormGridView.column(radioButtons, spacing: 4)
        group.edgeInsets = NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 0)
        group.setAccessibilityElement(true)
        group.setAccessibilityRole(.radioGroup)
        group.setAccessibleName(content.label.trimmingColon)
        let buttons = SheetBuilder.buttonRow([cancelButton, confirmButton], width: width)
        let stack = SheetBuilder.content([heading, label, group, detailLabel, buttons])
        window = SheetBuilder.window(content: stack, title: content.title, cancelButton: cancelButton, initialFirstResponder: radioButtons.first)
        super.init()
        for button in radioButtons {
            button.target = self
            button.action = #selector(radioChosen(_:))
        }
        confirmButton.target = self
        confirmButton.action = #selector(confirmPressed(_:))
        cancelButton.target = self
        cancelButton.action = #selector(cancelPressed(_:))
        update()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    /// Shows the sheet; returns the chosen identifier, `nil` = cancelled.
    public func run(host: any DialogPresentationHost, placement: DialogPlacement) async -> String? {
        let session = DialogSession<String?>(window: window, host: host, placement: placement)
        self.session = session
        session.onPresented = { [weak self] in
            guard let self, let index = self.content.choices.firstIndex(where: { $0.id == self.selectedID }) else { return }
            self.window.makeFirstResponder(self.radioButtons[index])
        }
        return await session.run(cancelResult: nil)
    }

    /// Selects a choice (a click, the arrow keys or tests).
    public func select(_ id: String) {
        guard content.choices.contains(where: { $0.id == id }) else { return }
        selectedID = id
        update()
    }

    private func update() {
        for (button, choice) in zip(radioButtons, content.choices) { button.state = choice.id == selectedID ? .on : .off }
        let detail = content.choices.first { $0.id == selectedID }?.detail
        detailLabel.stringValue = detail ?? ""
        detailLabel.isHidden = detail == nil
    }

    @objc private func radioChosen(_ sender: NSButton) {
        guard let index = radioButtons.firstIndex(of: sender) else { return }
        select(content.choices[index].id)
    }

    @objc private func confirmPressed(_ sender: Any?) {
        session?.finish(selectedID)
    }

    @objc private func cancelPressed(_ sender: Any?) {
        session?.finish(nil)
    }
}
