import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerFileSystem
import ExplorerModel
import ExplorerOperations
import ExplorerSystem
import Foundation
import UniformTypeIdentifiers

/// Properties ▸ General of files, folders, packages, apps, links, Trash items and multiple
/// items (PANE-108 … PANE-119, PANE-135, PANE-141, PANE-142, PANE-161, MAC-G026, DEV-187).
///
/// Rows (PANE-109 order): the icon and the name field, Tags, Type of file, Opens with, Location,
/// Size, Size on disk, Contains, Created, Modified, Accessed (+ More dates), Attributes
/// (Read-only, Hidden, Advanced…), the quarantine block with Unblock, and More Info.
final class GeneralTab: NSObject, PropertiesTabContent, NSTextFieldDelegate {
    let tabID = PropertiesTabID.general
    var title: String { loc("properties.tab.general") }
    let contentView: NSView
    var preferredFirstResponder: NSView? { nameField.isEditable ? nameField : readOnlyToFirstButton }

    let context: PropertiesContext
    var model: PropertiesModel { context.model }
    let form: FormGridView
    static let valueWidth: CGFloat = 300

    // Header
    let iconView = EditableIconView()
    let nameField: NSTextField
    let headerLabel = NSTextField(labelWithString: "")
    let tagEditor: TagEditorView
    // Values
    let typeValue = FormGridView.value(width: valueWidth)
    let opensWithPopUp = NSPopUpButton(frame: .zero, pullsDown: false)
    let changeButton: NSButton
    let changeAllButton: NSButton
    let originValue = FormGridView.value(width: valueWidth)
    let locationValue = FormGridView.value(width: valueWidth)
    /// Another app's progress on the item (MAC-G051).
    let foreignProgressRow = ForeignProgressRow(width: valueWidth)
    let revealLocationButton = NSButton()
    let sizeValue = FormGridView.value(width: valueWidth)
    let sizeOnDiskValue = FormGridView.value(width: valueWidth)
    /// "Links: 3" for a file with several hard links (DEV-179).
    let linksValue = FormGridView.value(width: valueWidth)
    let containsValue = FormGridView.value(width: valueWidth)
    let sizeSpinner = NSProgressIndicator()
    let unreadableNote = FormGridView.note("", width: valueWidth)
    let createdValue = FormGridView.value(width: valueWidth)
    let modifiedValue = FormGridView.value(width: valueWidth)
    let accessedValue = FormGridView.value(width: valueWidth)
    let deletedValue = FormGridView.value(width: valueWidth)
    let moreDates: DisclosureRow
    let dateAddedValue = FormGridView.value(width: valueWidth)
    let lastOpenedValue = FormGridView.value(width: valueWidth)
    let attributesChangedValue = FormGridView.value(width: valueWidth)
    let readOnlyBox: NSButton
    let hiddenBox: NSButton
    let advancedButton: NSButton
    let iCloudDocumentsValue = FormGridView.value(width: valueWidth)
    /// "Sync Desktop and Documents with iCloud…": opens iCloud settings (PANE-141, DEV-075).
    let iCloudSettingsLink: LinkButton
    let restoreButton: NSButton
    let securityNote = FormGridView.note("", width: valueWidth)
    let unblockBox: NSButton
    let whereFromValue = FormGridView.value(width: valueWidth)
    let moreInfo: DisclosureRow
    let hideExtensionBox: NSButton
    let stationeryBox: NSButton
    let commentField = NSTextField()
    let versionValue = FormGridView.value(width: valueWidth)
    let copyrightValue = FormGridView.value(width: valueWidth)
    let architectureValue = FormGridView.value(width: valueWidth)
    let rosettaNote = FormGridView.note(loc("properties.general.rosettaHint"), width: valueWidth)

    private var readOnlyToFirstButton: NSView? { form.rows["attributes"].flatMap { _ in readOnlyBox } }
    private var applications: [ApplicationInfo] = []
    private var iconTask: Task<Void, Never>?
    private var appsTask: Task<Void, Never>?
    private var initialLocked: NSControl.StateValue = .off
    private var initialHidden: NSControl.StateValue = .off

    init(context: PropertiesContext) {
        self.context = context
        form = FormGridView(valueWidth: Self.valueWidth)
        let field = NSTextField()
        let cell = FileNameTextFieldCell(textCell: "")
        cell.isEditable = true
        cell.isBezeled = true
        cell.isScrollable = true
        cell.wraps = false
        field.cell = cell
        field.bezelStyle = .roundedBezel
        nameField = field
        tagEditor = TagEditorView(width: Self.valueWidth)
        changeButton = makeButton(loc("properties.opensWith.change"), identifier: "properties.opensWith.change", target: nil, action: nil)
        changeAllButton = makeButton(loc("properties.opensWith.changeAll"), identifier: "properties.opensWith.changeAll", target: nil, action: nil,
                                     help: loc("properties.opensWith.changeAllHelp"))
        moreDates = DisclosureRow(title: loc("properties.general.moreDates"), identifier: "properties.moreDates")
        readOnlyBox = makeCheckbox(loc("properties.attributes.readOnly"), identifier: "properties.readOnly", target: nil, action: nil,
                                   help: loc("properties.attributes.readOnlyHelp"))
        hiddenBox = makeCheckbox(loc("properties.attributes.hidden"), identifier: "properties.hidden", target: nil, action: nil)
        advancedButton = makeButton(loc("properties.attributes.advanced"), identifier: "properties.advanced", target: nil, action: nil)
        restoreButton = makeButton(loc("properties.trash.restore"), identifier: "properties.restore", target: nil, action: nil)
        unblockBox = makeCheckbox(loc("properties.security.unblock"), identifier: "properties.unblock", target: nil, action: nil)
        moreInfo = DisclosureRow(title: loc("moreInfo.title"), identifier: "properties.moreInfo")
        iCloudSettingsLink = LinkButton(title: CloudStatusService.desktopAndDocumentsSettingsTitle, identifier: "properties.iCloudSettings",
                                        help: CloudStatusService.desktopAndDocumentsSettingsHelp, target: nil, action: nil)
        hideExtensionBox = makeCheckbox(loc("properties.moreInfo.hideExtension"), identifier: "properties.hideExtension", target: nil, action: nil)
        stationeryBox = makeCheckbox(loc("properties.moreInfo.stationery"), identifier: "properties.stationery", target: nil, action: nil)
        contentView = form
        super.init()
        build()
        reload()
    }

