import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerSystem
import Foundation

/// The result of Properties ▸ Opens with ▸ Change… (PANE-110).
public struct ChooseDefaultApplicationResult: Hashable, Sendable {
    /// The chosen app.
    public var application: ApplicationInfo
    /// "Only for this file" (Finder's per-file default) instead of every file of the type.
    public var onlyThisFile: Bool

    /// A result.
    public init(application: ApplicationInfo, onlyThisFile: Bool) {
        self.application = application
        self.onlyThisFile = onlyThisFile
    }
}

/// The Choose Application sheet (CMD-202, DEV-186, D-68) in two modes: *Open* with [Just Once]
/// (default, ↩) and [Always] for Open With ▸ Choose Another App…, and *Change default* with
/// "Only for this file" and [OK] for Properties ▸ Opens with (PANE-110).
///
/// The list shows Current default, Suggested apps and, with "Show all apps", All apps; the
/// search field filters by name; [Browse…] adds any app; "Find in the App Store" searches the
/// store for the extension.
public final class ChooseApplicationSheet: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    /// The mode.
    public enum Mode: Hashable, Sendable {
        /// Open With ▸ Choose Another App… (Just Once / Always).
        case open(allowsAlways: Bool)
        /// Properties ▸ Opens with ▸ Change… (Only for this file / OK).
        case changeDefault
    }

    /// The answer of the sheet.
    public enum Answer: Hashable, Sendable {
        case cancelled
        case open(ApplicationInfo, always: Bool)
        case changeDefault(ApplicationInfo, onlyThisFile: Bool)
    }

    /// The window.
    public let window: DialogWindow
    /// The list model.
    public private(set) var model: ChooseApplicationModel
    /// The mode.
    public let mode: Mode
    /// The list.
    public let tableView = NSTableView()
    /// The search field.
    public let searchField = NSSearchField()
    /// "Show all apps".
    public let showAllBox: NSButton
    /// [Browse…].
    public let browseButton: NSButton
    /// "Find in the App Store".
    public let appStoreButton: NSButton
    /// "Only for this file" (change-default mode).
    public let onlyThisFileBox: NSButton
    /// [Just Once] / [OK].
    public let primaryButton: DialogButton
    /// [Always] (open mode).
    public let alwaysButton: DialogButton
    /// [Cancel].
    public let cancelButton: DialogButton
    /// The spinner while All apps loads.
    public let spinner = NSProgressIndicator()
    /// The title label.
    public let titleLabel: NSTextField

    private let items: [URL]
    private let dataSource: any PropertiesDataSource
    private let openPanels: any OpenPanelPresenting
    private let openURL: (URL) -> Void
    private var rows: [ChooseApplicationModel.Row] = []
    private var session: DialogSession<Answer>?
    private var loadTask: Task<Void, Never>?

    /// A sheet for `items`.
    public init(items: [URL], mode: Mode, model: ChooseApplicationModel, dataSource: any PropertiesDataSource, openPanels: any OpenPanelPresenting,
                openURL: @escaping (URL) -> Void) {
        self.items = items
        self.mode = mode
        self.model = model
        self.dataSource = dataSource
        self.openPanels = openPanels
        self.openURL = openURL
        let title = ChooseApplicationModel.title(for: items)
        titleLabel = FormGridView.heading(title)
        showAllBox = makeCheckbox(loc("chooseApp.showAll"), identifier: "chooseApp.showAll", target: nil, action: nil)
        browseButton = makeButton(loc("chooseApp.browse"), identifier: "chooseApp.browse", target: nil, action: nil)
        appStoreButton = makeButton(loc("chooseApp.appStore"), identifier: "chooseApp.appStore", target: nil, action: nil)
        appStoreButton.bezelStyle = .inline
        appStoreButton.isBordered = false
        appStoreButton.contentTintColor = .linkColor
        onlyThisFileBox = makeCheckbox(loc("chooseApp.onlyThisFile"), identifier: "chooseApp.onlyThisFile", target: nil, action: nil)
        switch mode {
        case .open:
            primaryButton = DialogButton(spec: DialogButtonSpec(id: "justOnce", title: loc("chooseApp.justOnce"), role: .default), target: nil, action: nil)
        case .changeDefault:
            primaryButton = DialogButton(spec: DialogButtonSpec(id: "ok", title: loc("dialog.ok"), role: .default), target: nil, action: nil)
        }
        alwaysButton = DialogButton(spec: DialogButtonSpec(id: "always", title: loc("chooseApp.always"), role: .normal,
                                                           help: loc("chooseApp.alwaysHelp")), target: nil, action: nil)
        cancelButton = DialogButton(spec: DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel), target: nil, action: nil)

        let width: CGFloat = 420
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("app"))
        column.width = width - 20
        tableView.addTableColumn(column)
        tableView.headerView = nil
        tableView.rowHeight = 22
        tableView.style = .inset
        tableView.allowsEmptySelection = false
        tableView.setAccessibleName(loc("chooseApp.listLabel"))
        tableView.setAccessibilityIdentifier("chooseApp.list")
        let scroll = NSScrollView()
        scroll.documentView = tableView
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.heightAnchor.constraint(equalToConstant: 260).isActive = true
        scroll.widthAnchor.constraint(equalToConstant: width).isActive = true
        let searchCell = FileNameSearchFieldCell(textCell: "")
        searchCell.placeholderString = loc("chooseApp.searchPlaceholder")
        searchField.cell = searchCell
        searchField.isBezeled = true
        searchField.bezelStyle = .roundedBezel
        searchField.placeholderString = loc("chooseApp.searchPlaceholder")
        searchField.setAccessibleName(loc("chooseApp.searchLabel"))
        searchField.setAccessibilityIdentifier("chooseApp.search")
        searchField.translatesAutoresizingMaskIntoConstraints = false
        searchField.widthAnchor.constraint(equalToConstant: width).isActive = true
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        spinner.setAccessibleName(loc("chooseApp.loading"))
        let optionsRow = FormGridView.row([showAllBox, spinner], spacing: 6)
        let linksRow = FormGridView.row([browseButton, appStoreButton])
        let buttons = NSStackView()
        buttons.orientation = .horizontal
        buttons.spacing = DialogMetrics.buttonSpacing
        buttons.translatesAutoresizingMaskIntoConstraints = false
        buttons.widthAnchor.constraint(equalToConstant: width).isActive = true
        var views: [NSView] = [titleLabel, searchField, scroll, optionsRow, linksRow]
        switch mode {
        case .open:
            buttons.addView(alwaysButton, in: .leading)
            buttons.addView(cancelButton, in: .trailing)
            buttons.addView(primaryButton, in: .trailing)
        case .changeDefault:
            views.append(onlyThisFileBox)
            buttons.addView(cancelButton, in: .trailing)
            buttons.addView(primaryButton, in: .trailing)
        }
        views.append(buttons)
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = DialogMetrics.spacing + 2
        stack.edgeInsets = NSEdgeInsets(top: DialogMetrics.margin, left: DialogMetrics.margin, bottom: DialogMetrics.margin, right: DialogMetrics.margin)
        window = DialogWindow(contentView: stack, title: title)
        window.cancelButton = cancelButton
        super.init()
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.doubleAction = #selector(doubleClicked(_:))
        searchField.delegate = self
        searchField.target = self
        searchField.action = #selector(searchChanged(_:))
        for control in [showAllBox, browseButton, appStoreButton, primaryButton, alwaysButton, cancelButton] as [NSControl] {
            control.target = self
        }
        showAllBox.action = #selector(showAllToggled(_:))
        browseButton.action = #selector(browsePressed(_:))
        appStoreButton.action = #selector(appStorePressed(_:))
        primaryButton.action = #selector(primaryPressed(_:))
        alwaysButton.action = #selector(alwaysPressed(_:))
        cancelButton.action = #selector(cancelPressed(_:))
        if case .open(let allowsAlways) = mode { alwaysButton.isEnabled = allowsAlways }
        appStoreButton.isHidden = items.first.flatMap(ApplicationService.appStoreSearchURL(for:)) == nil
        window.setContentSize(stack.fittingSize)
        window.initialFirstResponder = tableView
        reloadRows(selecting: model.currentDefault ?? model.firstApplication)
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    isolated deinit {
        loadTask?.cancel()
    }

    // MARK: Running

    /// Shows the sheet and returns the answer (``Answer/cancelled`` for ⎋ and task cancellation).
    public func run(host: any DialogPresentationHost, placement: DialogPlacement) async -> Answer {
        let session = DialogSession<Answer>(window: window, host: host, placement: placement)
        self.session = session
        return await session.run(cancelResult: .cancelled)
    }

    /// The selected app.
    public var selectedApplication: ApplicationInfo? {
        rows.indices.contains(tableView.selectedRow) ? rows[tableView.selectedRow].application : nil
    }

    /// The app rows (tests).
    public var applicationRows: [ApplicationInfo] { rows.compactMap(\.application) }

    /// The visible rows (tests).
    public var visibleRows: [ChooseApplicationModel.Row] { rows }

    /// Selects an app row.
    public func select(_ app: ApplicationInfo) {
        guard let index = rows.firstIndex(where: { $0.application?.id == app.id }) else { return }
        tableView.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        tableView.scrollRowToVisible(index)
        updateButtons()
    }

    private func reloadRows(selecting app: ApplicationInfo?) {
        rows = model.rows
        tableView.reloadData()
        if let app, rows.contains(where: { $0.application?.id == app.id }) {
            select(app)
        } else if let first = rows.firstIndex(where: { !$0.isHeader }) {
            tableView.selectRowIndexes(IndexSet(integer: first), byExtendingSelection: false)
        }
        updateButtons()
    }

    private func updateButtons() {
        let hasSelection = selectedApplication != nil
        primaryButton.isEnabled = hasSelection
        if case .open(let allowsAlways) = mode { alwaysButton.isEnabled = hasSelection && allowsAlways }
    }

    // MARK: Actions

    /// Changes the search text (the field's action and tests).
    public func setSearchText(_ text: String) {
        searchField.stringValue = text
        let selected = selectedApplication
        model.searchText = text
        reloadRows(selecting: selected)
    }

    @objc private func searchChanged(_ sender: NSSearchField) {
        setSearchText(sender.stringValue)
    }

    public func controlTextDidChange(_ obj: Notification) {
        setSearchText(searchField.stringValue)
    }

    /// Shows or hides All apps (loaded on first use).
    public func setShowsAllApplications(_ shows: Bool) async {
        showAllBox.state = shows ? .on : .off
        let selected = selectedApplication
        model.showsAllApplications = shows
        if shows, model.allApplications.isEmpty {
            spinner.startAnimation(nil)
            let apps = await dataSource.installedApplications()
            spinner.stopAnimation(nil)
            model.allApplications = apps
        }
        reloadRows(selecting: selected)
    }

    @objc private func showAllToggled(_ sender: NSButton) {
        loadTask?.cancel()
        loadTask = Task { [weak self] in await self?.setShowsAllApplications(sender.state == .on) }
    }

    @objc private func browsePressed(_ sender: Any?) {
        Task { await browse() }
    }

    /// Browse…: an open panel restricted to apps, starting in /Applications (DEV-186).
    public func browse() async {
        guard let url = await openPanels.chooseItem(for: .application, prompt: loc("chooseApp.browsePrompt"), parent: window) else { return }
        let info = await dataSource.applicationInfo(at: url)
        if !model.browsed.contains(where: { $0.id == info.id }) { model.browsed.insert(info, at: 0) }
        reloadRows(selecting: info)
    }

    @objc private func appStorePressed(_ sender: Any?) {
        guard let url = items.first.flatMap(ApplicationService.appStoreSearchURL(for:)) else { return }
        openURL(url)
    }

    @objc private func doubleClicked(_ sender: Any?) {
        guard tableView.clickedRow >= 0, selectedApplication != nil else { return }
        primaryPressed(sender)
    }

    @objc private func primaryPressed(_ sender: Any?) {
        guard let app = selectedApplication else { return }
        switch mode {
        case .open: session?.finish(.open(app, always: false))
        case .changeDefault: session?.finish(.changeDefault(app, onlyThisFile: onlyThisFileBox.state == .on))
        }
    }

    @objc private func alwaysPressed(_ sender: Any?) {
        guard let app = selectedApplication, case .open(true) = mode else { return }
        session?.finish(.open(app, always: true))
    }

    @objc private func cancelPressed(_ sender: Any?) {
        session?.finish(.cancelled)
    }

    // MARK: Table

    public func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    public func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool { rows[row].isHeader }

    public func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { !rows[row].isHeader }

    public func tableViewSelectionDidChange(_ notification: Notification) { updateButtons() }

    public func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let cell = NSTableCellView()
        let text = NSTextField(labelWithString: "")
        text.lineBreakMode = .byTruncatingTail
        text.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(text)
        cell.textField = text
        switch rows[row] {
        case .header(let section):
            text.stringValue = section.title
            text.font = .boldSystemFont(ofSize: NSFont.smallSystemFontSize)
            text.textColor = .secondaryLabelColor
            NSLayoutConstraint.activate([
                text.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
                text.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor),
                text.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            ])
            cell.setAccessibilityRole(.staticText)
        case .application(let app, _):
            let image = NSImageView(image: PropertiesIcons.applicationIcon(app.url))
            image.translatesAutoresizingMaskIntoConstraints = false
            image.hideFromAccessibility()
            cell.addSubview(image)
            cell.imageView = image
            text.stringValue = app.name
            NSLayoutConstraint.activate([
                image.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
                image.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                image.widthAnchor.constraint(equalToConstant: 16),
                image.heightAnchor.constraint(equalToConstant: 16),
                text.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: 6),
                text.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor),
                text.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            ])
            cell.setAccessibleName(app.version.map { "\(app.name), \($0)" } ?? app.name)
        }
        return cell
    }
}

