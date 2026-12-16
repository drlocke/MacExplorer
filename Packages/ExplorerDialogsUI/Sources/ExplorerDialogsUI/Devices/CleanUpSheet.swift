import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerFileSystem
import ExplorerModel
import ExplorerSystem
import Foundation

// MARK: - Model

/// The state of the Clean Up sheet (DEV-021, PANE-145): the categories as the scan delivers
/// them, the checked ones, the list items the user unchecked and the running total.
@MainActor
public final class CleanUpModel {
    /// The scope.
    public let scope: CleanUpScope
    /// The purgeable space of the volume (informational), `nil` when unknown.
    public let purgeableBytes: Int64?
    /// The scanned categories.
    public private(set) var categories: [CleanUpCategoryID: CleanUpCategory] = [:]
    /// The checked categories.
    public private(set) var checked: Set<CleanUpCategoryID>
    /// List items the user unchecked.
    public private(set) var excluded: Set<URL> = []

    /// A model; the default categories are checked.
    public init(scope: CleanUpScope, purgeableBytes: Int64? = nil) {
        self.scope = scope
        self.purgeableBytes = purgeableBytes
        checked = Set(scope.categories.filter(\.isCheckedByDefault))
    }

    /// The categories of the sheet in order.
    public var categoryIDs: [CleanUpCategoryID] { scope.categories }

    /// Whether some categories are still being computed.
    public var isScanning: Bool { scope.categories.contains { categories[$0] == nil } }

    /// Stores a computed category.
    public func receive(_ category: CleanUpCategory) {
        categories[category.id] = category
        if category.isEmpty || category.isUnreadable { checked.remove(category.id) }
    }

    /// Whether a category can be checked (computed, readable and not empty).
    public func isAvailable(_ id: CleanUpCategoryID) -> Bool {
        guard let category = categories[id] else { return false }
        return !category.isUnreadable && !category.isEmpty
    }

    /// Checks or unchecks a category.
    public func setChecked(_ id: CleanUpCategoryID, _ on: Bool) {
        if on, isAvailable(id) { checked.insert(id) } else { checked.remove(id) }
    }

    /// Checks or unchecks one listed item.
    public func setIncluded(_ url: URL, _ on: Bool) {
        if on { excluded.remove(url) } else { excluded.insert(url) }
    }

    /// Whether a listed item is checked.
    public func isIncluded(_ url: URL) -> Bool { !excluded.contains(url) }

    /// The bytes a category frees as checked now (listed categories: the checked items).
    public func bytes(of id: CleanUpCategoryID) -> Int64 {
        guard let category = categories[id] else { return 0 }
        guard id.listsItems else { return category.size }
        return category.items.filter { isIncluded($0.url) }.reduce(0) { $0 + $1.size }
    }

    /// The running total of the checked categories.
    public var total: Int64 { checked.reduce(0) { $0 + bytes(of: $1) } }

    /// The most that could be freed (every category with every item).
    public var maximum: Int64 { categories.values.reduce(0) { $0 + $1.size } }

    /// The plan of [Clean Up].
    public func plan(safety: CleanUpSafety) -> CleanUpPlan {
        CleanUpPlan.make(categories: categoryIDs.compactMap { categories[$0] }, checked: checked, excluded: excluded, safety: safety)
    }
}

// MARK: - Texts

/// The texts of Clean Up.
@MainActor
enum CleanUpTexts {
    static func title(_ id: CleanUpCategoryID, formatter: DialogFormatter, scope: CleanUpScope) -> String {
        switch id {
        case .volumeTrash: loc("cleanUp.category.volumeTrash")
        case .appCaches: loc("cleanUp.category.appCaches")
        case .userCaches: loc("cleanUp.category.userCaches")
        case .largeFiles: loc("cleanUp.category.largeFiles \(formatter.size(scope.largeFileMinimum))")
        case .oldDownloads: loc("cleanUp.category.oldDownloads")
        }
    }

