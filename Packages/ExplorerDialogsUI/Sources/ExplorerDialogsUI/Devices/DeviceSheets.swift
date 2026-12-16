import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerOperations
import ExplorerSystem
import Foundation

// MARK: - Disk image password (DEV-035)

/// The answer of the disk image password sheet (DEV-035).
public nonisolated struct DiskImagePasswordAnswer: Hashable, Sendable {
    /// The typed password (passed to `hdiutil` on standard input only).
    public var password: DiskPassword
    /// [x] Remember password in my keychain.
    public var remembersPassword: Bool

    /// An answer.
    public init(password: DiskPassword, remembersPassword: Bool) {
        self.password = password
        self.remembersPassword = remembersPassword
    }
}

/// The password sheet of an encrypted disk image (DEV-035): "Enter a password to access
/// “NAME”.", the password field, [ ] Remember password in my keychain, [Cancel] [OK]. A wrong
/// password shows the sheet again with "The password is incorrect." MacExplorer never hands
/// encrypted images to the system's DiskImageMounter (it would open a Finder window).
public final class DiskImagePasswordSheet: NSObject, NSTextFieldDelegate {
    /// The window.
    public let window: DialogWindow
    /// "Enter a password to access “NAME”."
    public let messageLabel: NSTextField
    /// The password.
    public let passwordField: NSSecureTextField
    /// Remember password in my keychain.
    public let rememberBox: NSButton
    /// "The password is incorrect." after a failed attempt.
    public let problemLabel: NSTextField
    /// [OK].
    public let okButton: DialogButton
    /// [Cancel].
    public let cancelButton: DialogButton
    private var session: DialogSession<DiskImagePasswordAnswer?>?

    /// A sheet for the image `imageName`; `isRetry` shows that the last password was wrong.
    public init(imageName: String, isRetry: Bool = false) {
        let width: CGFloat = 380
        messageLabel = FormGridView.note(DiskImageService.passwordPrompt(imageName), width: width)
        messageLabel.textColor = .labelColor
        messageLabel.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        let passwordLabel = NSTextField(labelWithString: loc("diskImagePassword.label"))
        passwordField = SheetBuilder.secureField(width: width - 80, identifier: "diskImagePassword.password",
                                                 label: loc("diskImagePassword.label").trimmingColon)
        passwordField.setAccessibilityTitleUIElement(passwordLabel)
        rememberBox = makeCheckbox(DiskImageService.rememberPasswordLabel, identifier: "diskImagePassword.remember", target: nil, action: nil)
        problemLabel = SheetBuilder.note(width: width, identifier: "diskImagePassword.problem")
        problemLabel.textColor = .systemRed
        problemLabel.stringValue = isRetry ? loc("diskImagePassword.wrong") : ""
        problemLabel.isHidden = !isRetry
        okButton = DialogButton(spec: DialogButtonSpec(id: "ok", title: loc("dialog.ok"), role: .default), target: nil, action: nil)
        cancelButton = DialogButton(spec: DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel), target: nil, action: nil)
        let icon = NSImageView(image: SymbolCatalog.image("lock.fill", accessibilityDescription: nil, pointSize: 28))
        icon.contentTintColor = .secondaryLabelColor
        icon.hideFromAccessibility()
        let top = FormGridView.row([icon, messageLabel], spacing: 12)
        top.alignment = .top
        let buttons = SheetBuilder.buttonRow([cancelButton, okButton], width: width + 40)
        let content = SheetBuilder.content([top, FormGridView.row([passwordLabel, passwordField]), rememberBox, problemLabel, buttons])
        window = SheetBuilder.window(content: content, title: loc("diskImagePassword.title"), cancelButton: cancelButton,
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
    public func run(host: any DialogPresentationHost, placement: DialogPlacement) async -> DiskImagePasswordAnswer? {
        let session = DialogSession<DiskImagePasswordAnswer?>(window: window, host: host, placement: placement)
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
        session?.finish(DiskImagePasswordAnswer(password: DiskPassword(password), remembersPassword: rememberBox.state == .on))
    }

    @objc private func cancelPressed(_ sender: Any?) {
        session?.finish(nil)
    }
}

// MARK: - New Disk Image (DEV-039)

/// The state of the New Disk Image sheet (DEV-039): name (the folder's name), format,
/// encryption with password and verification, destination (the folder's parent).
@MainActor
public final class NewDiskImageModel {
    /// The folder the image is made from.
    public let folder: URL
    /// The formats offered, the default first.
    public let formats: [DiskImageCreationFormat]
    /// The encryptions offered.
    public let encryptions: [DiskImageEncryption]
    /// The image and volume name.
    public var name: String
    /// The format.
    public var format: DiskImageCreationFormat
    /// The encryption.
    public var encryption: DiskImageEncryption
    /// The password of an encrypted image.
    public var password = ""
    /// The repeated password.
    public var verification = ""
    /// The folder the image is written to.
    public var destination: URL
    private let namingStyle: NameGenerator.Style

