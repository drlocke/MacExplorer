import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerFileSystem
import ExplorerModel
import ExplorerOperations
import Foundation

/// What limits one right in Effective Access (PANE-124).
public enum EffectiveAccessLimit: String, Hashable, Sendable {
    case acl, posix, locked, systemIntegrityProtection, readOnlyVolume

    /// The localized reason.
    public var title: String {
        switch self {
        case .acl: loc("properties.effective.limit.acl")
        case .posix: loc("properties.effective.limit.posix")
        case .locked: loc("properties.effective.limit.locked")
        case .systemIntegrityProtection: loc("properties.effective.limit.sip")
        case .readOnlyVolume: loc("properties.effective.limit.readOnlyVolume")
        }
    }
}

/// One row of Effective Access.
public struct EffectiveAccessRow: Hashable, Sendable {
    /// The right ("Read", "Write" …).
    public var title: String
    /// Whether the account has it.
    public var isGranted: Bool
    /// What limits it, when it is not granted.
    public var limit: EffectiveAccessLimit?
}

/// Effective Access rows for an account (PANE-124; partial: TCC and sandboxing are not
/// computable, the footnote says so).
public enum EffectiveAccessRows {
    /// The rows Read, Write, Execute (Traverse), Delete with the limit of each denied right.
    public static func rows(access: EffectiveAccess, attributes: ItemAttributes?, entries: [ACLEntrySpec], principal: PermissionPrincipal?,
                            isReadOnlyVolume: Bool) -> [EffectiveAccessRow] {
        func denies(_ right: ACLEntrySpec.Rights) -> Bool {
            entries.contains { $0.kind == .deny && !$0.rights.intersection(right).isEmpty && (principal == nil || $0.principal == principal || $0.principal == .everyone) }
        }
        func writeLimit(_ right: ACLEntrySpec.Rights) -> EffectiveAccessLimit {
            if attributes?.isRestricted == true { return .systemIntegrityProtection }
            if isReadOnlyVolume { return .readOnlyVolume }
            if attributes?.isLocked == true { return .locked }
            return denies(right) ? .acl : .posix
        }
        let isDirectory = attributes?.isDirectory ?? false
        return [
            EffectiveAccessRow(title: isDirectory ? loc("properties.effective.list") : loc("properties.effective.read"), isGranted: access.canRead,
                               limit: access.canRead ? nil : (denies(.readData) ? .acl : .posix)),
            EffectiveAccessRow(title: isDirectory ? loc("properties.effective.addItems") : loc("properties.effective.write"), isGranted: access.canWrite,
                               limit: access.canWrite ? nil : writeLimit(.writeData)),
            EffectiveAccessRow(title: isDirectory ? loc("properties.effective.traverse") : loc("properties.effective.execute"), isGranted: access.canExecute,
                               limit: access.canExecute ? nil : (denies(.execute) ? .acl : .posix)),
            EffectiveAccessRow(title: loc("properties.effective.delete"), isGranted: access.canDelete,
                               limit: access.canDelete ? nil : writeLimit(.delete)),
        ]
    }
}