    static func help(_ id: CleanUpCategoryID) -> String {
        switch id {
        case .volumeTrash: loc("cleanUp.category.volumeTrash.help")
        case .appCaches: loc("cleanUp.category.appCaches.help")
        case .userCaches: loc("cleanUp.category.userCaches.help")
        case .largeFiles: loc("cleanUp.category.largeFiles.help")
        case .oldDownloads: loc("cleanUp.category.oldDownloads.help")
        }
    }
}

// MARK: - Sheet

/// The Clean Up sheet of a volume (DEV-021, PANE-145; `drive.cleanUp` and [Clean Up…] in
/// Properties ▸ General): a checklist with sizes and a running total — this volume's Trash,
/// MacExplorer's caches, the user's caches (unchecked, "Apps may need to rebuild these files."
/// with [Show in MacExplorer]), large files and old Downloads (each a list to review; checked
/// items move to the Trash) — the purgeable space with [Storage Settings…], and
/// [Cancel] [Clean Up]. Nothing is removed before [Clean Up]; the Trash and the user caches
/// then still ask the usual confirmations.
public final class CleanUpSheet: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    /// Announcements (set by the dialog owner).
    public var feedback: DialogFeedback = .none
    /// Opens a folder in a new tab ([Show in MacExplorer]).
    public var openFolder: ((URL) -> Void)?
    /// Opens System Settings ▸ General ▸ Storage.
    public var openStorageSettings: () -> Void = {}
    /// The model.
    public let model: CleanUpModel
    /// The window.
    public let window: DialogWindow
    /// The check box of each category.
    public private(set) var checkBoxes: [CleanUpCategoryID: NSButton] = [:]
    /// The size of each category.
    public private(set) var sizeLabels: [CleanUpCategoryID: NSTextField] = [:]
    /// The review lists (large files, old Downloads).
    public private(set) var lists: [CleanUpCategoryID: NSTableView] = [:]
    /// "You can free up to … on “…”." (or "Calculating…").
    public let summaryLabel: NSTextField
    /// "Total amount of disk space you gain: …".
    public let totalLabel: NSTextField
    /// The purgeable space line.
    public let purgeableLabel: NSTextField
    /// [Show in MacExplorer] of the user caches.
    public let showCachesButton: NSButton
    /// [Storage Settings…].
    public let storageSettingsButton: NSButton
    /// [Clean Up].
    public let cleanUpButton: DialogButton
    /// [Cancel].
    public let cancelButton: DialogButton
    private let formatter: DialogFormatter
    private var listContainers: [CleanUpCategoryID: NSScrollView] = [:]
    private var session: DialogSession<Bool>?
    private static let width: CGFloat = 520
    private static let indent: CGFloat = 20

    /// A sheet for `model`; sizes follow `settings` (D-02).
    public init(model: CleanUpModel, settings: AppSettings) {
        self.model = model
        formatter = DialogFormatter(settings: settings)
        let width = Self.width
        summaryLabel = FormGridView.note(loc("cleanUp.calculating \(model.scope.volumeName)"), width: width)
        summaryLabel.font = .systemFont(ofSize: NSFont.systemFontSize)
        summaryLabel.textColor = .labelColor
        summaryLabel.setAccessibilityIdentifier("cleanUp.summary")
        totalLabel = NSTextField(labelWithString: "")
        totalLabel.setAccessibilityIdentifier("cleanUp.total")
        purgeableLabel = FormGridView.note("", width: width - 180)
        purgeableLabel.setAccessibilityIdentifier("cleanUp.purgeable")
        showCachesButton = makeButton(loc("cleanUp.showCaches"), identifier: "cleanUp.showCaches", target: nil, action: nil)
        showCachesButton.controlSize = .small
        storageSettingsButton = makeButton(loc("cleanUp.storageSettings"), identifier: "cleanUp.storageSettings", target: nil, action: nil,
                                           help: loc("properties.volume.detailsHelp"))
        cleanUpButton = DialogButton(spec: DialogButtonSpec(id: "cleanUp", title: loc("cleanUp.cleanUp"), role: .default), target: nil, action: nil)
        cancelButton = DialogButton(spec: DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel), target: nil, action: nil)
        var views: [NSView] = [FormGridView.heading(loc("cleanUp.title \(model.scope.volumeName)")), summaryLabel,
                               FormGridView.heading(loc("cleanUp.filesToCleanUp"))]
        var categoryViews: [NSView] = []
        var boxes: [CleanUpCategoryID: NSButton] = [:]
        var sizes: [CleanUpCategoryID: NSTextField] = [:]
        var tables: [CleanUpCategoryID: NSTableView] = [:]
        var scrolls: [CleanUpCategoryID: NSScrollView] = [:]
        for id in model.categoryIDs {
            let title = CleanUpTexts.title(id, formatter: formatter, scope: model.scope)
            let box = makeCheckbox(title, identifier: "cleanUp.\(id.rawValue)", target: nil, action: nil, help: CleanUpTexts.help(id))
            box.state = model.checked.contains(id) ? .on : .off
            box.isEnabled = false
            let size = NSTextField(labelWithString: loc("cleanUp.calculatingSize"))
            size.alignment = .right
            size.textColor = .secondaryLabelColor
            size.hideFromAccessibility()
            size.translatesAutoresizingMaskIntoConstraints = false
            size.widthAnchor.constraint(equalToConstant: 110).isActive = true
            let spacer = NSView()
            spacer.translatesAutoresizingMaskIntoConstraints = false
            spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
            let header = FormGridView.row([box, spacer, size])
            header.translatesAutoresizingMaskIntoConstraints = false
            header.widthAnchor.constraint(equalToConstant: width).isActive = true
            var detailViews: [NSView] = [FormGridView.note(CleanUpTexts.help(id), width: width - Self.indent - (id == .userCaches ? 150 : 0))]
            if id == .userCaches { detailViews.append(showCachesButton) }
            let detail = FormGridView.row(detailViews)
            detail.edgeInsets = NSEdgeInsets(top: 0, left: Self.indent, bottom: 0, right: 0)
            var column: [NSView] = [header, detail]
            if id.listsItems {
                let (scroll, table) = Self.makeList(for: id, title: title)
                scroll.isHidden = true
                let wrapper = FormGridView.row([scroll])
                wrapper.edgeInsets = NSEdgeInsets(top: 0, left: Self.indent, bottom: 0, right: 0)
                column.append(wrapper)
                tables[id] = table
                scrolls[id] = scroll
            }
            categoryViews.append(FormGridView.column(column, spacing: 4))
            boxes[id] = box
            sizes[id] = size
        }
        views.append(FormGridView.column(categoryViews, spacing: DialogMetrics.spacing + 2))
        let purgeableRow = FormGridView.row([purgeableLabel, storageSettingsButton])
        purgeableRow.alignment = .centerY
        views.append(purgeableRow)
        views.append(totalLabel)
        views.append(SheetBuilder.buttonRow([cancelButton, cleanUpButton], width: width))
        let content = SheetBuilder.content(views)
        window = SheetBuilder.window(content: content, title: loc("cleanUp.title \(model.scope.volumeName)"), cancelButton: cancelButton,
                                     initialFirstResponder: boxes[model.categoryIDs.first ?? .volumeTrash])
        checkBoxes = boxes
        sizeLabels = sizes
        lists = tables
        listContainers = scrolls
        super.init()
        for (id, box) in boxes {
            box.target = self
            box.action = #selector(categoryToggled(_:))
            box.tag = model.categoryIDs.firstIndex(of: id) ?? 0
        }
        for table in tables.values {
            table.dataSource = self
            table.delegate = self
        }
        showCachesButton.target = self
        showCachesButton.action = #selector(showCachesPressed(_:))
        storageSettingsButton.target = self
        storageSettingsButton.action = #selector(storageSettingsPressed(_:))
        cleanUpButton.target = self
        cleanUpButton.action = #selector(cleanUpPressed(_:))
        cancelButton.target = self
        cancelButton.action = #selector(cancelPressed(_:))
        refresh()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    private static func makeList(for id: CleanUpCategoryID, title: String) -> (NSScrollView, NSTableView) {
        let table = NSTableView()
        let detailTitle = id == .oldDownloads ? loc("cleanUp.list.column.dateAdded") : loc("cleanUp.list.column.folder")
        for (identifier, columnTitle, columnWidth) in [("name", loc("cleanUp.list.column.name"), CGFloat(230)),
                                                       ("size", loc("cleanUp.list.column.size"), CGFloat(80)),
                                                       ("detail", detailTitle, width - indent - 340)] {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(identifier))
            column.title = columnTitle
            column.width = columnWidth
            table.addTableColumn(column)
        }
        table.rowHeight = 20
        table.style = .inset
        table.allowsMultipleSelection = false
        table.setAccessibleName(title)
        table.setAccessibilityIdentifier("cleanUp.\(id.rawValue).list")
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.widthAnchor.constraint(equalToConstant: width - indent).isActive = true
        scroll.heightAnchor.constraint(equalToConstant: 96).isActive = true
        return (scroll, table)
    }

    /// Shows the sheet; `true` = [Clean Up], `false` = cancelled.
    public func run(host: any DialogPresentationHost, placement: DialogPlacement) async -> Bool {
        let session = DialogSession<Bool>(window: window, host: host, placement: placement)
        self.session = session
        return await session.run(cancelResult: false)
    }

    /// Whether the sheet is still shown.
    public var isShown: Bool { !(session?.isFinished ?? false) }

    /// Adds a computed category.
    public func receive(_ category: CleanUpCategory) {
        model.receive(category)
        lists[category.id]?.reloadData()
        refresh()
        if !model.isScanning { feedback.announce(summaryText) }
    }

    private var summaryText: String {
        if model.isScanning { return loc("cleanUp.calculating \(model.scope.volumeName)") }
        if model.maximum == 0 { return loc("cleanUp.nothingToCleanUp \(model.scope.volumeName)") }
        return loc("cleanUp.summary \(formatter.size(model.maximum)) \(model.scope.volumeName)")
    }

    /// Updates the check boxes, sizes, lists and the total.
    func refresh() {
        summaryLabel.stringValue = summaryText
        for id in model.categoryIDs {
            guard let box = checkBoxes[id], let size = sizeLabels[id] else { continue }
            let title = CleanUpTexts.title(id, formatter: formatter, scope: model.scope)
            box.isEnabled = model.isAvailable(id)
            box.state = model.checked.contains(id) ? .on : .off
            let sizeText: String
            if let category = model.categories[id] {
                sizeText = category.isUnreadable ? loc("cleanUp.sizeUnknown") : formatter.size(id.listsItems ? model.bytes(of: id) : category.size)
                listContainers[id]?.isHidden = category.items.isEmpty
                lists[id]?.isEnabled = model.checked.contains(id)
            } else {
                sizeText = loc("cleanUp.calculatingSize")
            }
            size.stringValue = sizeText
            box.setAccessibleName(loc("cleanUp.labelWithValue \(title) \(sizeText)"))
        }
        showCachesButton.isEnabled = openFolder != nil
        if let purgeable = model.purgeableBytes, purgeable > 0 {
            purgeableLabel.stringValue = loc("cleanUp.purgeable \(formatter.size(purgeable))")
        } else {
            purgeableLabel.stringValue = loc("cleanUp.purgeableNone")
        }
        totalLabel.stringValue = loc("cleanUp.total \(formatter.size(model.total))")
        cleanUpButton.isEnabled = !model.checked.isEmpty && model.total > 0
        SheetBuilder.fitToContent(window)
    }

    // MARK: Lists

    public func numberOfRows(in tableView: NSTableView) -> Int {
        guard let id = category(of: tableView) else { return 0 }
        return model.categories[id]?.items.count ?? 0
    }

    private func category(of table: NSTableView) -> CleanUpCategoryID? {
        lists.first { $0.value === table }?.key
    }

    public func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let id = category(of: tableView), let items = model.categories[id]?.items, items.indices.contains(row) else { return nil }
        let item = items[row]
        let cell = NSTableCellView()
        let view: NSView
        switch tableColumn?.identifier.rawValue {
        case "name":
            let box = NSButton(checkboxWithTitle: item.name, target: self, action: #selector(itemToggled(_:)))
            box.state = model.isIncluded(item.url) ? .on : .off
            box.isEnabled = model.checked.contains(id)
            box.lineBreakMode = .byTruncatingMiddle
            box.identifier = NSUserInterfaceItemIdentifier(item.url.path(percentEncoded: false))
            box.setAccessibleName(loc("cleanUp.labelWithValue \(item.name) \(formatter.size(item.size))"))
            box.setAccessibilityIdentifier("cleanUp.item")
            view = box
        case "size":
            let label = NSTextField(labelWithString: formatter.size(item.size))
            label.alignment = .right
            view = label
        default:
            let text = id == .oldDownloads
                ? item.date.map { formatter.date($0, now: model.scope.now) } ?? ""
                : Self.displayFolder(of: item.url, home: model.scope.homeDirectory)
            let label = NSTextField(labelWithString: text)
            label.lineBreakMode = .byTruncatingMiddle
            label.textColor = .secondaryLabelColor
            view = label
        }
        view.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
            view.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -2),
            view.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        if tableColumn?.identifier.rawValue == "size" {
            view.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -2).isActive = true
        }
        return cell
    }

    /// "~/Movies/Exports" for the folder column.
    static func displayFolder(of url: URL, home: URL) -> String {
        let folder = url.deletingLastPathComponent().dialogPath
        let homePath = home.dialogPath
        if folder == homePath { return "~" }
        if folder.hasPrefix(homePath + "/") { return "~" + folder.dropFirst(homePath.count) }
        return folder
    }

    // MARK: Actions

    @objc private func categoryToggled(_ sender: NSButton) {
        guard model.categoryIDs.indices.contains(sender.tag) else { return }
        let id = model.categoryIDs[sender.tag]
        setChecked(id, sender.state == .on)
    }

    /// Checks or unchecks a category (the check box).
    public func setChecked(_ id: CleanUpCategoryID, _ on: Bool) {
        model.setChecked(id, on)
        lists[id]?.reloadData()
        refresh()
        feedback.announce(loc("cleanUp.total \(formatter.size(model.total))"), priority: .low)
    }

    @objc private func itemToggled(_ sender: NSButton) {
        guard let path = sender.identifier?.rawValue else { return }
        let url = model.categories.values.flatMap(\.items).first { $0.url.path(percentEncoded: false) == path }?.url
        guard let url else { return }
        setIncluded(url, sender.state == .on)
    }

    /// Checks or unchecks a listed item.
    public func setIncluded(_ url: URL, _ on: Bool) {
        model.setIncluded(url, on)
        refresh()
    }

    @objc private func showCachesPressed(_ sender: Any?) {
        openFolder?(model.scope.userCachesFolder)
    }

    @objc private func storageSettingsPressed(_ sender: Any?) {
        openStorageSettings()
    }

    @objc private func cleanUpPressed(_ sender: Any?) {
        guard cleanUpButton.isEnabled else {
            feedback.refuse(loc("cleanUp.nothingChecked"))
            return
        }
        session?.finish(true)
    }

    @objc private func cancelPressed(_ sender: Any?) {
        session?.finish(false)
    }
}