    isolated deinit {
        iconTask?.cancel()
        appsTask?.cancel()
    }

    // MARK: Building

    private func build() {
        let width = Self.valueWidth
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.pasteboard = context.environment.pasteboard
        iconView.onSetIcon = { [weak self] data in self?.model.changes.customIcon = .set(data) }
        iconView.onRemoveIcon = { [weak self] in
            guard let self else { return }
            self.model.changes.customIcon = (self.model.entry?.hasCustomIcon ?? false) ? .remove : nil
        }
        iconView.onRefuse = { [weak self] message in self?.context.environment.reportRefusal(message) }
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.widthAnchor.constraint(equalToConstant: PropertiesIcons.headerSize).isActive = true
        iconView.heightAnchor.constraint(equalToConstant: PropertiesIcons.headerSize).isActive = true
        nameField.setAccessibleName(loc("properties.general.nameLabel"))
        nameField.setAccessibilityIdentifier("properties.name")
        nameField.delegate = self
        nameField.translatesAutoresizingMaskIntoConstraints = false
        nameField.widthAnchor.constraint(equalToConstant: width).isActive = true
        // The field keeps the height of its line next to the 32-pt icon when the app text size
        // grows (A11Y-G083).
        nameField.setContentCompressionResistancePriority(.required, for: .vertical)
        headerLabel.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        headerLabel.setAccessibilityIdentifier("properties.header")
        headerLabel.isSelectable = true
        let header = FormGridView.row([iconView, nameField, headerLabel], spacing: DialogMetrics.spacing)
        header.alignment = .centerY
        form.addFullWidthRow("header", view: header)
        form.addRow("tags", label: loc("properties.general.tags"), value: tagEditor)
        tagEditor.onAdd = { [weak self] tag in self?.model.addTag(tag) }
        tagEditor.onRemove = { [weak self] name in self?.model.removeTag(named: name) }
        tagEditor.knownTags = model.app.stores.tags.entries.map { FinderTag(name: $0.name, color: $0.color) }
        form.addSeparator("separator.type")
        form.addRow("type", label: loc("properties.general.typeOfFile"), value: typeValue)
        opensWithPopUp.target = self
        opensWithPopUp.action = #selector(opensWithChosen(_:))
        opensWithPopUp.setAccessibilityIdentifier("properties.opensWith")
        opensWithPopUp.translatesAutoresizingMaskIntoConstraints = false
        opensWithPopUp.widthAnchor.constraint(lessThanOrEqualToConstant: width - 90).isActive = true
        changeButton.target = self
        changeButton.action = #selector(changePressed(_:))
        changeAllButton.target = self
        changeAllButton.action = #selector(changeAllPressed(_:))
        form.addRow("opensWith", label: loc("properties.general.opensWith"), value: FormGridView.row([opensWithPopUp, changeButton]))
        form.addValueOnlyRow("changeAll", value: changeAllButton)
        form.addRow("origin", label: loc("properties.trash.origin"), value: originValue)
        revealLocationButton.bezelStyle = .inline
        revealLocationButton.image = SymbolCatalog.image("arrow.right.circle", accessibilityDescription: loc("properties.general.openLocation"))
        revealLocationButton.imagePosition = .imageOnly
        revealLocationButton.isBordered = false
        revealLocationButton.toolTip = loc("properties.general.openLocation")
        revealLocationButton.setAccessibilityIdentifier("properties.location.open")
        revealLocationButton.setAccessibleName(loc("properties.general.openLocation"))
        sizeToHitTarget(revealLocationButton, edge: Metrics.minimumHitTarget)
        revealLocationButton.target = self
        revealLocationButton.action = #selector(openLocation(_:))
        locationValue.setAccessibilityIdentifier("properties.location")
        form.addRow("location", label: loc("properties.general.location"), value: FormGridView.row([locationValue, revealLocationButton], spacing: 4))
        form.rows["location"]?.value.hideFromAccessibility()
        pairLabel(of: "location", with: locationValue)
        form.addRow("foreignProgress", label: loc("properties.general.foreignProgress"), value: foreignProgressRow.view)
        pairLabel(of: "foreignProgress", with: foreignProgressRow.textLabel)
        form.setHidden(true, row: "foreignProgress")
        foreignProgressRow.onVisibilityChange = { [weak self] visible in
            guard let self else { return }
            self.form.setHidden(!visible, row: "foreignProgress")
            self.context.contentSizeDidChange()
        }
        form.addSeparator("separator.size")
        form.addRow("size", label: loc("properties.general.size"), value: sizeValue)
        form.addRow("sizeOnDisk", label: loc("properties.general.sizeOnDisk"), value: sizeOnDiskValue)
        form.addRow("links", label: loc("properties.general.links"), value: linksValue)
        sizeSpinner.style = .spinning
        sizeSpinner.controlSize = .small
        sizeSpinner.isDisplayedWhenStopped = false
        sizeSpinner.setAccessibleName(loc("accessibility.properties.calculating"))
        form.addRow("contains", label: loc("properties.general.contains"), value: FormGridView.row([containsValue, sizeSpinner], spacing: 6))
        pairLabel(of: "contains", with: containsValue)
        form.addValueOnlyRow("unreadable", value: unreadableNote)
        form.addSeparator("separator.dates")
        form.addRow("created", label: loc("properties.general.created"), value: createdValue)
        form.addRow("modified", label: loc("properties.general.modified"), value: modifiedValue)
        form.addRow("accessed", label: loc("properties.general.accessed"), value: accessedValue)
        form.addRow("deleted", label: loc("properties.trash.deleted"), value: deletedValue)
        form.addFullWidthRow("moreDates", view: moreDates)
        moreDates.onToggle = { [weak self] _ in
            self?.reload()
            self?.context.contentSizeDidChange()
        }
        form.addRow("dateAdded", label: loc("properties.general.dateAdded"), value: dateAddedValue)
        form.addRow("lastOpened", label: loc("properties.general.lastOpened"), value: lastOpenedValue)
        form.addRow("attributesChanged", label: loc("properties.general.attributesChanged"), value: attributesChangedValue)
        form.addSeparator("separator.attributes")
        readOnlyBox.target = self
        readOnlyBox.action = #selector(readOnlyToggled(_:))
        hiddenBox.target = self
        hiddenBox.action = #selector(hiddenToggled(_:))
        advancedButton.target = self
        advancedButton.action = #selector(advancedPressed(_:))
        let attributes = FormGridView.row([readOnlyBox, hiddenBox, advancedButton], spacing: DialogMetrics.spacing + 4)
        attributes.alignment = .centerY
        form.addRow("attributes", label: loc("properties.general.attributes"), value: attributes)
        attributes.hideFromAccessibility()
        // iCloud Desktop & Documents (PANE-141, DEV-075): where the folder lives and the link to
        // the system setting that changes it (enabling it stays a system setting).
        iCloudSettingsLink.target = self
        iCloudSettingsLink.action = #selector(openICloudSettings(_:))
        form.addRow("iCloudDocuments", label: loc("properties.general.iCloudDocuments"),
                    value: FormGridView.column([iCloudDocumentsValue, iCloudSettingsLink], spacing: 2))
        pairLabel(of: "iCloudDocuments", with: iCloudDocumentsValue)
        restoreButton.target = self
        restoreButton.action = #selector(restorePressed(_:))
        form.addValueOnlyRow("restore", value: restoreButton)
        form.addSeparator("separator.security")
        unblockBox.target = self
        unblockBox.action = #selector(unblockToggled(_:))
        form.addRow("security", label: loc("properties.general.security"), value: FormGridView.column([securityNote, unblockBox]))
        pairLabel(of: "security", with: securityNote)
        form.addRow("whereFrom", label: loc("properties.general.whereFrom"), value: whereFromValue)
        form.addFullWidthRow("moreInfo", view: moreInfo)
        moreInfo.onToggle = { [weak self] _ in
            self?.reload()
            self?.context.contentSizeDidChange()
        }
        hideExtensionBox.target = self
        hideExtensionBox.action = #selector(hideExtensionToggled(_:))
        stationeryBox.target = self
        stationeryBox.action = #selector(stationeryToggled(_:))
        form.addValueOnlyRow("hideExtension", value: hideExtensionBox)
        form.addValueOnlyRow("stationery", value: stationeryBox)
        let commentCell = NSTextFieldCell(textCell: "")
        commentCell.isEditable = true
        commentCell.isBezeled = true
        commentCell.wraps = true
        commentCell.isScrollable = false
        commentField.cell = commentCell
        commentField.bezelStyle = .squareBezel
        commentField.placeholderString = loc("properties.moreInfo.commentPlaceholder")
        commentField.setAccessibilityIdentifier("properties.comment")
        commentField.delegate = self
        commentField.translatesAutoresizingMaskIntoConstraints = false
        commentField.widthAnchor.constraint(equalToConstant: width).isActive = true
        commentField.heightAnchor.constraint(equalToConstant: 44).isActive = true
        form.addRow("comments", label: loc("properties.moreInfo.comments"), value: commentField)
        form.addRow("version", label: loc("properties.moreInfo.version"), value: versionValue)
        form.addRow("copyright", label: loc("properties.moreInfo.copyright"), value: copyrightValue)
        form.addRow("architecture", label: loc("properties.moreInfo.architecture"), value: architectureValue)
        form.addValueOnlyRow("rosetta", value: rosettaNote)
    }

