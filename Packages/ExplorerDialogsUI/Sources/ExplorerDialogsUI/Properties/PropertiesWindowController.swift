import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerSystem
import Foundation

/// The identity of a Properties tab. The cases follow the Windows tab order (PANE-107): General,
/// Tools, Hardware, Sharing, Security, Details, Previous Versions, Customize, then the Mac tabs
/// (Alias/Link, Signature). A window shows only the tabs its object has.
public enum PropertiesTabID: String, Hashable, Sendable, CaseIterable {
    case general, tools, hardware, sharing, security, details, previousVersions, customize, alias, signature

    /// The tab a request asks for; `.volume` is a volume's General tab.
    public init(_ tab: PropertiesRequest.Tab) {
        switch tab {
        case .general, .volume: self = .general
        case .security: self = .security
        case .details: self = .details
        case .previousVersions: self = .previousVersions
        case .customize: self = .customize
        case .alias: self = .alias
        case .sharing: self = .sharing
        case .signature: self = .signature
        }
    }
}

/// One tab of a Properties window.
@MainActor
protocol PropertiesTabContent: AnyObject {
    /// The tab's identity.
    var tabID: PropertiesTabID { get }
    /// The localized tab title.
    var title: String { get }
    /// The content (fixed width, the height it needs).
    var contentView: NSView { get }
    /// The control that gets the focus when the tab is selected.
    var preferredFirstResponder: NSView? { get }
    /// Updates the tab after a model change.
    func modelDidChange(_ change: PropertiesModel.Change)
    /// Ends editing in the tab's fields (Apply/OK) so typed text reaches the model.
    func commitEditing()
}

/// The keys of a Properties window (Appendix A §3.3 scope P, CMD-451, CMD-452, PANE-107).
public enum PropertiesWindowKey: Hashable, Sendable {
    /// ⌃⇥ or ⇧⌘]: the next tab (wraps).
    case nextTab
    /// ⌃⇧⇥ or ⇧⌘[: the previous tab (wraps).
    case previousTab
    /// ⌘1 … ⌘9: tab n (1-based).
    case selectTab(Int)
    /// ⌘W: close (asks "Discard changes?" with pending edits).
    case close

    /// The key of a key-down event, `nil` for other keys.
    public init?(_ event: NSEvent) {
        guard event.type == .keyDown else { return nil }
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let characters = event.charactersIgnoringModifiers ?? ""
        if event.keyCode == 48 || characters == "\t" || characters == "\u{19}" {
            if modifiers == [.control] { self = .nextTab; return }
            if modifiers == [.control, .shift] { self = .previousTab; return }
            return nil
        }
        switch (modifiers, characters) {
        case ([.command, .shift], "]"), ([.command, .shift], "}"):
            self = .nextTab
        case ([.command, .shift], "["), ([.command, .shift], "{"):
            self = .previousTab
        case ([.command], "w"), ([.command], "W"):
            self = .close
        case ([.command], let text) where text.count == 1:
            guard let digit = text.first?.wholeNumberValue, (1...9).contains(digit) else { return nil }
            self = .selectTab(digit)
        default:
            return nil
        }
    }
}

/// The Properties window: dialog keys go to the controller before the main menu, so ⌘1…⌘9,
/// ⌃⇥ and ⇧⌘]/[ switch the window's tabs and never the browser tabs behind it (CMD-451, CMD-452).
public final class PropertiesWindow: NSWindow {
    /// Handles the window's keys; returns whether a key was handled.
    public var keyHandler: ((PropertiesWindowKey) -> Bool)?
    /// Called for ⎋ and ⌘. (Cancel).
    public var cancelHandler: (() -> Void)?

    public override func sendEvent(_ event: NSEvent) {
        // ⌃⇥ reaches the first responder as a key-down (the key-view loop would take it).
        if event.type == .keyDown, let key = PropertiesWindowKey(event), key == .nextTab || key == .previousTab,
           keyHandler?(key) == true {
            return
        }
        super.sendEvent(event)
    }

