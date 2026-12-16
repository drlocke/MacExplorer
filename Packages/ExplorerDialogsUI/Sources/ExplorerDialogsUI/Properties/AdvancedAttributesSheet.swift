import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerOperations
import Foundation

/// The "Advanced Attributes" sheet of Properties ▸ General (PANE-115, PANE-116, PANE-117,
/// DEV-156, DEV-168): Time Machine inclusion in place of the archive bit, Spotlight indexing,
/// transparent compression and the (disabled) per-file encryption with the volume's status and,
/// for a folder, [Create Encrypted Disk Image…] (`drive.newDiskImageFromFolder` with the payload
/// ``encryptedImagePayload``). [OK] records the choices; they are written with the Properties
/// window's Apply or OK.
@MainActor
final class AdvancedAttributesSheet: NSObject {
    let context: PropertiesContext
    let window: DialogWindow
    let backupBox: NSButton
    let indexingBox: NSButton
    let indexedValue: NSTextField
    let spotlightSettingsButton: NSButton
    let compressBox: NSButton
    let compressNote: NSTextField
    let encryptBox: NSButton
    let encryptNote: NSTextField
    let timeMachineButton: NSButton
    let encryptedImageButton: NSButton
    let okButton: DialogButton
    let cancelButton: DialogButton
    private var session: DialogSession<Bool>?

    /// The Spotlight settings deep link (PANE-115).
    static let spotlightSettingsURL = URL(string: "x-apple.systempreferences:com.apple.Spotlight-Settings.extension")
    /// The Time Machine settings deep link (DEV-156).
    static let timeMachineSettingsURL = URL(string: "x-apple.systempreferences:com.apple.Time-Machine-Settings.extension")
    /// The payload of `drive.newDiskImageFromFolder` that asks for an encrypted image (PANE-117).
    static let encryptedImagePayload = CommandPayload.string("encrypted")

    init(context: PropertiesContext) {
        self.context = context
        let model = context.model
        let entries = model.entries.filter(\.exists)
        let width: CGFloat = 400
        backupBox = makeCheckbox(loc("properties.advanced.includeInBackups"), identifier: "properties.advanced.backup", target: nil, action: nil)
        indexingBox = makeCheckbox(loc("properties.advanced.allowIndexing"), identifier: "properties.advanced.indexing", target: nil, action: nil)
        indexedValue = NSTextField(labelWithString: "")
        spotlightSettingsButton = makeButton(loc("properties.advanced.spotlightSettings"), identifier: "properties.advanced.spotlightSettings",
                                             target: nil, action: nil)
        compressBox = makeCheckbox(loc("properties.advanced.compress"), identifier: "properties.advanced.compress", target: nil, action: nil)
        compressNote = FormGridView.note(FileCompressionJob.rewriteNote, width: width - 20)
        encryptBox = makeCheckbox(loc("properties.advanced.encrypt"), identifier: "properties.advanced.encrypt", target: nil, action: nil)
        encryptNote = FormGridView.note("", width: width - 20)
        timeMachineButton = makeButton(loc("properties.advanced.timeMachineSettings"), identifier: "properties.advanced.timeMachine",
                                       target: nil, action: nil)
        encryptedImageButton = makeButton(loc("properties.advanced.encryptedImage"), identifier: "properties.advanced.encryptedImage", target: nil,
                                          action: nil, help: loc("properties.advanced.encryptedImageHelp"))
        okButton = DialogButton(spec: DialogButtonSpec(id: "ok", title: loc("dialog.ok"), role: .default), target: nil, action: nil)
        cancelButton = DialogButton(spec: DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel), target: nil, action: nil)