    /// Labels a value that sits in a stack with other controls.
    private func pairLabel(of row: String, with value: NSView) {
        guard let label = form.rows[row]?.labelField else { return }
        value.setAccessibilityTitleUIElement(label)
        value.setAccessibleName(form.rows[row]?.spokenLabel)
    }

    // MARK: Updating

    func modelDidChange(_ change: PropertiesModel.Change) {
        switch change {
        case .sizes: updateSizes()
        case .applying: updateEnabledState()
        case .changes, .entries, .identity: reload()
        }
    }

    func commitEditing() {
        if let editor = nameField.currentEditor() { nameField.stringValue = editor.string }
        nameChanged()
        commentChanged()
    }

    /// Fills every row from the model.
    func reload() {
        let kind = model.kind
        let entry = model.entry
        let formatter = context.environment.formatter
        let dates = DateFormatterStyle.self
        let locale = formatter.locale
        let timeZone = formatter.timeZone
        let isMultiple = kind == .multiple
        let isTrash = kind == .trashItem
        let summary = model.summary

        // Header.
        loadIcon()
        // Another app's download or copy of the item (MAC-G051).
        foreignProgressRow.follow(isMultiple || isTrash ? nil : entry?.item, in: model.app.foreignProgress)
        form.setHidden(foreignProgressRow.progress == nil, row: "foreignProgress")
        if isMultiple {
            nameField.isHidden = true
            headerLabel.isHidden = false
            headerLabel.stringValue = loc("properties.counts \(summary.fileCount) \(summary.folderCount)")
        } else if isTrash || entry?.exists == false {
            nameField.isHidden = true
            headerLabel.isHidden = false
            headerLabel.stringValue = entry?.trashItem?.originalName ?? entry?.displayName ?? ""
        } else {
            nameField.isHidden = false
            headerLabel.isHidden = true
            if nameField.currentEditor() == nil { nameField.stringValue = model.changes.name ?? model.editableName }
            let rules = model.app.nameRules(for: entry?.url.deletingLastPathComponent() ?? model.app.homeDirectory)
            (nameField.cell as? FileNameTextFieldCell)?.inputPolicy = .name(rules)
            nameField.isEditable = entry?.item != nil
        }

        // Tags (PANE-119, MAC-G026).
        tagEditor.show(model.effectiveTags)
        form.setHidden(isTrash, row: "tags")

        // Type (PANE-109).
        let typeRow = form.rows["type"]
        if isMultiple {
            typeRow?.labelField?.stringValue = loc("properties.general.type")
            typeValue.stringValue = summary.commonType.map { loc("properties.multiple.allOfType \($0)") } ?? loc("properties.multiple.multipleTypes")
        } else if let entry {
            let isFolderLike = entry.kind == .folder
            typeRow?.labelField?.stringValue = isFolderLike ? loc("properties.general.type") : loc("properties.general.typeOfFile")
            typeValue.stringValue = Self.typeText(for: entry)
        }
        typeRow.map { $0.value.setAccessibleName($0.spokenLabel) }

        // Opens with (PANE-110, DEV-187).
        let showsOpensWith = !isMultiple && !isTrash && [PropertiesKind.file, .package, .internetShortcut, .windowsShortcut].contains(kind)
        form.setHidden(!showsOpensWith, row: "opensWith")
        form.setHidden(!showsOpensWith, row: "changeAll")
        if showsOpensWith { updateOpensWith() }

        // Location (PANE-111) and origin (PANE-161).
        if isTrash, let trash = entry?.trashItem {
            form.setHidden(false, row: "origin")
            originValue.stringValue = trash.originalFolderPath ?? loc("properties.trash.originUnknown")
            form.setHidden(true, row: "location")
        } else {
            form.setHidden(true, row: "origin")
            form.setHidden(false, row: "location")
            if isMultiple {
                locationValue.stringValue = summary.commonFolder.map { loc("properties.multiple.allIn \($0)") } ?? loc("properties.multiple.variousFolders")
            } else {
                locationValue.stringValue = entry?.parentPath ?? ""
            }
        }
        revealLocationButton.isHidden = isTrash || (isMultiple && (summary.commonFolder == nil || context.openFolder == nil))

        // Sizes (PANE-112, PANE-135).
        updateSizes()

        // Hard links (DEV-179): files with more than one link.
        let linkCount = Int(entry?.attributes?.linkCount ?? 1)
        let showsLinks = !isMultiple && !isTrash && kind != .folder && entry?.attributes?.isDirectory == false
            && entry?.attributes?.isSymbolicLink == false && linkCount > 1
        linksValue.stringValue = showsLinks ? String(linkCount) : ""
        form.setHidden(!showsLinks, row: "links")

        // Dates (PANE-113).
        let item = entry?.item
        func text(_ date: Date?) -> String { date.map { dates.propertiesString(from: $0, locale: locale, timeZone: timeZone) } ?? "" }
        let showsDates = !isMultiple && item != nil
        let isFolder = kind == .folder
        createdValue.stringValue = text(item?.dateCreated)
        modifiedValue.stringValue = text(item?.dateModified)
        accessedValue.stringValue = text(item?.dateAccessed)
        form.setHidden(!showsDates || item?.dateCreated == nil, row: "created")
        form.setHidden(!showsDates || isFolder && !moreDates.isExpanded || item?.dateModified == nil, row: "modified")
        form.setHidden(!showsDates || isFolder && !moreDates.isExpanded || item?.dateAccessed == nil, row: "accessed")
        if let deleted = entry?.trashItem?.dateDeleted {
            deletedValue.stringValue = text(deleted)
            form.setHidden(false, row: "deleted")
        } else {
            form.setHidden(true, row: "deleted")
        }
        form.setHidden(!showsDates || isTrash, row: "moreDates")
        let expanded = showsDates && !isTrash && moreDates.isExpanded
        dateAddedValue.stringValue = text(item?.dateAdded)
        lastOpenedValue.stringValue = text(Self.date(entry?.metadata[.dateLastOpened]))
        attributesChangedValue.stringValue = text(Self.date(entry?.metadata[.dateAttributesChanged]))
        form.setHidden(!expanded || item?.dateAdded == nil, row: "dateAdded")
        form.setHidden(!expanded || lastOpenedValue.stringValue.isEmpty, row: "lastOpened")
        form.setHidden(!expanded || attributesChangedValue.stringValue.isEmpty, row: "attributesChanged")
        form.setHidden(!showsDates && !isTrash, row: "separator.dates")

        // Attributes (PANE-114, PANE-142).
        updateAttributes()
        form.setHidden(!isKnownFolder(named: ["Desktop", "Documents"]), row: "iCloudDocuments")
        iCloudDocumentsValue.stringValue = CloudStatusService.desktopAndDocumentsStatusText(synced: isICloudDesktopAndDocuments)

        // Trash restore (PANE-161).
        form.setHidden(!isTrash, row: "restore")
        restoreButton.title = entry?.trashItem?.restorePath == nil ? loc("properties.trash.restoreTo") : loc("properties.trash.restore")

        // Quarantine (PANE-118).
        let quarantine = entry?.attributes?.quarantine
        let showsSecurity = !isMultiple && !isTrash && entry?.isQuarantined == true
        form.setHidden(!showsSecurity, row: "security")
        form.setHidden(!showsSecurity, row: "separator.security")
        securityNote.stringValue = loc("properties.security.quarantineNote")
        unblockBox.state = model.changes.unblock ? .on : .off
        whereFromValue.stringValue = Self.whereFromText(quarantine: quarantine, whereFrom: entry?.attributes?.whereFrom ?? [], formatter: formatter)
        form.setHidden(!showsSecurity || whereFromValue.stringValue.isEmpty, row: "whereFrom")

        // More Info (PANE-119).
        let showsMoreInfo = !isMultiple && !isTrash && item != nil
        form.setHidden(!showsMoreInfo, row: "moreInfo")
        let info = showsMoreInfo && moreInfo.isExpanded
        let isFile = [PropertiesKind.file, .package, .application, .internetShortcut, .windowsShortcut].contains(kind)
        hideExtensionBox.state = (model.changes.extensionHidden ?? entry?.hasHiddenExtension ?? false) ? .on : .off
        hideExtensionBox.isEnabled = !(entry?.url.pathExtension.isEmpty ?? true)
        stationeryBox.state = (model.changes.stationery ?? entry?.isStationery ?? false) ? .on : .off
        form.setHidden(!info || !isFile, row: "hideExtension")
        form.setHidden(!info || kind != .file, row: "stationery")
        if commentField.currentEditor() == nil { commentField.stringValue = model.changes.comment ?? entry?.comment ?? "" }
        form.setHidden(!info, row: "comments")
        let isApp = kind == .application
        versionValue.stringValue = Self.string(entry?.metadata[.version])
        copyrightValue.stringValue = Self.string(entry?.metadata[.copyright])
        architectureValue.stringValue = Self.architectureText(entry?.metadata[.architecture])
        form.setHidden(!info || !isApp || versionValue.stringValue.isEmpty, row: "version")
        form.setHidden(!info || !isApp || copyrightValue.stringValue.isEmpty, row: "copyright")
        form.setHidden(!info || !isApp || architectureValue.stringValue.isEmpty, row: "architecture")
        form.setHidden(!info || !isApp, row: "rosetta")
        if showsMoreInfo, info, !showsSecurity, let from = entry?.attributes?.whereFrom, !from.isEmpty {
            whereFromValue.stringValue = from.joined(separator: "\n")
            form.setHidden(false, row: "whereFrom")
        }
        updateEnabledState()
    }