    public override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if let key = PropertiesWindowKey(event), keyHandler?(key) == true { return true }
        if DialogKey(event) == .cancel, event.modifierFlags.contains(.command) {
            cancelHandler?()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    public override func cancelOperation(_ sender: Any?) {
        if let cancelHandler {
            cancelHandler()
        } else {
            super.cancelOperation(sender)
        }
    }
}

/// A Properties window (PANE-107, A11Y-G015): a modeless window per item or selection with
/// the object's tabs and [Apply] … [Cancel] [OK] (D-48). OK applies and closes, Cancel discards,
/// Apply is enabled only with pending edits; ↩ = OK, ⎋ = Cancel, ⌘W asks "Discard changes?"
/// with pending edits. The window follows its item across renames and moves and shows "The
/// item no longer exists." after a deletion.
public final class PropertiesWindowController: NSWindowController, NSWindowDelegate, NSTabViewDelegate {
    /// The model.
    public let model: PropertiesModel
    /// The tab view (AX tab group).
    public let tabView = NSTabView()
    /// [Apply].
    public let applyButton: NSButton
    /// [Cancel].
    public let cancelButton: NSButton
    /// [OK] (default button).
    public let okButton: NSButton
    /// "The item no longer exists."
    public let missingBanner: NSTextField
    /// "?" at the leading edge of the button row: opens the help topic of the selected tab
    /// (MAC-G084); `nil` when the app opens no help.
    public private(set) var helpButton: ContextHelpButton?
    /// Called after the window closed (the registry forgets it).
    var onClose: ((PropertiesWindowController) -> Void)?
    /// The tabs in order.
    private(set) var tabs: [any PropertiesTabContent] = []
    private let host: any DialogPresentationHost
    private var observer: UUID?
    private var isClosing = false
    /// The window's services (sheets and dialogs of the tabs).
    let context: PropertiesContext

    init(model: PropertiesModel, context: PropertiesContext, host: any DialogPresentationHost) {
        self.model = model
        self.context = context
        self.host = host
        applyButton = makeButton(loc("properties.button.apply"), identifier: "properties.apply", target: nil, action: nil)
        cancelButton = makeButton(loc("dialog.cancel"), identifier: "properties.cancel", target: nil, action: nil)
        okButton = makeButton(loc("dialog.ok"), identifier: "properties.ok", target: nil, action: nil)
        missingBanner = NSTextField(wrappingLabelWithString: loc("properties.itemNoLongerExists"))
        let window = PropertiesWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 520), styleMask: [.titled, .closable, .miniaturizable],
                                      backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.tabbingMode = .disallowed
        super.init(window: window)
        window.delegate = self
        window.keyHandler = { [weak self] key in self?.handle(key) ?? false }
        window.cancelHandler = { [weak self] in self?.cancel() }
        model.window = window
        buildContent()
        observer = model.addObserver { [weak self] change in self?.modelDidChange(change) }
        refreshChrome()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    isolated deinit {
        if let observer { model.removeObserver(observer) }
    }

    // MARK: Building