        let title = FormGridView.heading(loc("properties.advanced.title"))
        let archiveHeading = NSTextField(labelWithString: loc("properties.advanced.archiveHeading"))
        archiveHeading.textColor = .secondaryLabelColor
        let compressHeading = NSTextField(labelWithString: loc("properties.advanced.compressHeading"))
        compressHeading.textColor = .secondaryLabelColor
        let buttons = NSStackView()
        buttons.orientation = .horizontal
        buttons.spacing = DialogMetrics.buttonSpacing
        buttons.addView(cancelButton, in: .trailing)
        buttons.addView(okButton, in: .trailing)
        let stack = NSStackView(views: [
            title, archiveHeading, backupBox, timeMachineButton, indexingBox, indexedValue, spotlightSettingsButton,
            compressHeading, compressBox, compressNote, encryptBox, encryptNote, encryptedImageButton, buttons,
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = DialogMetrics.spacing
        stack.setCustomSpacing(DialogMetrics.groupSpacing, after: spotlightSettingsButton)
        stack.setCustomSpacing(DialogMetrics.groupSpacing, after: encryptedImageButton)
        stack.edgeInsets = NSEdgeInsets(top: DialogMetrics.margin, left: DialogMetrics.margin, bottom: DialogMetrics.margin, right: DialogMetrics.margin)
        buttons.translatesAutoresizingMaskIntoConstraints = false
        buttons.widthAnchor.constraint(equalToConstant: width).isActive = true
        window = DialogWindow(contentView: stack, title: loc("properties.advanced.title"))
        window.cancelButton = cancelButton
        super.init()
        for control in [backupBox, indexingBox, compressBox] {
            control.allowsMixedState = entries.count > 1
        }
        let changes = model.changes
        backupBox.state = changes.excludedFromBackup.map { $0 ? .off : .on } ?? Self.inverse(PropertiesSummary.state(entries.map(\.isExcludedFromBackup)))
        compressBox.state = changes.compressed.map { $0 ? .on : .off } ?? PropertiesSummary.state(entries.map(\.isCompressed))
        compressBox.isEnabled = entries.allSatisfy(\.compressionSupported)
        let folders = entries.filter(\.isFolderLike)
        let onStartupVolume = entries.contains { $0.containingVolume?.isStartupVolume ?? true }
        indexingBox.state = changes.spotlightIndexing.map { $0 ? .on : .off } ?? (entries.contains(where: Self.isExcludedFromIndex) ? .off : .on)
        indexingBox.isHidden = folders.isEmpty || onStartupVolume
        spotlightSettingsButton.isHidden = !(folders.isEmpty || onStartupVolume)
        indexedValue.stringValue = entries.contains(where: Self.isExcludedFromIndex) ? loc("properties.advanced.indexedNo") : loc("properties.advanced.indexedYes")
        encryptBox.isEnabled = false
        encryptBox.state = .off
        let encrypted = entries.first?.containingVolume?.isEncrypted ?? false
        encryptNote.stringValue = encrypted ? loc("properties.advanced.encryptionYes") : loc("properties.advanced.encryptionNo")
        backupBox.target = self
        compressBox.target = self
        indexingBox.target = self
        backupBox.action = #selector(normalize(_:))
        compressBox.action = #selector(normalize(_:))
        indexingBox.action = #selector(normalize(_:))
        okButton.target = self
        okButton.action = #selector(okPressed(_:))
        cancelButton.target = self
        cancelButton.action = #selector(cancelPressed(_:))
        spotlightSettingsButton.target = self
        spotlightSettingsButton.action = #selector(openSpotlightSettings(_:))
        timeMachineButton.target = self
        timeMachineButton.action = #selector(openTimeMachineSettings(_:))
        encryptedImageButton.target = self
        encryptedImageButton.action = #selector(createEncryptedImage(_:))
        let folder = entries.count == 1 && entries[0].kind == .folder ? entries[0].item : nil
        encryptedImageButton.isHidden = folder == nil
        encryptedImageButton.isEnabled = folder.map { context.canPerform(.driveNewDiskImageFromFolder, on: $0, targetKind: .folder) } ?? false
        initialBackup = backupBox.state
        initialCompress = compressBox.state
        initialIndexing = indexingBox.state
        window.setContentSize(stack.fittingSize)
        window.initialFirstResponder = backupBox
    }

    private var initialBackup: NSControl.StateValue = .off
    private var initialCompress: NSControl.StateValue = .off
    private var initialIndexing: NSControl.StateValue = .off

    /// Whether an item lies in a folder Spotlight does not index (`.noindex`, DEV-168).
    static func isExcludedFromIndex(_ entry: PropertiesEntry) -> Bool {
        entry.url.pathComponents.contains { $0.hasSuffix(".noindex") }
    }

    private static func inverse(_ state: NSControl.StateValue) -> NSControl.StateValue {
        switch state {
        case .on: .off
        case .off: .on
        default: .mixed
        }
    }

    @objc private func normalize(_ sender: NSButton) {
        let initial: NSControl.StateValue = sender === backupBox ? initialBackup : (sender === compressBox ? initialCompress : initialIndexing)
        sender.state = GeneralTab.normalizedClick(sender.state, initial: initial)
    }

    /// Shows the sheet; `true` when the choices were recorded.
    @discardableResult
    func run() async -> Bool {
        let session = DialogSession<Bool>(window: window, host: context.host, placement: context.sheetPlacement)
        self.session = session
        return await session.run(cancelResult: false)
    }

    @objc private func okPressed(_ sender: Any?) {
        let model = context.model
        if backupBox.state != initialBackup, backupBox.state != .mixed {
            model.changes.excludedFromBackup = backupBox.state == .off
        }
        if compressBox.state != initialCompress, compressBox.state != .mixed {
            model.changes.compressed = compressBox.state == .on
        }
        if indexingBox.state != initialIndexing, !indexingBox.isHidden, indexingBox.state != .mixed {
            model.changes.spotlightIndexing = indexingBox.state == .on
        }
        session?.finish(true)
    }

    @objc private func cancelPressed(_ sender: Any?) {
        session?.finish(false)
    }

    @objc private func openSpotlightSettings(_ sender: Any?) {
        if let url = Self.spotlightSettingsURL { context.openURL(url) }
    }

    @objc private func openTimeMachineSettings(_ sender: Any?) {
        if let url = Self.timeMachineSettingsURL { context.openURL(url) }
    }

    /// Create Encrypted Disk Image…: closes the sheet and runs New Disk Image from Folder for the
    /// folder with encryption asked for (PANE-117).
    @objc func createEncryptedImage(_ sender: Any?) {
        guard let item = context.model.entry?.item else { return }
        session?.finish(false)
        var commandContext = context.commandContext(for: item, targetKind: .folder)
        commandContext.payload = Self.encryptedImagePayload
        let dispatcher = context.model.app.dispatcher
        let context = context
        Task {
            let result = await dispatcher.perform(.driveNewDiskImageFromFolder, in: commandContext)
            context.reportIfRefused(result)
        }
    }
}
