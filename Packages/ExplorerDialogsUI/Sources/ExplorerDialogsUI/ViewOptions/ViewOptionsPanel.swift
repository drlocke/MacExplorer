import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerOperations
import Foundation

// MARK: - Model

/// What the View Options panel shows and changes (VIEWS-G240): the view of the active tab of
/// the key browser window. Every change applies at once to that folder's view (no OK button)
/// and is recorded per folder like any other view change.
@MainActor
public final class ViewOptionsModel {
    /// The app model.
    public let app: AppModel

    /// The tab whose folder the panel shows: the active tab of the key browser window (else
    /// the first window).
    public var tab: TabModel? { (app.keyWindow ?? app.windows.first)?.activeTab }

    /// A model over `app`.
    public init(app: AppModel) {
        self.app = app
    }

    /// The panel title: the display name of the folder, "View Options" without a window.
    public var title: String {
        guard let tab else { return loc("viewOptions.title") }
        let name = tab.titleInfo.baseTitle
        return name.isEmpty ? loc("viewOptions.title") : name
    }

    /// The folder's view settings.
    public var settings: ViewSettings? { tab?.viewSettings }

    /// Whether the location has a view that can be changed (fixed pages like Home have none).
    public var hasView: Bool {
        guard let tab else { return false }
        return !tab.resolvedView.isFixedPage
    }

    /// The layout whose controls are shown (icon layouts by their band).
    public var layout: ViewLayout { settings?.checkedLayout ?? .details }

    /// Whether the icon controls apply (Small, Medium, Large and Extra large icons).
    public var showsIconControls: Bool { hasView && layout.isIconLayout }

    /// Whether the Details controls apply.
    public var showsDetailsControls: Bool { hasView && layout == .details }

    /// Home, This Mac and Network: the folder buttons do not apply there.
    public var isLimitedLocation: Bool {
        switch tab?.location {
        case .home, .thisMac, .network, .networkHost, .none: true
        default: !hasView
        }
    }

    /// Whether the active tab shows the user's home folder (Show Library Folder, VIEWS-G250).
    public var isHomeFolder: Bool {
        guard case .folder(let url) = tab?.location else { return false }
        return url.standardizedFileURL.dialogPath == app.homeDirectory.standardizedFileURL.dialogPath
    }

    /// `~/Library`.
    public var libraryFolder: URL { app.homeDirectory.appending(path: "Library", directoryHint: .isDirectory) }

    // MARK: Values

    /// The family of the current layout (text sizes are global per family).
    public var layoutFamily: AppSettings.LayoutFamily { AppSettings.LayoutFamily(layout: layout) }

    /// The text size of the current layout family, 10–16 pt.
    public var textSize: Int {
        app.settings[AppSettings.Keys.viewTextSizePerLayout][layoutFamily.rawValue] ?? layoutFamily.defaultTextSize
    }

    /// The text sizes offered.
    public static let textSizes = Array(10...16)

    /// Sets the text size of the current layout family (every folder with that layout follows).
    public func setTextSize(_ size: Int) {
        var sizes = app.settings[AppSettings.Keys.viewTextSizePerLayout]
        sizes[layoutFamily.rawValue] = min(max(size, 10), 16)
        _ = app.stores.settings.set(sizes, for: AppSettings.Keys.viewTextSizePerLayout)
    }

    /// The Sort By keys: the fixed keys, then the other sortable columns.
    public var sortKeys: [PropertyKey] {
        PropertyCatalog.sortByKeys(visibleColumns: settings?.columns.map(\.key) ?? [])
    }

    /// The Group By keys ((None) is offered separately).
    public var groupKeys: [PropertyKey] {
        PropertyCatalog.groupByKeys(visibleColumns: settings?.columns.map(\.key) ?? [])
    }

    /// The Details columns of the check list: the current columns, then the common columns.
    public var columnKeys: [PropertyKey] {
        var keys: [PropertyKey] = []
        for key in (settings?.columns.map(\.key) ?? []) + PropertyCatalog.commonHeaderColumns where !keys.contains(key) {
            if PropertyCatalog.descriptor(for: key)?.inChooseDetails ?? false { keys.append(key) }
        }
        return keys
    }

    /// The title of a property.
    public static func title(of key: PropertyKey) -> String {
        PropertyCatalog.descriptor(for: key)?.title ?? key.rawValue
    }

    /// Changes the folder's view.
    public func update(_ change: (inout ViewSettings) -> Void) {
        tab?.updateView(change)
    }

    /// Sort By a key, keeping the direction of a key that was already first.
    public func setSort(_ key: PropertyKey) {
        update { settings in
            let ascending = settings.sort.first?.key == key ? settings.sort.first?.ascending ?? true
                : (PropertyCatalog.descriptor(for: key)?.defaultSortAscending ?? true)
            settings.sort = [ExplorerCore.SortDescriptor(key: key, ascending: ascending)]
        }
    }

    /// Ascending or descending.
    public func setSortAscending(_ ascending: Bool) {
        update { settings in
            guard let first = settings.sort.first else { return }
            settings.sort[0] = ExplorerCore.SortDescriptor(key: first.key, ascending: ascending)
        }
    }

    /// Group By a key, `nil` = (None).
    public func setGroup(_ key: PropertyKey?) {
        update { settings in
            settings.groupBy = key
            if let key { settings.groupAscending = PropertyCatalog.defaultGroupAscending(for: key) }
        }
    }

