import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerOperations
import Foundation

/// Chooses a folder for the archive sheets' [Choose…] (an `NSOpenPanel` sheet on the dialog;
/// tests answer from a script).
@MainActor
public protocol FolderChoosing: AnyObject {
    /// A folder (the panel can create folders), `nil` = cancelled.
    func chooseFolder(prompt: String, startingAt folder: URL?, parent: NSWindow?) async -> URL?
    /// Several folders (Search Again In ▸ Custom…, SRCH-013); `nil` = cancelled.
    func chooseFolders(title: String, prompt: String, startingAt folder: URL?, parent: NSWindow?) async -> [URL]?
}

/// The production folder chooser.
public final class SystemFolderChooser: FolderChoosing {
    /// A chooser.
    public init() {}

    public func chooseFolder(prompt: String, startingAt folder: URL?, parent: NSWindow?) async -> URL? {
        let panel = Self.panel(prompt: prompt, folder: folder, multiple: false)
        return await Self.run(panel, parent: parent) ? panel.url : nil
    }

    public func chooseFolders(title: String, prompt: String, startingAt folder: URL?, parent: NSWindow?) async -> [URL]? {
        let panel = Self.panel(prompt: prompt, folder: folder, multiple: true)
        panel.message = title
        return await Self.run(panel, parent: parent) ? panel.urls : nil
    }

    private static func panel(prompt: String, folder: URL?, multiple: Bool) -> NSOpenPanel {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = multiple
        panel.prompt = prompt
        panel.directoryURL = folder
        return panel
    }

    private static func run(_ panel: NSOpenPanel, parent: NSWindow?) async -> Bool {
        let response: NSApplication.ModalResponse
        if let parent, parent.isVisible {
            response = await panel.beginSheetModal(for: parent)
        } else {
            response = panel.runModal()
        }
        return response == .OK
    }
}

// MARK: - Create Archive (DEV-088)

/// The Create Archive sheet: the Windows 24H2 wizard fields in order — Destination, file name,
/// Archive format, Compression method, Compression level, Retain symbolic links, Retain hard
/// links — then the collapsed More options (password with confirmation and encryption for ZIP,
/// Include macOS metadata, Exclude .DS_Store files) and [Cancel] [Create].
public final class CreateArchiveSheet: NSObject, NSTextFieldDelegate {
    /// Refusals and announcements (A11Y-G020, A11Y-G121; set by the dialog owner).
    public var feedback: DialogFeedback = .none
    /// The model.
    public let model: CreateArchiveModel
    /// The window.
    public let window: DialogWindow
    /// The form.
    public let form: FormGridView
    /// The destination path.
    public let destinationControl = NSPathControl()
    /// [Choose…].
    public let chooseButton: NSButton
    /// The base name.
    public let nameField: NSTextField
    /// The extension after the name (".zip").
    public let extensionLabel = NSTextField(labelWithString: "")
    /// Archive format.
    public let formatPopUp: NSPopUpButton
    /// Compression method.
    public let methodPopUp: NSPopUpButton
    /// Compression level.
    public let levelPopUp: NSPopUpButton
    /// Retain symbolic links.
    public let symbolicLinksBox: NSButton
    /// Retain hard links.
    public let hardLinksBox: NSButton
    /// More options.
    public let moreOptions: DisclosureRow
    /// Password.
    public let passwordField: NSSecureTextField
    /// Confirm password.
    public let confirmationField: NSSecureTextField
    /// Encryption.
    public let encryptionPopUp: NSPopUpButton
    /// Include macOS metadata.
    public let metadataBox: NSButton
    /// Exclude .DS_Store files.
    public let dsStoreBox: NSButton
    /// The validation note.
    public let problemLabel: NSTextField
    /// [Create].
    public let createButton: DialogButton
    /// [Cancel].
    public let cancelButton: DialogButton
    private let chooser: any FolderChoosing
    private let homeDirectory: URL
    private var session: DialogSession<CreateArchiveResult?>?

    private static let optionRows = ["password", "confirmation", "encryption", "metadata", "dsStore"]