/// "Advanced Security Settings for %@" (PANE-123, PANE-124, DEV-159): the owner with
/// [Change…], the permission entries (Type, Principal, Access, Inherited from, Applies to) with
/// the POSIX mode as pseudo entries, [Add…] [Remove] [Edit…], Disable / Enable inheritance,
/// "Replace all child object permission entries…", and Effective Access. OK writes the entries
/// with a ``PermissionsJob`` (recursively with the replace option).
final class AdvancedSecuritySheet: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    let context: PropertiesContext
    let url: URL
    let window: DialogWindow
    let entriesTable = NSTableView()
    let addButton: NSButton
    let removeButton: NSButton
    let editButton: NSButton
    let inheritanceButton: NSButton
    let replaceChildrenBox: NSButton
    let ownerValue = NSTextField(labelWithString: "")
    let changeOwnerButton: NSButton
    let replaceOwnerBox: NSButton
    let accountPopUp = NSPopUpButton(frame: .zero, pullsDown: false)
    let viewAccessButton: NSButton
    let effectiveGrid = NSGridView(numberOfColumns: 3, rows: 0)
    let okButton: DialogButton
    let cancelButton: DialogButton

    /// The entries being edited (explicit and inherited).
    private(set) var entries: [ACLEntrySpec]
    private(set) var inheritedFrom: [ACLEntrySpec: URL] = [:]
    private(set) var inheritanceChange: Bool?
    private(set) var effectiveRows: [EffectiveAccessRow] = []
    private let state: SecurityEditState
    private let accounts: PropertiesAccounts?
    private var session: DialogSession<Bool>?
    private var hasEdits = false

    /// The POSIX pseudo entries plus the ACL entries.
    struct DisplayRow: Hashable {
        var type: String
        var principal: String
        var access: String
        var inheritedFrom: String
        var appliesTo: String
        var entry: ACLEntrySpec?
    }

    init(context: PropertiesContext, url: URL, state: SecurityEditState, infos: [ACLEntryInfo], accounts: PropertiesAccounts?) {
        self.context = context
        self.url = url
        self.state = state
        self.accounts = accounts
        entries = state.entries
        inheritedFrom = Dictionary(infos.compactMap { info in info.inheritedFrom.map { (info.entry, $0) } }, uniquingKeysWith: { first, _ in first })
        addButton = makeButton(loc("properties.advancedSecurity.add"), identifier: "properties.advancedSecurity.add", target: nil, action: nil)
        removeButton = makeButton(loc("properties.advancedSecurity.remove"), identifier: "properties.advancedSecurity.remove", target: nil, action: nil)
        editButton = makeButton(loc("properties.advancedSecurity.edit"), identifier: "properties.advancedSecurity.edit", target: nil, action: nil)
        inheritanceButton = makeButton(loc("properties.advancedSecurity.disableInheritance"), identifier: "properties.advancedSecurity.inheritance",
                                       target: nil, action: nil)
        replaceChildrenBox = makeCheckbox(loc("properties.advancedSecurity.replaceChildren"), identifier: "properties.advancedSecurity.replaceChildren",
                                          target: nil, action: nil)
        changeOwnerButton = makeButton(loc("properties.advancedSecurity.changeOwner"), identifier: "properties.advancedSecurity.changeOwner",
                                       target: nil, action: nil, help: loc("properties.advancedSecurity.adminHelp"))
        changeOwnerButton.image = SymbolCatalog.image("lock.fill", accessibilityDescription: nil)
        changeOwnerButton.imagePosition = .imageLeading
        replaceOwnerBox = makeCheckbox(PermissionsJob.replaceOwnerOnSubitemsTitle, identifier: "properties.advancedSecurity.replaceOwner", target: nil, action: nil)
        viewAccessButton = makeButton(loc("properties.effective.view"), identifier: "properties.effective.view", target: nil, action: nil)
        okButton = DialogButton(spec: DialogButtonSpec(id: "ok", title: loc("dialog.ok"), role: .default), target: nil, action: nil)
        cancelButton = DialogButton(spec: DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel), target: nil, action: nil)
        let name = FileNameCodec.displayName(of: url)
        let title = loc("properties.advancedSecurity.title \(name)")
        let heading = FormGridView.heading(title)
        let pathValue = FormGridView.value(url.path(percentEncoded: false), width: 520)
        let ownerLabel = FormGridView.label(loc("properties.advancedSecurity.ownerLabel"))
        ownerValue.setAccessibilityTitleUIElement(ownerLabel)
        let ownerRow = FormGridView.row([ownerLabel, ownerValue, changeOwnerButton], spacing: DialogMetrics.spacing)
        ownerRow.alignment = .firstBaseline
        let columns: [(String, String, CGFloat)] = [
            ("type", loc("properties.advancedSecurity.column.type"), 60), ("principal", loc("properties.advancedSecurity.column.principal"), 130),
            ("access", loc("properties.advancedSecurity.column.access"), 110), ("inherited", loc("properties.advancedSecurity.column.inheritedFrom"), 110),
            ("appliesTo", loc("properties.advancedSecurity.column.appliesTo"), 160),
        ]
        for (id, columnTitle, width) in columns {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
            column.title = columnTitle
            column.width = width
            entriesTable.addTableColumn(column)
        }
        entriesTable.rowHeight = 20
        entriesTable.usesAlternatingRowBackgroundColors = true
        entriesTable.setAccessibleName(loc("properties.advancedSecurity.entries"))
        entriesTable.setAccessibilityIdentifier("properties.advancedSecurity.entries")
        let scroll = NSScrollView()
        scroll.documentView = entriesTable
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.widthAnchor.constraint(equalToConstant: 580).isActive = true
        scroll.heightAnchor.constraint(equalToConstant: 170).isActive = true
        let entryButtons = FormGridView.row([addButton, removeButton, editButton, NSView(), inheritanceButton])
        entryButtons.translatesAutoresizingMaskIntoConstraints = false
        entryButtons.widthAnchor.constraint(equalToConstant: 580).isActive = true
        let effectiveHeading = FormGridView.heading(loc("properties.effective.title"))
        let accountRow = FormGridView.row([FormGridView.label(loc("properties.effective.account")), accountPopUp, viewAccessButton])
        accountRow.alignment = .centerY
        let footnote = FormGridView.note(loc("properties.effective.footnote"), width: 560)
        effectiveGrid.rowSpacing = 4
        effectiveGrid.columnSpacing = 16
        let buttons = NSStackView()
        buttons.orientation = .horizontal
        buttons.spacing = DialogMetrics.buttonSpacing
        buttons.translatesAutoresizingMaskIntoConstraints = false
        buttons.widthAnchor.constraint(equalToConstant: 580).isActive = true
        buttons.addView(cancelButton, in: .trailing)
        buttons.addView(okButton, in: .trailing)
        let stack = NSStackView(views: [heading, pathValue, ownerRow, replaceOwnerBox, scroll, entryButtons, replaceChildrenBox,
                                        effectiveHeading, accountRow, effectiveGrid, footnote, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = DialogMetrics.spacing
        stack.setCustomSpacing(DialogMetrics.groupSpacing, after: replaceChildrenBox)
        stack.edgeInsets = NSEdgeInsets(top: DialogMetrics.margin, left: DialogMetrics.margin, bottom: DialogMetrics.margin, right: DialogMetrics.margin)
        window = DialogWindow(contentView: stack, title: title)
        window.cancelButton = cancelButton
        super.init()
        entriesTable.dataSource = self
        entriesTable.delegate = self
        entriesTable.target = self
        entriesTable.doubleAction = #selector(editPressed(_:))
        for (button, action) in [(addButton, #selector(addPressed(_:))), (removeButton, #selector(removePressed(_:))),
                                 (editButton, #selector(editPressed(_:))), (inheritanceButton, #selector(inheritancePressed(_:))),
                                 (changeOwnerButton, #selector(changeOwnerPressed(_:))), (viewAccessButton, #selector(viewAccessPressed(_:))),
                                 (okButton, #selector(okPressed(_:))), (cancelButton, #selector(cancelPressed(_:)))] {
            button.target = self
            button.action = action
        }
        replaceOwnerBox.isHidden = !state.isDirectory
        replaceChildrenBox.isHidden = !state.isDirectory
        ownerValue.stringValue = state.ownerName
        fillAccounts()
        refresh()
        window.setContentSize(stack.fittingSize)
        window.initialFirstResponder = entriesTable
    }

    private func fillAccounts() {
        accountPopUp.removeAllItems()
        let users = accounts?.users ?? []
        for account in users {
            accountPopUp.addItem(withTitle: account.fullName.map { "\($0) (\(account.name))" } ?? account.name)
            accountPopUp.lastItem?.representedObject = account.principal.id
        }
        if let current = accounts?.currentUserID, let index = users.firstIndex(where: { $0.principal.id == current }) {
            accountPopUp.selectItem(at: index)
        }
        accountPopUp.setAccessibleName(loc("properties.effective.account"))
        accountPopUp.setAccessibilityIdentifier("properties.effective.account")
    }

    /// Shows the sheet; `true` when OK submitted the changes.
    @discardableResult
    func run() async -> Bool {
        let session = DialogSession<Bool>(window: window, host: context.host, placement: context.sheetPlacement)
        self.session = session
        return await session.run(cancelResult: false)
    }

    // MARK: Rows

    var displayRows: [DisplayRow] {
        var rows: [DisplayRow] = []
        let mode = state.effectiveMode
        let none = loc("properties.advancedSecurity.none")
        for (index, name) in [loc("properties.advancedSecurity.posixOwner \(state.ownerName)"), loc("properties.advancedSecurity.posixGroup \(state.groupName)"),
                              loc("properties.advancedSecurity.posixEveryone")].enumerated() {
            let bits = (mode >> UInt16(6 - index * 3)) & 0o7
            rows.append(DisplayRow(type: loc("properties.advancedSecurity.allow"), principal: name,
                                   access: FinderPrivilege(bits: bits).localizedTitle, inheritedFrom: none,
                                   appliesTo: state.isDirectory ? ACLEntrySpec.AppliesTo.thisFolderOnly.localizedTitle : "", entry: nil))
        }
        for entry in entries {
            let inherited = entry.inheritance.contains(.inherited)
            rows.append(DisplayRow(
                type: entry.kind == .allow ? loc("properties.advancedSecurity.allow") : loc("properties.advancedSecurity.deny"),
                principal: state.name(of: entry.principal),
                access: AccessSummary(entry.rights).localizedTitle,
                inheritedFrom: inherited ? (inheritedFrom[entry]?.path(percentEncoded: false) ?? loc("properties.advancedSecurity.parentFolder")) : none,
                appliesTo: state.isDirectory ? ACLEntrySpec.AppliesTo(inheritance: entry.inheritance).localizedTitle : "",
                entry: entry
            ))
        }
        return rows
    }

    private var selectedEntry: ACLEntrySpec? {
        let rows = displayRows
        return rows.indices.contains(entriesTable.selectedRow) ? rows[entriesTable.selectedRow].entry : nil
    }

    private var hasInheritedEntries: Bool { entries.contains { $0.inheritance.contains(.inherited) } }

    private var isReloading = false

    private func refresh() {
        isReloading = true
        entriesTable.reloadData()
        isReloading = false
        refreshButtons()
    }

    private func refreshButtons() {
        let selection = selectedEntry
        removeButton.isEnabled = selection != nil && selection?.inheritance.contains(.inherited) == false
        editButton.isEnabled = selection != nil && selection?.inheritance.contains(.inherited) == false
        let disabled = inheritanceChange != nil
        inheritanceButton.title = disabled || !hasInheritedEntries && !state.entries.contains(where: { $0.inheritance.contains(.inherited) })
            ? loc("properties.advancedSecurity.enableInheritance") : loc("properties.advancedSecurity.disableInheritance")
        inheritanceButton.isEnabled = hasInheritedEntries
        refreshEffectiveGrid()
    }

    private func refreshEffectiveGrid() {
        while effectiveGrid.numberOfRows > 0 { effectiveGrid.removeRow(at: 0) }
        guard !effectiveRows.isEmpty else { return }
        effectiveGrid.addRow(with: [FormGridView.label(loc("properties.effective.columnAccess")), FormGridView.label(loc("properties.effective.columnPermission")),
                                    FormGridView.label(loc("properties.effective.columnLimitedBy"))])
        for row in effectiveRows {
            let mark = NSImageView(image: SymbolCatalog.image(row.isGranted ? "checkmark" : "xmark",
                                                              accessibilityDescription: row.isGranted ? loc("properties.effective.granted") : loc("properties.effective.denied")))
            mark.contentTintColor = row.isGranted ? .systemGreen : .systemRed
            effectiveGrid.addRow(with: [mark, NSTextField(labelWithString: row.title), NSTextField(labelWithString: row.limit?.title ?? "")])
        }
    }

    // MARK: Table

    func numberOfRows(in tableView: NSTableView) -> Int { displayRows.count }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !isReloading else { return }
        refreshButtons()
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let entry = displayRows[row]
        let text: String = switch tableColumn?.identifier.rawValue {
        case "type": entry.type
        case "principal": entry.principal
        case "access": entry.access
        case "inherited": entry.inheritedFrom
        default: entry.appliesTo
        }
        let field = NSTextField(labelWithString: text)
        field.lineBreakMode = .byTruncatingMiddle
        if entry.entry == nil { field.textColor = .secondaryLabelColor }
        return field
    }

    // MARK: Actions

    @objc private func addPressed(_ sender: Any?) {
        guard let accounts else { return }
        Task {
            guard let account = await PrincipalPickerSheet(accounts: accounts).run(host: context.host, placement: .sheet(parent: window)) else { return }
            let editor = ACLEntryEditorSheet(entry: ACLEntrySpec(kind: .allow, principal: account.principal, rights: .read,
                                                                  inheritance: state.isDirectory ? [.fileInherit, .directoryInherit] : []),
                                             principalName: account.name, isDirectory: state.isDirectory)
            guard let entry = await editor.run(host: context.host, placement: .sheet(parent: window)) else { return }
            entries.append(entry)
            hasEdits = true
            refresh()
        }
    }

    @objc private func removePressed(_ sender: Any?) {
        guard let entry = selectedEntry, let index = entries.firstIndex(of: entry) else { return }
        entries.remove(at: index)
        hasEdits = true
        refresh()
    }

    @objc private func editPressed(_ sender: Any?) {
        guard let entry = selectedEntry, !entry.inheritance.contains(.inherited), let index = entries.firstIndex(of: entry) else { return }
        Task {
            let editor = ACLEntryEditorSheet(entry: entry, principalName: state.name(of: entry.principal), isDirectory: state.isDirectory)
            guard let edited = await editor.run(host: context.host, placement: .sheet(parent: window)) else { return }
            entries[index] = edited
            hasEdits = true
            refresh()
        }
    }

    /// Disable inheritance: "What would you like to do with the current inherited permissions?"
    @objc private func inheritancePressed(_ sender: Any?) {
        Task {
            let content = AlertContent(message: loc("properties.advancedSecurity.disableQuestion"), style: .warning, buttons: [
                DialogButtonSpec(id: "convert", title: loc("properties.advancedSecurity.convert"), role: .default),
                DialogButtonSpec(id: "remove", title: loc("properties.advancedSecurity.removeInherited"), role: .normal),
                DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel),
            ])
            let answer = await AlertRunner.run(content, environment: context.environment, host: context.host, placement: .sheet(parent: window)).buttonID
            switch answer {
            case "convert": disableInheritance(convert: true)
            case "remove": disableInheritance(convert: false)
            default: break
            }
        }
    }

    /// Turns inherited entries into explicit ones (convert) or removes them.
    func disableInheritance(convert: Bool) {
        inheritanceChange = convert
        entries = entries.compactMap { entry in
            guard entry.inheritance.contains(.inherited) else { return entry }
            guard convert else { return nil }
            var explicit = entry
            explicit.inheritance.remove(.inherited)
            return explicit
        }
        hasEdits = true
        refresh()
    }

    @objc private func changeOwnerPressed(_ sender: Any?) {
        guard let accounts else { return }
        Task {
            let users = PropertiesAccounts(users: accounts.users, groups: [], currentUserID: accounts.currentUserID, currentUserGroups: accounts.currentUserGroups)
            guard let account = await PrincipalPickerSheet(accounts: users).run(host: context.host, placement: .sheet(parent: window)) else { return }
            let recursive = replaceOwnerBox.state == .on
            await context.model.app.operations.submit(.setPermissions(targets: [url], operation: .takeOwnership(uid: account.principal.id, recursive: recursive)),
                                                      origin: OperationOrigin(selectsResults: false), checksDestination: false)
            ownerValue.stringValue = account.name
        }
    }

    @objc private func viewAccessPressed(_ sender: Any?) {
        Task { await viewEffectiveAccess() }
    }

    /// Computes Effective Access for the chosen account (the current user through `access(2)`).
    func viewEffectiveAccess() async {
        let dataSource = context.dataSource
        let uid = accountPopUp.selectedItem?.representedObject as? UInt32 ?? accounts?.currentUserID ?? 0
        let principal = PermissionPrincipal(kind: .user, id: uid)
        let access: EffectiveAccess?
        if uid == accounts?.currentUserID {
            access = await dataSource.currentUserAccess(to: url)
        } else {
            let groups = await dataSource.groupMemberships(of: principal)
            access = await dataSource.effectiveAccess(to: url, for: principal, groups: groups)
        }
        guard let access else { return }
        let entry = context.model.entry
        effectiveRows = EffectiveAccessRows.rows(access: access, attributes: entry?.attributes, entries: entries, principal: principal,
                                                 isReadOnlyVolume: entry?.containingVolume?.isReadOnly ?? false)
        refreshEffectiveGrid()
    }

    /// The job changes of OK.
    var changes: [PermissionChange] {
        var result: [PermissionChange] = []
        if let convert = inheritanceChange { result.append(.disableInheritance(convertToExplicit: convert)) }
        if hasEdits { result.append(.accessControlList(entries)) }
        return result
    }

    @objc private func okPressed(_ sender: Any?) {
        let changes = changes
        let recursive = replaceChildrenBox.state == .on
        let url = url
        let model = context.model
        let center = model.app.operations
        session?.finish(!changes.isEmpty || recursive)
        guard !changes.isEmpty || recursive else { return }
        Task {
            let operation: PermissionsJob.Operation = changes.isEmpty ? .applyToEnclosedItems : .change(changes, recursive: recursive)
            if let id = await center.submit(.setPermissions(targets: [url], operation: operation), origin: OperationOrigin(selectsResults: false),
                                            checksDestination: false) {
                _ = await center.completion(of: id)
                await model.load()
            }
        }
    }

    @objc private func cancelPressed(_ sender: Any?) {
        session?.finish(false)
    }
}

/// The entry editor of Advanced Security (PANE-123): Type (Allow/Deny), Applies to (seven
/// Windows choices), the 14 advanced rights with their Windows titles and "Only apply these
/// permissions to objects and/or containers within this container".
final class ACLEntryEditorSheet: NSObject {
    let window: DialogWindow
    let typePopUp = NSPopUpButton(frame: .zero, pullsDown: false)
    let appliesToPopUp = NSPopUpButton(frame: .zero, pullsDown: false)
    let onlyWithinBox: NSButton
    private(set) var rightBoxes: [(ACLEntrySpec.Rights.Advanced, NSButton)] = []
    let okButton: DialogButton
    let cancelButton: DialogButton
    private var entry: ACLEntrySpec
    private let isDirectory: Bool
    private var session: DialogSession<ACLEntrySpec?>?

    init(entry: ACLEntrySpec, principalName: String, isDirectory: Bool) {
        self.entry = entry
        self.isDirectory = isDirectory
        onlyWithinBox = makeCheckbox(loc("properties.advancedSecurity.onlyWithin"), identifier: "properties.advancedSecurity.onlyWithin", target: nil, action: nil)
        okButton = DialogButton(spec: DialogButtonSpec(id: "ok", title: loc("dialog.ok"), role: .default), target: nil, action: nil)
        cancelButton = DialogButton(spec: DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel), target: nil, action: nil)
        let title = loc("properties.advancedSecurity.entryTitle \(principalName)")
        let form = FormGridView(valueWidth: 260)
        typePopUp.addItems(withTitles: [loc("properties.advancedSecurity.allow"), loc("properties.advancedSecurity.deny")])
        typePopUp.selectItem(at: entry.kind == .allow ? 0 : 1)
        typePopUp.setAccessibilityIdentifier("properties.advancedSecurity.entryType")
        form.addRow("principal", label: loc("properties.advancedSecurity.column.principal"), value: NSTextField(labelWithString: principalName))
        form.addRow("type", label: loc("properties.advancedSecurity.column.type"), value: typePopUp)
        let choices = ACLEntrySpec.AppliesTo.allCases
        appliesToPopUp.addItems(withTitles: choices.map(\.localizedTitle))
        appliesToPopUp.selectItem(at: choices.firstIndex(of: ACLEntrySpec.AppliesTo(inheritance: entry.inheritance)) ?? 0)
        appliesToPopUp.setAccessibilityIdentifier("properties.advancedSecurity.appliesTo")
        if isDirectory { form.addRow("appliesTo", label: loc("properties.advancedSecurity.column.appliesTo"), value: appliesToPopUp) }
        let rights = NSGridView(numberOfColumns: 2, rows: 0)
        rights.rowSpacing = 4
        rights.columnSpacing = 16
        var pending: [NSButton] = []
        let advanced = ACLEntrySpec.Rights.Advanced.allCases
        for right in advanced {
            let box = NSButton(checkboxWithTitle: right.localizedTitle, target: nil, action: nil)
            box.state = right.isChecked(in: entry.rights) ? .on : .off
            box.setAccessibilityIdentifier("properties.advancedSecurity.right.\(right.rawValue)")
            rightBoxes.append((right, box))
            pending.append(box)
            if pending.count == 2 {
                rights.addRow(with: pending)
                pending = []
            }
        }
        if !pending.isEmpty { rights.addRow(with: pending + [NSGridCell.emptyContentView]) }
        onlyWithinBox.state = entry.inheritance.contains(.limitInherit) ? .on : .off
        onlyWithinBox.isHidden = !isDirectory
        let buttons = NSStackView()
        buttons.orientation = .horizontal
        buttons.spacing = DialogMetrics.buttonSpacing
        buttons.addView(cancelButton, in: .trailing)
        buttons.addView(okButton, in: .trailing)
        let stack = NSStackView(views: [FormGridView.heading(title), form, rights, onlyWithinBox, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = DialogMetrics.spacing + 2
        stack.edgeInsets = NSEdgeInsets(top: DialogMetrics.margin, left: DialogMetrics.margin, bottom: DialogMetrics.margin, right: DialogMetrics.margin)
        buttons.translatesAutoresizingMaskIntoConstraints = false
        buttons.widthAnchor.constraint(equalTo: rights.widthAnchor).isActive = true
        window = DialogWindow(contentView: stack, title: title)
        window.cancelButton = cancelButton
        super.init()
        for (_, box) in rightBoxes {
            box.target = self
            box.action = #selector(rightToggled(_:))
        }
        okButton.target = self
        okButton.action = #selector(okPressed(_:))
        cancelButton.target = self
        cancelButton.action = #selector(cancelPressed(_:))
        window.setContentSize(stack.fittingSize)
    }

    func run(host: any DialogPresentationHost, placement: DialogPlacement) async -> ACLEntrySpec? {
        let session = DialogSession<ACLEntrySpec?>(window: window, host: host, placement: placement)
        self.session = session
        return await session.run(cancelResult: nil)
    }

    /// Full control checks every right; unchecking one unchecks Full control.
    @objc private func rightToggled(_ sender: NSButton) {
        guard let (right, _) = rightBoxes.first(where: { $0.1 === sender }) else { return }
        if right == .fullControl {
            for (_, box) in rightBoxes { box.state = sender.state }
        } else if sender.state == .off {
            rightBoxes.first { $0.0 == .fullControl }?.1.state = .off
        }
    }

    /// The edited entry.
    var editedEntry: ACLEntrySpec {
        var result = entry
        result.kind = typePopUp.indexOfSelectedItem == 1 ? .deny : .allow
        result.rights = rightBoxes.filter { $0.1.state == .on }.reduce(ACLEntrySpec.Rights()) { $0.union($1.0.rights) }
        if isDirectory {
            var inheritance = ACLEntrySpec.AppliesTo.allCases[max(0, appliesToPopUp.indexOfSelectedItem)].inheritance
            if onlyWithinBox.state == .on { inheritance.insert(.limitInherit) }
            result.inheritance = inheritance
        }
        return result
    }

    @objc private func okPressed(_ sender: Any?) {
        session?.finish(editedEntry)
    }

    @objc private func cancelPressed(_ sender: Any?) {
        session?.finish(nil)
    }
}