    private func buildContent() {
        tabs = PropertiesTabFactory.tabs(for: model, context: context)
        tabView.tabViewType = .topTabsBezelBorder
        tabView.delegate = self
        tabView.translatesAutoresizingMaskIntoConstraints = false
        tabView.setAccessibilityIdentifier("properties.tabs")
        var maxSize = NSSize(width: 0, height: 0)
        for tab in tabs {
            let item = NSTabViewItem(identifier: tab.tabID.rawValue)
            item.label = tab.title
            let container = NSView()
            container.setAccessibilityIdentifier(Self.accessibilityIdentifier(of: tab.tabID, isVolume: model.kind == .volume))
            let content = tab.contentView
            content.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(content)
            NSLayoutConstraint.activate([
                content.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: DialogMetrics.margin),
                content.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -DialogMetrics.margin),
                content.topAnchor.constraint(equalTo: container.topAnchor, constant: DialogMetrics.groupSpacing),
                content.bottomAnchor.constraint(lessThanOrEqualTo: container.bottomAnchor, constant: -DialogMetrics.groupSpacing),
            ])
            item.view = container
            item.initialFirstResponder = tab.preferredFirstResponder
            tabView.addTabViewItem(item)
            let size = content.fittingSize
            maxSize.width = max(maxSize.width, size.width)
            maxSize.height = max(maxSize.height, size.height)
        }
        missingBanner.textColor = .systemRed
        missingBanner.isHidden = true
        missingBanner.setAccessibilityIdentifier("properties.missing")
        for button in [applyButton, cancelButton, okButton] { button.target = self }
        applyButton.action = #selector(applyPressed(_:))
        cancelButton.action = #selector(cancelPressed(_:))
        okButton.action = #selector(okPressed(_:))
        okButton.keyEquivalent = "\r"
        cancelButton.keyEquivalent = "\u{1b}"
        let buttons = NSStackView()
        buttons.orientation = .horizontal
        buttons.spacing = DialogMetrics.buttonSpacing
        if let help = ContextHelpButton.make(anchor: ContextHelp.anchor(for: tabs.first?.tabID ?? .general), environment: context.environment) {
            buttons.addView(help, in: .leading)
            helpButton = help
        }
        buttons.addView(applyButton, in: .trailing)
        buttons.addView(cancelButton, in: .trailing)
        buttons.addView(okButton, in: .trailing)
        for button in [applyButton, cancelButton, okButton] {
            button.widthAnchor.constraint(greaterThanOrEqualToConstant: DialogMetrics.minimumButtonWidth).isActive = true
        }
        let root = NSStackView(views: [tabView, missingBanner, buttons])
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = DialogMetrics.spacing + 4
        root.edgeInsets = NSEdgeInsets(top: DialogMetrics.spacing, left: DialogMetrics.margin, bottom: DialogMetrics.margin, right: DialogMetrics.margin)
        root.translatesAutoresizingMaskIntoConstraints = false
        tabView.frame = NSRect(x: 0, y: 0, width: 400, height: 300)
        let insets = NSSize(width: tabView.frame.width - tabView.contentRect.width, height: tabView.frame.height - tabView.contentRect.height)
        buttonRow = buttons
        tabInsets = insets
        tabWidthConstraint = tabView.widthAnchor.constraint(equalToConstant: tabViewWidth(contentWidth: maxSize.width))
        tabHeightConstraint = tabView.heightAnchor.constraint(equalToConstant: maxSize.height + 2 * DialogMetrics.groupSpacing + insets.height)
        NSLayoutConstraint.activate([
            tabWidthConstraint, tabHeightConstraint,
            buttons.widthAnchor.constraint(equalTo: tabView.widthAnchor),
            missingBanner.widthAnchor.constraint(lessThanOrEqualTo: tabView.widthAnchor),
        ])
        window?.contentView = root
        window?.setContentSize(root.fittingSize)
        window?.initialFirstResponder = tabs.first?.preferredFirstResponder
        tabView.setAccessibleName(model.title)
    }

    private var tabWidthConstraint: NSLayoutConstraint!
    private var tabHeightConstraint: NSLayoutConstraint!
    private var tabInsets = NSSize.zero
    private var buttonRow: NSStackView?

    /// The width of the tab view: the widest tab's content, at least as wide as the tab bar's
    /// titles and the button row need (both grow with the app text size and in German, A11Y-G083,
    /// MAC-G088), so no tab title and no button is cut off.
    private func tabViewWidth(contentWidth: CGFloat) -> CGFloat {
        var width = contentWidth + 2 * DialogMetrics.margin + tabInsets.width
        // macOS draws the tabs with a control inside the tab view.
        if let tabBar = DialogTextScaling.tabBar(of: tabView) {
            width = max(width, ceil(tabBar.intrinsicContentSize.width) + 2 * DialogMetrics.margin)
        }
        width = max(width, ceil(tabView.minimumSize.width))
        if let buttonRow { width = max(width, ceil(buttonRow.fittingSize.width)) }
        return width
    }

    /// Resizes the tab view to the widest and tallest tab (rows appear after loading, groups
    /// expand, the app text size changes) and the window to its content, keeping its top-left
    /// corner.
    func updateTabViewSize() {
        var maxSize = NSSize.zero
        for tab in tabs {
            tab.contentView.layoutSubtreeIfNeeded()
            let size = tab.contentView.fittingSize
            maxSize.width = max(maxSize.width, size.width)
            maxSize.height = max(maxSize.height, size.height)
        }
        tabWidthConstraint.constant = tabViewWidth(contentWidth: maxSize.width)
        tabHeightConstraint.constant = maxSize.height + 2 * DialogMetrics.groupSpacing + tabInsets.height
        guard let window, let content = window.contentView else { return }
        let size = content.fittingSize
        let current = window.contentRect(forFrameRect: window.frame).size
        guard abs(size.width - current.width) > 0.5 || abs(size.height - current.height) > 0.5 else { return }
        var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: size))
        let old = window.frame
        frame.origin = NSPoint(x: old.minX, y: old.maxY - frame.height)
        window.setFrame(frame, display: window.isVisible)
    }

    // MARK: Tabs (CMD-451, CMD-452)

    /// The tab identifiers in order.
    public var tabIDs: [PropertiesTabID] { tabs.map(\.tabID) }

    /// The tab titles in order.
    public var tabTitles: [String] { tabs.map(\.title) }

    /// The selected tab.
    public var selectedTab: PropertiesTabID? {
        guard let item = tabView.selectedTabViewItem, let raw = item.identifier as? String else { return nil }
        return PropertiesTabID(rawValue: raw)
    }

    /// Selects the tab a request asks for (`.volume` selects a volume's General tab); returns
    /// whether the window has it.
    @discardableResult
    public func select(_ tab: PropertiesRequest.Tab) -> Bool {
        select(PropertiesTabID(tab))
    }

    /// The `accessibilityIdentifier` of a tab's content (A11Y-G001, never localized):
    /// `properties.tab.general|security|details|versions|customize|alias|volume`, and the same
    /// scheme for the drive and signature tabs.
    nonisolated static func accessibilityIdentifier(of id: PropertiesTabID, isVolume: Bool) -> String {
        switch id {
        case .general: AccessibilityIdentifier.propertiesTab(isVolume ? .volume : .general)
        case .security: AccessibilityIdentifier.propertiesTab(.security)
        case .details: AccessibilityIdentifier.propertiesTab(.details)
        case .previousVersions: AccessibilityIdentifier.propertiesTab(.versions)
        case .customize: AccessibilityIdentifier.propertiesTab(.customize)
        case .alias: AccessibilityIdentifier.propertiesTab(.alias)
        case .tools, .hardware, .sharing, .signature: "properties.tab.\(id.rawValue)"
        }
    }

    /// Selects the tab a request asks for: its drive tab (Tools, Hardware) when set and present,
    /// else its tab (CMD-277: an alias opens on the Alias tab); returns whether one was selected.
    @discardableResult
    public func select(requestedBy request: PropertiesRequest) -> Bool {
        if let volumeTab = request.volumeTab, select(volumeTab == .tools ? PropertiesTabID.tools : .hardware) { return true }
        guard let tab = request.tab else { return false }
        return select(tab)
    }

    /// Selects a tab; returns whether the window has it.
    @discardableResult
    public func select(_ id: PropertiesTabID) -> Bool {
        guard let index = tabs.firstIndex(where: { $0.tabID == id }) else { return false }
        selectTab(at: index)
        return true
    }

    /// Selects the tab at a 0-based index.
    func selectTab(at index: Int) {
        guard tabs.indices.contains(index) else { return }
        tabView.selectTabViewItem(at: index)
        if let responder = tabs[index].preferredFirstResponder { window?.makeFirstResponder(responder) }
        context.environment.announceNavigation(tabs[index].title, .medium)
    }

    /// Handles a window key; returns whether it was consumed.
    public func handle(_ key: PropertiesWindowKey) -> Bool {
        let current = tabView.selectedTabViewItem.map { tabView.indexOfTabViewItem($0) } ?? 0
        switch key {
        case .nextTab:
            selectTab(at: tabs.isEmpty ? 0 : (current + 1) % tabs.count)
            return true
        case .previousTab:
            selectTab(at: tabs.isEmpty ? 0 : (current - 1 + tabs.count) % tabs.count)
            return true
        case .selectTab(let number):
            // A number beyond the tab count does nothing, but the chord is still consumed so it
            // never reaches the browser window's tabs (CMD-452).
            if tabs.indices.contains(number - 1) { selectTab(at: number - 1) }
            return true
        case .close:
            requestClose()
            return true
        }
    }

    public func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
        guard let raw = tabViewItem?.identifier as? String, let tab = tabs.first(where: { $0.tabID.rawValue == raw }) else { return }
        helpButton?.anchor = ContextHelp.anchor(for: tab.tabID)
        if let responder = tab.preferredFirstResponder, window?.firstResponder !== responder { window?.makeFirstResponder(responder) }
    }

    /// The tab content of an identifier (tests).
    func tab(_ id: PropertiesTabID) -> (any PropertiesTabContent)? { tabs.first { $0.tabID == id } }

    // MARK: Buttons (D-48)

    @objc private func applyPressed(_ sender: Any?) {
        Task { await apply() }
    }

    @objc private func cancelPressed(_ sender: Any?) {
        cancel()
    }

    @objc private func okPressed(_ sender: Any?) {
        Task { await ok() }
    }

    /// Apply: writes the edits and keeps the window open.
    @discardableResult
    public func apply() async -> PropertiesApplyOutcome {
        commitEditing()
        return await model.apply(closing: false)
    }

    /// OK: applies the edits and closes (stays open when a question was cancelled).
    @discardableResult
    public func ok() async -> PropertiesApplyOutcome {
        commitEditing()
        let outcome = await model.apply(closing: true)
        if outcome != .cancelled || model.itemNoLongerExists { close(discarding: true) }
        return outcome
    }

    /// Cancel: discards the edits and closes.
    public func cancel() {
        close(discarding: true)
    }

    /// ⌘W and the close button: asks "Discard changes?" when edits are pending.
    public func requestClose() {
        commitEditing()
        guard model.hasPendingChanges, model.canApply else {
            close(discarding: true)
            return
        }
        Task { await askToDiscard() }
    }

    private func askToDiscard() async {
        let content = AlertContent(
            message: loc("properties.discard.message"),
            informativeText: loc("properties.discard.informative \(model.title)"),
            style: .warning,
            buttons: [
                DialogButtonSpec(id: "apply", title: loc("properties.button.apply"), role: .default),
                DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel),
                DialogButtonSpec(id: "discard", title: loc("properties.discard.button"), role: .destructive),
            ]
        )
        switch await model.runAlert(content).buttonID {
        case "apply":
            await ok()
        case "discard":
            close(discarding: true)
        default:
            break
        }
    }

    private func close(discarding: Bool) {
        guard !isClosing else { return }
        isClosing = true
        model.stop()
        if let window {
            host.dismiss(window)
            window.orderOut(nil)
        }
        onClose?(self)
    }

    /// Whether the window was closed.
    public var isClosed: Bool { isClosing }

    private func commitEditing() {
        for tab in tabs { tab.commitEditing() }
        window?.makeFirstResponder(nil)
    }

    public func windowShouldClose(_ sender: NSWindow) -> Bool {
        requestClose()
        return false
    }

    public func windowDidBecomeKey(_ notification: Notification) {
        Task { await model.revalidateIdentity() }
    }

    // MARK: Updates

    private func modelDidChange(_ change: PropertiesModel.Change) {
        for tab in tabs { tab.modelDidChange(change) }
        switch change {
        case .entries, .identity: updateTabViewSize()
        // Edits (tags, the name) and live sizes can add a line to a row.
        case .changes, .sizes: setNeedsTabViewSize()
        case .applying: break
        }
        refreshChrome()
    }

    private var isTabViewSizeScheduled = false

    /// Recomputes the tab view size once on a later main-actor turn (edits and live folder sizes
    /// change the rows many times a second).
    func setNeedsTabViewSize() {
        guard !isTabViewSizeScheduled else { return }
        isTabViewSizeScheduled = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.isTabViewSizeScheduled = false
            self.updateTabViewSize()
        }
    }

    private func refreshChrome() {
        window?.title = model.title
        window?.setAccessibilityTitle(model.title)
        if let url = model.entry?.url, model.entry?.exists == true { window?.representedURL = url }
        applyButton.isEnabled = model.hasPendingChanges && model.canApply && model.inputProblem == nil
        okButton.isEnabled = model.canApply && model.inputProblem == nil
        missingBanner.isHidden = !model.itemNoLongerExists
    }
}