    /// A sheet for `model`.
    public init(model: CreateArchiveModel, chooser: any FolderChoosing, homeDirectory: URL) {
        self.model = model
        self.chooser = chooser
        self.homeDirectory = homeDirectory
        let fieldWidth: CGFloat = 300
        form = FormGridView(valueWidth: fieldWidth)
        chooseButton = makeButton(loc("createArchive.choose"), identifier: "createArchive.choose", target: nil, action: nil)
        nameField = SheetBuilder.textField(model.baseName, policy: .name(.apfs), width: 220, identifier: "createArchive.name",
                                           label: loc("createArchive.name").trimmingColon)
        formatPopUp = SheetBuilder.popUp(identifier: "createArchive.format", label: loc("createArchive.format").trimmingColon, width: fieldWidth)
        methodPopUp = SheetBuilder.popUp(identifier: "createArchive.method", label: loc("createArchive.method").trimmingColon, width: fieldWidth)
        levelPopUp = SheetBuilder.popUp(identifier: "createArchive.level", label: loc("createArchive.level").trimmingColon, width: 120)
        symbolicLinksBox = makeCheckbox(loc("createArchive.symbolicLinks"), identifier: "createArchive.symbolicLinks", target: nil, action: nil)
        hardLinksBox = makeCheckbox(loc("createArchive.hardLinks"), identifier: "createArchive.hardLinks", target: nil, action: nil,
                                    help: loc("createArchive.hardLinks.help"))
        moreOptions = DisclosureRow(title: loc("createArchive.moreOptions"), identifier: "createArchive.moreOptions")
        passwordField = SheetBuilder.secureField(width: 220, identifier: "createArchive.password", label: loc("createArchive.password").trimmingColon)
        confirmationField = SheetBuilder.secureField(width: 220, identifier: "createArchive.confirmation",
                                                     label: loc("createArchive.confirmation").trimmingColon)
        encryptionPopUp = SheetBuilder.popUp(identifier: "createArchive.encryption", label: loc("createArchive.encryption").trimmingColon, width: 220)
        metadataBox = makeCheckbox(loc("createArchive.macMetadata"), identifier: "createArchive.macMetadata", target: nil, action: nil,
                                   help: loc("createArchive.macMetadata.help"))
        dsStoreBox = makeCheckbox(loc("createArchive.dsStore"), identifier: "createArchive.dsStore", target: nil, action: nil)
        problemLabel = SheetBuilder.note(width: 440, identifier: "createArchive.problem")
        createButton = DialogButton(spec: DialogButtonSpec(id: "create", title: loc("createArchive.create"), role: .default), target: nil, action: nil)
        cancelButton = DialogButton(spec: DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel), target: nil, action: nil)

        destinationControl.pathStyle = .standard
        destinationControl.isEditable = false
        destinationControl.url = model.destinationFolder
        destinationControl.setAccessibleName(loc("createArchive.destination").trimmingColon)
        destinationControl.setAccessibilityIdentifier("createArchive.destination")
        destinationControl.translatesAutoresizingMaskIntoConstraints = false
        destinationControl.widthAnchor.constraint(equalToConstant: 220).isActive = true
        extensionLabel.textColor = .secondaryLabelColor
        extensionLabel.hideFromAccessibility()

        form.addRow("destination", label: loc("createArchive.destination"), value: FormGridView.row([destinationControl, chooseButton]))
        let nameRow = FormGridView.row([nameField, extensionLabel], spacing: 2)
        form.addRow("name", label: loc("createArchive.name"), value: nameRow)
        nameField.setAccessibilityTitleUIElement(form.rows["name"]?.labelField)
        form.addSeparator("separator.format")
        form.addRow("format", label: loc("createArchive.format"), value: formatPopUp)
        form.addRow("method", label: loc("createArchive.method"), value: methodPopUp)
        form.addRow("level", label: loc("createArchive.level"), value: levelPopUp)
        form.addValueOnlyRow("symbolicLinks", value: symbolicLinksBox)
        form.addValueOnlyRow("hardLinks", value: hardLinksBox)
        form.addFullWidthRow("moreOptions", view: moreOptions)
        form.addRow("password", label: loc("createArchive.password"), value: passwordField)
        form.addRow("confirmation", label: loc("createArchive.confirmation"), value: confirmationField)
        form.addRow("encryption", label: loc("createArchive.encryption"), value: encryptionPopUp)
        form.addValueOnlyRow("metadata", value: metadataBox)
        form.addValueOnlyRow("dsStore", value: dsStoreBox)

