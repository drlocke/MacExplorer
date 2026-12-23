import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerFileSystem
import ExplorerModel
import ExplorerStores
import Foundation

/// The view-settings side of Properties ▸ Customize (PANE-138, PANE-139): the folder's
/// template and its folder picture live in ExplorerStores' ``ViewSettingsStore`` (never in
/// `.DS_Store`).
@MainActor
enum CustomizeStore {
    /// The resolved view settings of a folder.
    static func resolved(_ folder: URL, app: AppModel) async -> ResolvedViewSettings {
        await app.viewSettingsService.resolve(.folder(folder), capabilities: LocationCapabilities(), children: nil,
                                              volumeClass: app.volumeClass(for: .folder(folder)), isCloudFolder: app.isCloudFolder(folder))
    }

    /// The folder's current template (the Optimize this folder for choice).
    static func currentFolderType(of folder: URL, app: AppModel) async -> FolderType {
        await resolved(folder, app: app).settings.template.folderType.optimizeForChoice
    }

    /// The folder's picture, if one was chosen.
    static func folderPicture(of folder: URL, app: AppModel) async -> StoredBookmark? {
        await resolved(folder, app: app).settings.folderPicture
    }

    /// Optimize this folder for (and optionally all subfolders); the choice wins over detection.
    static func apply(_ change: FolderTemplateChange, to folder: URL, app: AppModel) async {
        guard let context = await resolved(folder, app: app).context else { return }
        _ = app.stores.viewSettings.optimizeFolder(context, for: .folderType(change.folderType), alsoSubfolders: change.appliesToSubfolders)
    }

    /// Sets or removes the folder picture (PANE-139). The picture is written whatever
    /// `view.rememberFolderViews` says (a chosen picture is never dropped on OK), keeps the
    /// folder's view fields, and the store's change redraws the open tabs and Home tiles.
    static func apply(_ change: FolderPictureChange, to folder: URL, app: AppModel) async {
        guard let context = await resolved(folder, app: app).context else { return }
        let picture: StoredBookmark? = switch change {
        case .set(let url): app.bookmarks.bookmark(for: url)
        case .remove: nil
        }
        _ = app.stores.viewSettings.setFolderPicture(picture, for: context)
    }
}

/// Properties ▸ Customize (PANE-138, PANE-139, PANE-140, PANE-152): "Optimize this folder for"
/// with "Also apply this template to all subfolders" and the template's columns, the folder
/// picture ([Choose File…] [Restore Default]) and the custom icon ([Change Icon…] [Restore
/// Default]). Everything is applied with Apply/OK.
final class CustomizeTab: NSObject, PropertiesTabContent {
    let tabID = PropertiesTabID.customize
    var title: String { loc("properties.tab.customize") }
    let contentView: NSView
    var preferredFirstResponder: NSView? { isFolder ? templatePopUp : changeIconButton }
    let context: PropertiesContext
    var model: PropertiesModel { context.model }

    let templatePopUp = NSPopUpButton(frame: .zero, pullsDown: false)
    let subfoldersBox: NSButton
    let columnsNote = FormGridView.note("", width: 380)
    let pictureView = NSImageView()
    let chooseFileButton: NSButton
    let restorePictureButton: NSButton
    let iconView = NSImageView()
    let changeIconButton: NSButton
    let restoreIconButton: NSButton
    let writeAccessNote = FormGridView.note(loc("properties.customize.noWriteAccess"), width: 380)
    private(set) var currentType: FolderType = .generalItems
    private(set) var currentPicture: StoredBookmark?
    /// The preview of ``currentPicture``; `nil` while the picture is only in the cloud.
    private var currentPictureImage: NSImage?
    /// The picture the user chose, with its preview once it is read.
    private var chosenPicture: (url: URL, image: NSImage?)?
    private var loadTask: Task<Void, Never>?
    private var chosenPictureTask: Task<Void, Never>?
    private let templateSection: NSStackView
    private let pictureSection: NSStackView
    private var isFolder: Bool { model.kind == .folder }