/// What the tabs of one window share: the model, the environment, the data source and the
/// callbacks installed by the app (reveal, open, settings).
@MainActor
final class PropertiesContext {
    let model: PropertiesModel
    let environment: DialogEnvironment
    let dataSource: any PropertiesDataSource
    let host: any DialogPresentationHost
    /// Reveals an item in a browser tab (Show Original, Location), `nil` = hidden.
    var revealItem: ((URL) -> Void)?
    /// Opens a folder in a new tab, `nil` = hidden.
    var openFolder: ((URL) -> Void)?
    /// Clean Up… of the window's volume as a sheet (DEV-021), `nil` = the `drive.cleanUp` command.
    var cleanUp: ((VolumeRecord, DialogPlacement) async -> Void)?
    /// Opens a URL in the system (settings links, Time Machine, System Information).
    var openURL: (URL) -> Void
    /// Choose Application for "Opens with" (PANE-110).
    var applicationChooser: ChooseApplicationDialog
    /// Folder pickers (Restore To…, Select New Original…).
    var folderPicker: FolderPickerDialog
    /// Open panels for images and apps (Choose File…, Other…).
    var openPanels: any OpenPanelPresenting

    init(model: PropertiesModel, environment: DialogEnvironment, dataSource: any PropertiesDataSource, host: any DialogPresentationHost,
         applicationChooser: ChooseApplicationDialog, folderPicker: FolderPickerDialog, openPanels: any OpenPanelPresenting,
         openURL: @escaping (URL) -> Void) {
        self.model = model
        self.environment = environment
        self.dataSource = dataSource
        self.host = host
        self.applicationChooser = applicationChooser
        self.folderPicker = folderPicker
        self.openPanels = openPanels
        self.openURL = openURL
    }