        let heading = FormGridView.heading(loc("createArchive.title"))
        let intro = FormGridView.note(loc("createArchive.intro \(model.request.items.count)"), width: 440)
        let buttons = SheetBuilder.buttonRow([cancelButton, createButton], width: 460)
        let content = SheetBuilder.content([heading, intro, form, problemLabel, buttons])
        window = SheetBuilder.window(content: content, title: loc("createArchive.title"), cancelButton: cancelButton, initialFirstResponder: nameField)
        super.init()

        for format in CreateArchiveModel.formats {
            SheetBuilder.addItem(format.localizedTitle, identifier: format.rawValue, to: formatPopUp)
        }
        for encryption in AppSettings.CreateArchiveOptions.Encryption.allCases {
            SheetBuilder.addItem(Self.title(of: encryption), identifier: encryption.rawValue, to: encryptionPopUp)
        }
        for control in [formatPopUp, methodPopUp, levelPopUp, encryptionPopUp] as [NSControl] {
            control.target = self
            control.action = #selector(controlChanged(_:))
        }
        for box in [symbolicLinksBox, hardLinksBox, metadataBox, dsStoreBox] {
            box.target = self
            box.action = #selector(controlChanged(_:))
        }
        nameField.delegate = self
        passwordField.delegate = self
        confirmationField.delegate = self
        chooseButton.target = self
        chooseButton.action = #selector(choosePressed(_:))
        createButton.target = self
        createButton.action = #selector(createPressed(_:))
        cancelButton.target = self
        cancelButton.action = #selector(cancelPressed(_:))
        moreOptions.onToggle = { [weak self] _ in self?.updateOptionRows() }
        update()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    /// "AES-256" · "ZipCrypto (compatible)".
    static func title(of encryption: AppSettings.CreateArchiveOptions.Encryption) -> String {
        switch encryption {
        case .aes256: loc("createArchive.encryption.aes256")
        case .zipCrypto: loc("createArchive.encryption.zipCrypto")
        }
    }

    /// Shows the sheet; returns the result, `nil` = cancelled.
    public func run(host: any DialogPresentationHost, placement: DialogPlacement) async -> CreateArchiveResult? {
        let session = DialogSession<CreateArchiveResult?>(window: window, host: host, placement: placement)
        self.session = session
        session.onPresented = { [weak self] in
            guard let self else { return }
            self.window.makeFirstResponder(self.nameField)
            self.nameField.currentEditor()?.selectAll(nil)
        }
        return await session.run(cancelResult: nil)
    }

    // MARK: Updating

    /// Brings every control in line with the model.
    public func update() {
        let options = model.options
        SheetBuilder.select(options.format.rawValue, in: formatPopUp)
        methodPopUp.removeAllItems()
        for method in model.methodChoices {
            SheetBuilder.addItem(method.localizedTitle, identifier: method.rawValue, to: methodPopUp, enabled: model.isEnabled(method),
                                 toolTip: model.toolTip(for: method))
        }
        SheetBuilder.select(options.method.rawValue, in: methodPopUp)
        levelPopUp.removeAllItems()
        for level in 0...9 {
            SheetBuilder.addItem(Self.levelTitle(level), identifier: "\(level)", to: levelPopUp, enabled: model.levelRange.contains(level))
        }
        SheetBuilder.select("\(options.level)", in: levelPopUp)
        levelPopUp.isEnabled = model.hasLevel
        symbolicLinksBox.state = options.retainSymbolicLinks ? .on : .off
        hardLinksBox.state = options.retainHardLinks && model.supportsHardLinks ? .on : .off
        hardLinksBox.isEnabled = model.supportsHardLinks
        metadataBox.state = model.includesMacMetadata ? .on : .off
        dsStoreBox.state = options.excludeDSStoreFiles ? .on : .off
        SheetBuilder.select(options.encryption.rawValue, in: encryptionPopUp)
        extensionLabel.stringValue = "." + model.fileExtension
        destinationControl.url = model.destinationFolder
        destinationControl.setAccessibilityValue(model.destinationDisplayPath(homeDirectory: homeDirectory))
        updateOptionRows()
        updateProblem()
    }