// MARK: - Runner

/// Runs Clean Up… (DEV-021, PANE-145) for `drive.cleanUp` and the Properties button: the scan,
/// the sheet and the checked categories as normal operations — MacExplorer's caches are removed
/// at once, the Trash is emptied and the user caches are deleted after the usual confirmations,
/// and large files and old Downloads are moved to the Trash (undoable).
public final class CleanUpDialogs {
    /// The app model.
    public let app: AppModel
    /// The environment.
    public let environment: DialogEnvironment
    /// The host.
    public let host: any DialogPresentationHost
    /// Resolves anchors to browser windows.
    public let placement: DialogPlacementResolver
    /// The file system (tests inject a fake to prove the path rule).
    public var fileSystem: any CleanUpFileSystem = LiveCleanUpFileSystem()
    /// The temporary folder of archive items (`ArchiveTemporaryStore`).
    public var archiveTemporaryRoot: URL = ArchiveTemporaryStore.defaultRoot
    /// The bytes of the thumbnail memory cache, `nil` when unknown.
    public var thumbnailBytes: () -> Int64? = { nil }
    /// Clears the thumbnail memory cache.
    public var clearThumbnails: () async -> Void = {}
    /// Now.
    public var now: () -> Date = { Date() }
    /// Large files start at this size (1 GB; tests use smaller files).
    public var largeFileMinimum: Int64 = 1 << 30
    /// The sheet shown last (tests).
    public private(set) var currentSheet: CleanUpSheet?
    /// The scan of the sheet shown now (tests wait for it).
    public private(set) var currentScan: Task<Void, Never>?
    /// What the last [Clean Up] did (tests).
    public private(set) var lastPlan: CleanUpPlan?