    /// The sheet placement on the Properties window.
    var sheetPlacement: DialogPlacement { model.window.map { .sheet(parent: $0) } ?? .applicationModal }

    /// A tab showed or hid rows (More dates, More Info, another app's progress): the window
    /// takes the tab's new size at once.
    func contentSizeDidChange() {
        (model.window?.windowController as? PropertiesWindowController)?.updateTabViewSize()
    }

    /// A tab's asynchronously read content arrived (disks, FileVault, quota, indexing, sharing,
    /// versions, ACL rows …) and may have shown or hidden rows after the window sized itself:
    /// the window takes the tabs' new size on the next main-actor turn, once for several loads.
    /// Without it the rows are squeezed into the old size (A11Y-G083: the startup disk's capacity
    /// caption at 225 %).
    func contentDidLoad() {
        (model.window?.windowController as? PropertiesWindowController)?.setNeedsTabViewSize()
    }

    private var disksTask: Task<[VolumeDiskFacts], Never>?

    /// The disks of the window's volume (read once and shared by the Tools and Hardware tabs).
    func volumeDisks() async -> [VolumeDiskFacts] {
        if let disksTask { return await disksTask.value }
        guard let volume = model.entry?.volume else { return [] }
        let dataSource = dataSource
        let task = Task { await dataSource.disks(of: volume) }
        disksTask = task
        return await task.value
    }
}

