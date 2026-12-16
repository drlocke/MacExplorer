import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerSystem
import Foundation

/// Properties ▸ Previous Versions (PANE-130, DEV-152 … DEV-156): "Previous versions come from
/// Time Machine backups and app versions.", the versions (Name, Date modified, Source) grouped
/// under the date buckets (Today, Yesterday, Earlier this week …), [Open ▾] (Open, Open in Time
/// Machine), [Restore ▾] (Restore, Restore To…), the empty state and [Time Machine Settings…].
/// Restore asks first, replaces the item and moves the replaced version to the Trash (Edit ▸
/// Undo puts it back); Restore To… asks Replace / Keep Both when the folder already has an item
/// of that name (OPS-059); Open opens a read-only copy.
final class PreviousVersionsTab: NSObject, PropertiesTabContent, NSTableViewDataSource, NSTableViewDelegate {
    let tabID = PropertiesTabID.previousVersions
    var title: String { loc("properties.tab.previousVersions") }
    let contentView: NSView
    var preferredFirstResponder: NSView? { tableView }
    let context: PropertiesContext
    var model: PropertiesModel { context.model }

    let tableView = NSTableView()
    let emptyLabel = NSTextField(labelWithString: "")
    let notesLabel = FormGridView.note("", width: 400)
    let openButton = NSPopUpButton(frame: .zero, pullsDown: true)
    let restoreButton = NSPopUpButton(frame: .zero, pullsDown: true)
    let timeMachineButton: NSButton
    /// [Open in Time Machine] next to the note of a volume whose local snapshots only Time
    /// Machine shows (DEV-155, D-55), with the accent emphasis.
    let snapshotsButton: NSButton
    let spinner = NSProgressIndicator()
    private(set) var list: FileVersionList?
    /// The table rows: date bucket headings and versions.
    private(set) var rows: [Row] = []
    /// "Now" for the date buckets (tests pin it).
    var now: () -> Date = Date.init
    private var loadTask: Task<Void, Never>?

    /// One table row.
    enum Row: Hashable {
        /// A date bucket heading ("Today").
        case heading(String)
        /// A version.
        case version(FileVersion)

        var version: FileVersion? {
            if case .version(let version) = self { return version }
            return nil
        }
    }

    /// The Time Machine app.
    static let timeMachineAppURL = URL(filePath: "/System/Applications/Time Machine.app", directoryHint: .isDirectory)

    init(context: PropertiesContext) {
        self.context = context
        timeMachineButton = makeButton(loc("properties.advanced.timeMachineSettings"), identifier: "properties.versions.timeMachineSettings",
                                       target: nil, action: nil)
        snapshotsButton = makeButton(loc("properties.versions.openInTimeMachine"), identifier: "properties.versions.openSnapshots", target: nil,
                                     action: nil)
        snapshotsButton.bezelColor = .controlAccentColor
        snapshotsButton.isHidden = true
        let intro = FormGridView.note(loc("properties.versions.intro"), width: 400)
        let listLabel = NSTextField(labelWithString: context.model.entry?.isFolderLike == true ? loc("properties.versions.folderVersions")
                                                                                                 : loc("properties.versions.fileVersions"))
        let columns: [(String, String, CGFloat)] = [
            ("name", loc("properties.versions.column.name"), 150), ("date", loc("properties.versions.column.date"), 130),
            ("source", loc("properties.versions.column.source"), 120),
        ]
        for (id, title, width) in columns {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
            column.title = title
            column.width = width
            tableView.addTableColumn(column)
        }
        tableView.rowHeight = 20
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.setAccessibleName(loc("properties.versions.tableLabel"))
        tableView.setAccessibilityIdentifier("properties.versions.table")
        let scroll = NSScrollView()
        scroll.documentView = tableView
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.widthAnchor.constraint(equalToConstant: 400).isActive = true
        scroll.heightAnchor.constraint(equalToConstant: 220).isActive = true
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.alignment = .center
        emptyLabel.setAccessibilityIdentifier("properties.versions.empty")
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        spinner.setAccessibleName(loc("properties.versions.loading"))
        let buttons = FormGridView.row([openButton, restoreButton, spinner])
        buttons.alignment = .centerY
        let stack = NSStackView(views: [intro, listLabel, scroll, emptyLabel, buttons, notesLabel, snapshotsButton, timeMachineButton])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = DialogMetrics.spacing
        contentView = stack
        super.init()
        configureMenus()
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.doubleAction = #selector(openVersion(_:))
        timeMachineButton.target = self
        timeMachineButton.action = #selector(openTimeMachineSettings(_:))
        snapshotsButton.target = self
        snapshotsButton.action = #selector(openInTimeMachine(_:))
        load()
    }

