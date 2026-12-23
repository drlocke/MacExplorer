import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerFileSystem
import ExplorerModel
import ExplorerOperations
import Foundation

extension PropertiesContext {
    /// The browser tab commands run in: the key window's active tab, else the frontmost window's
    /// (`AppModel.windows` is front to back, TAB-046).
    var commandTab: TabModel? { model.app.keyWindow?.activeTab ?? model.app.windows.first?.activeTab }

    /// Shows an item in a browser tab: the app's reveal action, else Open File Location / Show
    /// Original (`file.openFileLocation`, NAV-125, PANE-155).
    func reveal(_ item: FileItem) async {
        if let revealItem {
            revealItem(item.url)
            return
        }
        let tab = commandTab
        let context = CommandContext(app: model.app, window: tab?.window, tab: tab, surface: .dialog,
                                     targetKind: item.kind == .alias || item.kind == .symlink ? .alias : .file, clickedItem: item, items: [item])
        _ = await model.app.dispatcher.perform(.fileOpenFileLocation, in: context)
    }
}

/// The Alias, Link and Windows Shortcut tab (PANE-154, PANE-156, PANE-158, DEV-177, DEV-180,
/// DEV-181):
/// - aliases: "Kind: Alias", "Original:" (the POSIX path or "Not found"), [Select New
///   Original…] (`file.fixAlias`), [Show Original], [Change Icon…];
/// - symbolic links: "Kind: Symbolic link", an editable "Target:" as stored (the link is
///   re-created on Apply/OK, relative targets stay relative), [Show Original];
/// - internet shortcuts: an editable "URL:" (an invalid address disables Apply with "Enter a
///   valid URL."), [Open], [Change Icon…] and [Load Icon] (the only network request);
/// - Windows `.lnk` files: target, arguments, start in, comment and icon location, read-only.
final class AliasTab: NSObject, PropertiesTabContent, NSTextFieldDelegate {
    let tabID = PropertiesTabID.alias
    var title: String {
        switch model.kind {
        case .internetShortcut: loc("properties.tab.link")
        case .windowsShortcut: loc("properties.tab.windowsShortcut")
        case .symbolicLink: loc("properties.tab.symbolicLink")
        default: loc("properties.tab.alias")
        }
    }
    let contentView: NSView
    var preferredFirstResponder: NSView? {
        switch model.kind {
        case .symbolicLink: targetField
        case .internetShortcut: urlField
        default: showOriginalButton.isHidden ? nil : showOriginalButton
        }
    }
    let context: PropertiesContext
    var model: PropertiesModel { context.model }
    let form: FormGridView
    static let valueWidth: CGFloat = 300

    let kindValue = FormGridView.value(width: valueWidth)
    let originalValue = FormGridView.value(width: valueWidth)
    let urlValue = FormGridView.value(width: valueWidth)
    /// The editable Target of a symbolic link (PANE-154, DEV-177).
    let targetField = NSTextField()
    /// The editable URL of an Internet shortcut (PANE-158).
    let urlField = NSTextField()
    /// The validation message of the typed URL or target.
    let problemLabel = FormGridView.note("", width: valueWidth)
    /// [Load Icon]: fetches the site's icon (the only network request of the tab).
    let loadIconButton: NSButton
    let argumentsValue = FormGridView.value(width: valueWidth)
    let startInValue = FormGridView.value(width: valueWidth)
    let commentValue = FormGridView.value(width: valueWidth)
    let iconLocationValue = FormGridView.value(width: valueWidth)
    let selectOriginalButton: NSButton
    let showOriginalButton: NSButton
    let openButton: NSButton
    let changeIconButton: NSButton
    let restoreIconButton: NSButton