    /// "6", "1 (fastest)", "9 (smallest)".
    static func levelTitle(_ level: Int) -> String {
        switch level {
        case 1: loc("createArchive.level.fastest")
        case 9: loc("createArchive.level.smallest")
        default: "\(level)"
        }
    }

    private func updateOptionRows() {
        let expanded = moreOptions.isExpanded
        for row in Self.optionRows { form.setHidden(!expanded, row: row) }
        for row in ["password", "confirmation", "encryption"] { form.setHidden(!expanded || !model.supportsPassword, row: row) }
        window.setContentSize(window.contentView?.fittingSize ?? window.frame.size)
    }

    private func updateProblem() {
        let problem = model.problem
        // An empty name only disables [Create]; the note explains real problems.
        let isEmptyName = model.baseName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        problemLabel.stringValue = problem ?? ""
        problemLabel.isHidden = problem == nil || isEmptyName
        problemLabel.textColor = .systemRed
        createButton.isEnabled = model.canCreate
    }

    // MARK: Actions

    @objc private func controlChanged(_ sender: NSControl) {
        switch sender {
        case formatPopUp:
            if let raw = SheetBuilder.selectedIdentifier(of: formatPopUp), let format = AppSettings.CreateArchiveOptions.Format(rawValue: raw) { model.select(format: format) }
        case methodPopUp:
            if let raw = SheetBuilder.selectedIdentifier(of: methodPopUp), let method = AppSettings.CreateArchiveOptions.Method(rawValue: raw) { model.select(method: method) }
        case levelPopUp:
            if let raw = SheetBuilder.selectedIdentifier(of: levelPopUp), let level = Int(raw) { model.select(level: level) }
        case encryptionPopUp:
            if let raw = SheetBuilder.selectedIdentifier(of: encryptionPopUp),
               let encryption = AppSettings.CreateArchiveOptions.Encryption(rawValue: raw) { model.select(encryption: encryption) }
        case symbolicLinksBox:
            model.retainsSymbolicLinks = symbolicLinksBox.state == .on
        case hardLinksBox:
            model.retainsHardLinks = hardLinksBox.state == .on
        case metadataBox:
            model.includesMacMetadata = metadataBox.state == .on
        case dsStoreBox:
            model.excludesDSStoreFiles = dsStoreBox.state == .on
        default:
            break
        }
        update()
    }

    public func controlTextDidChange(_ notification: Notification) {
        model.baseName = nameField.stringValue
        model.password = passwordField.stringValue
        model.passwordConfirmation = confirmationField.stringValue
        updateProblem()
    }

    @objc private func choosePressed(_ sender: Any?) {
        Task {
            guard let folder = await chooser.chooseFolder(prompt: loc("createArchive.choosePrompt"), startingAt: model.destinationFolder, parent: window) else { return }
            model.destinationFolder = folder
            update()
        }
    }

    @objc private func createPressed(_ sender: Any?) {
        controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
        guard model.canCreate else {
            feedback.refuse(model.problem ?? loc("createArchive.problem.name"))
            return
        }
        session?.finish(model.result)
    }

    @objc private func cancelPressed(_ sender: Any?) {
        session?.finish(nil)
    }
}

// MARK: - Extract Compressed Files (DEV-083)

/// The Extract Compressed Files sheet: "Files will be extracted to this folder:" with the path
/// (editable) and [Choose…], [x] Show extracted files when complete, [Cancel] [Extract]. The
/// job reports progress and uses the conflict dialogs of the engine.
public final class ExtractArchiveSheet: NSObject, NSTextFieldDelegate {
    /// Refusals and announcements (A11Y-G020, A11Y-G121; set by the dialog owner).
    public var feedback: DialogFeedback = .none
    /// The model.
    public let model: ExtractArchiveModel
    /// The window.
    public let window: DialogWindow
    /// The destination path.
    public let destinationField: NSTextField
    /// [Choose…].
    public let chooseButton: NSButton
    /// Show extracted files when complete.
    public let showFilesBox: NSButton
    /// The validation note.
    public let problemLabel: NSTextField
    /// [Extract].
    public let extractButton: DialogButton
    /// [Cancel].
    public let cancelButton: DialogButton
    private let chooser: any FolderChoosing
    private var session: DialogSession<ExtractArchiveResult?>?