    private func updateEnabledState() {
        let editable = model.canApply
        let isTrash = model.kind == .trashItem
        nameField.isEnabled = editable
        readOnlyBox.isEnabled = editable && !isTrash
        hiddenBox.isEnabled = editable && !isTrash && !model.summary.hiddenIsFixed
        advancedButton.isEnabled = editable && !isTrash
        unblockBox.isEnabled = editable
        restoreButton.isEnabled = !model.itemNoLongerExists
        changeButton.isEnabled = editable
        changeAllButton.isEnabled = editable && opensWithPopUp.selectedItem?.representedObject is URL
        opensWithPopUp.isEnabled = editable
        tagEditor.inputField.isEnabled = editable
    }

    private func updateAttributes() {
        let summary = model.summary
        let isFolderOrMultiple = model.kind == .multiple || model.entries.contains(where: \.isFolderLike)
        readOnlyBox.allowsMixedState = isFolderOrMultiple || summary.locked == .mixed
        hiddenBox.allowsMixedState = summary.hidden == .mixed
        initialLocked = summary.locked
        initialHidden = summary.hidden
        readOnlyBox.state = model.changes.locked.map { $0 ? .on : .off } ?? summary.locked
        hiddenBox.state = model.changes.hidden.map { $0 ? .on : .off } ?? summary.hidden
        if summary.hiddenIsFixed {
            hiddenBox.state = .on
            hiddenBox.toolTip = AttributeJob.dotNameHiddenToolTip
            hiddenBox.setAccessibilityHelp(AttributeJob.dotNameHiddenToolTip)
        } else {
            hiddenBox.toolTip = nil
            hiddenBox.setAccessibilityHelp(nil)
        }
    }

