import AppKit
import ExplorerCore
import ExplorerOperations
import Foundation

/// "Confirm Attribute Changes" (PANE-136): asked once when Read-only, Hidden or an advanced
/// attribute of a folder (or a selection with folders) changes. The texts come from
/// ExplorerOperations' ``AttributeJob`` (the job and the question use one wording).
@MainActor
enum AttributeScopeSheet {
    /// The accessory with the two choices; "this folder only" is selected.
    final class Choices: NSStackView {
        let thisFolderOnly: NSButton
        let enclosedItems: NSButton

        init() {
            thisFolderOnly = NSButton(radioButtonWithTitle: AttributeJob.thisFolderOnlyTitle, target: nil, action: nil)
            enclosedItems = NSButton(radioButtonWithTitle: AttributeJob.enclosedItemsTitle, target: nil, action: nil)
            super.init(frame: .zero)
            thisFolderOnly.state = .on
            thisFolderOnly.setAccessibilityIdentifier("properties.scope.thisFolderOnly")
            enclosedItems.setAccessibilityIdentifier("properties.scope.enclosedItems")
            for button in [thisFolderOnly, enclosedItems] {
                button.target = self
                button.action = #selector(choose(_:))
            }
            orientation = .vertical
            alignment = .leading
            spacing = 6
            addArrangedSubview(thisFolderOnly)
            addArrangedSubview(enclosedItems)
            setAccessibilityElement(true)
            setAccessibilityRole(.radioGroup)
            setAccessibleName(AttributeJob.confirmationTitle)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        @objc private func choose(_ sender: NSButton) {
            thisFolderOnly.state = sender === thisFolderOnly ? .on : .off
            enclosedItems.state = sender === enclosedItems ? .on : .off
        }

        var scope: AttributeJob.Scope { enclosedItems.state == .on ? .includingEnclosedItems : .itemsOnly }
    }

    /// Asks for the scope of `changes`; `nil` = Cancel.
    static func ask(changes: [PropertyChange], model: PropertiesModel) async -> AttributeJob.Scope? {
        let choices = Choices()
        let content = AlertContent(
            message: AttributeJob.confirmationTitle,
            informativeText: AttributeJob.confirmationMessage(for: changes),
            style: .informational,
            buttons: [
                DialogButtonSpec(id: "ok", title: loc("dialog.ok"), role: .default),
                DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel),
            ]
        )
        let result = await model.runAlert(content, accessory: choices)
        return result.buttonID == "ok" ? choices.scope : nil
    }
}