    /// Shows or hides a Details column (Name always stays).
    public func setColumn(_ key: PropertyKey, visible: Bool) {
        guard key != .name else { return }
        update { settings in
            if visible {
                guard !settings.columns.contains(where: { $0.key == key }) else { return }
                settings.columns.append(ColumnSetting(key, width: PropertyCatalog.descriptor(for: key)?.defaultWidth ?? 120))
            } else {
                settings.columns.removeAll { $0.key == key }
            }
        }
    }

    /// The icon size slider (VIEW-011): the icon layout follows the band of the size.
    public func setIconSize(_ size: Double) {
        update { settings in
            settings.iconSize = min(max(size, 16), 256)
            settings.layout = ViewSettings.iconLayout(forIconSize: settings.iconSize)
        }
    }

    /// "Use relative dates" (`view.dateFormat` relative vs. short).
    public var usesRelativeDates: Bool { app.settings[AppSettings.Keys.viewDateFormat] == .relative }

    /// Sets "Use relative dates".
    public func setUsesRelativeDates(_ on: Bool) {
        _ = app.stores.settings.set(on ? .relative : .short, for: AppSettings.Keys.viewDateFormat)
    }

    /// "Show disclosure triangles" (Details tree, VIEWS-G230).
    public var showsDisclosureTriangles: Bool { app.settings[AppSettings.Keys.viewDetailsDisclosureTriangles] }

    /// Sets "Show disclosure triangles".
    public func setShowsDisclosureTriangles(_ on: Bool) {
        _ = app.stores.settings.set(on, for: AppSettings.Keys.viewDetailsDisclosureTriangles)
    }

    /// "Calculate all sizes" of the folder: its own choice, else `view.calculateFolderSizes`
    /// where the volume policy allows it (VIEWS-G252).
    public var calculatesAllSizes: Bool {
        tab?.folderSizes.calculatesFolderSizes ?? false
    }

    /// Checks or unchecks "Calculate all sizes" for this folder only (VIEWS-G252). On a network
    /// volume checking it first asks "Calculating folder sizes on a network volume can take a
    /// long time …" [Calculate] [Cancel]; Cancel leaves it unchecked. Returns whether it is on
    /// afterwards.
    @discardableResult
    public func setCalculatesAllSizes(_ on: Bool) async -> Bool {
        guard let tab else { return false }
        return await tab.folderSizes.setCalculatesAllSizes(on)
    }

    // MARK: Commands

    /// The modifier keys held now (⌥ turns "Use as Defaults for Documents Folders" into "Use
    /// as Defaults for All Folders", VIEWS-G249); the panel follows `flagsChanged`.
    public var modifiers: CommandModifiers = []

    /// The context of the panel's commands: the panel's tab, the pane surface (the panel's own
    /// controls) and the held modifier keys.
    public var commandContext: CommandContext { commandContext(modifiers: modifiers) }

    /// The context of the panel's commands with explicit modifier keys (the keys of a click).
    public func commandContext(modifiers: CommandModifiers) -> CommandContext {
        CommandContext(app: app, tab: tab, surface: .pane, modifiers: modifiers)
    }

    /// The state of a folder command (Always open in this view, Use as Defaults …).
    public func state(of command: CommandID) -> CommandState {
        state(of: command, modifiers: modifiers)
    }

    /// The state of a folder command with explicit modifier keys.
    public func state(of command: CommandID, modifiers: CommandModifiers) -> CommandState {
        guard tab != nil, !isLimitedLocation else { return CommandState(isEnabled: false) }
        return app.dispatcher.state(of: command, in: commandContext(modifiers: modifiers))
    }

    /// The title of [Use as Defaults]: the handler's "Use as Defaults for Documents Folders"
    /// ("Use as Defaults for All Folders" while ⌥ is held), "Use as Defaults" where the command
    /// names no type (VIEWS-G249).
    public var useAsDefaultsTitle: String {
        let state = state(of: .viewApplyToFolders)
        guard state.title != nil else { return loc("viewOptions.useAsDefaults") }
        return app.dispatcher.title(of: .viewApplyToFolders, state: state, context: commandContext)
    }

    /// Runs a folder command for the panel's tab.
    @discardableResult
    public func perform(_ command: CommandID) async -> CommandResult {
        await perform(command, modifiers: modifiers)
    }

    /// Runs a folder command for the panel's tab with the modifier keys of the click.
    @discardableResult
    public func perform(_ command: CommandID, modifiers: CommandModifiers) async -> CommandResult {
        guard state(of: command, modifiers: modifiers).isEnabled else { return .unavailable }
        return await app.dispatcher.perform(command, in: commandContext(modifiers: modifiers))
    }

    // MARK: Restore to Defaults (VIEWS-G249, VIEW-075)

    /// Whether [Restore to Defaults] applies: a folder with a folder type of its own (not Home,
    /// This Mac, Network, Gallery or a library), while alerts can be shown.
    public var canRestoreDefaults: Bool {
        guard let tab, !isLimitedLocation, app.dialogs != nil else { return false }
        if case .library = tab.location { return false }
        return tab.resolvedView.resolution != nil
    }