    /// A model preset from `options`.
    public init(folder: URL, options: DiskImageCreationOptions, formats: [DiskImageCreationFormat] = DiskImageCreationFormat.allCases,
                encryptions: [DiskImageEncryption] = DiskImageEncryption.allCases) {
        self.folder = folder
        self.formats = formats.isEmpty ? DiskImageCreationFormat.allCases : formats
        self.encryptions = encryptions.isEmpty ? DiskImageEncryption.allCases : encryptions
        name = options.name
        format = options.format
        encryption = options.encryption
        destination = options.destination ?? folder.deletingLastPathComponent()
        namingStyle = options.namingStyle
        if let password = options.password {
            self.password = password.value
            verification = password.value
        }
    }

    /// Whether the password fields apply.
    public var isEncrypted: Bool { encryption != .none }

    /// Why [Create] is not possible, `nil` when it is.
    public var problem: String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return loc("newDiskImage.problem.name") }
        if let issue = NameValidator.validate(trimmed, rules: .apfs, isFolder: false).issues.first(where: { !$0.isWarning }) {
            return issue.localizedDescription
        }
        guard isEncrypted else { return nil }
        if password.isEmpty { return loc("newDiskImage.problem.password") }
        if password != verification { return loc("newDiskImage.problem.mismatch") }
        return nil
    }

    /// The options of [Create].
    public var result: DiskImageCreationOptions? {
        guard problem == nil else { return nil }
        return DiskImageCreationOptions(name: name.trimmingCharacters(in: .whitespacesAndNewlines), format: format, encryption: encryption,
                                        password: isEncrypted ? DiskPassword(password) : nil, destination: destination, namingStyle: namingStyle)
    }
}

/// The New Disk Image sheet (DEV-039, New Disk Image from “Folder”…): Name, Image format
/// (Compressed UDZO first), Encryption (None, AES-128, AES-256) with Password and Verify,
/// Where (the folder's parent, [Choose…]), [Cancel] [Create].
public final class NewDiskImageSheet: NSObject, NSTextFieldDelegate {
    /// Refusals and announcements (set by the dialog owner).
    public var feedback: DialogFeedback = .none
    /// The model.
    public let model: NewDiskImageModel
    /// The window.
    public let window: DialogWindow
    /// The form.
    public let form: FormGridView
    /// The name.
    public let nameField: NSTextField
    /// The format.
    public let formatPopUp: NSPopUpButton
    /// The encryption.
    public let encryptionPopUp: NSPopUpButton
    /// The password.
    public let passwordField: NSSecureTextField
    /// The repeated password.
    public let verifyField: NSSecureTextField
    /// The destination.
    public let destinationControl = NSPathControl()
    /// [Choose…].
    public let chooseButton: NSButton
    /// The validation note.
    public let problemLabel: NSTextField
    /// [Create].
    public let createButton: DialogButton
    /// [Cancel].
    public let cancelButton: DialogButton
    private let chooser: any FolderChoosing
    private var session: DialogSession<DiskImageCreationOptions?>?