    private func updateSizes() {
        let kind = model.kind
        let entry = model.entry
        let sizes = context.environment.formatter.sizes
        let live = model.liveSize
        let isMeasured = live != nil
        var logical: Int64?
        var allocated: Int64?
        if let live {
            logical = live.logicalSize
            allocated = live.allocatedSize
        } else if kind == .multiple {
            logical = model.summary.fileBytes
            allocated = model.summary.fileAllocatedBytes
        } else if let item = entry?.item, !item.isFolderLike {
            logical = item.size
            allocated = item.allocatedSize ?? item.size
        }
        sizeValue.stringValue = logical.map { sizes.detailedString(fromByteCount: $0) } ?? (isMeasured ? SizeFormatter.calculatingText : "")
        sizeOnDiskValue.stringValue = allocated.map { sizes.detailedString(fromByteCount: $0) } ?? ""
        let showsSizes = entry?.exists ?? (kind == .multiple)
        form.setHidden(!showsSizes || sizeValue.stringValue.isEmpty, row: "size")
        form.setHidden(!showsSizes || sizeOnDiskValue.stringValue.isEmpty, row: "sizeOnDisk")
        let showsContains = (kind == .folder || kind == .multiple && model.entries.contains(where: \.isFolderLike)) && live != nil
        if let live, showsContains {
            containsValue.stringValue = loc("properties.counts \(live.fileCount) \(live.folderCount)")
        }
        form.setHidden(!showsContains, row: "contains")
        if model.isCalculatingSize { sizeSpinner.startAnimation(nil) } else { sizeSpinner.stopAnimation(nil) }
        let unreadable = live?.hasUnreadableItems == true
        unreadableNote.stringValue = unreadable ? FolderSizeSnapshot.someItemsUnreadableText : ""
        form.setHidden(!unreadable, row: "unreadable")
        let spoken = [sizeValue.stringValue, logical.map { sizes.spokenString(fromByteCount: $0) }].compactMap { $0 }
        sizeValue.setAccessibilityValue(spoken.last)
    }

