import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerFileSystem
import ExplorerModel
import ExplorerOperations
import Foundation

// MARK: - Archive passwords (DEV-085)

/// "Password needed" of an encrypted archive (DEV-085): "The file “X” is password protected.
/// Enter the password below.", the password field, [ ] Remember for this session, [Cancel] [OK].
/// After a wrong password the sheet appears again with "The password is incorrect.". The
/// password stays in memory (``ArchivePassword`` never shows its text) and reaches the jobs only
/// through the session's ``ArchivePasswordStore``.
public final class ArchivePasswordSheet: NSObject, NSTextFieldDelegate {
    /// The window.
    public let window: DialogWindow
    /// "The file “X” is password protected. Enter the password below."
    public let messageLabel: NSTextField
    /// The password.
    public let passwordField: NSSecureTextField
    /// Remember for this session.
    public let rememberBox: NSButton
    /// "The password is incorrect." after a failed attempt.
    public let problemLabel: NSTextField
    /// [OK].
    public let okButton: DialogButton
    /// [Cancel].
    public let cancelButton: DialogButton
    private var session: DialogSession<ArchivePasswordAnswer?>?

    /// A sheet for `request`.
    public init(request: ArchivePasswordRequest) {
        let width: CGFloat = 380
        messageLabel = FormGridView.note(ArchiveMessages.passwordPrompt(fileName: request.fileName), width: width)
        messageLabel.textColor = .labelColor
        messageLabel.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        let passwordLabel = NSTextField(labelWithString: loc("dialog.archivePassword.label"))
        passwordField = SheetBuilder.secureField(width: width - 80, identifier: "archivePassword.password",
                                                 label: loc("dialog.archivePassword.label").trimmingColon)
        passwordField.setAccessibilityTitleUIElement(passwordLabel)
        rememberBox = makeCheckbox(ArchiveMessages.rememberPassword, identifier: "archivePassword.remember", target: nil, action: nil)
        problemLabel = SheetBuilder.note(width: width, identifier: "archivePassword.problem")
        problemLabel.textColor = .systemRed
        problemLabel.stringValue = request.isRetry ? ArchiveMessages.wrongPassword : ""
        problemLabel.isHidden = !request.isRetry
        okButton = DialogButton(spec: DialogButtonSpec(id: "ok", title: loc("dialog.ok"), role: .default), target: nil, action: nil)
        cancelButton = DialogButton(spec: DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel), target: nil, action: nil)
        let icon = NSImageView(image: SymbolCatalog.image("lock.fill", accessibilityDescription: nil, pointSize: 28))
        icon.contentTintColor = .secondaryLabelColor
        icon.hideFromAccessibility()
        let top = FormGridView.row([icon, messageLabel], spacing: 12)
        top.alignment = .top
        let buttons = SheetBuilder.buttonRow([cancelButton, okButton], width: width + 40)
        let content = SheetBuilder.content([top, FormGridView.row([passwordLabel, passwordField]), rememberBox, problemLabel, buttons])
        window = SheetBuilder.window(content: content, title: ArchiveMessages.passwordNeededTitle, cancelButton: cancelButton,
                                     initialFirstResponder: passwordField)
        super.init()
        passwordField.delegate = self
        okButton.target = self
        okButton.action = #selector(okPressed(_:))
        cancelButton.target = self
        cancelButton.action = #selector(cancelPressed(_:))
        okButton.isEnabled = false
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    /// Shows the sheet; the password, `nil` = cancelled.
    public func run(host: any DialogPresentationHost, placement: DialogPlacement) async -> ArchivePasswordAnswer? {
        let session = DialogSession<ArchivePasswordAnswer?>(window: window, host: host, placement: placement)
        self.session = session
        session.onPresented = { [weak self] in
            guard let self else { return }
            self.window.makeFirstResponder(self.passwordField)
        }
        return await session.run(cancelResult: nil)
    }

    /// The typed password.
    var typedPassword: String { passwordField.currentEditor()?.string ?? passwordField.stringValue }

    public func controlTextDidChange(_ notification: Notification) {
        okButton.isEnabled = !typedPassword.isEmpty
    }

    @objc private func okPressed(_ sender: Any?) {
        let password = typedPassword
        guard !password.isEmpty else { return }
        session?.finish(ArchivePasswordAnswer(password: ArchivePassword(password), remembersForSession: rememberBox.state == .on))
    }

    @objc private func cancelPressed(_ sender: Any?) {
        session?.finish(nil)
    }

    /// Shows the sheet for `request` and announces it (the wrong password at high priority).
    static func ask(_ request: ArchivePasswordRequest, environment: DialogEnvironment, host: any DialogPresentationHost,
                    placement: DialogPlacement, shown: (ArchivePasswordSheet) -> Void = { _ in }) async -> ArchivePasswordAnswer? {
        let sheet = ArchivePasswordSheet(request: request)
        shown(sheet)
        environment.announce(request.isRetry ? ArchiveMessages.wrongPassword : sheet.messageLabel.stringValue, request.isRetry ? .high : .medium)
        return await sheet.run(host: host, placement: placement)
    }
}

/// The password prompt on the recovery path of extract and ZIP update jobs (DEV-085): a job that
/// fails with `wrongPassword` for an archive gets "Password needed" instead of the error sheet.
/// OK stores the password in the session's ``ArchivePasswordStore`` with
/// ``ArchivePasswordStore/offer(_:for:rememberForSession:)`` and answers Try Again, so the job
/// reads it for its next attempt; Cancel cancels the job. The second prompt of the same job and
/// archive says that the password was wrong.
@MainActor
final class ArchivePasswordRecovery {
    /// The session's archive passwords (the jobs' store).
    let passwords: ArchivePasswordStore
    /// The archives each job asked for already (the next prompt shows "The password is incorrect.").
    private var asked: [UUID: Set<String>] = [:]

    init(passwords: ArchivePasswordStore) {
        self.passwords = passwords
    }

    /// Whether `failure` asks for an archive's password.
    static func asksForPassword(_ failure: OperationFailure) -> Bool {
        failure.error.kind == .archiveError(.wrongPassword) && failure.item != nil
    }

    /// The request of a failure of `job`; the prompt names the entry when the error names one.
    func request(for failure: OperationFailure, job: UUID) -> ArchivePasswordRequest? {
        guard Self.asksForPassword(failure), let archive = failure.item else { return nil }
        let archiveName = FileNameCodec.displayName(of: archive)
        let key = archive.standardizedFileURL.path
        let isRetry = asked[job]?.contains(key) ?? false
        asked[job, default: []].insert(key)
        return ArchivePasswordRequest(archive: archive, fileName: failure.error.itemName ?? archiveName, isRetry: isRetry)
    }

    /// Applies the answer: OK offers the password to the store and retries; Cancel cancels the job.
    func decision(for answer: ArchivePasswordAnswer?, request: ArchivePasswordRequest, job: UUID) -> ErrorRecoveryDecision {
        guard let answer else {
            asked[job] = nil
            return ErrorRecoveryDecision(.cancel)
        }
        passwords.offer(answer.password, for: request.archive, rememberForSession: answer.remembersForSession)
        return ErrorRecoveryDecision(.retry)
    }
}