    /// A sheet for `model`.
    public init(model: ExtractArchiveModel, chooser: any FolderChoosing) {
        self.model = model
        self.chooser = chooser
        let width: CGFloat = 440
        destinationField = SheetBuilder.textField(model.destinationText, policy: .path, width: width - 100, identifier: "extract.destination",
                                                  label: loc("extract.destinationLabel").trimmingColon)
        chooseButton = makeButton(loc("extract.choose"), identifier: "extract.choose", target: nil, action: nil)
        showFilesBox = makeCheckbox(loc("extract.showFiles"), identifier: "extract.showFiles", target: nil, action: nil)
        problemLabel = SheetBuilder.note(width: width, identifier: "extract.problem")
        extractButton = DialogButton(spec: DialogButtonSpec(id: "extract", title: loc("extract.extract"), role: .default), target: nil, action: nil)
        cancelButton = DialogButton(spec: DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel), target: nil, action: nil)
        let heading = FormGridView.heading(loc("extract.title"))
        let archiveName = FormGridView.note(model.request.archive.lastPathComponent, width: width)
        let label = NSTextField(labelWithString: loc("extract.destinationLabel"))
        destinationField.setAccessibilityTitleUIElement(label)
        let fieldRow = FormGridView.row([destinationField, chooseButton])
        let buttons = SheetBuilder.buttonRow([cancelButton, extractButton], width: width)
        let content = SheetBuilder.content([heading, archiveName, label, fieldRow, showFilesBox, problemLabel, buttons])
        window = SheetBuilder.window(content: content, title: loc("extract.title"), cancelButton: cancelButton, initialFirstResponder: destinationField)
        super.init()
        destinationField.delegate = self
        showFilesBox.state = model.showsFilesWhenComplete ? .on : .off
        showFilesBox.target = self
        showFilesBox.action = #selector(showFilesChanged(_:))
        chooseButton.target = self
        chooseButton.action = #selector(choosePressed(_:))
        extractButton.target = self
        extractButton.action = #selector(extractPressed(_:))
        cancelButton.target = self
        cancelButton.action = #selector(cancelPressed(_:))
        updateProblem()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    /// Shows the sheet; returns the result, `nil` = cancelled.
    public func run(host: any DialogPresentationHost, placement: DialogPlacement) async -> ExtractArchiveResult? {
        let session = DialogSession<ExtractArchiveResult?>(window: window, host: host, placement: placement)
        self.session = session
        session.onPresented = { [weak self] in
            guard let self else { return }
            self.window.makeFirstResponder(self.destinationField)
        }
        return await session.run(cancelResult: nil)
    }

    private func updateProblem() {
        let problem = model.problem
        problemLabel.stringValue = problem ?? ""
        problemLabel.isHidden = problem == nil
        extractButton.isEnabled = problem == nil
    }

    public func controlTextDidChange(_ notification: Notification) {
        model.destinationText = destinationField.stringValue
        updateProblem()
    }

    @objc private func showFilesChanged(_ sender: NSButton) {
        model.showsFilesWhenComplete = sender.state == .on
    }

    @objc private func choosePressed(_ sender: Any?) {
        Task {
            guard let folder = await chooser.chooseFolder(prompt: loc("extract.choosePrompt"), startingAt: model.request.archive.deletingLastPathComponent(),
                                                          parent: window) else { return }
            model.choose(folder)
            destinationField.stringValue = model.destinationText
            updateProblem()
        }
    }

    @objc private func extractPressed(_ sender: Any?) {
        model.destinationText = destinationField.currentEditor()?.string ?? destinationField.stringValue
        guard let result = model.result else {
            updateProblem()
            feedback.refuse(model.problem ?? loc("extract.problem.destination"))
            return
        }
        session?.finish(result)
    }

