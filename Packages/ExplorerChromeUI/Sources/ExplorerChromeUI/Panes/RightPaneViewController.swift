import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerPreview
import Foundation

/// What the trailing pane shows (PANE-069, PANE-081).
public nonisolated enum RightPaneMode: String, Hashable, Sendable {
    /// Nothing (the split item is collapsed).
    case none
    /// The details pane.
    case details
    /// The preview pane.
    case preview
    /// The details pane above the preview pane (`view.preview.showWithDetailsPane`).
    case stacked

    /// The mode of the settings: `ui.rightPane`, stacked with `view.preview.showWithDetailsPane`.
    public init(settings: AppSettings) {
        let pane = settings[AppSettings.Keys.uiRightPane]
        switch pane {
        case .none: self = .none
        case .details, .preview: self = settings[AppSettings.Keys.viewPreviewShowWithDetailsPane] ? .stacked : (pane == .details ? .details : .preview)
        }
    }

    /// Whether the preview pane is part of the mode.
    public var showsPreview: Bool { self == .preview || self == .stacked }
    /// Whether the details pane is part of the mode.
    public var showsDetails: Bool { self == .details || self == .stacked }
    /// The width range of the split item (details 220–600 pt, preview 220–900 pt).
    public var widthRange: ClosedRange<Double> { showsPreview ? 220...900 : 220...600 }
    /// The settings key of the remembered width.
    var widthKey: SettingKey<Double> { showsPreview ? AppSettings.Keys.uiPreviewPaneWidth : AppSettings.Keys.uiDetailsPaneWidth }
}

/// The root view of the trailing pane (the F6 stop "details/preview pane").
@MainActor
final class RightPaneRootView: NSView {
    nonisolated override var isFlipped: Bool { true }
}

/// The trailing split item's controller (PANE-069, PANE-081, the "preview pane host" of plan
/// §4.2): shows the details pane, the preview pane, or both stacked, and hands the active tab's
/// selection to the preview pane after the 100 ms debounce. It implements the preview pane's
/// delegate actions through the Model (open, reveal original, download, privacy settings,
/// Extract All, external links, focus back to the item list).
@MainActor
public final class RightPaneViewController: NSViewController, PreviewPaneDelegate {
    /// The window.
    public let windowModel: WindowModel
    let app: AppModel
    let dependencies: ChromeDependencies
    let activities: ChromeActivityCenter
    /// The mode shown.
    public private(set) var mode: RightPaneMode = .none
    /// The details pane, created on first use.
    public private(set) var details: DetailsPaneViewController?
    /// The preview pane, created on first use.
    public private(set) var preview: PreviewPaneViewController?
    private let stack = NSSplitView()
    private var tracker: ObservationTracker?
    private var settingsTracker: ObservationTracker?
    private var textScaleTracker: ObservationTracker?
    private var foreignProgressTracker: ObservationTracker?
    /// The item whose other-app progress the preview pane shows (MAC-G051).
    public private(set) var foreignProgressItem: FileItem?
    private let debounce: Debouncer
    /// The selection the preview pane shows.
    public private(set) var previewSelection: PreviewSelection = .none
    private var lastSelectionKey: [ItemID]?

    /// The selection debounce (PANE-081).
    public static let debounceDelay: TimeInterval = 0.1

    /// A pane host for a window.
    public init(windowModel: WindowModel, dependencies: ChromeDependencies, activities: ChromeActivityCenter = ChromeActivityCenter()) {
        self.windowModel = windowModel
        app = windowModel.app
        self.dependencies = dependencies
        self.activities = activities
        debounce = Debouncer(scheduler: windowModel.app.scheduler, delay: Self.debounceDelay)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        return nil
    }

    isolated deinit {
        tracker?.invalidate()
        settingsTracker?.invalidate()
        textScaleTracker?.invalidate()
        foreignProgressTracker?.invalidate()
        debounce.cancel()
    }

    public override func loadView() {
        let root = RightPaneRootView(frame: NSRect(x: 0, y: 0, width: 300, height: 500))
        root.setAccessibilityElement(true)
        root.setAccessibilityRole(.group)
        root.setAccessibilityIdentifier("rightPane")
        stack.isVertical = false
        stack.dividerStyle = .thin
        stack.frame = root.bounds
        stack.autoresizingMask = [.width, .height]
        root.addSubview(stack)
        view = root
    }

    // MARK: Mode

    /// Shows a mode (`.none` stops the panes).
    public func setMode(_ newMode: RightPaneMode) {
        guard newMode != mode || stack.subviews.isEmpty else { return }
        mode = newMode
        loadViewIfNeeded()
        for subview in stack.subviews { subview.removeFromSuperview() }
        for child in children { child.removeFromParent() }
        if newMode.showsDetails {
            let controller = details ?? DetailsPaneViewController(windowModel: windowModel, dependencies: dependencies, activities: activities)
            details = controller
            addChild(controller)
            stack.addArrangedSubview(controller.view)
        }
        if newMode.showsPreview {
            let controller = preview ?? makePreview()
            preview = controller
            addChild(controller)
            stack.addArrangedSubview(controller.view)
        }
        if newMode == .stacked { stack.setPosition(stack.bounds.height * 0.45, ofDividerAt: 0) }
        details?.setActive(newMode.showsDetails)
        if newMode.showsPreview {
            startFollowingSelection()
        } else {
            stopFollowingSelection()
            preview?.clear()
        }
        (view as? RightPaneRootView)?.setAccessibilityLabel(accessibilityLabel(for: newMode))
    }