/// Builds the tabs of a Properties window for its object (PANE-107).
@MainActor
enum PropertiesTabFactory {
    static func tabs(for model: PropertiesModel, context: PropertiesContext) -> [any PropertiesTabContent] {
        var tabs: [any PropertiesTabContent] = []
        let kind = model.kind
        switch kind {
        case .volume:
            tabs.append(VolumeGeneralTab(context: context))
        default:
            tabs.append(GeneralTab(context: context))
        }
        let entry = model.entry
        switch kind {
        case .alias, .symbolicLink, .internetShortcut, .windowsShortcut:
            tabs.append(AliasTab(context: context))
        default:
            break
        }
        let supportsPermissions = model.entries.allSatisfy { entry in
            guard let type = entry.containingVolume?.fileSystemType.lowercased() ?? entry.volume?.fileSystemType.lowercased() else { return true }
            return !["msdos", "exfat", "ntfs", "fat32"].contains(type)
        }
        switch kind {
        case .multiple:
            let folders = Set(model.entries.map(\.parentPath))
            if folders.count == 1, supportsPermissions { tabs.append(SecurityTab(context: context)) }
            tabs.append(DetailsTab(context: context))
        case .trashItem:
            tabs.append(DetailsTab(context: context))
        case .folder:
            if entry?.containingVolume?.isNetworkVolume != true { tabs.append(SharingTab(context: context)) }
            if supportsPermissions { tabs.append(SecurityTab(context: context)) }
            tabs.append(PreviousVersionsTab(context: context))
            tabs.append(CustomizeTab(context: context))
        case .volume:
            let volume = entry?.volume
            let isLocal = volume.map { !$0.isNetworkVolume } ?? true
            if isLocal {
                tabs.append(VolumeToolsTab(context: context))
                if volume?.bsdName != nil { tabs.append(VolumeHardwareTab(context: context)) }
                tabs.append(SharingTab(context: context))
            }
            if supportsPermissions { tabs.append(SecurityTab(context: context)) }
            tabs.append(PreviousVersionsTab(context: context))
            if isLocal { tabs.append(CustomizeTab(context: context)) }
        default:
            if supportsPermissions { tabs.append(SecurityTab(context: context)) }
            tabs.append(DetailsTab(context: context))
            tabs.append(PreviousVersionsTab(context: context))
            if entry?.showsSignatureTab == true { tabs.append(SignatureTab(context: context)) }
        }
        return tabs
    }
}