    private func loadIcon() {
        iconTask?.cancel()
        let environment = context.environment
        iconView.allowsIconChanges = model.canApply && model.kind != .multiple && model.kind != .trashItem && model.entry?.exists == true
        guard model.kind != .multiple, let entry = model.entry else {
            iconView.image = PropertiesIcons.multipleItemsIcon(pointSize: PropertiesIcons.headerSize)
            return
        }
        if case .set(let data) = model.changes.customIcon, let pending = NSImage(data: data) {
            iconView.image = pending
            return
        }
        if iconView.image == nil { iconView.image = PropertiesIcons.typeIcon(for: entry, pointSize: PropertiesIcons.headerSize) }
        let appearance = iconView.effectiveAppearance
        let dataSource = context.dataSource
        // A picture's thumbnail carries the picture's own description (A11Y-G122).
        // Not downloaded for it while it is only in the cloud (DEV-067).
        let isDescribed = entry.contentType?.conforms(to: .image) == true && entry.item?.flags.contains(.dataless) == false
        let describedURL = isDescribed ? entry.url : nil
        let name = entry.displayName
        iconTask = Task { [weak self] in
            let image = await PropertiesIcons.icon(for: entry, pointSize: PropertiesIcons.headerSize, appearance: appearance, environment: environment)
            guard !Task.isCancelled else { return }
            self?.iconView.image = image
            var description: String?
            if let describedURL { description = await dataSource.imageDescription(of: describedURL) }
            guard !Task.isCancelled else { return }
            self?.iconView.setImageDescription(description, name: name)
        }
    }

    /// Waits for the header icon and its description (tests).
    func waitForIcon() async {
        await iconTask?.value
    }

    // MARK: Opens with (PANE-110, DEV-187, CMD-203)

    private func updateOpensWith() {
        guard let entry = model.entry else { return }
        let current = entry.defaultApplication
        opensWithPopUp.removeAllItems()
        let menu = opensWithPopUp.menu ?? NSMenu()
        if let current {
            menu.addItem(Self.menuItem(for: current))
        } else {
            let unknown = NSMenuItem(title: loc("properties.opensWith.unknown"), action: nil, keyEquivalent: "")
            menu.addItem(unknown)
        }
        for app in applications where app.id != current?.id {
            menu.addItem(Self.menuItem(for: app))
        }
        menu.addItem(.separator())
        let other = NSMenuItem(title: loc("properties.opensWith.other"), action: nil, keyEquivalent: "")
        other.representedObject = "other"
        menu.addItem(other)
        opensWithPopUp.selectItem(at: 0)
        // A long app name is truncated in the narrow pop-up; the tooltip shows it whole (PANE-165).
        opensWithPopUp.toolTip = opensWithPopUp.titleOfSelectedItem
        opensWithPopUp.setAccessibleName(loc("properties.opensWith.spoken"))
        if applications.isEmpty, appsTask == nil { loadApplications(for: entry.url) }
    }

    private static func menuItem(for app: ApplicationInfo) -> NSMenuItem {
        let item = NSMenuItem(title: app.name, action: nil, keyEquivalent: "")
        item.toolTip = app.url.path(percentEncoded: false)
        item.setVisibleImage(PropertiesIcons.applicationIcon(app.url))
        item.representedObject = app.url
        return item
    }

    private func loadApplications(for url: URL) {
        let dataSource = context.dataSource
        appsTask = Task { [weak self] in
            let apps = await dataSource.applications(for: url)
            guard !Task.isCancelled, let self else { return }
            self.applications = apps
            self.updateOpensWith()
        }
    }