    /// A sheet for `model`; [Choose…] asks `chooser`.
    public init(model: NewDiskImageModel, chooser: any FolderChoosing) {
        self.model = model
        self.chooser = chooser
        let fieldWidth: CGFloat = 280
        form = FormGridView(valueWidth: fieldWidth)
        nameField = SheetBuilder.textField(model.name, policy: .name(.apfs), width: fieldWidth, identifier: "newDiskImage.name",
                                           label: loc("newDiskImage.name").trimmingColon)
        formatPopUp = SheetBuilder.popUp(identifier: "newDiskImage.format", label: loc("newDiskImage.format").trimmingColon, width: fieldWidth)
        encryptionPopUp = SheetBuilder.popUp(identifier: "newDiskImage.encryption", label: loc("newDiskImage.encryption").trimmingColon,
                                             width: fieldWidth)
        passwordField = SheetBuilder.secureField(width: fieldWidth, identifier: "newDiskImage.password", label: loc("newDiskImage.password").trimmingColon)
        verifyField = SheetBuilder.secureField(width: fieldWidth, identifier: "newDiskImage.verify", label: loc("newDiskImage.verify").trimmingColon)
        chooseButton = makeButton(loc("createArchive.choose"), identifier: "newDiskImage.choose", target: nil, action: nil)
        problemLabel = SheetBuilder.note(width: 400, identifier: "newDiskImage.problem")
        createButton = DialogButton(spec: DialogButtonSpec(id: "create", title: loc("newDiskImage.create"), role: .default), target: nil, action: nil)
        cancelButton = DialogButton(spec: DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel), target: nil, action: nil)
        destinationControl.pathStyle = .standard
        destinationControl.isEditable = false
        destinationControl.url = model.destination
        destinationControl.setAccessibleName(loc("newDiskImage.destination").trimmingColon)
        destinationControl.setAccessibilityIdentifier("newDiskImage.destination")
        destinationControl.translatesAutoresizingMaskIntoConstraints = false
        destinationControl.widthAnchor.constraint(equalToConstant: fieldWidth - 100).isActive = true
        form.addRow("name", label: loc("newDiskImage.name"), value: nameField)
        nameField.setAccessibilityTitleUIElement(form.rows["name"]?.labelField)
        form.addRow("destination", label: loc("newDiskImage.destination"), value: FormGridView.row([destinationControl, chooseButton]))
        form.addSeparator("separator.format")
        form.addRow("format", label: loc("newDiskImage.format"), value: formatPopUp)
        form.addRow("encryption", label: loc("newDiskImage.encryption"), value: encryptionPopUp)
        form.addRow("password", label: loc("newDiskImage.password"), value: passwordField)
        form.addRow("verify", label: loc("newDiskImage.verify"), value: verifyField)
        let title = loc("newDiskImage.title \(FileNameCodec.displayName(of: model.folder))")
        let heading = FormGridView.heading(title)
        let buttons = SheetBuilder.buttonRow([cancelButton, createButton], width: 420)
        let content = SheetBuilder.content([heading, form, problemLabel, buttons])
        window = SheetBuilder.window(content: content, title: title, cancelButton: cancelButton, initialFirstResponder: nameField)
        super.init()
        for format in model.formats {
            SheetBuilder.addItem(format.localizedTitle, identifier: format.rawValue, to: formatPopUp)
        }
        for encryption in model.encryptions {
            SheetBuilder.addItem(encryption.localizedTitle, identifier: encryption.rawValue, to: encryptionPopUp)
        }
        SheetBuilder.select(model.format.rawValue, in: formatPopUp)
        SheetBuilder.select(model.encryption.rawValue, in: encryptionPopUp)
        passwordField.stringValue = model.password
        verifyField.stringValue = model.verification
        for popUp in [formatPopUp, encryptionPopUp] {
            popUp.target = self
            popUp.action = #selector(popUpChanged(_:))
        }
        for field in [nameField, passwordField, verifyField] { field.delegate = self }
        chooseButton.target = self
        chooseButton.action = #selector(choosePressed(_:))
        createButton.target = self
        createButton.action = #selector(createPressed(_:))
        cancelButton.target = self
        cancelButton.action = #selector(cancelPressed(_:))
        update()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    /// Shows the sheet; the options, `nil` = cancelled.
    public func run(host: any DialogPresentationHost, placement: DialogPlacement) async -> DiskImageCreationOptions? {
        let session = DialogSession<DiskImageCreationOptions?>(window: window, host: host, placement: placement)
        self.session = session
        session.onPresented = { [weak self] in
            guard let self else { return }
            self.window.makeFirstResponder(self.nameField)
            self.nameField.currentEditor()?.selectAll(nil)
        }
        return await session.run(cancelResult: nil)
    }

    /// Shows the password rows for an encrypted image and the current problem.
    public func update() {
        form.setHidden(!model.isEncrypted, row: "password")
        form.setHidden(!model.isEncrypted, row: "verify")
        let problem = model.problem
        let isUntouched = model.isEncrypted && model.password.isEmpty && model.verification.isEmpty
        problemLabel.stringValue = problem ?? ""
        problemLabel.textColor = .systemRed
        problemLabel.isHidden = problem == nil || isUntouched
        createButton.isEnabled = problem == nil
        SheetBuilder.fitToContent(window)
    }