// MARK: - The registry

/// Opens and tracks the Properties windows (`DialogPresenting.showProperties`, PANE-106,
/// PANE-107): one window per item set; invoking Properties again for the same items brings the
/// existing window to the front (and selects the requested tab). This Mac opens its own window
/// (PANE-162), a library its Library Properties window (PANE-164); Properties of the Trash opens
/// Settings ▸ Files ▸ Delete and Trash (DEV-101) through ``showTrashSettings``.
public final class PropertiesWindows {
    /// The app model.
    public let app: AppModel
    /// The environment.
    public let environment: DialogEnvironment
    /// The data source.
    public let dataSource: any PropertiesDataSource
    /// The host that shows the windows.
    public let host: any DialogPresentationHost
    /// Reveals an item in a browser tab (Show Original, the Location row; installed by the app).
    public var revealItem: ((URL) -> Void)?
    /// Opens Settings ▸ Files ▸ Delete and Trash (DEV-101; installed by the app in round 3).
    public var showTrashSettings: (() -> Void)?
    /// Clean Up… of a volume as a sheet on its Properties window (DEV-021, PANE-145; installed
    /// by the coordinator). Without it [Clean Up…] runs `drive.cleanUp`.
    public var cleanUp: ((VolumeRecord, DialogPlacement) async -> Void)?
    /// Opens a URL with the system (settings deep links, Time Machine, System Information).
    public var openURL: (URL) -> Void = { NSWorkspace.shared.open($0) }
    /// Open panels (images for icons, apps for Other…).
    public var openPanels: any OpenPanelPresenting = SystemOpenPanels()
    /// Choose Application (the Opens with Change… sheet).
    public lazy var applicationChooser = ChooseApplicationDialog(environment: environment, dataSource: dataSource, host: host)
    /// The folder picker (Restore To…).
    public lazy var folderPicker = FolderPickerDialog(app: app, environment: environment, host: host)
    /// This Mac's window.
    public private(set) var aboutThisMac: AboutThisMacWindowController?
    /// The open Library Properties windows.
    public private(set) var libraryWindows: [LibraryPropertiesWindowController] = []

    /// The open windows in opening order.
    public private(set) var controllers: [PropertiesWindowController] = []
    private var keys: [ObjectIdentifier: String] = [:]
    private var pending: [String: Task<PropertiesWindowController?, Never>] = [:]

    /// A registry.
    public init(app: AppModel, environment: DialogEnvironment, dataSource: any PropertiesDataSource, host: any DialogPresentationHost) {
        self.app = app
        self.environment = environment
        self.dataSource = dataSource
        self.host = host
    }

    /// `DialogPresenting.showProperties(_:)`: opens the window without waiting.
    public func show(_ request: PropertiesRequest) {
        Task { await open(request) }
    }

    /// The key of an item set (order-independent).
    public static func key(for urls: [URL]) -> String {
        urls.map(\.dialogPath).sorted().joined(separator: "\n")
    }

