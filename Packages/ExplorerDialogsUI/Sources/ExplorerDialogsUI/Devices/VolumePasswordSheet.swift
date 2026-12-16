import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerSystem
import Foundation

// MARK: - Volume passwords (DEV-024)

/// What the password sheet of a volume encryption command asks for (DEV-024). The app builds it
/// from ExplorerCommands' `VolumePasswordRequest`.
public nonisolated struct VolumePasswordSheetContent: Hashable, Sendable {
    /// What the password is for.
    public enum Purpose: String, Hashable, Sendable, CaseIterable {
        /// A new password with verification and an optional hint (Encrypt “NAME”…).
        case encrypt
        /// The current password (Decrypt “NAME”…).
        case decrypt
        /// The current password with "Remember this password in my keychain" (Unlock).
        case unlock
        /// The current password, then a new password with verification and an optional hint.
        case changePassword
    }

    /// What the password is for.
    public var purpose: Purpose
    /// The sheet title ("Encrypt “KINGSTON”").
    public var title: String
    /// The prompt ("Enter the password to unlock “KINGSTON”.").
    public var message: String
    /// The confirming button ("Encrypt", "Decrypt", "Unlock", "Change Password").
    public var confirmTitle: String
    /// Why the previous attempt failed ("The password is incorrect."), `nil` on the first one.
    public var problem: String?

    /// Content.
    public init(purpose: Purpose, title: String, message: String, confirmTitle: String, problem: String? = nil) {
        self.purpose = purpose
        self.title = title
        self.message = message
        self.confirmTitle = confirmTitle
        self.problem = problem
    }

    /// Whether the sheet asks for the current password (all but Encrypt).
    public var asksForCurrentPassword: Bool { purpose != .encrypt }
    /// Whether the sheet asks for a new password with verification and hint.
    public var asksForNewPassword: Bool { purpose == .encrypt || purpose == .changePassword }
    /// Whether the sheet offers "Remember this password in my keychain" (Unlock).
    public var offersKeychain: Bool { purpose == .unlock }
}

/// The passwords the sheet returns. ``DiskPassword`` never shows its text in descriptions, so
/// the answer can be logged or compared in tests without revealing a password.
public nonisolated struct VolumePasswordSheetAnswer: Hashable, Sendable {
    /// The current password (Decrypt, Unlock, Change Password).
    public var currentPassword: DiskPassword?
    /// The new, verified password (Encrypt, Change Password).
    public var newPassword: DiskPassword?
    /// The password hint, `nil` when empty (Encrypt, Change Password).
    public var hint: String?
    /// "Remember this password in my keychain" (Unlock).
    public var remembersInKeychain: Bool

    /// An answer.
    public init(currentPassword: DiskPassword? = nil, newPassword: DiskPassword? = nil, hint: String? = nil, remembersInKeychain: Bool = false) {
        self.currentPassword = currentPassword
        self.newPassword = newPassword
        self.hint = hint
        self.remembersInKeychain = remembersInKeychain
    }
}

/// The password sheet of Encrypt, Decrypt, Unlock and Change Password (DEV-024): a padlock, the
/// prompt, the previous attempt's problem in red, then by purpose the current password, the new
/// password with "Verify:" and "Password hint:", or "Remember this password in my keychain",
/// and [Cancel] [Confirm]. The confirm button is enabled once every password field has text; a
/// verification that does not match, or a hint that contains the password, keeps the sheet open
/// with the reason under the fields, announced and with the alert sound. Every field is a
/// secure field (except the hint), labelled for VoiceOver and in the key view loop.
public final class VolumePasswordSheet: NSObject, NSTextFieldDelegate {
    /// The content.
    public let content: VolumePasswordSheetContent
    /// The window.
    public let window: DialogWindow
    /// The prompt.
    public let messageLabel: NSTextField
    /// The previous attempt's problem, or the reason the sheet stays open.
    public let problemLabel: NSTextField
    /// The current password (`nil` for Encrypt).
    public let currentField: NSSecureTextField?
    /// The new password (`nil` for Decrypt and Unlock).
    public let newField: NSSecureTextField?
    /// The verification of the new password.
    public let verifyField: NSSecureTextField?
    /// The optional password hint.
    public let hintField: NSTextField?
    /// "Remember this password in my keychain" (Unlock only).
    public let keychainBox: NSButton?
    /// The confirming button (default).
    public let confirmButton: DialogButton
    /// [Cancel].
    public let cancelButton: DialogButton
    /// Reports a refused confirmation (the alert sound and the announcement).
    public var feedback = DialogFeedback.none
    private var session: DialogSession<VolumePasswordSheetAnswer?>?

    /// The width of the fields.
    static let fieldWidth: CGFloat = 240