    public func controlTextDidChange(_ notification: Notification) {
        guard let field = notification.object as? NSTextField else { return }
        let text = field.currentEditor()?.string ?? field.stringValue
        switch field {
        case nameField: model.name = text
        case passwordField: model.password = text
        case verifyField: model.verification = text
        default: break
        }
        update()
    }

    @objc private func popUpChanged(_ sender: NSPopUpButton) {
        if let format = SheetBuilder.selectedIdentifier(of: formatPopUp).flatMap(DiskImageCreationFormat.init(rawValue:)) { model.format = format }
        if let encryption = SheetBuilder.selectedIdentifier(of: encryptionPopUp).flatMap(DiskImageEncryption.init(rawValue:)) {
            model.encryption = encryption
        }
        update()
        if sender === encryptionPopUp, model.isEncrypted { window.makeFirstResponder(passwordField) }
    }

    @objc private func choosePressed(_ sender: Any?) {
        Task { await chooseDestination() }
    }

    /// [Choose…]: another destination folder.
    public func chooseDestination() async {
        guard let folder = await chooser.chooseFolder(prompt: loc("createArchive.choosePrompt"), startingAt: model.destination, parent: window) else { return }
        model.destination = folder
        destinationControl.url = folder
    }

    @objc private func createPressed(_ sender: Any?) {
        guard let result = model.result else {
            feedback.refuse(model.problem ?? loc("newDiskImage.problem.name"))
            return
        }
        session?.finish(result)
    }

    @objc private func cancelPressed(_ sender: Any?) {
        session?.finish(nil)
    }
}

// MARK: - Import Pictures and Videos (DEV-031)

/// What the Import sheet starts with and answers (DEV-031).
public nonisolated struct ImportPicturesSheetOptions: Hashable, Sendable {
    /// The folder the pictures and videos go into (default `~/Pictures`).
    public var destination: URL
    /// The subfolder naming (default Year-Month, "Group by month").
    public var subfolders: ImportJob.Subfolders
    /// Delete from device after importing.
    public var deletesAfterImport: Bool

    /// Options.
    public init(destination: URL, subfolders: ImportJob.Subfolders = .yearMonth, deletesAfterImport: Bool = false) {
        self.destination = destination
        self.subfolders = subfolders
        self.deletesAfterImport = deletesAfterImport
    }
}

/// The answer of the Import sheet.
public nonisolated enum ImportPicturesSheetAnswer: Hashable, Sendable {
    /// [Import] with these options.
    case importItems(ImportPicturesSheetOptions)
    /// [Open Photos]: Photos imports instead (its import view shows the device).
    case openPhotos
    /// [Open Image Capture].
    case openImageCapture
}

/// The Import Pictures and Videos sheet (DEV-031): Import to (default `~/Pictures`, [Choose…]),
/// Subfolders (None · Year · Year-Month · Date taken), [ ] Delete from device after importing,
/// [Open Photos] [Open Image Capture] … [Cancel] [Import].
public final class ImportPicturesSheet: NSObject {
    /// The window.
    public let window: DialogWindow
    /// The form.
    public let form: FormGridView
    /// The destination.
    public let destinationControl = NSPathControl()
    /// [Choose…].
    public let chooseButton: NSButton
    /// The subfolder naming.
    public let subfoldersPopUp: NSPopUpButton
    /// Delete from device after importing.
    public let deleteBox: NSButton
    /// [Open Photos].
    public let openPhotosButton: DialogButton
    /// [Open Image Capture].
    public let openImageCaptureButton: DialogButton
    /// [Import].
    public let importButton: DialogButton
    /// [Cancel].
    public let cancelButton: DialogButton
    /// The options chosen so far.
    public private(set) var options: ImportPicturesSheetOptions
    private let chooser: any FolderChoosing
    private var session: DialogSession<ImportPicturesSheetAnswer?>?