    private func accessibilityLabel(for mode: RightPaneMode) -> String {
        switch mode {
        case .none: ""
        case .details: AccessibleControlLabel.detailsPane.label
        case .preview: AccessibleControlLabel.previewPane.label
        case .stacked: AccessibleControlLabel.detailsPane.label + ", " + AccessibleControlLabel.previewPane.label
        }
    }

    private func makePreview() -> PreviewPaneViewController {
        let controller = dependencies.previewPaneFactory?() ?? PreviewPaneViewController(registry: PreviewProviderRegistry(providers: []))
        controller.delegate = self
        controller.settings = Self.previewSettings(app.settings)
        // The preview's announcements ("Page 2 of 5") and failure reports (a wrong PDF password,
        // a font that cannot be installed) reach the app's AnnouncementCenter and UserFeedback
        // (A11Y-G020, A11Y-G121).
        controller.feedback = ChromePreviewFeedback.make(app: app, windowID: windowModel.id, key: "previewPane")
        // The app's text size (A11Y-G081), live: the state messages, labels and bars relayout.
        controller.textScale = textScaleFactor
        textScaleTracker?.invalidate()
        textScaleTracker = ObservationTracker.track { [weak self, weak controller] in
            guard let self else { return }
            let factor = self.textScaleFactor
            controller?.textScale = factor
        }
        // The bar's Cancel, Pause and Resume go to the publishing app (MAC-G051).
        controller.onForeignProgressAction = { [weak self] action in self?.performForeignProgressAction(action) }
        return controller
    }

    /// The app's text scale (1 without one).
    private var textScaleFactor: Double { dependencies.textScale?.factor ?? 1 }

    /// The preview settings of Appendix B §B.2.2.
    static func previewSettings(_ settings: AppSettings) -> PreviewSettings {
        PreviewSettings(showRichPreviews: settings[AppSettings.Keys.viewShowRichPreviews],
                        blockDownloadedWebFiles: settings[AppSettings.Keys.viewPreviewBlockDownloadedWebFiles],
                        folderContents: settings[AppSettings.Keys.viewPreviewFolderContents],
                        multipleSelection: settings[AppSettings.Keys.viewPreviewMultipleSelection],
                        networkAutoLoadLimitMB: settings[AppSettings.Keys.viewNetworkPreviewAutoLoadLimitMB])
    }

    // MARK: Selection (PANE-081)

    private func startFollowingSelection() {
        guard tracker == nil else { return }
        lastSelectionKey = nil
        tracker = ObservationTracker.track { [weak self] in self?.selectionChanged() }
        settingsTracker = ObservationTracker.track { [weak self] in
            guard let self, let preview = self.preview else { return }
            let settings = Self.previewSettings(self.app.settings)
            if preview.settings != settings { preview.settings = settings }
        }
        showSelectionNow()
    }

    private func stopFollowingSelection() {
        tracker?.invalidate()
        tracker = nil
        settingsTracker?.invalidate()
        settingsTracker = nil
        followForeignProgress(of: nil)
        debounce.cancel()
    }

    // MARK: Other apps' progress (MAC-G051)

    /// The item the preview shows: the selected item, or the focused one of a multiple
    /// selection; virtual items have no file another app could write.
    private func previewedFileItem() -> FileItem? {
        guard let tab = windowModel.activeTab else { return nil }
        let id: ItemID?
        switch previewSelection {
        case .none: id = nil
        case .single(let item): id = item.id
        case .multiple(_, let focused): id = focused?.id
        }
        guard let id else { return nil }
        return tab.selection.selectedItems.first { $0.id == id }
    }

    /// Shows another app's progress on the previewed item above the preview ("Being downloaded
    /// by another app (45%)" with Cancel and, when the publisher allows it, Pause/Resume) and
    /// follows it: the center's updates arrive at most 10 times a second; the bar goes when the
    /// publisher finishes. The pane drops the bar itself when another item is shown.
    private func followForeignProgress(of item: FileItem?) {
        foreignProgressTracker?.invalidate()
        foreignProgressTracker = nil
        foreignProgressItem = item
        guard let item, let preview else {
            preview?.foreignProgress = nil
            return
        }
        let center = app.foreignProgress
        foreignProgressTracker = ObservationTracker.track { [weak preview] in
            let progress = center.itemProgress(of: item)?.previewProgress
            preview?.foreignProgress = progress
        }
    }

    /// Forwards a button of the progress bar to the app that publishes the progress.
    func performForeignProgressAction(_ action: PreviewForeignProgressAction) {
        guard let item = foreignProgressItem else { return }
        switch action {
        case .cancel: app.foreignProgress.cancel(item)
        case .pause: app.foreignProgress.pause(item)
        case .resume: app.foreignProgress.resume(item)
        }
    }

