import AppKit
import ExplorerCore
import ExplorerModel
import SwiftUI

/// The Settings window (⌘,, VIEW-097, Appendix B §B.1): toolbar-style tabs with SF Symbols (the
/// macOS settings convention), each tab a grouped SwiftUI form built from ``SettingsLayout``.
///
/// - Every control writes its key at once (no OK / Cancel / Apply); Edit ▸ Undo reverts the last
///   changes and the last Restore Defaults while the window is key (the window's undo manager is
///   ``SettingsModel/undoManager``).
/// - The window title is the selected tab's name; the tab is remembered in
///   `ui.settingsWindow.selectedTab` (B.3.1).
/// - Alerts of the window (Restore Defaults, the preset switch, Replace …) are sheets on it.
/// - The `System` rows re-read macOS whenever the window appears and when MacExplorer becomes
///   active (§B.0.2).
public final class SettingsWindowController: NSObject, NSWindowDelegate {
    /// The fixed content width (§B.1.1).
    public static let contentWidth: CGFloat = 720
    /// The largest share of the screen height a tab uses before its form scrolls.
    public static let maximumScreenShare: CGFloat = 0.8

    /// The model.
    public let model: SettingsModel
    /// The Keyboard tab's shortcut editor.
    public let keyboard: KeyboardSettingsModel
    /// The Navigation tab's tag registry editor.
    public let tags: TagSettingsModel
    /// The window.
    public let window: NSWindow
    /// The tab view controller (toolbar style).
    public let tabController: NSTabViewController
    /// The alert shown last (tests answer through it).
    public private(set) var currentAlert: AlertDialog?
    private let dialogEnvironment: DialogEnvironment
    private let host: any DialogPresentationHost
    private let presenter: any WindowPresenting
    private var activationObserver: (any NSObjectProtocol)?
    private var isSelectingProgrammatically = false