    init(context: PropertiesContext) {
        self.context = context
        form = FormGridView(valueWidth: Self.valueWidth)
        selectOriginalButton = makeButton(loc("properties.alias.selectNewOriginal"), identifier: "properties.alias.selectNewOriginal", target: nil, action: nil)
        showOriginalButton = makeButton(LinkResolver.showOriginalTitle, identifier: "properties.alias.showOriginal", target: nil, action: nil)
        openButton = makeButton(loc("properties.link.open"), identifier: "properties.link.open", target: nil, action: nil)
        changeIconButton = makeButton(loc("properties.customize.changeIcon"), identifier: "properties.alias.changeIcon", target: nil, action: nil)
        restoreIconButton = makeButton(loc("properties.customize.restoreDefault"), identifier: "properties.alias.restoreIcon", target: nil, action: nil)
        loadIconButton = makeButton(loc("properties.link.loadIcon"), identifier: "properties.link.loadIcon", target: nil, action: nil,
                                    help: loc("properties.link.loadIconHelp"))
        contentView = form
        super.init()
        for (field, identifier, label) in [(targetField, "properties.alias.targetField", loc("properties.alias.target")),
                                           (urlField, "properties.link.urlField", loc("properties.link.url"))] {
            field.isEditable = true
            field.isBezeled = true
            field.bezelStyle = .roundedBezel
            field.lineBreakMode = .byTruncatingMiddle
            field.cell?.isScrollable = true
            field.delegate = self
            field.setAccessibilityIdentifier(identifier)
            field.setAccessibleName(label.hasSuffix(":") ? String(label.dropLast()) : label)
            field.translatesAutoresizingMaskIntoConstraints = false
            field.widthAnchor.constraint(equalToConstant: Self.valueWidth).isActive = true
        }
        problemLabel.textColor = .systemRed
        problemLabel.setAccessibilityIdentifier("properties.alias.problem")
        form.addRow("kind", label: loc("properties.alias.kind"), value: kindValue)
        form.addRow("original", label: loc("properties.alias.original"), value: originalValue)
        form.addRow("target", label: loc("properties.alias.target"), value: targetField)
        form.addRow("url", label: loc("properties.link.url"), value: urlField)
        form.addValueOnlyRow("problem", value: problemLabel)
        form.addRow("arguments", label: loc("properties.shortcut.arguments"), value: argumentsValue)
        form.addRow("startIn", label: loc("properties.shortcut.startIn"), value: startInValue)
        form.addRow("comment", label: loc("properties.shortcut.comment"), value: commentValue)
        form.addRow("iconLocation", label: loc("properties.shortcut.iconLocation"), value: iconLocationValue)
        form.addSeparator("separator.actions")
        let actions = FormGridView.column([
            FormGridView.row([selectOriginalButton, showOriginalButton, openButton]),
            FormGridView.row([changeIconButton, restoreIconButton, loadIconButton]),
        ], spacing: DialogMetrics.spacing)
        form.addValueOnlyRow("actions", value: actions)
        for (button, action) in [(selectOriginalButton, #selector(selectNewOriginal(_:))), (showOriginalButton, #selector(showOriginal(_:))),
                                 (openButton, #selector(openLink(_:))), (changeIconButton, #selector(changeIcon(_:))),
                                 (restoreIconButton, #selector(restoreIcon(_:))), (loadIconButton, #selector(loadIcon(_:)))] {
            button.target = self
            button.action = action
        }
        reload()
    }

    func modelDidChange(_ change: PropertiesModel.Change) {
        switch change {
        case .entries, .identity, .changes, .applying: reload()
        case .sizes: break
        }
    }

    func commitEditing() {
        if let editor = targetField.currentEditor() { targetField.stringValue = editor.string }
        if let editor = urlField.currentEditor() { urlField.stringValue = editor.string }
        switch model.kind {
        case .symbolicLink: model.setLinkTarget(targetField.stringValue)
        case .internetShortcut: model.setShortcutAddress(urlField.stringValue)
        default: break
        }
    }

    func controlTextDidChange(_ notification: Notification) {
        guard let field = notification.object as? NSTextField else { return }
        if field === targetField { model.setLinkTarget(field.stringValue) }
        if field === urlField { model.setShortcutAddress(field.stringValue) }
    }

    /// Types a target or address (tests and the fields).
    func type(_ text: String) {
        switch model.kind {
        case .symbolicLink:
            targetField.stringValue = text
            model.setLinkTarget(text)
        case .internetShortcut:
            urlField.stringValue = text
            model.setShortcutAddress(text)
        default:
            break
        }
    }

    private func reload() {
        guard let entry = model.entry else { return }
        let kind = entry.kind
        // A link file that is only in the cloud was not read; it is not broken (DEV-067).
        let isCloudOnly = entry.item?.flags.contains(.dataless) == true
        let notFound = isCloudOnly ? ExplorerError(.notDownloaded).message : loc("properties.alias.notFound")
        form.setHidden(true, row: "url")
        form.setHidden(true, row: "target")
        form.setHidden(false, row: "original")
        for row in ["arguments", "startIn", "comment", "iconLocation"] { form.setHidden(true, row: row) }
        switch kind {
        case .alias:
            kindValue.stringValue = loc("properties.type.alias")
            form.rows["original"]?.labelField?.stringValue = loc("properties.alias.original")
            if let original = entry.alias?.original ?? entry.item?.linkTarget {
                originalValue.stringValue = original.path(percentEncoded: false)
            } else if let recorded = entry.alias?.info.targetPath {
                originalValue.stringValue = entry.alias?.needsMount == true ? loc("properties.alias.onServer \(recorded)") : loc("properties.alias.notFoundPath \(recorded)")
            } else {
                originalValue.stringValue = notFound
            }
        case .symbolicLink:
            kindValue.stringValue = loc("properties.type.symbolicLink")
            form.setHidden(true, row: "original")
            form.setHidden(false, row: "target")
            if targetField.currentEditor() == nil {
                targetField.stringValue = model.changes.linkTarget ?? entry.symbolicLinkDestination ?? entry.item?.linkTarget?.path(percentEncoded: false) ?? ""
            }
            targetField.isEnabled = model.canApply
        case .internetShortcut:
            kindValue.stringValue = loc("properties.link.kind")
            form.setHidden(true, row: "original")
            form.setHidden(false, row: "url")
            urlValue.stringValue = entry.internetShortcut?.url.absoluteString ?? notFound
            if urlField.currentEditor() == nil { urlField.stringValue = model.changes.shortcutAddress ?? entry.internetShortcut?.url.absoluteString ?? "" }
            urlField.isEnabled = model.canApply
        case .windowsShortcut:
            kindValue.stringValue = loc("properties.shortcut.kind")
            form.rows["original"]?.labelField?.stringValue = loc("properties.alias.target")
            let link = entry.shellLink
            originalValue.stringValue = link?.displayTarget ?? notFound
            argumentsValue.stringValue = link?.arguments ?? ""
            startInValue.stringValue = link?.workingDirectory ?? ""
            commentValue.stringValue = link?.name ?? ""
            iconLocationValue.stringValue = link?.iconLocation ?? ""
            form.setHidden(argumentsValue.stringValue.isEmpty, row: "arguments")
            form.setHidden(startInValue.stringValue.isEmpty, row: "startIn")
            form.setHidden(commentValue.stringValue.isEmpty, row: "comment")
            form.setHidden(iconLocationValue.stringValue.isEmpty, row: "iconLocation")
        default:
            break
        }
        form.rows["original"].map { $0.value.setAccessibleName($0.spokenLabel) }
        let hasOriginal = entry.alias?.original != nil || entry.item?.linkTarget != nil
        selectOriginalButton.isHidden = kind != .alias
        selectOriginalButton.isEnabled = model.canApply
        showOriginalButton.isHidden = !(kind == .alias || kind == .symbolicLink)
        showOriginalButton.isEnabled = hasOriginal || entry.alias?.needsMount == true
        openButton.isHidden = kind != .internetShortcut
        openButton.isEnabled = entry.internetShortcut != nil
        let canChangeIcon = kind != .windowsShortcut && kind != .symbolicLink
        changeIconButton.isHidden = !canChangeIcon
        restoreIconButton.isHidden = !canChangeIcon
        changeIconButton.isEnabled = model.canApply
        let hasIcon = model.changes.customIcon.map { $0 != .remove } ?? entry.hasCustomIcon
        restoreIconButton.isEnabled = model.canApply && hasIcon
        loadIconButton.isHidden = kind != .internetShortcut
        loadIconButton.isEnabled = model.canApply && !isLoadingIcon && Self.iconSite(of: model.changes.shortcutAddress, current: entry.internetShortcut?.url) != nil
        let problem = model.inputProblem
        problemLabel.stringValue = problem ?? ""
        form.setHidden(problem == nil, row: "problem")
        if let problem, problem != announcedProblem { context.environment.announce(problem, .high) }
        announcedProblem = problem
    }

    private var announcedProblem: String?
    private var isLoadingIcon = false
    private var iconTask: Task<Void, Never>?

    /// The icon download in flight (tests).
    var pendingIconLoad: Task<Void, Never>? { iconTask }

    isolated deinit {
        iconTask?.cancel()
    }

    /// The site whose icon [Load Icon] fetches: the typed address when it is valid, else the
    /// shortcut's address; only web addresses have one.
    static func iconSite(of typed: String?, current: URL?) -> URL? {
        let url = typed.flatMap { InternetShortcutUpdateJob.validatedURL($0) } ?? current
        guard let url, let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme), url.host() != nil else { return nil }
        return url
    }

    /// [Load Icon]: fetches the site's icon and sets it as the shortcut's custom icon (applied
    /// with OK or Apply, PANE-158). Nothing is fetched before the click.
    @objc func loadIcon(_ sender: Any?) {
        guard let site = Self.iconSite(of: model.changes.shortcutAddress, current: model.entry?.internetShortcut?.url) else { return }
        isLoadingIcon = true
        reload()
        let dataSource = context.dataSource
        let environment = context.environment
        iconTask = Task { [weak self] in
            let data = await dataSource.favicon(for: site)
            guard let self, !Task.isCancelled else { return }
            self.isLoadingIcon = false
            if let data, let image = NSImage(data: data), let png = IconPickerSheet.pngData(of: image) {
                self.model.changes.customIcon = .set(png)
            } else {
                environment.reportRefusal(loc("properties.link.iconUnavailable"))
                self.reload()
            }
        }
    }

    // MARK: Actions

    /// Select New Original…: `file.fixAlias` chooses the new original and rewrites the alias
    /// (undoable, DEV-177).
    @objc private func selectNewOriginal(_ sender: Any?) {
        guard let item = model.entry?.item else { return }
        let context = context
        let commandContext = context.commandContext(for: item, targetKind: .alias)
        Task {
            let result = await model.app.dispatcher.perform(.fileFixAlias, in: commandContext)
            if result == .performed { await model.load() } else { context.reportIfRefused(result) }
        }
    }

    /// Show Original: reveals and selects the original (NAV-125, PANE-155).
    @objc private func showOriginal(_ sender: Any?) {
        guard let item = model.entry?.item else { return }
        Task { await context.reveal(item) }
    }

    /// Open: opens the shortcut's address with its default handler.
    @objc private func openLink(_ sender: Any?) {
        guard let url = model.entry?.internetShortcut?.url else { return }
        context.openURL(url)
    }

    /// Change Icon…: the icon sheet of PANE-140 for the alias file itself (PANE-156).
    @objc private func changeIcon(_ sender: Any?) {
        guard let entry = model.entry else { return }
        Task {
            let sheet = IconPickerSheet(context: context, baseIcon: PropertiesIcons.typeIcon(for: entry, pointSize: 256), isFolder: false)
            guard let data = await sheet.run() else { return }
            model.changes.customIcon = .set(data)
        }
    }

    @objc private func restoreIcon(_ sender: Any?) {
        model.changes.customIcon = (model.entry?.hasCustomIcon ?? false) ? .remove : nil
    }
}