    private func selectionChanged() {
        let tab = windowModel.activeTab
        _ = tab?.selection.revision
        _ = tab?.selection.focusedID
        _ = windowModel.activeTabID
        debounce.call { [weak self] in self?.showSelectionNow() }
    }

    /// Hands the selection to the preview pane now (after the debounce, and in tests); the pane
    /// cancels the running render first.
    public func showSelectionNow() {
        guard mode.showsPreview, let preview else { return }
        let selection = currentPreviewSelection()
        let key = Self.key(of: selection)
        guard key != lastSelectionKey else { return }
        lastSelectionKey = key
        previewSelection = selection
        preview.show(selection)
        followForeignProgress(of: previewedFileItem())
    }

    /// Re-renders the current selection (settings changed, Preview Anyway).
    public func reloadPreview() {
        lastSelectionKey = nil
        preview?.reload()
    }

    private static func key(of selection: PreviewSelection) -> [ItemID] {
        switch selection {
        case .none: []
        case .single(let item): [item.id]
        case .multiple(let count, let focused): [ItemID(rawValue: "multiple:\(count)")] + (focused.map { [$0.id] } ?? [])
        }
    }

    /// The preview selection of the active tab: the selected items in view order and the focused
    /// item (virtual items have nothing to preview).
    func currentPreviewSelection() -> PreviewSelection {
        guard let tab = windowModel.activeTab else { return .none }
        let items = tab.selection.selectedItems.filter { !VirtualItems.isVirtual($0) && $0.kind != .virtual }
        let previewItems = items.map(previewItem(for:))
        let focusedIndex = tab.selection.focusedID.flatMap { id in items.firstIndex { $0.id == id } }
        return PreviewSelection(items: previewItems, focusedIndex: focusedIndex)
    }

    /// The preview item of a listed item.
    func previewItem(for item: FileItem) -> PreviewItem {
        let volume = app.volumes.volume(containing: item.url)
        let isDataless: Bool = if case .cloudOnly? = item.cloudStatus { true } else { item.flags.contains(.dataless) }
        // An item of a list-only folder (r without x, NAV-G026) cannot be read: the pane says
        // why there is no preview and reads nothing.
        let isLimitedAccess = windowModel.activeTab.map(StatusBarView.isLimitedAccess) ?? false
        return PreviewItem(id: item.id, url: item.url, displayName: item.displayName, contentType: item.contentType, kind: item.kind, size: item.size,
                           modificationDate: item.dateModified, isDataless: isDataless,
                           cloudProviderName: isDataless ? app.cloudName(of: item.url.path(percentEncoded: false)) : nil,
                           isQuarantined: item.flags.contains(.quarantined) ? true : nil, volumeClass: volume?.volumeClass ?? .localFast,
                           linkTarget: item.linkTarget, isLimitedAccess: isLimitedAccess)
    }

    // MARK: Focus (F6, PANE-098)

    /// Moves keyboard focus into the pane: the preview content, else the details pane.
    @discardableResult
    public func focusContent() -> Bool {
        if mode.showsPreview, let preview, preview.focusContent() { return true }
        if mode.showsDetails, let details { return details.focusContent() }
        return false
    }

    /// Whether the first responder is inside the pane.
    public var containsFirstResponder: Bool {
        guard let window = view.window, let responder = window.firstResponder as? NSView else { return false }
        return responder === view || responder.isDescendant(of: view)
    }

    // MARK: PreviewPaneDelegate

    private var paneContext: CommandContext { app.dispatcher.context(for: windowModel, surface: .pane) }

    public func previewPane(_ pane: PreviewPaneViewController, open url: URL) {
        let openIntents = app.openIntents
        let window = windowModel
        Task { await openIntents.openFiles([url], window: window) }
    }

    public func previewPane(_ pane: PreviewPaneViewController, revealOriginalOf url: URL) {
        let context = paneContext
        let dispatcher = app.dispatcher
        Task { await dispatcher.perform(.fileOpenFileLocation, in: context) }
    }

    public func previewPane(_ pane: PreviewPaneViewController, download item: PreviewItem) {
        let context = paneContext
        let dispatcher = app.dispatcher
        Task { await dispatcher.perform(.cloudDownloadNow, in: context) }
    }

    public func previewPaneOpenPrivacySettings(_ pane: PreviewPaneViewController) {
        guard let tab = windowModel.activeTab else { return }
        Task { await tab.openPrivacySettings() }
    }

    public func previewPane(_ pane: PreviewPaneViewController, extractAll archiveURL: URL) {
        let context = paneContext
        let dispatcher = app.dispatcher
        Task { await dispatcher.perform(.archiveExtractAll, in: context) }
    }

    public func previewPane(_ pane: PreviewPaneViewController, openExternal url: URL) {
        let applications = app.services.applications
        Task { _ = await applications.openWithDefaultHandler(url) }
    }

    public func previewPaneReturnFocusToItemList(_ pane: PreviewPaneViewController) {
        windowModel.chrome?.focus(.content)
    }
}