    /// [Restore to Defaults] = Reset Folders of the folder's type (VIEWS-G249, VIEW-075), like
    /// Settings ▸ View ▸ Folder views: the destructive alert "Do you want to reset all folders
    /// of this type to their default view settings?" [Reset Folders] [Cancel] with Cancel as the
    /// default (↩ and ⎋ cancel); confirming removes the type's own template default and clears
    /// the view of every folder of that type that is not set to "Always open in this view". One
    /// Edit ▸ Undo brings the previous records back.
    @discardableResult
    public func restoreDefaults() async -> CommandResult {
        guard canRestoreDefaults, let tab, let dialogs = app.dialogs else { return .unavailable }
        let request = AlertRequest(message: loc("settings.folderViews.resetQuestion"),
                                   buttons: [AlertButton(id: "cancel", title: AlertButton.cancel.title, role: .default),
                                             AlertButton(id: "reset", title: loc("settings.folderViews.reset"), role: .destructive)],
                                   style: .warning)
        guard await dialogs.showAlert(request, anchor: commandContext.dialogAnchor).buttonID == "reset" else { return .cancelled }
        let snapshot = app.stores.viewSettings.resetFolders(of: tab.resolvedView.settings.template)
        // The open tabs showing folders of the type re-resolve from the store's change.
        app.undo.registerViewRecordsChange(snapshot, actionName: loc("settings.folderViews.reset"), windowID: tab.window?.id, tabID: tab.id)
        return .performed
    }

    // MARK: Library folder (VIEWS-G250)

    /// Whether `~/Library` is hidden, `nil` when it cannot be read.
    public func isLibraryHidden() async -> Bool? {
        guard let item = try? await app.services.fileSystem.item(at: libraryFolder) else { return nil }
        return item.flags.contains(.hidden)
    }

    /// Show Library Folder: clears (or sets) the hidden flag of `~/Library` with an attribute
    /// job (undoable; Finder shows the same state).
    @discardableResult
    public func setShowsLibraryFolder(_ shows: Bool) async -> UUID? {
        let origin = OperationOrigin(windowID: tab?.window?.id, tabID: tab?.id, selectsResults: false)
        return await app.operations.submit(.setAttributes(targets: [libraryFolder], changes: [.hidden(!shows)], scope: .itemsOnly),
                                           origin: origin, checksDestination: false)
    }
}

// MARK: - Panel

/// The View Options panel (VIEWS-G240, ⌘J "Show View Options"): a floating utility panel
/// titled with the folder of the key browser window's active tab. It follows window and tab
/// changes and shows the controls of the current layout; every change applies immediately.
///
/// - All layouts: Always open in this view, Sort By (with the direction), Group By, Text size,
///   Show icon preview, Show Library Folder (home folder only) and [Use as Defaults]
///   [Restore to Defaults] [Apply to Sub-folders].
/// - Icon layouts: Icon size (16–256), Grid spacing, Label position, Show item info,
///   Background (Default · Color · Picture).
/// - Details: Icon size (small · large), Show Columns with [More…], Use relative dates,
///   Calculate all sizes, Show disclosure triangles.
///
/// Locations without folder views (Home, This Mac, Network) disable the folder buttons with a
/// tooltip. The panel opens and closes with `ui.viewOptionsPanel.open`, so it reopens at
/// launch when it was open at quit.
public final class ViewOptionsPanelController: NSObject, NSWindowDelegate {
    /// The model.
    public let model: ViewOptionsModel
    /// The panel.
    public let panel: NSPanel
    /// "No view options for this location."
    public let noOptionsLabel: NSTextField
    /// Always open in this view.
    public let alwaysOpenBox: NSButton
    /// Sort By.
    public let sortPopUp: NSPopUpButton
    /// Ascending / Descending.
    public let sortOrderPopUp: NSPopUpButton
    /// Group By.
    public let groupPopUp: NSPopUpButton
    /// Text size.
    public let textSizePopUp: NSPopUpButton
    /// Show icon preview.
    public let iconPreviewBox: NSButton
    /// Show Library Folder (home folder only).
    public let libraryBox: NSButton
    /// Icon size (icon layouts).
    public let iconSizeSlider: NSSlider
    /// Grid spacing (icon layouts).
    public let gridSpacingSlider: NSSlider
    /// Label position (icon layouts).
    public let labelPositionPopUp: NSPopUpButton
    /// Show item info (icon layouts).
    public let itemInfoBox: NSButton
    /// Background (icon layouts).
    public let backgroundPopUp: NSPopUpButton
    /// The background colour.
    public let colorWell: NSColorWell
    /// [Choose Picture…].
    public let pictureButton: NSButton
    /// Details icon size (small · large).
    public let detailsIconSizePopUp: NSPopUpButton
    /// The column check boxes, by property.
    public private(set) var columnBoxes: [PropertyKey: NSButton] = [:]
    /// [More…] (Choose Details).
    public let moreColumnsButton: NSButton
    /// Use relative dates.
    public let relativeDatesBox: NSButton
    /// Calculate all sizes.
    public let calculateSizesBox: NSButton
    /// Show disclosure triangles.
    public let disclosureTrianglesBox: NSButton
    /// [Use as Defaults].
    public let useAsDefaultsButton: NSButton
    /// [Restore to Defaults].
    public let restoreDefaultsButton: NSButton
    /// [Apply to Sub-folders].
    public let applyToSubfoldersButton: NSButton
    /// The form rows by identifier (visibility follows the layout).
    public let form: FormGridView
    /// Whether `~/Library` is hidden (read when the home folder is shown).
    public private(set) var libraryHidden: Bool?
    private let columnStack = NSStackView()
    private let presenter: any WindowPresenting
    private let openPanels: any OpenPanelPresenting
    private var tracker: ObservationTracker?
    private var settingsToken: ObserverToken?
    private var isClosingProgrammatically = false
    private var libraryTask: Task<Void, Never>?
    private var flagsMonitor: Any?
    /// The running change of "Calculate all sizes" (it may ask first on network volumes).
    public private(set) var calculateSizesTask: Task<Void, Never>?
    /// The running Restore to Defaults (it asks first).
    private var restoreDefaultsTask: Task<Void, Never>?