    init(context: PropertiesContext) {
        self.context = context
        subfoldersBox = makeCheckbox(loc("properties.customize.subfolders"), identifier: "properties.customize.subfolders", target: nil, action: nil)
        chooseFileButton = makeButton(loc("properties.customize.chooseFile"), identifier: "properties.customize.chooseFile", target: nil, action: nil)
        restorePictureButton = makeButton(loc("properties.customize.restoreDefault"), identifier: "properties.customize.restorePicture", target: nil, action: nil)
        changeIconButton = makeButton(loc("properties.customize.changeIcon"), identifier: "properties.customize.changeIcon", target: nil, action: nil)
        restoreIconButton = makeButton(loc("properties.customize.restoreDefault"), identifier: "properties.customize.restoreIcon", target: nil, action: nil)
        let question = FormGridView.heading(loc("properties.customize.question"))
        let optimizeLabel = NSTextField(labelWithString: loc("properties.customize.optimizeFor"))
        templatePopUp.addItems(withTitles: FolderType.userSelectable.map(\.title))
        templatePopUp.setAccessibleName(loc("properties.customize.optimizeForSpoken"))
        templatePopUp.setAccessibilityIdentifier("properties.customize.template")
        templateSection = FormGridView.column([question, optimizeLabel, templatePopUp, subfoldersBox, columnsNote], spacing: DialogMetrics.spacing)
        let pictureHeading = FormGridView.heading(loc("properties.customize.picturesHeading"))
        let pictureText = FormGridView.note(loc("properties.customize.picturesText"), width: 380)
        pictureView.imageScaling = .scaleProportionallyUpOrDown
        pictureView.setAccessibleName(loc("properties.customize.picturePreview"))
        pictureView.translatesAutoresizingMaskIntoConstraints = false
        pictureView.widthAnchor.constraint(equalToConstant: 64).isActive = true
        pictureView.heightAnchor.constraint(equalToConstant: 64).isActive = true
        let pictureButtons = FormGridView.column([chooseFileButton, restorePictureButton], spacing: DialogMetrics.spacing)
        let pictureRow = FormGridView.row([pictureButtons, pictureView], spacing: DialogMetrics.groupSpacing)
        pictureRow.alignment = .top
        pictureSection = FormGridView.column([pictureHeading, pictureText, pictureRow], spacing: DialogMetrics.spacing)
        let iconHeading = FormGridView.heading(loc("properties.customize.iconsHeading"))
        let iconText = FormGridView.note(loc("properties.customize.iconsText"), width: 380)
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.setAccessibleName(loc("properties.customize.iconPreview"))
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.widthAnchor.constraint(equalToConstant: 48).isActive = true
        iconView.heightAnchor.constraint(equalToConstant: 48).isActive = true
        let iconButtons = FormGridView.column([changeIconButton, restoreIconButton], spacing: DialogMetrics.spacing)
        let iconRow = FormGridView.row([iconButtons, iconView], spacing: DialogMetrics.groupSpacing)
        iconRow.alignment = .top
        let iconSection = FormGridView.column([iconHeading, iconText, iconRow, writeAccessNote], spacing: DialogMetrics.spacing)
        let separator1 = NSBox()
        separator1.boxType = .separator
        let separator2 = NSBox()
        separator2.boxType = .separator
        let stack = NSStackView(views: [templateSection, separator1, pictureSection, separator2, iconSection])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = DialogMetrics.groupSpacing
        for separator in [separator1, separator2] {
            separator.translatesAutoresizingMaskIntoConstraints = false
            separator.widthAnchor.constraint(equalToConstant: 380).isActive = true
        }
        contentView = stack
        super.init()
        templatePopUp.target = self
        templatePopUp.action = #selector(templateChanged(_:))
        subfoldersBox.target = self
        subfoldersBox.action = #selector(templateChanged(_:))
        for (button, action) in [(chooseFileButton, #selector(chooseFilePressed(_:))), (restorePictureButton, #selector(restorePicturePressed(_:))),
                                 (changeIconButton, #selector(changeIconPressed(_:))), (restoreIconButton, #selector(restoreIconPressed(_:)))] {
            button.target = self
            button.action = action
        }
        let folderOnly = model.kind == .folder
        templateSection.isHidden = !folderOnly
        separator1.isHidden = !folderOnly
        pictureSection.isHidden = !folderOnly
        separator2.isHidden = !folderOnly
        load()
        refresh()
    }

    isolated deinit {
        loadTask?.cancel()
        chosenPictureTask?.cancel()
    }

    private func load() {
        guard let url = model.entry?.url, isFolder else { return }
        let app = model.app
        loadTask = Task { [weak self] in
            let type = await CustomizeStore.currentFolderType(of: url, app: app)
            let picture = await CustomizeStore.folderPicture(of: url, app: app)
            var image: NSImage?
            if let picture { image = await Self.previewImage(at: URL(filePath: picture.path), policy: .doNotMaterialize) }
            guard let self, !Task.isCancelled else { return }
            self.currentType = type
            self.currentPicture = picture
            self.currentPictureImage = image
            self.refresh()
            self.context.contentDidLoad()
        }
    }

    /// The load in flight (tests).
    var pendingLoad: Task<Void, Never>? { loadTask }

    /// A picture for the preview, read off the main thread; `nil` when it cannot be read.
    private static func previewImage(at url: URL, policy: DatalessIOPolicy) async -> NSImage? {
        guard let data = (try? await FileContents.load(url, limit: 100_000_000, policy: policy))?.data else { return nil }
        return NSImage(data: data)
    }

    /// The preview of the picture the user chose, `nil` until it is read. The user picked the
    /// file, so it is downloaded when it is only in the cloud (DEV-067).
    private func chosenPreview(of url: URL) -> NSImage? {
        if let chosenPicture, chosenPicture.url == url { return chosenPicture.image }
        chosenPicture = (url, nil)
        chosenPictureTask?.cancel()
        chosenPictureTask = Task { [weak self] in
            let image = await Self.previewImage(at: url, policy: .materialize)
            guard let self, !Task.isCancelled else { return }
            self.chosenPicture = (url, image)
            self.refresh()
        }
        return nil
    }

    func modelDidChange(_ change: PropertiesModel.Change) {
        switch change {
        case .entries, .identity:
            if model.changes.folderTemplate == nil, model.changes.folderPicture == nil { load() }
            refresh()
        case .changes, .applying:
            refresh()
        case .sizes:
            break
        }
    }

    func commitEditing() {}

    private func refresh() {
        let type = model.changes.folderTemplate?.folderType ?? currentType
        templatePopUp.selectItem(at: FolderType.userSelectable.firstIndex(of: type) ?? 0)
        subfoldersBox.state = model.changes.folderTemplate?.appliesToSubfolders == true ? .on : .off
        let columns = FolderTemplates.builtInPreset(for: .folderType(type))?.columns.compactMap { PropertyCatalog.descriptor(for: $0.key)?.title } ?? []
        columnsNote.stringValue = columns.isEmpty ? "" : loc("properties.customize.columns \(columns.joined(separator: ", "))")
        switch model.changes.folderPicture {
        case .set(let url)?:
            pictureView.image = chosenPreview(of: url)
        case .remove?:
            pictureView.image = nil
        case nil:
            pictureView.image = currentPictureImage
        }
        let hasPicture = model.changes.folderPicture.map { $0 != .remove } ?? (currentPicture != nil)
        restorePictureButton.isEnabled = hasPicture && model.canApply
        chooseFileButton.isEnabled = model.canApply
        switch model.changes.customIcon {
        case .set(let data)?: iconView.image = NSImage(data: data)
        case .remove?, nil:
            if let entry = model.entry { iconView.image = PropertiesIcons.typeIcon(for: entry, pointSize: 48) }
        }
        let canWrite = model.entry?.access?.canWrite ?? true
        changeIconButton.isEnabled = canWrite && model.canApply
        let hasIcon = model.changes.customIcon.map { $0 != .remove } ?? (model.entry?.hasCustomIcon ?? false)
        restoreIconButton.isEnabled = canWrite && hasIcon && model.canApply
        writeAccessNote.isHidden = canWrite
    }

    // MARK: Actions

    @objc private func templateChanged(_ sender: Any?) {
        let type = FolderType.userSelectable[max(0, templatePopUp.indexOfSelectedItem)]
        let subfolders = subfoldersBox.state == .on
        model.changes.folderTemplate = type == currentType && !subfolders ? nil : FolderTemplateChange(folderType: type, appliesToSubfolders: subfolders)
    }

    /// Chooses the folder type (tests and the pop-up).
    func choose(_ type: FolderType, subfolders: Bool) {
        templatePopUp.selectItem(at: FolderType.userSelectable.firstIndex(of: type) ?? 0)
        subfoldersBox.state = subfolders ? .on : .off
        templateChanged(nil)
    }

    @objc private func chooseFilePressed(_ sender: Any?) {
        Task {
            guard let url = await context.openPanels.chooseItem(for: .image, prompt: loc("properties.customize.choose"), parent: model.window) else { return }
            model.changes.folderPicture = .set(url)
        }
    }

    @objc private func restorePicturePressed(_ sender: Any?) {
        model.changes.folderPicture = currentPicture == nil ? nil : .remove
    }

    @objc private func changeIconPressed(_ sender: Any?) {
        guard let entry = model.entry else { return }
        Task {
            let sheet = IconPickerSheet(context: context, baseIcon: PropertiesIcons.typeIcon(for: entry, pointSize: 256), isFolder: entry.isFolderLike)
            guard let data = await sheet.run() else { return }
            model.changes.customIcon = .set(data)
        }
    }

    @objc private func restoreIconPressed(_ sender: Any?) {
        model.changes.customIcon = (model.entry?.hasCustomIcon ?? false) ? .remove : nil
    }
}

/// The Change Icon sheet (PANE-140, PANE-156): the sources Images (any image or `.icns` file),
/// Symbols (an SF Symbol composited on the folder with a tint colour), Emoji, Apps (an app's
/// icon) and Paste (the pasteboard image), with a preview. OK returns the icon as PNG data.
final class IconPickerSheet: NSObject, NSTextFieldDelegate {
    /// The sources.
    enum Source: Int, CaseIterable {
        case images, symbols, emoji, apps, paste

        var title: String {
            switch self {
            case .images: loc("properties.icon.source.images")
            case .symbols: loc("properties.icon.source.symbols")
            case .emoji: loc("properties.icon.source.emoji")
            case .apps: loc("properties.icon.source.apps")
            case .paste: loc("properties.icon.source.paste")
            }
        }
    }

    /// Symbols offered on the folder (a curated set; any symbol name can be typed).
    static let symbolNames = ["star.fill", "heart.fill", "bookmark.fill", "flag.fill", "doc.text.fill", "photo.fill", "music.note", "film.fill",
                              "hammer.fill", "wrench.and.screwdriver.fill", "briefcase.fill", "house.fill", "graduationcap.fill", "gamecontroller.fill",
                              "cart.fill", "creditcard.fill", "airplane", "car.fill", "leaf.fill", "globe", "lock.fill", "archivebox.fill",
                              "tray.full.fill", "person.fill", "person.2.fill", "chevron.left.forwardslash.chevron.right", "terminal.fill", "cloud.fill"]

    let context: PropertiesContext
    let window: DialogWindow
    let sourceControl = NSSegmentedControl()
    let preview = NSImageView()
    let chooseImageButton: NSButton
    let chooseAppButton: NSButton
    let symbolPopUp = NSPopUpButton(frame: .zero, pullsDown: false)
    let colorWell = NSColorWell(style: .minimal)
    let emojiField = NSTextField()
    let pasteNote = FormGridView.note("", width: 300)
    let okButton: DialogButton
    let cancelButton: DialogButton
    private let baseIcon: NSImage
    private let isFolder: Bool
    private(set) var image: NSImage?
    private var session: DialogSession<Data?>?
    private let panes: [Source: NSView]

    init(context: PropertiesContext, baseIcon: NSImage, isFolder: Bool) {
        self.context = context
        self.baseIcon = baseIcon
        self.isFolder = isFolder
        chooseImageButton = makeButton(loc("properties.icon.chooseImage"), identifier: "properties.icon.chooseImage", target: nil, action: nil)
        chooseAppButton = makeButton(loc("properties.icon.chooseApp"), identifier: "properties.icon.chooseApp", target: nil, action: nil)
        okButton = DialogButton(spec: DialogButtonSpec(id: "ok", title: loc("dialog.ok"), role: .default), target: nil, action: nil)
        cancelButton = DialogButton(spec: DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel), target: nil, action: nil)
        sourceControl.segmentCount = Source.allCases.count
        for source in Source.allCases {
            sourceControl.setLabel(source.title, forSegment: source.rawValue)
        }
        sourceControl.selectedSegment = 0
        sourceControl.setAccessibleName(loc("properties.icon.sourceSpoken"))
        sourceControl.setAccessibilityIdentifier("properties.icon.source")
        preview.imageScaling = .scaleProportionallyUpOrDown
        preview.setAccessibleName(loc("properties.icon.preview"))
        preview.translatesAutoresizingMaskIntoConstraints = false
        preview.widthAnchor.constraint(equalToConstant: 128).isActive = true
        preview.heightAnchor.constraint(equalToConstant: 128).isActive = true
        for name in Self.symbolNames {
            symbolPopUp.addItem(withTitle: name)
            symbolPopUp.lastItem?.setVisibleImage(SymbolCatalog.image(name, accessibilityDescription: nil))
        }
        symbolPopUp.setAccessibleName(loc("properties.icon.symbol"))
        symbolPopUp.setAccessibilityIdentifier("properties.icon.symbol")
        colorWell.color = .controlAccentColor
        colorWell.setAccessibleName(loc("properties.icon.tint"))
        let emojiCell = NSTextFieldCell(textCell: "")
        emojiCell.isEditable = true
        emojiCell.isBezeled = true
        emojiField.cell = emojiCell
        emojiField.bezelStyle = .roundedBezel
        emojiField.placeholderString = loc("properties.icon.emojiPlaceholder")
        emojiField.setAccessibleName(loc("properties.icon.source.emoji"))
        emojiField.setAccessibilityIdentifier("properties.icon.emoji")
        panes = [
            .images: FormGridView.column([chooseImageButton]),
            .symbols: FormGridView.row([symbolPopUp, colorWell]),
            .emoji: FormGridView.column([emojiField]),
            .apps: FormGridView.column([chooseAppButton]),
            .paste: FormGridView.column([pasteNote]),
        ]
        let paneStack = NSStackView(views: Array(panes.values))
        paneStack.orientation = .vertical
        paneStack.alignment = .leading
        let content = FormGridView.row([paneStack, preview], spacing: DialogMetrics.groupSpacing)
        content.alignment = .top
        let buttons = NSStackView()
        buttons.orientation = .horizontal
        buttons.spacing = DialogMetrics.buttonSpacing
        buttons.addView(cancelButton, in: .trailing)
        buttons.addView(okButton, in: .trailing)
        let title = loc("properties.icon.title")
        let stack = NSStackView(views: [FormGridView.heading(title), sourceControl, content, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = DialogMetrics.spacing + 4
        stack.edgeInsets = NSEdgeInsets(top: DialogMetrics.margin, left: DialogMetrics.margin, bottom: DialogMetrics.margin, right: DialogMetrics.margin)
        buttons.translatesAutoresizingMaskIntoConstraints = false
        buttons.widthAnchor.constraint(equalToConstant: 460).isActive = true
        window = DialogWindow(contentView: stack, title: title)
        window.cancelButton = cancelButton
        super.init()
        sourceControl.target = self
        sourceControl.action = #selector(sourceChanged(_:))
        for (button, action) in [(chooseImageButton, #selector(chooseImage(_:))), (chooseAppButton, #selector(chooseApp(_:))),
                                 (okButton, #selector(okPressed(_:))), (cancelButton, #selector(cancelPressed(_:)))] {
            button.target = self
            button.action = action
        }
        symbolPopUp.target = self
        symbolPopUp.action = #selector(symbolChanged(_:))
        colorWell.target = self
        colorWell.action = #selector(symbolChanged(_:))
        emojiField.delegate = self
        show(.images)
        window.setContentSize(stack.fittingSize)
    }

    /// Shows the sheet; the icon as PNG data, `nil` = cancelled.
    func run() async -> Data? {
        let session = DialogSession<Data?>(window: window, host: context.host, placement: context.sheetPlacement)
        self.session = session
        return await session.run(cancelResult: nil)
    }

    /// Switches the source.
    func show(_ source: Source) {
        sourceControl.selectedSegment = source.rawValue
        for (candidate, view) in panes { view.isHidden = candidate != source }
        switch source {
        case .symbols: symbolChanged(nil)
        case .emoji: updateEmoji()
        case .paste:
            let pasted = NSImage(pasteboard: context.environment.pasteboard)
            pasteNote.stringValue = pasted == nil ? loc("properties.icon.pasteEmpty") : loc("properties.icon.pasteReady")
            setImage(pasted)
        case .images, .apps:
            setImage(nil)
        }
    }

    private func setImage(_ newImage: NSImage?) {
        image = newImage
        preview.image = newImage ?? baseIcon
        okButton.isEnabled = newImage != nil
    }

    @objc private func sourceChanged(_ sender: NSSegmentedControl) {
        show(Source(rawValue: sender.selectedSegment) ?? .images)
    }

    @objc private func chooseImage(_ sender: Any?) {
        Task {
            guard let url = await context.openPanels.chooseItem(for: .image, prompt: loc("properties.customize.choose"), parent: window),
                  let data = await context.dataSource.iconImageData(from: url) else { return }
            setImage(NSImage(data: data))
        }
    }

    @objc private func chooseApp(_ sender: Any?) {
        Task {
            guard let url = await context.openPanels.chooseItem(for: .application, prompt: loc("properties.customize.choose"), parent: window) else { return }
            setImage(PropertiesIcons.applicationIcon(url, pointSize: 512))
        }
    }

    @objc private func symbolChanged(_ sender: Any?) {
        let name = symbolPopUp.titleOfSelectedItem ?? Self.symbolNames[0]
        setImage(Self.composite(symbol: name, tint: colorWell.color, on: isFolder ? baseIcon : nil))
    }

    func controlTextDidChange(_ obj: Notification) { updateEmoji() }

    private func updateEmoji() {
        let text = emojiField.stringValue.trimmingCharacters(in: .whitespaces)
        guard let first = text.first else {
            setImage(nil)
            return
        }
        setImage(Self.composite(text: String(first), on: isFolder ? baseIcon : nil))
    }

    /// An SF Symbol on the folder icon (or alone), tinted.
    static func composite(symbol name: String, tint: NSColor, on base: NSImage?) -> NSImage {
        let size = NSSize(width: 512, height: 512)
        return NSImage(size: size, flipped: false) { rect in
            base?.draw(in: rect)
            let symbol = SymbolCatalog.image(name, accessibilityDescription: nil, pointSize: base == nil ? 360 : 200)
            let symbolRect = NSRect(x: (rect.width - 240) / 2, y: base == nil ? (rect.height - 240) / 2 : rect.height * 0.22, width: 240, height: 240)
            NSGraphicsContext.saveGraphicsState()
            symbol.draw(in: symbolRect)
            tint.set()
            symbolRect.fill(using: .sourceIn)
            NSGraphicsContext.restoreGraphicsState()
            base?.draw(in: rect, from: .zero, operation: .destinationOver, fraction: 1)
            return true
        }
    }

    /// An emoji on the folder icon (or alone).
    static func composite(text: String, on base: NSImage?) -> NSImage {
        let size = NSSize(width: 512, height: 512)
        return NSImage(size: size, flipped: false) { rect in
            base?.draw(in: rect)
            let font = NSFont.systemFont(ofSize: base == nil ? 400 : 220)
            let attributes: [NSAttributedString.Key: Any] = [.font: font]
            let textSize = (text as NSString).size(withAttributes: attributes)
            let origin = NSPoint(x: (rect.width - textSize.width) / 2, y: base == nil ? (rect.height - textSize.height) / 2 : rect.height * 0.18)
            (text as NSString).draw(at: origin, withAttributes: attributes)
            return true
        }
    }

    /// PNG data of an image at 512 pt.
    static func pngData(of image: NSImage) -> Data? {
        let size = NSSize(width: 512, height: 512)
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8,
                                            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
                                            bitsPerPixel: 0) else { return nil }
        bitmap.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        image.draw(in: NSRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        return bitmap.representation(using: .png, properties: [:])
    }

    @objc private func okPressed(_ sender: Any?) {
        guard let image, let data = Self.pngData(of: image) else { return }
        session?.finish(data)
    }

    @objc private func cancelPressed(_ sender: Any?) {
        session?.finish(nil)
    }
}