    /// The pop-up changes this file's default only (Finder, DEV-187); Other… opens Choose
    /// Application.
    @objc private func opensWithChosen(_ sender: NSPopUpButton) {
        guard let entry = model.entry else { return }
        if (sender.selectedItem?.representedObject as? String) == "other" {
            sender.selectItem(at: 0)
            Task { await chooseApplication(for: entry) }
            return
        }
        sender.toolTip = sender.titleOfSelectedItem
        guard let app = sender.selectedItem?.representedObject as? URL, app != entry.defaultApplication?.url else { return }
        Task { await setDefault(app, for: entry, typeWide: false) }
    }

    @objc private func changePressed(_ sender: Any?) {
        guard let entry = model.entry else { return }
        Task { await chooseApplication(for: entry) }
    }

    /// Change All…: "Are you sure you want to change all similar documents to open with …?"
    @objc private func changeAllPressed(_ sender: Any?) {
        guard let entry = model.entry, let app = opensWithPopUp.selectedItem?.representedObject as? URL else { return }
        let name = opensWithPopUp.selectedItem?.title ?? app.lastPathComponent
        Task {
            let content = AlertContent(message: ApplicationService.changeAllConfirmationMessage(applicationName: name), style: .warning, buttons: [
                DialogButtonSpec(id: "continue", title: loc("dialog.continue"), role: .default),
                DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel),
            ])
            guard await model.runAlert(content).buttonID == "continue" else { return }
            await setDefault(app, for: entry, typeWide: true)
        }
    }

    /// Choose Application with "Only for this file" (PANE-110); applied at once like Windows.
    func chooseApplication(for entry: PropertiesEntry) async {
        guard let choice = await context.applicationChooser.chooseDefaultApplication(for: entry.url, current: entry.defaultApplication,
                                                                                         placement: context.sheetPlacement) else { return }
        await setDefault(choice.application.url, for: entry, typeWide: !choice.onlyThisFile)
    }

    private func setDefault(_ app: URL, for entry: PropertiesEntry, typeWide: Bool) async {
        do throws(ExplorerError) {
            if typeWide {
                let change = try await context.dataSource.setDefaultApplication(app, forContentTypeOf: entry.url, fallsBackToFile: false)
                if let note = change.note { context.environment.announce(note, .medium) }
            } else {
                try await context.dataSource.setDefaultApplication(app, forFile: entry.url)
            }
        } catch {
            let content = AlertContent(message: error.message, style: .warning, buttons: [DialogButtonSpec(id: "ok", title: loc("dialog.ok"), role: .default)],
                                       playsAlertSound: true)
            _ = await model.runAlert(content)
        }
        applications = []
        appsTask = nil
        await model.load()
    }

    // MARK: Actions

    func controlTextDidChange(_ notification: Notification) {
        guard let field = notification.object as? NSTextField else { return }
        if field === nameField { nameChanged() } else if field === commentField { commentChanged() }
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        controlTextDidChange(notification)
    }

    private func nameChanged() {
        guard !nameField.isHidden, model.entry?.exists == true else { return }
        model.setName(nameField.stringValue)
    }

    private func commentChanged() {
        guard model.entry?.exists == true, !(form.rows["comments"]?.gridRow.isHidden ?? true) || commentField.currentEditor() != nil else { return }
        let original = model.entry?.comment ?? ""
        model.changes.comment = commentField.stringValue == original ? nil : commentField.stringValue
    }

    @objc private func readOnlyToggled(_ sender: NSButton) {
        let state = Self.normalizedClick(sender.state, initial: initialLocked)
        sender.state = state
        model.changes.locked = state == initialLocked ? nil : (state == .on)
    }

    @objc private func hiddenToggled(_ sender: NSButton) {
        let state = Self.normalizedClick(sender.state, initial: initialHidden)
        sender.state = state
        model.changes.hidden = state == initialHidden ? nil : (state == .on)
    }

    /// A tri-state box cycles on/off after the first click; mixed is only the initial state.
    static func normalizedClick(_ state: NSControl.StateValue, initial: NSControl.StateValue) -> NSControl.StateValue {
        guard state == .mixed else { return state }
        return initial == .mixed ? .mixed : .on
    }

    @objc private func unblockToggled(_ sender: NSButton) {
        model.changes.unblock = sender.state == .on
    }

    @objc private func hideExtensionToggled(_ sender: NSButton) {
        let original = model.entry?.hasHiddenExtension ?? false
        let value = sender.state == .on
        model.changes.extensionHidden = value == original ? nil : value
    }

    @objc private func stationeryToggled(_ sender: NSButton) {
        let original = model.entry?.isStationery ?? false
        let value = sender.state == .on
        model.changes.stationery = value == original ? nil : value
    }

    @objc private func advancedPressed(_ sender: Any?) {
        Task { await AdvancedAttributesSheet(context: context).run() }
    }

    /// The Location row's button: shows the item in its folder (a selection's common folder).
    @objc private func openLocation(_ sender: Any?) {
        if model.kind != .multiple, let item = model.entry?.item {
            Task { await context.reveal(item) }
        } else if let folder = model.summary.commonFolder {
            context.openFolder?(URL(filePath: folder, directoryHint: .isDirectory))
        }
    }

    /// Restore / Restore To… of a Trash item (PANE-161): moves it back and closes the window.
    @objc private func restorePressed(_ sender: Any?) {
        Task { await restoreFromTrash() }
    }

    /// [Restore] of a Trash item (PANE-161): moves it back to its origin and closes the window;
    /// when the origin folder no longer exists it asks first (the restore re-creates it). An
    /// item without a known origin offers Restore To… (a folder picker) instead.
    func restoreFromTrash() async {
        guard let entry = model.entry, let trash = entry.trashItem else { return }
        var destination: URL?
        var original: URL?
        if let path = trash.restorePath {
            let url = URL(filePath: path)
            let folder = url.deletingLastPathComponent()
            if (try? await model.app.services.fileSystem.item(at: folder)) == nil {
                let content = AlertContent(message: loc("properties.trash.recreateQuestion \(FileNameCodec.displayName(of: folder))"),
                                           informativeText: loc("properties.trash.recreateDetail \(folder.path(percentEncoded: false))"),
                                           buttons: [DialogButtonSpec(id: "restore", title: loc("properties.trash.restore"), role: .default),
                                                     DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel)])
                guard await model.runAlert(content).buttonID == "restore" else { return }
            }
            original = url
        } else {
            let request = FolderPickerRequest(purpose: .chooseFolder, itemCount: 1)
            guard let chosen = await context.folderPicker.chooseFolder(request, placement: context.sheetPlacement) else { return }
            destination = chosen
        }
        // Items deleted on other computers ask once before they are restored; a Windows Recycle
        // Bin item takes its `$I` file along (DEVICES-G11).
        let item = RestoreItem(trashedURL: entry.url, originalURL: original, ledgerRecordID: trash.record?.id,
                               windowsInfoURL: trash.windowsInfoURL, isFromOtherComputer: trash.isFromOtherComputer)
        await model.app.operations.submit(.restore(items: [item], destination: destination), origin: OperationOrigin(selectsResults: false),
                                          checksDestination: false)
        (model.window?.windowController as? PropertiesWindowController)?.cancel()
    }

    // MARK: Texts

    /// "Plain Text Document (.txt)", "File", "TXT File (.txt)", "Folder", "Alias" (PANE-109).
    static func typeText(for entry: PropertiesEntry) -> String {
        switch entry.kind {
        case .folder: return loc("properties.type.folder")
        case .alias: return loc("properties.type.alias")
        case .symbolicLink: return loc("properties.type.symbolicLink")
        case .volume: return entry.volume.map(VolumeNaming.propertiesType(for:)) ?? loc("properties.type.folder")
        default: break
        }
        let description = entry.item?.typeDescription ?? ""
        let ext = entry.url.pathExtension
        if entry.kind == .application { return description.isEmpty ? loc("properties.type.file") : description }
        if ext.isEmpty { return loc("properties.type.file") }
        if description.isEmpty || UTType(filenameExtension: ext)?.isDynamic == true && description.caseInsensitiveCompare(ext) == .orderedSame {
            return loc("properties.type.unknownExtension \(ext.uppercased()) \(ext)")
        }
        return loc("properties.type.withExtension \(description) \(ext)")
    }

    /// "Downloaded by Safari from example.com on 25.09.2026" (PANE-118).
    static func whereFromText(quarantine: QuarantineInfo?, whereFrom: [String], formatter: DialogFormatter) -> String {
        let source = quarantine?.dataURL?.host(percentEncoded: false) ?? quarantine?.originURL?.host(percentEncoded: false)
            ?? whereFrom.first.flatMap { URL(string: $0)?.host(percentEncoded: false) ?? $0 }
        guard let source else { return "" }
        let date = quarantine?.timestamp.map { formatter.date($0) }
        switch (quarantine?.agentName, date) {
        case (let agent?, let date?): return loc("properties.security.downloadedByOn \(agent) \(source) \(date)")
        case (let agent?, nil): return loc("properties.security.downloadedBy \(agent) \(source)")
        case (nil, let date?): return loc("properties.security.downloadedOn \(source) \(date)")
        case (nil, nil): return source
        }
    }

    /// "Apple silicon", "Intel", "Universal" (PANE-119).
    static func architectureText(_ value: PropertyValue?) -> String {
        let text: String
        switch value {
        case .string(let raw)?: text = raw
        case .strings(let raw)?: text = raw.joined(separator: " ")
        default: return ""
        }
        let lower = text.lowercased()
        let arm = lower.contains("arm64")
        let intel = lower.contains("x86_64") || lower.contains("i386")
        switch (arm, intel) {
        case (true, true): return loc("properties.architecture.universal")
        case (true, false): return loc("properties.architecture.appleSilicon")
        case (false, true): return loc("properties.architecture.intel")
        case (false, false): return text
        }
    }

    static func string(_ value: PropertyValue?) -> String {
        switch value {
        case .string(let text)?: text
        case .strings(let texts)?: texts.joined(separator: ValueFormatter.listSeparator)
        default: ""
        }
    }

    static func date(_ value: PropertyValue?) -> Date? {
        if case .date(let date)? = value { return date }
        return nil
    }

    // MARK: Known folders (PANE-141)

    private func isKnownFolder(named names: [String]) -> Bool {
        guard model.kind == .folder, let url = model.entry?.url else { return false }
        let home = model.app.homeDirectory
        return names.contains { home.appending(component: $0).dialogPath == url.dialogPath } // posix-name: fixed home folder names
    }

    /// "Sync Desktop and Documents with iCloud…": System Settings ▸ iCloud (DEV-075).
    @objc func openICloudSettings(_ sender: Any?) {
        context.openURL(CloudStatusService.desktopAndDocumentsSettingsURL)
    }

    /// Whether ~/Desktop and ~/Documents sync with iCloud Drive (iCloud Desktop & Documents).
    private var isICloudDesktopAndDocuments: Bool {
        guard let url = model.entry?.url else { return false }
        return model.app.isCloudFolder(url)
    }
}