    /// A sheet for the device `sourceName`, preset with `options`.
    public init(sourceName: String, options: ImportPicturesSheetOptions, chooser: any FolderChoosing) {
        self.options = options
        self.chooser = chooser
        let fieldWidth: CGFloat = 300
        form = FormGridView(valueWidth: fieldWidth)
        chooseButton = makeButton(loc("createArchive.choose"), identifier: "importPictures.choose", target: nil, action: nil)
        subfoldersPopUp = SheetBuilder.popUp(identifier: "importPictures.subfolders", label: loc("importPictures.subfolders").trimmingColon,
                                             width: fieldWidth)
        deleteBox = makeCheckbox(loc("importPictures.delete"), identifier: "importPictures.delete", target: nil, action: nil)
        openPhotosButton = DialogButton(spec: DialogButtonSpec(id: "openPhotos", title: loc("importPictures.openPhotos"), role: .auxiliary),
                                        target: nil, action: nil)
        openImageCaptureButton = DialogButton(spec: DialogButtonSpec(id: "openImageCapture", title: DeviceBrowser.openImageCaptureTitle,
                                                                     role: .auxiliary), target: nil, action: nil)
        importButton = DialogButton(spec: DialogButtonSpec(id: "import", title: loc("importPictures.import"), role: .default), target: nil, action: nil)
        cancelButton = DialogButton(spec: DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel), target: nil, action: nil)
        destinationControl.pathStyle = .standard
        destinationControl.isEditable = false
        destinationControl.url = options.destination
        destinationControl.setAccessibleName(loc("importPictures.destination").trimmingColon)
        destinationControl.setAccessibilityIdentifier("importPictures.destination")
        destinationControl.translatesAutoresizingMaskIntoConstraints = false
        destinationControl.widthAnchor.constraint(equalToConstant: fieldWidth - 100).isActive = true
        form.addRow("destination", label: loc("importPictures.destination"), value: FormGridView.row([destinationControl, chooseButton]))
        form.addRow("subfolders", label: loc("importPictures.subfolders"), value: subfoldersPopUp)
        form.addValueOnlyRow("delete", value: deleteBox)
        let title = loc("importPictures.title \(sourceName)")
        let heading = FormGridView.heading(title)
        let buttons = SheetBuilder.buttonRow([openPhotosButton, openImageCaptureButton, cancelButton, importButton], width: 560)
        let content = SheetBuilder.content([heading, form, buttons])
        window = SheetBuilder.window(content: content, title: title, cancelButton: cancelButton, initialFirstResponder: subfoldersPopUp)
        super.init()
        for subfolders in ImportJob.Subfolders.allCases {
            SheetBuilder.addItem(Self.title(of: subfolders), identifier: subfolders.rawValue, to: subfoldersPopUp)
        }
        SheetBuilder.select(options.subfolders.rawValue, in: subfoldersPopUp)
        deleteBox.state = options.deletesAfterImport ? .on : .off
        subfoldersPopUp.target = self
        subfoldersPopUp.action = #selector(controlChanged(_:))
        deleteBox.target = self
        deleteBox.action = #selector(controlChanged(_:))
        chooseButton.target = self
        chooseButton.action = #selector(choosePressed(_:))
        for button in [openPhotosButton, openImageCaptureButton, importButton, cancelButton] {
            button.target = self
            button.action = #selector(buttonPressed(_:))
        }
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    /// "Year-Month (group by month)".
    public static func title(of subfolders: ImportJob.Subfolders) -> String {
        switch subfolders {
        case .none: loc("importPictures.subfolders.none")
        case .year: loc("importPictures.subfolders.year")
        case .yearMonth: loc("importPictures.subfolders.yearMonth")
        case .dateTaken: loc("importPictures.subfolders.dateTaken")
        }
    }

    /// Shows the sheet; the answer, `nil` = cancelled.
    public func run(host: any DialogPresentationHost, placement: DialogPlacement) async -> ImportPicturesSheetAnswer? {
        let session = DialogSession<ImportPicturesSheetAnswer?>(window: window, host: host, placement: placement)
        self.session = session
        return await session.run(cancelResult: nil)
    }

    @objc private func controlChanged(_ sender: Any?) {
        if let subfolders = SheetBuilder.selectedIdentifier(of: subfoldersPopUp).flatMap(ImportJob.Subfolders.init(rawValue:)) {
            options.subfolders = subfolders
        }
        options.deletesAfterImport = deleteBox.state == .on
    }

    @objc private func choosePressed(_ sender: Any?) {
        Task { await chooseDestination() }
    }

    /// [Choose…]: another destination folder.
    public func chooseDestination() async {
        guard let folder = await chooser.chooseFolder(prompt: loc("createArchive.choosePrompt"), startingAt: options.destination, parent: window) else {
            return
        }
        options.destination = folder
        destinationControl.url = folder
    }