    /// A runner.
    public init(app: AppModel, environment: DialogEnvironment, host: any DialogPresentationHost, placement: DialogPlacementResolver) {
        self.app = app
        self.environment = environment
        self.host = host
        self.placement = placement
    }

    /// MacExplorer's cache folders: archive item copies and `~/Library/Caches/<bundle id>`
    /// (remote desktop files).
    public var appCacheFolders: [URL] {
        [archiveTemporaryRoot,
         app.homeDirectory.appending(components: "Library", "Caches", "de.macexplorer.MacExplorer", directoryHint: .isDirectory)]
    }

    /// The scope of a volume.
    public func scope(for volume: VolumeRecord) -> CleanUpScope {
        let home = app.homeDirectory
        let root = volume.mountPoint
        let rootPath = root.dialogPath
        let holdsHome = volume.isStartupVolume || (rootPath != "/" && home.dialogPath.hasPrefix(rootPath + "/"))
        var trash = app.trash.snapshot?.roots.filter { root in
            switch root.kind {
            case .home, .volume: root.volumeRoot.dialogPath == rootPath
            case .otherUser, .windowsRecycleBin: false
            }
        }.map(\.url) ?? []
        if trash.isEmpty {
            trash = volume.isStartupVolume || holdsHome && rootPath == "/"
                ? [home.appending(component: ".Trash", directoryHint: .isDirectory)]
                : [root.appending(components: ".Trashes", String(getuid()), directoryHint: .isDirectory)] // posix-name: the user ID folder of .Trashes
        }
        var scope = CleanUpScope(volumeRoot: root, volumeName: VolumeNaming.displayName(for: volume), homeDirectory: home, holdsHome: holdsHome,
                                 trashFolders: trash, appCacheFolders: appCacheFolders, now: now())
        scope.largeFileMinimum = largeFileMinimum
        return scope
    }