    @objc private func cancelPressed(_ sender: Any?) {
        session?.finish(nil)
    }
}

// MARK: - Runner

/// Runs Create Archive and Extract All for `DialogPresenting.createArchive(_:anchor:)` and
/// `extractArchive(_:anchor:)`: sheets on the anchor's browser window, app-modal without one.
public final class ArchiveDialogs {
    /// The app model.
    public let app: AppModel
    /// The environment.
    public let environment: DialogEnvironment
    /// The host.
    public let host: any DialogPresentationHost
    /// Resolves anchors to browser windows.
    public var placement: DialogPlacementResolver?
    /// [Choose…].
    public var chooser: any FolderChoosing
    /// Finds optional archive tools.
    public var tools = ArchiveToolLocator()
    /// The Create Archive sheet shown last (tests).
    public private(set) var currentCreateSheet: CreateArchiveSheet?
    /// The Extract sheet shown last (tests).
    public private(set) var currentExtractSheet: ExtractArchiveSheet?
    /// The "Password needed" sheet shown last (tests).
    public private(set) var currentPasswordSheet: ArchivePasswordSheet?

    /// A runner.
    public init(app: AppModel, environment: DialogEnvironment, host: any DialogPresentationHost, placement: DialogPlacementResolver? = nil,
                chooser: any FolderChoosing = SystemFolderChooser()) {
        self.app = app
        self.environment = environment
        self.host = host
        self.placement = placement
        self.chooser = chooser
    }

    private func resolve(_ anchor: DialogAnchor) -> DialogPlacement {
        placement?.placement(for: DialogAnchor(windowID: anchor.windowID)) ?? .applicationModal
    }

    /// `DialogPresenting.askArchivePassword(_:anchor:)`: "Password needed" for an encrypted entry
    /// that is opened (DEV-085).
    public func askArchivePassword(_ request: ArchivePasswordRequest, anchor: DialogAnchor) async -> ArchivePasswordAnswer? {
        await ArchivePasswordSheet.ask(request, environment: environment, host: host, placement: resolve(anchor)) { [weak self] sheet in
            self?.currentPasswordSheet = sheet
        }
    }

    /// `DialogPresenting.createArchive(_:anchor:)`.
    public func createArchive(_ request: CreateArchiveRequest, anchor: DialogAnchor) async -> CreateArchiveResult? {
        await createArchive(request, placement: resolve(anchor))
    }

    /// Create Archive at an explicit placement.
    public func createArchive(_ request: CreateArchiveRequest, placement: DialogPlacement) async -> CreateArchiveResult? {
        let model = CreateArchiveModel(request: request, includesMacMetadata: app.settings[AppSettings.Keys.filesArchivesIncludeMacMetadata], tools: tools)
        let sheet = CreateArchiveSheet(model: model, chooser: chooser, homeDirectory: app.homeDirectory)
        sheet.feedback = DialogFeedback(environment: environment)
        currentCreateSheet = sheet
        environment.announce(sheet.window.title, .medium)
        return await sheet.run(host: host, placement: placement)
    }

    /// `DialogPresenting.extractArchive(_:anchor:)`.
    public func extractArchive(_ request: ExtractArchiveRequest, anchor: DialogAnchor) async -> ExtractArchiveResult? {
        await extractArchive(request, placement: resolve(anchor))
    }

    /// Extract All at an explicit placement.
    public func extractArchive(_ request: ExtractArchiveRequest, placement: DialogPlacement) async -> ExtractArchiveResult? {
        let sheet = ExtractArchiveSheet(model: ExtractArchiveModel(request: request, homeDirectory: app.homeDirectory), chooser: chooser)
        sheet.feedback = DialogFeedback(environment: environment)
        currentExtractSheet = sheet
        environment.announce(sheet.window.title, .medium)
        return await sheet.run(host: host, placement: placement)
    }
}

extension String {
    /// The text without a trailing colon (spoken labels).
    var trimmingColon: String { hasSuffix(":") ? String(dropLast()) : self }
}