/// Runs the Choose Application sheet for `DialogPresenting.chooseApplication` (CMD-202) and for
/// Properties ▸ Opens with (PANE-110).
public final class ChooseApplicationDialog {
    /// The environment.
    public let environment: DialogEnvironment
    /// The data source (Launch Services).
    public let dataSource: any PropertiesDataSource
    /// The host.
    public let host: any DialogPresentationHost
    /// Resolves anchors to browser windows (sheets), `nil` = app-modal.
    public var placement: DialogPlacementResolver?
    /// Open panels (Browse…).
    public var openPanels: any OpenPanelPresenting = SystemOpenPanels()
    /// Opens the App Store search.
    public var openURL: (URL) -> Void = { NSWorkspace.shared.open($0) }
    /// The sheet shown last (tests drive it).
    public private(set) var currentSheet: ChooseApplicationSheet?

    /// A dialog runner.
    public init(environment: DialogEnvironment, dataSource: any PropertiesDataSource, host: any DialogPresentationHost,
                placement: DialogPlacementResolver? = nil) {
        self.environment = environment
        self.dataSource = dataSource
        self.host = host
        self.placement = placement
    }

    /// `DialogPresenting.chooseApplication(_:anchor:)`; `nil` = cancelled.
    public func chooseApplication(_ request: ChooseApplicationRequest, anchor: DialogAnchor) async -> ChooseApplicationResult? {
        let placement = placement?.placement(for: DialogAnchor(windowID: anchor.windowID)) ?? .applicationModal
        return await chooseApplication(request, placement: placement)
    }