    /// A sheet for `content`.
    public init(content: VolumePasswordSheetContent) {
        self.content = content
        let width: CGFloat = 400
        messageLabel = FormGridView.note(content.message, width: width - 52)
        messageLabel.textColor = .labelColor
        messageLabel.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        messageLabel.setAccessibilityIdentifier("volumePassword.message")
        problemLabel = SheetBuilder.note(width: width, identifier: "volumePassword.problem")
        problemLabel.textColor = .systemRed
        problemLabel.stringValue = content.problem ?? ""
        problemLabel.isHidden = content.problem == nil

        let form = FormGridView(valueWidth: Self.fieldWidth)
        func secure(_ identifier: String, label: String) -> NSSecureTextField {
            let field = SheetBuilder.secureField(width: Self.fieldWidth, identifier: "volumePassword.\(identifier)", label: label.trimmingColon)
            let row = form.addRow(identifier, label: label, value: field)
            if let labelField = row.labelField { field.setAccessibilityTitleUIElement(labelField) }
            return field
        }
        currentField = content.asksForCurrentPassword
            ? secure("current", label: content.purpose == .changePassword ? loc("volumePassword.oldPassword") : loc("volumePassword.password"))
            : nil
        if content.asksForNewPassword {
            newField = secure("new", label: content.purpose == .changePassword ? loc("volumePassword.newPassword") : loc("volumePassword.password"))
            verifyField = secure("verify", label: loc("volumePassword.verify"))
            let hint = NSTextField()
            hint.bezelStyle = .roundedBezel
            hint.placeholderString = loc("volumePassword.hintPlaceholder")
            hint.setAccessibleName(loc("volumePassword.hint").trimmingColon)
            hint.setAccessibilityIdentifier("volumePassword.hint")
            hint.translatesAutoresizingMaskIntoConstraints = false
            hint.widthAnchor.constraint(equalToConstant: Self.fieldWidth).isActive = true
            let row = form.addRow("hint", label: loc("volumePassword.hint"), value: hint)
            if let labelField = row.labelField { hint.setAccessibilityTitleUIElement(labelField) }
            hintField = hint
        } else {
            newField = nil
            verifyField = nil
            hintField = nil
        }
        if content.offersKeychain {
            let box = makeCheckbox(VolumeEncryptionService.rememberPasswordLabel, identifier: "volumePassword.keychain", target: nil, action: nil)
            form.addValueOnlyRow("keychain", value: box)
            keychainBox = box
        } else {
            keychainBox = nil
        }

        confirmButton = DialogButton(spec: DialogButtonSpec(id: "confirm", title: content.confirmTitle, role: .default), target: nil, action: nil)
        cancelButton = DialogButton(spec: DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel), target: nil, action: nil)
        let icon = NSImageView(image: SymbolCatalog.image("lock.fill", accessibilityDescription: nil, pointSize: 28))
        icon.contentTintColor = .secondaryLabelColor
        icon.hideFromAccessibility()
        let top = FormGridView.row([icon, messageLabel], spacing: 12)
        top.alignment = .top
        let buttons = SheetBuilder.buttonRow([cancelButton, confirmButton], width: width)
        let stack = SheetBuilder.content([top, form, problemLabel, buttons])
        let first: NSView? = currentField ?? newField
        window = SheetBuilder.window(content: stack, title: content.title, cancelButton: cancelButton, initialFirstResponder: first)
        super.init()
        for field in passwordFields { field.delegate = self }
        confirmButton.target = self
        confirmButton.action = #selector(confirmPressed(_:))
        cancelButton.target = self
        cancelButton.action = #selector(cancelPressed(_:))
        updateConfirm()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    /// The secure fields in order.
    var passwordFields: [NSSecureTextField] { [currentField, newField, verifyField].compactMap { $0 } }

    /// Shows the sheet; the passwords, `nil` = cancelled.
    public func run(host: any DialogPresentationHost, placement: DialogPlacement) async -> VolumePasswordSheetAnswer? {
        let session = DialogSession<VolumePasswordSheetAnswer?>(window: window, host: host, placement: placement)
        self.session = session
        session.onPresented = { [weak self] in
            guard let self, let first = self.currentField ?? self.newField else { return }
            self.window.makeFirstResponder(first)
        }
        return await session.run(cancelResult: nil)
    }

    /// The text of a field, also while it is being edited.
    static func text(of field: NSTextField?) -> String {
        guard let field else { return "" }
        return field.currentEditor()?.string ?? field.stringValue
    }

    public func controlTextDidChange(_ notification: Notification) {
        updateConfirm()
    }

    /// Enables the confirm button once every password field has text.
    func updateConfirm() {
        confirmButton.isEnabled = passwordFields.allSatisfy { !Self.text(of: $0).isEmpty }
    }

    /// Why the entered passwords cannot be used, `nil` when they can.
    public var validationProblem: String? {
        guard content.asksForNewPassword else { return nil }
        let new = Self.text(of: newField)
        if new != Self.text(of: verifyField) { return loc("volumePassword.mismatch") }
        let hint = Self.text(of: hintField)
        if !hint.isEmpty, !new.isEmpty, hint.range(of: new, options: [.caseInsensitive]) != nil { return loc("volumePassword.hintContainsPassword") }
        return nil
    }

    /// Confirms (the button, ↩, tests): refused while a field is empty or the verification does
    /// not match; otherwise the sheet closes with the passwords.
    public func confirm() {
        guard passwordFields.allSatisfy({ !Self.text(of: $0).isEmpty }) else { return }
        if let problem = validationProblem {
            problemLabel.stringValue = problem
            problemLabel.isHidden = false
            feedback.refuse(problem)
            let field = problem == loc("volumePassword.mismatch") ? verifyField : hintField
            if let field {
                window.makeFirstResponder(field)
                field.currentEditor()?.selectAll(nil)
            }
            SheetBuilder.fitToContent(window)
            return
        }
        let hint = Self.text(of: hintField).trimmingCharacters(in: .whitespacesAndNewlines)
        let answer = VolumePasswordSheetAnswer(
            currentPassword: currentField.map { DiskPassword(Self.text(of: $0)) },
            newPassword: newField.map { DiskPassword(Self.text(of: $0)) },
            hint: hint.isEmpty ? nil : hint,
            remembersInKeychain: keychainBox?.state == .on
        )
        session?.finish(answer)
    }

    @objc private func confirmPressed(_ sender: Any?) {
        confirm()
    }

    @objc private func cancelPressed(_ sender: Any?) {
        session?.finish(nil)
    }
}