    /// Clean Up… on the anchor's window.
    public func cleanUp(volume: VolumeRecord, anchor: DialogAnchor) async {
        await cleanUp(volume: volume, placement: placement.placement(for: DialogAnchor(windowID: anchor.windowID)), windowID: anchor.windowID)
    }

    /// Clean Up… at an explicit placement (the Properties window); returns the plan that ran,
    /// `nil` when cancelled.
    @discardableResult
    public func cleanUp(volume: VolumeRecord, placement: DialogPlacement, windowID: UUID? = nil) async -> CleanUpPlan? {
        await cleanUp(scope: scope(for: volume), purgeableBytes: volume.capacity?.purgeable, placement: placement, windowID: windowID)
    }

    /// Clean Up… for a scope.
    @discardableResult
    public func cleanUp(scope: CleanUpScope, purgeableBytes: Int64?, placement: DialogPlacement, windowID: UUID? = nil) async -> CleanUpPlan? {
        let sheet = CleanUpSheet(model: CleanUpModel(scope: scope, purgeableBytes: purgeableBytes), settings: app.settings)
        sheet.feedback = DialogFeedback(environment: environment)
        sheet.openFolder = environment.openFolder
        sheet.openStorageSettings = { [weak environment] in environment?.systemActions.openStorageSettings() }
        sheet.refresh()
        currentSheet = sheet
        let thumbnails = thumbnailBytes() ?? 0
        let scanner = CleanUpScanner(fileSystem: fileSystem, thumbnailBytes: { thumbnails })
        let stream = scanner.scan(scope)
        let scan = Task { [weak sheet] in
            for await category in stream {
                guard let sheet, sheet.isShown else { break }
                sheet.receive(category)
            }
        }
        currentScan = scan
        environment.announce(sheet.window.title, .medium)
        let confirmed = await sheet.run(host: host, placement: placement)
        scan.cancel()
        guard confirmed else { return nil }
        let plan = sheet.model.plan(safety: CleanUpSafety(scope: scope, resolve: { [fileSystem] in fileSystem.resolvingSymbolicLinks($0) }))
        lastPlan = plan
        await perform(plan, scope: scope, scanner: scanner, cacheBytes: sheet.model.bytes(of: .appCaches),
                      origin: OperationOrigin(windowID: windowID, selectsResults: false))
        return plan
    }