    @objc private func buttonPressed(_ sender: DialogButton) {
        controlChanged(sender)
        switch sender.spec.id {
        case "import": session?.finish(.importItems(options))
        case "openPhotos": session?.finish(.openPhotos)
        case "openImageCapture": session?.finish(.openImageCapture)
        default: session?.finish(nil)
        }
    }
}

// MARK: - Burn Disc Image (DEV-037)

/// The answer of the Burn Disc Image sheet (DEV-037).
public nonisolated struct BurnDiscSheetAnswer: Hashable, Sendable {
    /// The chosen burner.
    public var burner: OpticalDrive
    /// Verify disc after burning, Eject when done.
    public var options: BurnOptions

    /// An answer.
    public init(burner: OpticalDrive, options: BurnOptions) {
        self.burner = burner
        self.options = options
    }
}

/// The Burn Disc Image sheet (DEV-037): the burner pop-up, [x] Verify disc after burning,
/// [x] Eject when done (both on by default), [Cancel] [Burn].
public final class BurnDiscSheet: NSObject {
    /// The window.
    public let window: DialogWindow
    /// The burners.
    public let burnerPopUp: NSPopUpButton
    /// Verify disc after burning.
    public let verifyBox: NSButton
    /// Eject when done.
    public let ejectBox: NSButton
    /// [Burn].
    public let burnButton: DialogButton
    /// [Cancel].
    public let cancelButton: DialogButton
    /// The burners offered.
    public let burners: [OpticalDrive]
    private var session: DialogSession<BurnDiscSheetAnswer?>?

    /// A sheet for the image `imageName` and the attached `burners`.
    public init(imageName: String, burners: [OpticalDrive], options: BurnOptions = BurnOptions()) {
        self.burners = burners
        let form = FormGridView(valueWidth: 280)
        burnerPopUp = SheetBuilder.popUp(identifier: "burnDisc.burner", label: loc("burnDisc.burner").trimmingColon, width: 280)
        verifyBox = makeCheckbox(BurnService.verifyTitle, identifier: "burnDisc.verify", target: nil, action: nil)
        ejectBox = makeCheckbox(BurnService.ejectWhenDoneTitle, identifier: "burnDisc.eject", target: nil, action: nil)
        burnButton = DialogButton(spec: DialogButtonSpec(id: "burn", title: loc("burnDisc.burn"), role: .default), target: nil, action: nil)
        cancelButton = DialogButton(spec: DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel), target: nil, action: nil)
        form.addRow("burner", label: loc("burnDisc.burner"), value: burnerPopUp)
        form.addValueOnlyRow("verify", value: verifyBox)
        form.addValueOnlyRow("eject", value: ejectBox)
        let title = loc("burnDisc.title \(imageName)")
        let buttons = SheetBuilder.buttonRow([cancelButton, burnButton], width: 380)
        let content = SheetBuilder.content([FormGridView.heading(title), form, buttons])
        window = SheetBuilder.window(content: content, title: title, cancelButton: cancelButton, initialFirstResponder: burnerPopUp)
        super.init()
        for burner in burners { SheetBuilder.addItem(burner.name, identifier: burner.id, to: burnerPopUp) }
        verifyBox.state = options.verifies ? .on : .off
        ejectBox.state = options.ejects ? .on : .off
        burnButton.isEnabled = !burners.isEmpty
        burnButton.target = self
        burnButton.action = #selector(burnPressed(_:))
        cancelButton.target = self
        cancelButton.action = #selector(cancelPressed(_:))
        SheetBuilder.fitToContent(window)
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    /// Shows the sheet; the burner and options, `nil` = cancelled.
    public func run(host: any DialogPresentationHost, placement: DialogPlacement) async -> BurnDiscSheetAnswer? {
        let session = DialogSession<BurnDiscSheetAnswer?>(window: window, host: host, placement: placement)
        self.session = session
        return await session.run(cancelResult: nil)
    }

    @objc private func burnPressed(_ sender: Any?) {
        guard let id = SheetBuilder.selectedIdentifier(of: burnerPopUp), let burner = burners.first(where: { $0.id == id }) else { return }
        session?.finish(BurnDiscSheetAnswer(burner: burner, options: BurnOptions(verifies: verifyBox.state == .on, ejects: ejectBox.state == .on)))
    }

    @objc private func cancelPressed(_ sender: Any?) {
        session?.finish(nil)
    }
}

// MARK: - Runner