    isolated deinit {
        loadTask?.cancel()
    }

    private func configureMenus() {
        func menu(_ title: String, _ items: [(String, Selector, String)]) -> NSMenu {
            let menu = NSMenu()
            menu.addItem(NSMenuItem(title: title, action: nil, keyEquivalent: ""))
            for (itemTitle, action, identifier) in items {
                let item = NSMenuItem(title: itemTitle, action: action, keyEquivalent: "")
                item.target = self
                item.identifier = NSUserInterfaceItemIdentifier(identifier)
                menu.addItem(item)
            }
            return menu
        }
        openButton.menu = menu(loc("properties.versions.open"), [(loc("properties.versions.open"), #selector(openVersion(_:)), "open"),
                                                               (loc("properties.versions.openInTimeMachine"), #selector(openInTimeMachine(_:)), "timeMachine")])
        restoreButton.menu = menu(loc("properties.versions.restore"), [(loc("properties.versions.restore"), #selector(restoreVersion(_:)), "restore"),
                                                                     (loc("properties.versions.restoreTo"), #selector(restoreVersionTo(_:)), "restoreTo")])
        openButton.setAccessibleName(loc("properties.versions.open"))
        openButton.setAccessibilityIdentifier("properties.versions.openMenu")
        restoreButton.setAccessibleName(loc("properties.versions.restore"))
        restoreButton.setAccessibilityIdentifier("properties.versions.restoreMenu")
    }

    private func load() {
        loadTask?.cancel()
        guard let url = model.entry?.url, model.entry?.exists == true else { return }
        let dataSource = context.dataSource
        spinner.startAnimation(nil)
        loadTask = Task { [weak self] in
            let list = await dataSource.versions(of: url)
            guard !Task.isCancelled, let self else { return }
            self.spinner.stopAnimation(nil)
            self.list = list
            self.refresh()
            self.context.contentDidLoad()
        }
    }

    /// The load in flight (tests).
    var pendingLoad: Task<Void, Never>? { loadTask }

    private var isReloading = false

    private func refresh() {
        isReloading = true
        rows = list.map { list in
            list.groupedByDate(now: now()).flatMap { group in [Row.heading(group.bucket.label)] + group.versions.map(Row.version) }
        } ?? []
        tableView.reloadData()
        if tableView.selectedRow < 0, let first = rows.firstIndex(where: { $0.version != nil }) {
            tableView.selectRowIndexes(IndexSet(integer: first), byExtendingSelection: false)
        }
        isReloading = false
        refreshButtons()
    }

    /// The date bucket titles in table order (tests).
    var headingTitles: [String] {
        rows.compactMap { row in
            if case .heading(let title) = row { return title }
            return nil
        }
    }

    /// Selects a version row (tests and VoiceOver).
    func select(_ version: FileVersion) {
        guard let index = rows.firstIndex(of: .version(version)) else { return }
        tableView.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
    }

    private func refreshButtons() {
        let versions = list?.versions ?? []
        emptyLabel.stringValue = list?.emptyMessage ?? ""
        emptyLabel.isHidden = !versions.isEmpty
        notesLabel.stringValue = list?.notes.joined(separator: "\n") ?? ""
        notesLabel.isHidden = notesLabel.stringValue.isEmpty
        snapshotsButton.isHidden = list?.localSnapshotsInTimeMachine != true
        let hasSelection = selectedVersion != nil
        openButton.isEnabled = hasSelection
        restoreButton.isEnabled = hasSelection && model.canApply
    }

    var selectedVersion: FileVersion? {
        guard rows.indices.contains(tableView.selectedRow) else { return nil }
        return rows[tableView.selectedRow].version
    }

    func modelDidChange(_ change: PropertiesModel.Change) {
        switch change {
        case .identity: load()
        case .applying: refreshButtons()
        default: break
        }
    }

    func commitEditing() {}

    // MARK: Table

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool { rows.indices.contains(row) && rows[row].version == nil }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { rows.indices.contains(row) && rows[row].version != nil }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !isReloading else { return }
        refreshButtons()
    }

    /// New rows take the app text size (A11Y-G081).
    func tableView(_ tableView: NSTableView, didAdd rowView: NSTableRowView, forRow row: Int) {
        context.environment.textScaling.prepare(rowView)
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard rows.indices.contains(row) else { return nil }
        guard let version = rows[row].version else {
            guard case .heading(let title) = rows[row] else { return nil }
            let heading = HeadingLabel(labelWithString: title)
            heading.font = .boldSystemFont(ofSize: NSFont.smallSystemFontSize)
            heading.textColor = .secondaryLabelColor
            return heading
        }
        let formatter = context.environment.formatter
        let text: String = switch tableColumn?.identifier.rawValue {
        case "name": version.name
        case "date": formatter.date(version.modificationDate)
        default: version.locationText
        }
        let field = NSTextField(labelWithString: text)
        field.lineBreakMode = .byTruncatingTail
        return field
    }

    // MARK: Actions

    @objc private func openVersion(_ sender: Any?) {
        guard let version = selectedVersion else { return }
        Task { await open(version) }
    }

    /// Open: a read-only copy opens with its default app (the original is unchanged).
    func open(_ version: FileVersion) async {
        do throws(ExplorerError) {
            let copy = try await context.dataSource.openReadOnlyCopy(of: version)
            if model.entry?.isFolderLike == true, let openFolder = context.openFolder {
                openFolder(copy)
            } else {
                context.openURL(copy)
            }
        } catch {
            await showError(error.message)
        }
    }

    @objc private func openInTimeMachine(_ sender: Any?) {
        context.openURL(Self.timeMachineAppURL)
    }

    @objc private func restoreVersion(_ sender: Any?) {
        guard let version = selectedVersion else { return }
        Task { await restore(version) }
    }

    /// Restore: "Are you sure you want to restore the previous version of “X”?", then replaces
    /// the item (the replaced version goes to the Trash).
    func restore(_ version: FileVersion) async {
        let name = model.entry?.displayName ?? version.name
        let content = AlertContent(message: loc("properties.versions.restoreQuestion \(name)"),
                                   informativeText: FileVersionService.restoreConfirmation(for: version, locale: context.environment.formatter.locale,
                                                                                           timeZone: context.environment.formatter.timeZone),
                                   style: .warning, buttons: [
                                       DialogButtonSpec(id: "restore", title: loc("properties.versions.restore"), role: .default),
                                       DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel),
                                   ])
        guard await model.runAlert(content).buttonID == "restore" else { return }
        do throws(ExplorerError) {
            let replaced = try await context.dataSource.restore(version)
            if let replaced { registerUndo(of: version, replaced: replaced) }
            context.environment.announce(loc("accessibility.properties.versionRestored"), .medium)
            await model.load()
            load()
        } catch {
            await showError(error.message)
        }
    }

    /// Edit ▸ Undo Restore: the replaced version comes back from the Trash; Redo restores the
    /// version again.
    private func registerUndo(of version: FileVersion, replaced: URL) {
        let app = model.app
        let dataSource = context.dataSource
        let item = version.itemURL
        app.undo.register(Self.undoStep(version: version, replaced: replaced, item: item, dataSource: dataSource))
    }

    /// The undo step of a restore (and, as its inverse, the redo).
    static func undoStep(version: FileVersion, replaced: URL, item: URL, dataSource: any PropertiesDataSource) -> ModelUndoStep {
        ModelUndoStep(actionName: loc("properties.versions.restoreAction")) {
            do throws(ExplorerError) {
                try await dataSource.undoRestore(of: item, replacedVersion: replaced)
            } catch {
                Log.ui.error("Undoing a version restore failed: \(String(describing: error.kind), privacy: .public)")
                return nil
            }
            return ModelUndoStep(actionName: loc("properties.versions.restoreAction")) {
                do throws(ExplorerError) {
                    guard let again = try await dataSource.restore(version) else { return nil }
                    return undoStep(version: version, replaced: again, item: item, dataSource: dataSource)
                } catch {
                    Log.ui.error("Redoing a version restore failed: \(String(describing: error.kind), privacy: .public)")
                    return nil
                }
            }
        }
    }

    @objc private func restoreVersionTo(_ sender: Any?) {
        guard let version = selectedVersion else { return }
        Task { await restoreTo(version) }
    }

    /// Restore To…: copies the version into a chosen folder; an item of the same name there asks
    /// Replace / Keep Both / Cancel (OPS-059).
    func restoreTo(_ version: FileVersion) async {
        let request = FolderPickerRequest(purpose: .chooseFolder, itemCount: 1, initialFolder: model.entry?.url.deletingLastPathComponent())
        guard let folder = await context.folderPicker.chooseFolder(request, placement: context.sheetPlacement) else { return }
        await restore(version, into: folder)
    }

    /// Copies a version into `folder`, resolving a name conflict with the user.
    func restore(_ version: FileVersion, into folder: URL) async {
        do throws(ExplorerError) {
            _ = try await context.dataSource.restore(version, to: folder, name: nil, replacing: false)
            context.environment.announce(loc("accessibility.properties.versionRestored"), .medium)
        } catch {
            guard error.kind == .alreadyExists else {
                await showError(error.message)
                return
            }
            await resolveConflict(of: version, in: folder)
        }
    }

    private func resolveConflict(of version: FileVersion, in folder: URL) async {
        let content = AlertContent(message: loc("properties.versions.conflict \(version.name)"), informativeText: loc("properties.versions.conflictDetail"),
                                   style: .warning, buttons: [
                                       DialogButtonSpec(id: "replace", title: loc("properties.versions.replace"), role: .default),
                                       DialogButtonSpec(id: "keepBoth", title: loc("ops.conflict.keepBoth"), role: .normal),
                                       DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel),
                                   ])
        let answer = await model.runAlert(content).buttonID
        do throws(ExplorerError) {
            switch answer {
            case "replace":
                _ = try await context.dataSource.restore(version, to: folder, name: nil, replacing: true)
            case "keepBoth":
                let name = await keepBothName(for: version.name, in: folder)
                _ = try await context.dataSource.restore(version, to: folder, name: name, replacing: false)
            default:
                return
            }
            context.environment.announce(loc("accessibility.properties.versionRestored"), .medium)
        } catch {
            await showError(error.message)
        }
    }

    /// The keep-both name ("Report (2).txt") of `name` in `folder` with the copy naming setting.
    /// `name` and the candidates are display names (a "/" in them is a ":" on disk), so each
    /// probe goes through `FileNameCodec` (NAV-G001).
    func keepBothName(for name: String, in folder: URL) async -> String {
        let generator = NameGenerator(settings: model.app.settings)
        let fileSystem = model.app.services.fileSystem
        let isFolder = model.entry?.isFolderLike ?? false
        for candidate in generator.candidates(for: name, isFolder: isFolder, strategy: .numbered).prefix(1_000) {
            if (try? await fileSystem.item(at: FileNameCodec.appending(displayName: candidate, to: folder))) == nil { return candidate }
        }
        return name
    }

    @objc private func openTimeMachineSettings(_ sender: Any?) {
        if let url = AdvancedAttributesSheet.timeMachineSettingsURL { context.openURL(url) }
    }

    private func showError(_ message: String) async {
        _ = await model.runAlert(AlertContent(message: message, style: .warning, buttons: [DialogButtonSpec(id: "ok", title: loc("dialog.ok"), role: .default)],
                                              playsAlertSound: true))
    }
}