    /// Runs a plan: MacExplorer's caches, then the Trash (and waits for it, so items moved to
    /// the Trash afterwards stay undoable), then the user caches and the moves to the Trash.
    func perform(_ plan: CleanUpPlan, scope: CleanUpScope, scanner: CleanUpScanner, cacheBytes: Int64, origin: OperationOrigin) async {
        for refused in plan.refusedItems {
            Log.ui.error("Clean Up refused a path outside its folders: \(refused.path(percentEncoded: false), privacy: .private)")
        }
        if plan.clearsThumbnails { await clearThumbnails() }
        if !plan.appCacheItems.isEmpty {
            let safety = CleanUpSafety(scope: scope, resolve: { [fileSystem] in fileSystem.resolvingSymbolicLinks($0) })
            let failed = await scanner.remove(plan.appCacheItems, safety: safety)
            if failed > 0 {
                app.feedback.report(loc("cleanUp.cachesNotRemoved \(failed)"), category: .operation, kind: .error, windowID: origin.windowID)
            }
        }
        if plan.clearsThumbnails || !plan.appCacheItems.isEmpty {
            let formatter = DialogFormatter(settings: app.settings)
            app.feedback.report(loc("cleanUp.cachesCleared \(formatter.size(cacheBytes))"), category: .operation, windowID: origin.windowID)
        }
        if let volume = plan.emptiedTrashVolume,
           let id = await app.operations.emptyTrash(volume: volume, itemCount: plan.trashItemCount, origin: origin) {
            _ = await app.operations.completion(of: id)
            app.trash.setNeedsRescan()
        }
        if !plan.userCacheItems.isEmpty {
            await app.operations.deletePermanently(plan.userCacheItems, origin: origin)
        }
        if !plan.trashedItems.isEmpty {
            await app.operations.moveToTrash(plan.trashedItems, origin: origin)
        }
    }
}

extension CleanUpScanner {
    /// Removes MacExplorer cache entries on the scanner's queue (each checked again against the
    /// path rule); the number of failures.
    func remove(_ urls: [URL], safety: CleanUpSafety) async -> Int {
        let fileSystem = fileSystem
        return await withCheckedContinuation { continuation in
            removalQueue.async {
                var failed = 0
                for url in urls where safety.allows(url, for: .appCaches) {
                    do throws(ExplorerError) {
                        try fileSystem.removeItem(at: url)
                    } catch {
                        failed += 1
                        Log.ui.error("Clean Up could not remove a cache item: \(String(describing: error.kind), privacy: .public)")
                    }
                }
                continuation.resume(returning: failed)
            }
        }
    }

    /// The queue of removals (blocking calls stay off the cooperative pool).
    nonisolated var removalQueue: DispatchQueue { CleanUpScanner.sharedRemovalQueue }

    nonisolated static let sharedRemovalQueue = DispatchQueue(label: "de.macexplorer.dialogs.cleanUp.remove")
}