    /// Opens (or brings forward) the window for a request; returns it once it is shown.
    @discardableResult
    public func open(_ request: PropertiesRequest) async -> PropertiesWindowController? {
        var items = request.items
        if items.isEmpty, let location = request.location {
            switch location {
            case .thisMac:
                showAboutThisMac()
                return nil
            case .trash:
                showTrashSettings?()
                return nil
            case .library(let id):
                showLibraryProperties(id)
                return nil
            case .folder(let url):
                items = [url]
            default:
                Log.ui.info("Properties are not available for \(String(describing: location), privacy: .public)")
                return nil
            }
        }
        guard !items.isEmpty else { return nil }
        let key = Self.key(for: items)
        if let existing = controller(forKey: key) {
            existing.select(requestedBy: request)
            existing.window?.makeKeyAndOrderFront(nil)
            return existing
        }
        if let task = pending[key] { return await task.value }
        let task = Task { [weak self] () -> PropertiesWindowController? in
            guard let self else { return nil }
            var itemsRequest = PropertiesRequest(items: items, location: request.location, tab: request.tab)
            itemsRequest.volumeTab = request.volumeTab
            return await self.makeWindow(for: itemsRequest, key: key)
        }
        pending[key] = task
        let controller = await task.value
        pending[key] = nil
        return controller
    }

    private func makeWindow(for request: PropertiesRequest, key: String) async -> PropertiesWindowController? {
        let model = PropertiesModel(request: request, app: app, dataSource: dataSource, environment: environment, host: host)
        await model.load()
        let context = PropertiesContext(model: model, environment: environment, dataSource: dataSource, host: host,
                                        applicationChooser: applicationChooser, folderPicker: folderPicker, openPanels: openPanels, openURL: openURL)
        context.revealItem = revealItem
        context.openFolder = environment.openFolder
        context.cleanUp = cleanUp
        applicationChooser.openPanels = openPanels
        applicationChooser.openURL = openURL
        let controller = PropertiesWindowController(model: model, context: context, host: host)
        controller.onClose = { [weak self] closed in self?.forget(closed) }
        controllers.append(controller)
        keys[ObjectIdentifier(controller)] = key
        controller.select(requestedBy: request)
        if let window = controller.window {
            // The tab view has the size of its largest tab: a new text size recomputes it.
            environment.textScaling.register(window, sizing: .keep) { [weak controller] in controller?.updateTabViewSize() }
            host.present(window, placement: .window)
            if controllers.count > 1, let previous = controllers.dropLast().last?.window {
                window.setFrameTopLeftPoint(window.cascadeTopLeft(from: NSPoint(x: previous.frame.minX, y: previous.frame.maxY)))
            }
        }
        model.startLiveSizes()
        await model.startWatchingIdentity()
        return controller
    }

    /// The open window of an item set.
    public func controller(for urls: [URL]) -> PropertiesWindowController? { controller(forKey: Self.key(for: urls)) }

    private func controller(forKey key: String) -> PropertiesWindowController? {
        controllers.first { keys[ObjectIdentifier($0)] == key }
    }

    private func forget(_ controller: PropertiesWindowController) {
        controllers.removeAll { $0 === controller }
        keys[ObjectIdentifier(controller)] = nil
    }

    /// Library Properties (PANE-164, DEV-108; `file.properties` on a library, `tools.manageLibrary`):
    /// one window per library; asking again brings it to the front.
    @discardableResult
    public func showLibraryProperties(_ id: LibraryID) -> LibraryPropertiesWindowController {
        if let existing = libraryWindows.first(where: { $0.model.libraryID == id && !$0.isClosed }) {
            existing.window?.makeKeyAndOrderFront(nil)
            return existing
        }
        let model = LibraryPropertiesModel(libraryID: id, app: app, dataSource: dataSource)
        let controller = LibraryPropertiesWindowController(model: model, environment: environment, host: host, folderPicker: folderPicker,
                                                           openPanels: openPanels)
        controller.onClose = { [weak self] closed in self?.libraryWindows.removeAll { $0 === closed } }
        libraryWindows.append(controller)
        controller.present()
        return controller
    }

    /// This Mac's Properties (PANE-162, `tools.aboutThisMac`).
    public func showAboutThisMac() {
        if let aboutThisMac, !aboutThisMac.isClosed {
            aboutThisMac.window?.makeKeyAndOrderFront(nil)
            return
        }
        let controller = AboutThisMacWindowController(app: app, environment: environment, dataSource: dataSource, host: host, openURL: openURL)
        aboutThisMac = controller
        controller.present()
    }
}