    /// The panel width.
    static let width: CGFloat = 300

    /// A panel over `model`, shown through `presenter`; [Choose Picture…] asks `openPanels`.
    public init(model: ViewOptionsModel, presenter: any WindowPresenting, openPanels: any OpenPanelPresenting) {
        self.model = model
        self.presenter = presenter
        self.openPanels = openPanels
        let valueWidth: CGFloat = 170
        form = FormGridView(valueWidth: valueWidth)
        noOptionsLabel = FormGridView.note(loc("viewOptions.noOptions"), width: Self.width - 40)
        alwaysOpenBox = makeCheckbox(loc("viewOptions.alwaysOpen"), identifier: "viewOptions.alwaysOpen", target: nil, action: nil)
        sortPopUp = SheetBuilder.popUp(identifier: "viewOptions.sortBy", label: loc("viewOptions.sortBy").trimmingColon, width: valueWidth)
        sortOrderPopUp = SheetBuilder.popUp(identifier: "viewOptions.sortOrder", label: loc("viewOptions.sortOrder").trimmingColon, width: valueWidth)
        groupPopUp = SheetBuilder.popUp(identifier: "viewOptions.groupBy", label: loc("viewOptions.groupBy").trimmingColon, width: valueWidth)
        textSizePopUp = SheetBuilder.popUp(identifier: "viewOptions.textSize", label: loc("viewOptions.textSize").trimmingColon, width: 80)
        iconPreviewBox = makeCheckbox(loc("viewOptions.iconPreview"), identifier: "viewOptions.iconPreview", target: nil, action: nil)
        libraryBox = makeCheckbox(loc("viewOptions.showLibrary"), identifier: "viewOptions.showLibrary", target: nil, action: nil,
                                  help: loc("viewOptions.showLibrary.help"))
        iconSizeSlider = NSSlider(value: 48, minValue: 16, maxValue: 256, target: nil, action: nil)
        gridSpacingSlider = NSSlider(value: 1, minValue: 0.5, maxValue: 2, target: nil, action: nil)
        labelPositionPopUp = SheetBuilder.popUp(identifier: "viewOptions.labelPosition", label: loc("viewOptions.labelPosition").trimmingColon,
                                                width: valueWidth)
        itemInfoBox = makeCheckbox(loc("viewOptions.itemInfo"), identifier: "viewOptions.itemInfo", target: nil, action: nil)
        backgroundPopUp = SheetBuilder.popUp(identifier: "viewOptions.background", label: loc("viewOptions.background").trimmingColon,
                                             width: valueWidth)
        colorWell = NSColorWell(style: .minimal)
        pictureButton = makeButton(loc("viewOptions.choosePicture"), identifier: "viewOptions.choosePicture", target: nil, action: nil)
        detailsIconSizePopUp = SheetBuilder.popUp(identifier: "viewOptions.detailsIconSize", label: loc("viewOptions.iconSize").trimmingColon,
                                                  width: valueWidth)
        moreColumnsButton = makeButton(loc("viewOptions.moreColumns"), identifier: "viewOptions.moreColumns", target: nil, action: nil)
        relativeDatesBox = makeCheckbox(loc("viewOptions.relativeDates"), identifier: "viewOptions.relativeDates", target: nil, action: nil)
        calculateSizesBox = makeCheckbox(loc("viewOptions.calculateSizes"), identifier: "viewOptions.calculateSizes", target: nil, action: nil)
        disclosureTrianglesBox = makeCheckbox(loc("viewOptions.disclosureTriangles"), identifier: "viewOptions.disclosureTriangles",
                                              target: nil, action: nil)
        useAsDefaultsButton = makeButton(loc("viewOptions.useAsDefaults"), identifier: "viewOptions.useAsDefaults", target: nil, action: nil)
        restoreDefaultsButton = makeButton(loc("viewOptions.restoreDefaults"), identifier: "viewOptions.restoreDefaults", target: nil, action: nil)
        applyToSubfoldersButton = makeButton(loc("viewOptions.applyToSubfolders"), identifier: "viewOptions.applyToSubfolders", target: nil,
                                             action: nil)
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 400),
                        styleMask: [.titled, .closable, .utilityWindow], backing: .buffered, defer: true)
        super.init()
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.setAccessibilityIdentifier("viewOptions.panel")
        build()
        refresh()
        tracker = ObservationTracker.track { [weak self] in self?.refresh() }
        settingsToken = model.app.observeSettings([]) { [weak self] in
            self?.followOpenSetting()
            self?.refresh()
        }
        // ⌥ retitles [Use as Defaults] while it is held, whichever window is key (VIEWS-G249).
        flagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.modifierFlagsChanged(event.modifierFlags)
            return event
        }
        followOpenSetting()
    }

    isolated deinit {
        tracker?.invalidate()
        settingsToken?.cancel()
        libraryTask?.cancel()
        calculateSizesTask?.cancel()
        restoreDefaultsTask?.cancel()
        if let flagsMonitor { NSEvent.removeMonitor(flagsMonitor) }
    }

    // MARK: Building

    private func build() {
        for size in ViewOptionsModel.textSizes { SheetBuilder.addItem(String(size), identifier: String(size), to: textSizePopUp) }
        SheetBuilder.addItem(loc("viewOptions.ascending"), identifier: "ascending", to: sortOrderPopUp)
        SheetBuilder.addItem(loc("viewOptions.descending"), identifier: "descending", to: sortOrderPopUp)
        SheetBuilder.addItem(loc("viewOptions.labelBottom"), identifier: ViewSettings.LabelPosition.bottom.rawValue, to: labelPositionPopUp)
        SheetBuilder.addItem(loc("viewOptions.labelRight"), identifier: ViewSettings.LabelPosition.right.rawValue, to: labelPositionPopUp)
        SheetBuilder.addItem(loc("viewOptions.background.default"), identifier: "default", to: backgroundPopUp)
        SheetBuilder.addItem(loc("viewOptions.background.color"), identifier: "color", to: backgroundPopUp)
        SheetBuilder.addItem(loc("viewOptions.background.picture"), identifier: "picture", to: backgroundPopUp)
        SheetBuilder.addItem(loc("viewOptions.iconSize.small"), identifier: "16", to: detailsIconSizePopUp)
        SheetBuilder.addItem(loc("viewOptions.iconSize.large"), identifier: "32", to: detailsIconSizePopUp)
        for (slider, label, identifier) in [(iconSizeSlider, loc("viewOptions.iconSize"), "viewOptions.iconSize"),
                                            (gridSpacingSlider, loc("viewOptions.gridSpacing"), "viewOptions.gridSpacing")] {
            slider.isContinuous = false
            slider.setAccessibleName(label.trimmingColon)
            slider.setAccessibilityIdentifier(identifier)
            slider.translatesAutoresizingMaskIntoConstraints = false
            slider.widthAnchor.constraint(equalToConstant: 170).isActive = true
            // The track is drawn centred; the hit region is at least 20 pt high (A11Y-G066).
            slider.heightAnchor.constraint(greaterThanOrEqualToConstant: Metrics.minimumHitTarget).isActive = true
        }
        colorWell.setAccessibleName(loc("viewOptions.background.color"))
        colorWell.setAccessibilityIdentifier("viewOptions.color")
        columnStack.orientation = .vertical
        columnStack.alignment = .leading
        columnStack.spacing = 2
        form.addFullWidthRow("noOptions", view: noOptionsLabel)
        form.addValueOnlyRow("alwaysOpen", value: alwaysOpenBox)
        form.addRow("sortBy", label: loc("viewOptions.sortBy"), value: sortPopUp)
        form.addRow("sortOrder", label: loc("viewOptions.sortOrder"), value: sortOrderPopUp)
        form.addRow("groupBy", label: loc("viewOptions.groupBy"), value: groupPopUp)
        form.addRow("textSize", label: loc("viewOptions.textSize"), value: textSizePopUp)
        form.addRow("iconSize", label: loc("viewOptions.iconSize"), value: iconSizeSlider)
        form.addRow("gridSpacing", label: loc("viewOptions.gridSpacing"), value: gridSpacingSlider)
        form.addRow("labelPosition", label: loc("viewOptions.labelPosition"), value: labelPositionPopUp)
        form.addValueOnlyRow("itemInfo", value: itemInfoBox)
        form.addValueOnlyRow("iconPreview", value: iconPreviewBox)
        form.addRow("background", label: loc("viewOptions.background"), value: FormGridView.row([backgroundPopUp, colorWell]))
        form.addValueOnlyRow("picture", value: pictureButton)
        form.addRow("detailsIconSize", label: loc("viewOptions.iconSize"), value: detailsIconSizePopUp)
        form.addRow("columns", label: loc("viewOptions.showColumns"), value: FormGridView.column([columnStack, moreColumnsButton]))
        form.addValueOnlyRow("relativeDates", value: relativeDatesBox)
        form.addValueOnlyRow("calculateSizes", value: calculateSizesBox)
        form.addValueOnlyRow("disclosureTriangles", value: disclosureTrianglesBox)
        form.addValueOnlyRow("library", value: libraryBox)
        form.addSeparator("separator.buttons")
        let buttons = FormGridView.column([useAsDefaultsButton, restoreDefaultsButton, applyToSubfoldersButton], spacing: 6)
        form.addValueOnlyRow("buttons", value: buttons)
        for label in form.rows.values.compactMap(\.labelField) { label.hideFromAccessibility() }
        let stack = NSStackView(views: [form])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.edgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        panel.contentView = stack

        let controls: [(NSControl, Selector)] = [
            (alwaysOpenBox, #selector(alwaysOpenChanged(_:))), (sortPopUp, #selector(sortChanged(_:))),
            (sortOrderPopUp, #selector(sortOrderChanged(_:))), (groupPopUp, #selector(groupChanged(_:))),
            (textSizePopUp, #selector(textSizeChanged(_:))), (iconPreviewBox, #selector(iconPreviewChanged(_:))),
            (libraryBox, #selector(libraryChanged(_:))), (iconSizeSlider, #selector(iconSizeChanged(_:))),
            (gridSpacingSlider, #selector(gridSpacingChanged(_:))), (labelPositionPopUp, #selector(labelPositionChanged(_:))),
            (itemInfoBox, #selector(itemInfoChanged(_:))), (backgroundPopUp, #selector(backgroundChanged(_:))),
            (colorWell, #selector(colorChanged(_:))), (pictureButton, #selector(choosePicture(_:))),
            (detailsIconSizePopUp, #selector(detailsIconSizeChanged(_:))), (moreColumnsButton, #selector(moreColumns(_:))),
            (relativeDatesBox, #selector(relativeDatesChanged(_:))), (calculateSizesBox, #selector(calculateSizesChanged(_:))),
            (disclosureTrianglesBox, #selector(disclosureTrianglesChanged(_:))),
            (useAsDefaultsButton, #selector(useAsDefaults(_:))), (restoreDefaultsButton, #selector(restoreDefaults(_:))),
            (applyToSubfoldersButton, #selector(applyToSubfolders(_:))),
        ]
        for (control, action) in controls {
            control.target = self
            control.action = action
        }
    }

    // MARK: Showing

    /// Whether the panel is shown.
    public var isShown: Bool { presenter.isVisible(panel) }

    /// Shows or hides the panel as `ui.viewOptionsPanel.open` says.
    private func followOpenSetting() {
        let open = model.app.settings[AppSettings.Keys.uiViewOptionsPanelOpen]
        if open, !isShown {
            refresh()
            presenter.orderFront(panel, makeKey: false)
        } else if !open, isShown {
            isClosingProgrammatically = true
            presenter.orderOut(panel)
            isClosingProgrammatically = false
        }
    }

    public func windowWillClose(_ notification: Notification) {
        guard !isClosingProgrammatically else { return }
        _ = model.app.stores.settings.set(false, for: AppSettings.Keys.uiViewOptionsPanelOpen)
    }

    // MARK: Refresh

    /// Shows the values of the current tab and the controls of its layout.
    public func refresh() {
        let model = model
        panel.title = model.title
        panel.setAccessibilityTitle(loc("viewOptions.accessibilityTitle \(model.title)"))
        let hasView = model.hasView
        let icons = model.showsIconControls
        let details = model.showsDetailsControls
        form.setHidden(hasView, row: "noOptions")
        for row in ["alwaysOpen", "sortBy", "sortOrder", "groupBy", "textSize", "iconPreview"] { form.setHidden(!hasView, row: row) }
        for row in ["iconSize", "gridSpacing", "labelPosition", "itemInfo", "background"] { form.setHidden(!icons, row: row) }
        for row in ["detailsIconSize", "columns", "relativeDates", "calculateSizes", "disclosureTriangles"] { form.setHidden(!details, row: row) }
        form.setHidden(!model.isHomeFolder, row: "library")
        if let settings = model.settings, hasView { show(settings, icons: icons, details: details) }
        let alwaysOpen = model.state(of: .viewAlwaysOpenInThisView)
        alwaysOpenBox.isEnabled = alwaysOpen.isEnabled
        alwaysOpenBox.state = alwaysOpen.checkState == .on || model.settings?.pinned == true ? .on : .off
        updateUseAsDefaultsTitle()
        let restoreState = CommandState(isEnabled: model.canRestoreDefaults)
        for (button, state) in [(useAsDefaultsButton, model.state(of: CommandID.viewApplyToFolders)), (restoreDefaultsButton, restoreState),
                                (applyToSubfoldersButton, model.state(of: .viewApplyToSubfolders))] {
            button.isEnabled = state.isEnabled
            let tip = state.isEnabled ? nil : (state.toolTip ?? loc("viewOptions.notAvailable"))
            button.toolTip = tip
            button.setAccessibilityHelp(tip)
        }
        if model.isHomeFolder { loadLibraryState() } else { libraryHidden = nil }
        libraryBox.state = libraryHidden == false ? .on : .off
        libraryBox.isEnabled = libraryHidden != nil
        relativeDatesBox.state = model.usesRelativeDates ? .on : .off
        disclosureTrianglesBox.state = model.showsDisclosureTriangles ? .on : .off
        fitPanel()
    }

    /// The modifier keys changed (the local `flagsChanged` monitor; tests call it directly):
    /// [Use as Defaults] names every folder type while ⌥ is held (VIEWS-G249).
    public func modifierFlagsChanged(_ flags: NSEvent.ModifierFlags) {
        let modifiers = CommandModifiers(flags)
        guard modifiers != model.modifiers else { return }
        model.modifiers = modifiers
        if updateUseAsDefaultsTitle() { fitPanel() }
    }

    /// Applies the handler's title to [Use as Defaults]; returns whether it changed.
    @discardableResult
    private func updateUseAsDefaultsTitle() -> Bool {
        let title = model.useAsDefaultsTitle
        guard useAsDefaultsButton.title != title else { return false }
        useAsDefaultsButton.title = title
        useAsDefaultsButton.setAccessibleName(title)
        return true
    }

    private func show(_ settings: ViewSettings, icons: Bool, details: Bool) {
        let model = model
        fill(sortPopUp, keys: model.sortKeys, selected: settings.sort.first?.key)
        SheetBuilder.select(settings.sort.first?.ascending == false ? "descending" : "ascending", in: sortOrderPopUp)
        groupPopUp.removeAllItems()
        SheetBuilder.addItem(loc("viewOptions.groupNone"), identifier: "", to: groupPopUp)
        for key in model.groupKeys { SheetBuilder.addItem(ViewOptionsModel.title(of: key), identifier: key.rawValue, to: groupPopUp) }
        SheetBuilder.select(settings.groupBy?.rawValue ?? "", in: groupPopUp)
        SheetBuilder.select(String(model.textSize), in: textSizePopUp)
        iconPreviewBox.state = settings.showIconPreview ? .on : .off
        if icons {
            iconSizeSlider.doubleValue = settings.iconSize
            iconSizeSlider.setAccessibilityValueDescription(loc("viewOptions.points \(String(Int(settings.iconSize)))"))
            gridSpacingSlider.doubleValue = settings.gridSpacing
            SheetBuilder.select(settings.labelPosition.rawValue, in: labelPositionPopUp)
            itemInfoBox.state = settings.showItemInfo ? .on : .off
            switch settings.background {
            case .default:
                SheetBuilder.select("default", in: backgroundPopUp)
            case .color(let color):
                SheetBuilder.select("color", in: backgroundPopUp)
                colorWell.color = NSColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: color.alpha) // lint:allow color:allow the folder's chosen background
            case .picture:
                SheetBuilder.select("picture", in: backgroundPopUp)
            }
            colorWell.isHidden = SheetBuilder.selectedIdentifier(of: backgroundPopUp) != "color"
            form.setHidden(SheetBuilder.selectedIdentifier(of: backgroundPopUp) != "picture", row: "picture")
        } else {
            form.setHidden(true, row: "picture")
        }
        if details {
            SheetBuilder.select(settings.detailsIconSize >= 32 ? "32" : "16", in: detailsIconSizePopUp)
            rebuildColumns(settings)
            calculateSizesBox.state = model.calculatesAllSizes ? .on : .off
        }
    }

    private func fill(_ popUp: NSPopUpButton, keys: [PropertyKey], selected: PropertyKey?) {
        popUp.removeAllItems()
        for key in keys { SheetBuilder.addItem(ViewOptionsModel.title(of: key), identifier: key.rawValue, to: popUp) }
        if let selected {
            if !keys.contains(selected) { SheetBuilder.addItem(ViewOptionsModel.title(of: selected), identifier: selected.rawValue, to: popUp) }
            SheetBuilder.select(selected.rawValue, in: popUp)
        }
    }

    private func rebuildColumns(_ settings: ViewSettings) {
        let keys = model.columnKeys
        let visible = Set(settings.columns.map(\.key))
        if keys != columnStack.arrangedSubviews.compactMap({ ($0 as? NSButton)?.identifier.map { PropertyKey(rawValue: $0.rawValue) } }) {
            for view in columnStack.arrangedSubviews { columnStack.removeView(view) }
            columnBoxes = [:]
            for key in keys {
                let box = makeCheckbox(ViewOptionsModel.title(of: key), identifier: "viewOptions.column.\(key.rawValue)", target: self,
                                       action: #selector(columnChanged(_:)))
                box.identifier = NSUserInterfaceItemIdentifier(key.rawValue)
                columnStack.addArrangedSubview(box)
                columnBoxes[key] = box
            }
        }
        for (key, box) in columnBoxes {
            box.state = visible.contains(key) ? .on : .off
            box.isEnabled = key != .name
        }
    }

    private func fitPanel() {
        guard let content = panel.contentView else { return }
        content.layoutSubtreeIfNeeded()
        let size = content.fittingSize
        panel.setContentSize(NSSize(width: max(Self.width, size.width), height: size.height))
    }

    private func loadLibraryState() {
        guard libraryTask == nil else { return }
        let model = model
        libraryTask = Task { [weak self] in
            let hidden = await model.isLibraryHidden()
            guard let self else { return }
            self.libraryTask = nil
            guard hidden != self.libraryHidden else { return }
            self.libraryHidden = hidden
            self.libraryBox.state = hidden == false ? .on : .off
            self.libraryBox.isEnabled = hidden != nil
        }
    }

    /// Waits for the `~/Library` read (tests).
    public func waitForLibraryState() async {
        await libraryTask?.value
    }

    // MARK: Actions

    @objc private func alwaysOpenChanged(_ sender: NSButton) {
        Task { [weak self] in
            await self?.model.perform(.viewAlwaysOpenInThisView)
            self?.refresh()
        }
    }

    @objc private func sortChanged(_ sender: NSPopUpButton) {
        guard let key = SheetBuilder.selectedIdentifier(of: sender).map(PropertyKey.init(rawValue:)) else { return }
        model.setSort(key)
    }

    @objc private func sortOrderChanged(_ sender: NSPopUpButton) {
        model.setSortAscending(SheetBuilder.selectedIdentifier(of: sender) != "descending")
    }

    @objc private func groupChanged(_ sender: NSPopUpButton) {
        let identifier = SheetBuilder.selectedIdentifier(of: sender) ?? ""
        model.setGroup(identifier.isEmpty ? nil : PropertyKey(rawValue: identifier))
    }

    @objc private func textSizeChanged(_ sender: NSPopUpButton) {
        guard let size = SheetBuilder.selectedIdentifier(of: sender).flatMap(Int.init) else { return }
        model.setTextSize(size)
    }

    @objc private func iconPreviewChanged(_ sender: NSButton) {
        model.update { $0.showIconPreview = sender.state == .on }
    }

    @objc private func libraryChanged(_ sender: NSButton) {
        let shows = sender.state == .on
        Task { [weak self] in
            guard let self, let id = await self.model.setShowsLibraryFolder(shows) else { return }
            _ = await self.model.app.operations.completion(of: id)
            self.libraryHidden = nil
            self.loadLibraryState()
        }
    }

    @objc private func iconSizeChanged(_ sender: NSSlider) {
        model.setIconSize(sender.doubleValue)
    }

    @objc private func gridSpacingChanged(_ sender: NSSlider) {
        model.update { $0.gridSpacing = sender.doubleValue }
    }

    @objc private func labelPositionChanged(_ sender: NSPopUpButton) {
        guard let position = SheetBuilder.selectedIdentifier(of: sender).flatMap(ViewSettings.LabelPosition.init(rawValue:)) else { return }
        model.update { $0.labelPosition = position }
    }

    @objc private func itemInfoChanged(_ sender: NSButton) {
        model.update { $0.showItemInfo = sender.state == .on }
    }

    @objc private func backgroundChanged(_ sender: NSPopUpButton) {
        switch SheetBuilder.selectedIdentifier(of: sender) {
        case "color": setBackgroundColor(colorWell.color)
        case "picture": Task { await choosePictureNow() }
        default: model.update { $0.background = .default }
        }
    }

    @objc private func colorChanged(_ sender: NSColorWell) {
        setBackgroundColor(sender.color)
    }

    /// Sets a solid background colour.
    public func setBackgroundColor(_ color: NSColor) {
        guard let rgb = color.usingColorSpace(.sRGB) else { return }
        let components = (rgb.redComponent, rgb.greenComponent, rgb.blueComponent, rgb.alphaComponent)
        let value = ViewSettings.Color(red: components.0, green: components.1, blue: components.2, alpha: components.3) // color:allow the user's colour
        model.update { $0.background = .color(value) }
    }

    @objc private func choosePicture(_ sender: Any?) {
        Task { await choosePictureNow() }
    }

    /// [Choose Picture…]: an image for the background, referenced by bookmark.
    public func choosePictureNow() async {
        guard let url = await openPanels.chooseItem(for: .image, prompt: loc("chooseApp.browsePrompt"), parent: panel) else {
            refresh()
            return
        }
        let resolver = model.app.bookmarks
        let bookmark = await Task.detached { resolver.bookmark(for: url) }.value
        model.update { $0.background = .picture(bookmark) }
    }

    @objc private func detailsIconSizeChanged(_ sender: NSPopUpButton) {
        let size = SheetBuilder.selectedIdentifier(of: sender) == "32" ? 32 : 16
        model.update { $0.detailsIconSize = size }
    }

    @objc private func columnChanged(_ sender: NSButton) {
        guard let raw = sender.identifier?.rawValue else { return }
        model.setColumn(PropertyKey(rawValue: raw), visible: sender.state == .on)
    }

    @objc private func moreColumns(_ sender: Any?) {
        let model = model
        Task { _ = await model.app.dispatcher.perform(.columnChooseDetails, in: model.commandContext) }
    }

    @objc private func relativeDatesChanged(_ sender: NSButton) {
        model.setUsesRelativeDates(sender.state == .on)
    }

    @objc private func calculateSizesChanged(_ sender: NSButton) {
        setCalculatesAllSizes(sender.state == .on)
    }

    /// "Calculate all sizes" for this folder only (VIEWS-G252): on a network volume checking it
    /// asks first, and the check box shows the outcome (Cancel leaves it unchecked).
    public func setCalculatesAllSizes(_ on: Bool) {
        calculateSizesTask?.cancel()
        let model = model
        calculateSizesTask = Task { [weak self] in
            let isOn = await model.setCalculatesAllSizes(on)
            guard let self, !Task.isCancelled else { return }
            self.calculateSizesBox.state = isOn ? .on : .off
            self.calculateSizesTask = nil
        }
    }

    /// Waits for the running "Calculate all sizes" change (tests).
    public func waitForCalculateSizes() async {
        await calculateSizesTask?.value
    }

    @objc private func disclosureTrianglesChanged(_ sender: NSButton) {
        model.setShowsDisclosureTriangles(sender.state == .on)
    }

    @objc private func useAsDefaults(_ sender: Any?) {
        // The keys held at the click (or key press) decide the scope: ⌥ = every folder type
        // (VIEWS-G249). Without such an event (VoiceOver press) the tracked keys count.
        let event = NSApp.currentEvent
        let clickFlags: NSEvent.ModifierFlags? = switch event?.type {
        case .leftMouseDown?, .leftMouseUp?, .keyDown?: event?.modifierFlags
        default: nil
        }
        useAsDefaults(modifiers: clickFlags.map(CommandModifiers.init) ?? model.modifiers)
    }

    /// [Use as Defaults…] with the given modifier keys (a click; tests).
    public func useAsDefaults(modifiers: CommandModifiers) {
        Task { [weak self] in
            await self?.model.perform(.viewApplyToFolders, modifiers: modifiers)
            self?.refresh()
        }
    }

    @objc private func restoreDefaults(_ sender: Any?) {
        restoreDefaultsTask = Task { [weak self] in
            await self?.model.restoreDefaults()
            self?.refresh()
        }
    }

    /// Waits for the running Restore to Defaults (tests).
    public func waitForRestoreDefaults() async {
        await restoreDefaultsTask?.value
    }

    @objc private func applyToSubfolders(_ sender: Any?) {
        Task { [weak self] in
            await self?.model.perform(.viewApplyToSubfolders)
            self?.refresh()
        }
    }
}