    /// Choose Another App… at an explicit placement.
    public func chooseApplication(_ request: ChooseApplicationRequest, placement: DialogPlacement) async -> ChooseApplicationResult? {
        guard !request.items.isEmpty else { return nil }
        let model = await listModel(for: request.items, list: request.list)
        let sheet = makeSheet(items: request.items, mode: .open(allowsAlways: ChooseApplicationModel.allowsAlways(for: request.items)), model: model)
        guard case .open(let app, let always) = await sheet.run(host: host, placement: placement) else { return nil }
        return ChooseApplicationResult(applicationURL: app.url, always: always)
    }

    /// Properties ▸ Opens with ▸ Change… / Other…; `nil` = cancelled.
    public func chooseDefaultApplication(for url: URL, current: ApplicationInfo?, placement: DialogPlacement) async -> ChooseDefaultApplicationResult? {
        var model = await listModel(for: [url], list: nil)
        if let current { model.currentDefault = current }
        let sheet = makeSheet(items: [url], mode: .changeDefault, model: model)
        guard case .changeDefault(let app, let onlyThisFile) = await sheet.run(host: host, placement: placement) else { return nil }
        return ChooseDefaultApplicationResult(application: app, onlyThisFile: onlyThisFile)
    }

    private func makeSheet(items: [URL], mode: ChooseApplicationSheet.Mode, model: ChooseApplicationModel) -> ChooseApplicationSheet {
        let sheet = ChooseApplicationSheet(items: items, mode: mode, model: model, dataSource: dataSource, openPanels: openPanels, openURL: openURL)
        currentSheet = sheet
        environment.announce(sheet.window.title, .medium)
        return sheet
    }

    private func listModel(for items: [URL], list: OpenWithList?) async -> ChooseApplicationModel {
        let locale = environment.formatter.locale
        if let list { return ChooseApplicationModel(list: list, locale: locale) }
        guard let first = items.first else { return ChooseApplicationModel(currentDefault: nil, suggested: [], locale: locale) }
        let current = await dataSource.defaultApplication(for: first)
        let apps = await dataSource.applications(for: first)
        return ChooseApplicationModel(currentDefault: current, suggested: apps.filter { $0.id != current?.id }, locale: locale)
    }
}