/// Runs the device sheets for the app's command panels (DEV-031, DEV-035, DEV-037, DEV-039,
/// DEV-017): each sheet appears on the anchor's window.
public final class DeviceDialogs {
    /// The environment.
    public let environment: DialogEnvironment
    /// The host.
    public let host: any DialogPresentationHost
    /// Resolves anchors to browser windows.
    public let placement: DialogPlacementResolver
    /// [Choose…] of the sheets.
    public var chooser: any FolderChoosing
    /// The sheets shown last (tests).
    public private(set) var currentPasswordSheet: DiskImagePasswordSheet?
    public private(set) var currentVolumePasswordSheet: VolumePasswordSheet?
    public private(set) var currentNewDiskImageSheet: NewDiskImageSheet?
    public private(set) var currentImportSheet: ImportPicturesSheet?
    public private(set) var currentBurnSheet: BurnDiscSheet?
    public internal(set) var currentFormatSheet: FormatSheet?
    /// The erase confirmation of the Format sheet shown last (tests answer it).
    public internal(set) var currentFormatAlert: AlertDialog?

    /// A runner.
    public init(environment: DialogEnvironment, host: any DialogPresentationHost, placement: DialogPlacementResolver, chooser: any FolderChoosing) {
        self.environment = environment
        self.host = host
        self.placement = placement
        self.chooser = chooser
    }

    func resolve(_ anchor: DialogAnchor) -> DialogPlacement {
        placement.placement(for: DialogAnchor(windowID: anchor.windowID))
    }

    /// The password of an encrypted disk image (DEV-035); `isRetry` after a wrong password.
    public func askDiskImagePassword(imageName: String, isRetry: Bool, anchor: DialogAnchor) async -> DiskImagePasswordAnswer? {
        let sheet = DiskImagePasswordSheet(imageName: imageName, isRetry: isRetry)
        currentPasswordSheet = sheet
        environment.announce(isRetry ? loc("diskImagePassword.wrong") : sheet.messageLabel.stringValue, isRetry ? .high : .medium)
        return await sheet.run(host: host, placement: resolve(anchor))
    }

    /// The password sheet of Encrypt, Decrypt, Unlock and Change Password (DEV-024); a problem
    /// of the previous attempt is shown and announced at high priority. `nil` = cancelled.
    public func askVolumePassword(_ content: VolumePasswordSheetContent, anchor: DialogAnchor) async -> VolumePasswordSheetAnswer? {
        let sheet = VolumePasswordSheet(content: content)
        sheet.feedback = DialogFeedback(environment: environment)
        currentVolumePasswordSheet = sheet
        if let problem = content.problem {
            environment.announce(problem, .high)
        } else {
            environment.announce(content.message, .medium)
        }
        return await sheet.run(host: host, placement: resolve(anchor))
    }

    /// The New Disk Image sheet (DEV-039).
    public func chooseDiskImageOptions(folder: URL, options: DiskImageCreationOptions, formats: [DiskImageCreationFormat],
                                       encryptions: [DiskImageEncryption], anchor: DialogAnchor) async -> DiskImageCreationOptions? {
        let sheet = NewDiskImageSheet(model: NewDiskImageModel(folder: folder, options: options, formats: formats, encryptions: encryptions),
                                      chooser: chooser)
        sheet.feedback = DialogFeedback(environment: environment)
        currentNewDiskImageSheet = sheet
        environment.announce(sheet.window.title, .medium)
        return await sheet.run(host: host, placement: resolve(anchor))
    }

    /// The Import Pictures and Videos sheet (DEV-031).
    public func chooseImportOptions(sourceName: String, options: ImportPicturesSheetOptions, anchor: DialogAnchor) async -> ImportPicturesSheetAnswer? {
        let sheet = ImportPicturesSheet(sourceName: sourceName, options: options, chooser: chooser)
        currentImportSheet = sheet
        environment.announce(sheet.window.title, .medium)
        return await sheet.run(host: host, placement: resolve(anchor))
    }

    /// The Burn Disc Image sheet (DEV-037).
    public func chooseBurnOptions(imageName: String, burners: [OpticalDrive], anchor: DialogAnchor) async -> BurnDiscSheetAnswer? {
        let sheet = BurnDiscSheet(imageName: imageName, burners: burners)
        currentBurnSheet = sheet
        environment.announce(sheet.window.title, .medium)
        return await sheet.run(host: host, placement: resolve(anchor))
    }
}