    /// A Settings window over `app`. Alerts go through `host` as sheets on the window.
    public init(app: AppModel, environment: SettingsEnvironment, dialogEnvironment: DialogEnvironment, host: any DialogPresentationHost,
                presenter: any WindowPresenting = AppKitWindowPresenter()) {
        model = SettingsModel(app: app, environment: environment)
        model.textScaling = dialogEnvironment.textScaling
        keyboard = KeyboardSettingsModel(settings: model)
        tags = TagSettingsModel(settings: model)
        self.dialogEnvironment = dialogEnvironment
        self.host = host
        self.presenter = presenter
        let tabs = SettingsTabViewController()
        tabs.tabStyle = .toolbar
        tabs.canPropagateSelectedChildViewControllerTitle = true
        tabController = tabs
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: Self.contentWidth, height: 480), styleMask: [.titled, .closable, .miniaturizable],
                          backing: .buffered, defer: true)
        super.init()
        let models = SettingsModels(settings: model, keyboard: keyboard, tags: tags)
        for tab in SettingsTab.allCases {
            let hosting = NSHostingController(rootView: SettingsTabView(models: models, tab: tab))
            hosting.title = tab.title
            hosting.sizingOptions = []
            hosting.preferredContentSize = NSSize(width: Self.contentWidth, height: Self.height(for: tab, model: model))
            let item = NSTabViewItem(viewController: hosting)
            item.identifier = tab.rawValue
            item.label = tab.title
            item.image = NSImage(systemSymbolName: tab.symbolName, accessibilityDescription: tab.title)
            tabs.addTabViewItem(item)
        }
        tabs.onSelect = { [weak self] identifier in self?.tabSelected(identifier) }
        // Reduce Motion: the tab switch resizes without the cross-fade.
        tabs.transitionOptions = model.reducesMotion ? [.allowUserInteraction] : [.crossfade, .allowUserInteraction]
        window.contentViewController = tabs
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.toolbarStyle = .preference
        window.setAccessibilityIdentifier("settings.window")
        environment.presentAlert = { [weak self] content in
            guard let self else { return AlertResult(buttonID: content.escapeID ?? "") }
            return await self.presentAlert(content)
        }
        if let panels = environment.panels as? SystemSettingsPanels {
            panels.parentWindow = { [weak self] in self?.window }
        }
        select(app.settings[AppSettings.Keys.uiSettingsWindowSelectedTab], remember: false)
    }

    isolated deinit {
        if let activationObserver { NotificationCenter.default.removeObserver(activationObserver) }
    }

    // MARK: Showing

    /// Whether the window is on screen.
    public var isShown: Bool { presenter.isVisible(window) }

    /// Shows the window on `tab` (`nil` = the last selected tab) and highlights `section`
    /// (`<tab>.<section>`, the deep links of §B.1.2), and for a moment one of its rows (PAL-005).
    public func show(tab: SettingsTab? = nil, section: String? = nil, row: String? = nil) {
        if let tab { select(tab) }
        model.highlightedSection = section
        model.highlight(row: row)
        if !isShown {
            window.center()
            startObservingActivation()
        }
        presenter.orderFront(window, makeKey: true)
        Task { await model.refreshSystemState() }
    }

    /// Closes the window.
    public func close() {
        presenter.orderOut(window)
        stopObservingActivation()
    }

    /// Opts into frame autosave (the app; tests keep the defaults of the test runner untouched).
    public func enableFrameAutosave() {
        window.setFrameAutosaveName("MacExplorer Settings")
    }

    // MARK: Tabs

    /// The selected tab.
    public var selectedTab: SettingsTab {
        let index = tabController.selectedTabViewItemIndex
        guard tabController.tabViewItems.indices.contains(index),
              let raw = tabController.tabViewItems[index].identifier as? String, let tab = SettingsTab(rawValue: raw) else { return .general }
        return tab
    }

    /// The tab identifiers in toolbar order (tests, VIEW-097).
    public var tabTitles: [String] { tabController.tabViewItems.map(\.label) }

    /// Selects a tab; the choice is remembered unless `remember` is false.
    public func select(_ tab: SettingsTab, remember: Bool = true) {
        guard let index = tabController.tabViewItems.firstIndex(where: { ($0.identifier as? String) == tab.rawValue }) else { return }
        isSelectingProgrammatically = !remember
        tabController.selectedTabViewItemIndex = index
        isSelectingProgrammatically = false
        window.title = tab.title
        fitWindow(to: tab)
        if remember { rememberTab(tab) }
    }

    private func tabSelected(_ identifier: String) {
        guard let tab = SettingsTab(rawValue: identifier) else { return }
        window.title = tab.title
        if !isSelectingProgrammatically { rememberTab(tab) }
        model.environment.announce(tab.title)
    }

    private func rememberTab(_ tab: SettingsTab) {
        let key = AppSettings.Keys.uiSettingsWindowSelectedTab
        guard model.app.settings[key] != tab else { return }
        _ = model.app.stores.settings.set(tab, for: key)
    }

    private func fitWindow(to tab: SettingsTab) {
        let size = NSSize(width: Self.contentWidth, height: Self.height(for: tab, model: model))
        guard window.contentRect(forFrameRect: window.frame).size != size else { return }
        window.setContentSize(size)
    }

    /// The content height of a tab: its estimated form height, at most 80 % of the screen.
    static func height(for tab: SettingsTab, model: SettingsModel) -> CGFloat {
        let screen = NSScreen.main?.visibleFrame.height ?? 900
        let sections = model.sections(for: tab)
        var height: CGFloat = 52 + 40
        for section in sections {
            height += section.title == nil ? 16 : 44
            if section.footnoteKey != nil { height += 30 }
            for row in section.rows where model.isVisible(row) { height += rowHeight(row) }
        }
        return min(max(height, 320), (screen * maximumScreenShare).rounded())
    }

    private static func rowHeight(_ row: SettingsRow) -> CGFloat {
        let helpLines: CGFloat = row.key.flatMap(SettingsStrings.help(for:)) == nil ? 0 : 16
        switch row.control {
        case .toggle, .invertedToggle, .popUp, .number: return 36 + helpLines
        case .radio:
            let count = row.key.map { SettingsStrings.valueOrder[$0]?.count ?? 2 } ?? 2
            return 16 + CGFloat(count) * 22 + helpLines
        case .custom(let custom):
            switch custom {
            case .shortcutEditor: return 480
            case .tags: return 280
            case .maintenance: return 240
            case .contentTypes, .hiddenContextMenuCommands: return 230
            case .contextMenuPreview: return 360
            case .indexTable, .nameIndexLocations, .gitRepositories, .galleryCollection: return 170
            case .trashVolumes, .cloudSpace, .homeSections, .navigationSections, .editors, .aiActions, .quickActions, .driveLetters: return 150
            case .folderViews, .defaultFileManager, .columnFillWeights: return 100
            default: return 44
            }
        }
    }

    // MARK: Alerts

    /// Shows an alert as a sheet on the window (app-modal while the window is hidden).
    func presentAlert(_ content: AlertContent) async -> AlertResult {
        let placement: DialogPlacement = presenter.isVisible(window) ? .sheet(parent: window) : .applicationModal
        return await AlertRunner.run(content, environment: dialogEnvironment, host: host, placement: placement) { [weak self] dialog in
            self?.currentAlert = dialog
        }
    }

    // MARK: Activation

    private func startObservingActivation() {
        guard activationObserver == nil else { return }
        activationObserver = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                Task { await self.model.refreshSystemState() }
            }
        }
    }

    private func stopObservingActivation() {
        if let activationObserver { NotificationCenter.default.removeObserver(activationObserver) }
        activationObserver = nil
    }

    // MARK: NSWindowDelegate

    public func windowWillReturnUndoManager(_ window: NSWindow) -> UndoManager? { model.undoManager }

    public func windowWillClose(_ notification: Notification) {
        stopObservingActivation()
        model.highlightedSection = nil
        model.highlight(row: nil)
    }
}

/// The tab view controller of the Settings window: reports selection changes.
final class SettingsTabViewController: NSTabViewController {
    /// Called with the identifier of the selected tab.
    var onSelect: ((String) -> Void)?

    override func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
        super.tabView(tabView, didSelect: tabViewItem)
        if let identifier = tabViewItem?.identifier as? String { onSelect?(identifier) }
    }
}
