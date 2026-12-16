import AppKit
import ExplorerCore
import Foundation
import Quartz

/// The Quick Look panel as the controller uses it; ``SystemQuickLookPanel`` wraps
/// `QLPreviewPanel.shared()`, tests inject a fake.
@MainActor
public protocol QuickLookPanelProtocol: AnyObject {
    var isVisible: Bool { get }
    var dataSource: (any QLPreviewPanelDataSource)? { get set }
    var delegate: (any QLPreviewPanelDelegate)? { get set }
    var currentPreviewItemIndex: Int { get set }
    var displayState: Any? { get set }
    var isInFullScreenMode: Bool { get }
    /// Called before (`true`) and after (`false`) `currentPreviewItemIndex` changes.
    var onCurrentIndexChange: ((_ isPrior: Bool) -> Void)? { get set }
    func reloadData()
    func refreshCurrentPreviewItem()
    func updateController()
    func makeKeyAndOrderFront(_ sender: Any?)
    func orderOut(_ sender: Any?)
    @discardableResult func enterFullScreen() -> Bool
    func exitFullScreen()
    /// Whether `window` is the panel's window (key events the panel receives, MAC-G005).
    func isPanelWindow(_ window: NSWindow?) -> Bool
}

public extension QuickLookPanelProtocol {
    func isPanelWindow(_ window: NSWindow?) -> Bool { false }
}

/// `QLPreviewPanel.shared()` (one instance per app, not subclassed).
@MainActor
public final class SystemQuickLookPanel: QuickLookPanelProtocol {
    /// The wrapped system panel.
    public let panel: QLPreviewPanel
    /// Called before (`true`) and after (`false`) the panel's current item changes (KVO).
    public var onCurrentIndexChange: ((Bool) -> Void)?
    private var observation: NSKeyValueObservation?

    /// Wraps a panel and observes its current index.
    public init(_ panel: QLPreviewPanel) {
        self.panel = panel
        observation = panel.observe(\.currentPreviewItemIndex, options: [.prior]) { [weak self] _, change in
            let prior = change.isPrior
            MainActor.assumeIsolated { self?.onCurrentIndexChange?(prior) }
        }
    }

    /// The shared panel; `nil` when Quick Look is unavailable.
    public static func shared() -> SystemQuickLookPanel? {
        QLPreviewPanel.shared().map(SystemQuickLookPanel.init)
    }

    /// Whether the shared panel was created already (without creating it).
    public static var exists: Bool { QLPreviewPanel.sharedPreviewPanelExists() }

    public var isVisible: Bool { panel.isVisible }
    public var dataSource: (any QLPreviewPanelDataSource)? {
        get { panel.dataSource }
        set { panel.dataSource = newValue }
    }
    public var delegate: (any QLPreviewPanelDelegate)? {
        get { panel.delegate as? any QLPreviewPanelDelegate }
        set { panel.delegate = newValue }
    }
    public var currentPreviewItemIndex: Int {
        get { panel.currentPreviewItemIndex }
        set { panel.currentPreviewItemIndex = newValue }
    }
    public var displayState: Any? {
        get { panel.displayState }
        set { panel.displayState = newValue }
    }
    public var isInFullScreenMode: Bool { panel.isInFullScreenMode }
    public func reloadData() { panel.reloadData() }
    public func refreshCurrentPreviewItem() { panel.refreshCurrentPreviewItem() }
    public func updateController() { panel.updateController() }
    public func makeKeyAndOrderFront(_ sender: Any?) { panel.makeKeyAndOrderFront(sender) }
    public func orderOut(_ sender: Any?) { panel.orderOut(sender) }
    @discardableResult public func enterFullScreen() -> Bool { panel.enterFullScreenMode(nil, withOptions: nil) }
    public func exitFullScreen() { panel.exitFullScreenMode(options: nil) }
    public func isPanelWindow(_ window: NSWindow?) -> Bool { window === panel }
}

/// The surface that controls the panel (BrowserViewController, NavigationPaneViewController):
/// keyboard forwarding (MAC-G003), zoom transitions (MAC-G004) and selection sync. Every
/// method has a default.
@MainActor
public protocol QuickLookPanelHost: AnyObject {
    /// The panel shows another item: move the view's focus or selection to it (MAC-G003).
    func quickLookPanel(_ controller: QuickLookPanelController, didShow item: QuickLookItem, at index: Int)
    /// A key event the panel did not handle; return `true` when the view handled it (MAC-G003).
    func quickLookPanel(_ controller: QuickLookPanelController, handle event: NSEvent) -> Bool
    /// The icon rectangle of the item in screen coordinates, `.zero` for a fade (MAC-G004).
    func quickLookPanel(_ controller: QuickLookPanelController, sourceFrameOnScreenFor item: QuickLookItem) -> NSRect
    /// The image the zoom starts from and its content rectangle.
    func quickLookPanel(_ controller: QuickLookPanelController, transitionImageFor item: QuickLookItem, contentRect: inout NSRect) -> NSImage?
    /// The panel closed: restore the first responder on the last previewed item (A11Y-G017).
    func quickLookPanelDidClose(_ controller: QuickLookPanelController, lastItem: QuickLookItem?)
}

public extension QuickLookPanelHost {
    func quickLookPanel(_ controller: QuickLookPanelController, didShow item: QuickLookItem, at index: Int) {}
    func quickLookPanel(_ controller: QuickLookPanelController, handle event: NSEvent) -> Bool { false }
    func quickLookPanel(_ controller: QuickLookPanelController, sourceFrameOnScreenFor item: QuickLookItem) -> NSRect { .zero }
    func quickLookPanel(_ controller: QuickLookPanelController, transitionImageFor item: QuickLookItem, contentRect: inout NSRect) -> NSImage? { nil }
    func quickLookPanelDidClose(_ controller: QuickLookPanelController, lastItem: QuickLookItem?) {}
}

/// Controls the system Quick Look panel for one surface (one per tab and one for the
/// navigation pane): MAC-G001, MAC-G002, MAC-G006, MAC-G007, A11Y-G017.
///
/// The surface implements `acceptsPreviewPanelControl(_:)` (true while it is first responder
/// or its ancestor) and forwards `beginPreviewPanelControl(_:)` / `endPreviewPanelControl(_:)`
/// to ``takeControl(of:)`` / ``releaseControl(of:)``. Only the controller in control mutates the panel; the others keep
/// their snapshots for the moment they get control.
@MainActor
public final class QuickLookPanelController: NSObject, QLPreviewPanelDelegate {
    /// Posted before the panel shows an item; `userInfo[urlKey]` is its URL (MAC-G011: the
    /// preview pane pauses its player for that URL).
    public nonisolated static let willShowItemNotification = Notification.Name("de.macexplorer.preview.quickLookWillShowItem")
    /// The `userInfo` key of the URL in ``willShowItemNotification``.
    public nonisolated static let urlKey = "url"

    /// The items the panel shows (the surface's snapshot).
    public let dataSource: QuickLookDataSource
    /// The controlling surface (weak).
    public weak var host: (any QuickLookPanelHost)?
    /// Reduce Motion (zoom or fade).
    public let conditions: PreviewSystemConditions
    private let panelProvider: @MainActor () -> (any QuickLookPanelProtocol)?
    private var panel: (any QuickLookPanelProtocol)?
    /// Whether this controller controls the panel (between begin and end).
    public private(set) var hasControl = false
    /// The index shown last (display states, announcements).
    public private(set) var currentIndex: Int?
    private var reloadScheduled = false
    /// Open the panel in full screen as soon as control is gained.
    private var pendingFullScreen = false
    /// The number of coalesced reloads performed (tests: at most one per run-loop turn).
    public private(set) var reloadCount = 0
    /// The last accessibility announcement (tests).
    public private(set) var lastAnnouncement: String?
    /// The app's announcements (A11Y-G020): the surface connects it to `AnnouncementCenter`, so
    /// "%@, %lld of %lld" passes its gate, throttle and accessibility log. The panel is the key
    /// window while it shows, so the surface announces with the global scope.
    public var feedback: PreviewFeedback = .none
    /// Intercepts ⌘W while the panel is key, before the main menu's Close Tab sees it (MAC-G005).
    private var keyMonitor: Any?

    /// Creates the controller of one surface; `panelProvider` returns the shared system panel
    /// (tests inject a fake).
    public init(dataSource: QuickLookDataSource = QuickLookDataSource(), conditions: PreviewSystemConditions = .live,
                panelProvider: @escaping @MainActor () -> (any QuickLookPanelProtocol)? = { SystemQuickLookPanel.shared() }) {
        self.dataSource = dataSource
        self.conditions = conditions
        self.panelProvider = panelProvider
        super.init()
    }

    isolated deinit {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
    }

    private func resolvedPanel() -> (any QuickLookPanelProtocol)? {
        if let panel { return panel }
        panel = panelProvider()
        return panel
    }

    /// Whether the panel is visible.
    public var isPanelVisible: Bool { panel?.isVisible ?? false }

    /// The item the panel shows.
    public var currentItem: QuickLookItem? {
        guard let snapshot = dataSource.snapshot, let currentIndex, snapshot.items.indices.contains(currentIndex) else { return nil }
        return snapshot.items[currentIndex]
    }

    // MARK: - Commands

    /// `file.quickLook` (MAC-G001): open → close, closed → open with the snapshot. Returns
    /// `false` when nothing can be previewed (the caller beeps, MAC-G002).
    @discardableResult
    public func toggle(snapshot: QuickLookSnapshot?) -> Bool {
        if let panel, panel.isVisible {
            close()
            return true
        }
        return open(snapshot: snapshot, fullScreen: false)
    }

    /// Opens the panel (`file.quickLookFullScreen` with `fullScreen`, MAC-G006). A visible
    /// panel switches to full screen.
    @discardableResult
    public func open(snapshot: QuickLookSnapshot?, fullScreen: Bool) -> Bool {
        guard let snapshot, !snapshot.items.isEmpty, let panel = resolvedPanel() else { return false }
        dataSource.setSnapshot(snapshot)
        currentIndex = snapshot.startIndex
        if panel.isVisible, hasControl {
            panel.reloadData()
            panel.currentPreviewItemIndex = snapshot.startIndex
            if fullScreen, !panel.isInFullScreenMode { panel.enterFullScreen() }
            return true
        }
        pendingFullScreen = fullScreen
        if fullScreen {
            // Goes straight to full screen when the panel is not yet visible.
            panel.enterFullScreen()
        } else {
            panel.makeKeyAndOrderFront(nil)
        }
        if hasControl { applySnapshotToPanel() }
        return true
    }

    /// Closes the panel.
    public func close() {
        guard let panel else { return }
        storeDisplayState()
        if panel.isInFullScreenMode { panel.exitFullScreen() }
        panel.orderOut(nil)
    }

    // MARK: - Control (called by the surface)

    /// Called from the surface's `beginPreviewPanelControl(_:)`.
    public func takeControl(of panel: QLPreviewPanel) {
        if let existing = self.panel as? SystemQuickLookPanel, existing.panel === panel {
            begin(existing)
        } else {
            begin(SystemQuickLookPanel(panel))
        }
    }

    /// Called from the surface's `endPreviewPanelControl(_:)`.
    public func releaseControl(of panel: QLPreviewPanel) {
        end()
    }

    /// Takes control of a panel.
    public func begin(_ panel: any QuickLookPanelProtocol) {
        self.panel = panel
        hasControl = true
        panel.dataSource = dataSource
        panel.delegate = self
        panel.onCurrentIndexChange = { [weak self] isPrior in self?.panelIndexChanged(isPrior: isPrior) }
        installKeyMonitor()
        applySnapshotToPanel()
    }

    /// Gives up control; the surface's first responder and VoiceOver focus return to the last
    /// previewed item (A11Y-G017).
    public func end() {
        guard hasControl, let panel else { return }
        storeDisplayState()
        let last = currentItem
        panel.onCurrentIndexChange = nil
        if panel.dataSource === dataSource { panel.dataSource = nil }
        if panel.delegate === self { panel.delegate = nil }
        hasControl = false
        pendingFullScreen = false
        removeKeyMonitor()
        host?.quickLookPanelDidClose(self, lastItem: last)
    }

    // MARK: - Close keys (MAC-G005)

    /// Whether the panel is open and controlled by this surface (the key monitor is installed).
    var isInterceptingKeys: Bool { keyMonitor != nil }

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.handleKeyEquivalent(event) else { return event }
            return nil
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    /// ⌘W while the panel is the key window closes the panel. It is handled before the main
    /// menu sees the chord, so the menu's Close Tab (⌘W) never closes the tab behind the panel.
    func handleKeyEquivalent(_ event: NSEvent) -> Bool {
        guard hasControl, event.type == .keyDown, let panel, panel.isVisible, panel.isPanelWindow(event.window),
              Self.isCloseChord(event) else { return false }
        close()
        return true
    }

    /// ⌘W (layout independent: the character, not the key position).
    static func isCloseChord(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .function, .numericPad])
        return modifiers == .command && event.charactersIgnoringModifiers?.lowercased() == "w"
    }

    private func applySnapshotToPanel() {
        guard hasControl, let panel else { return }
        panel.reloadData()
        if let snapshot = dataSource.snapshot, !snapshot.items.isEmpty {
            let index = min(currentIndex ?? snapshot.startIndex, snapshot.items.count - 1)
            panel.currentPreviewItemIndex = index
            currentIndex = index
            announceCurrentItem()
            notifyWillShow()
        }
        if pendingFullScreen, !panel.isInFullScreenMode { panel.enterFullScreen() }
        pendingFullScreen = false
    }

    // MARK: - Updates (MAC-G003, MAC-G007)

    /// The surface's selection or visible items changed. Rule 1: in the selection model an
    /// empty selection closes the panel; the folder and collection models stay open while
    /// items remain. Reloads are coalesced to one per run-loop turn.
    public func selectionDidChange(_ snapshot: QuickLookSnapshot?) {
        guard hasControl, let panel, panel.isVisible else {
            if !hasControl { dataSource.setSnapshot(snapshot) }
            return
        }
        guard let snapshot, !snapshot.items.isEmpty else {
            dataSource.setSnapshot(nil)
            close()
            return
        }
        dataSource.setSnapshot(snapshot)
        currentIndex = snapshot.startIndex
        scheduleReload()
    }

    private func scheduleReload() {
        guard !reloadScheduled else { return }
        reloadScheduled = true
        RunLoop.main.perform { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.reloadScheduled = false
                self.reloadCount += 1
                self.applySnapshotToPanel()
            }
        }
    }

    /// Performs a pending coalesced reload now (tests).
    public func flushPendingReload() {
        guard reloadScheduled else { return }
        reloadScheduled = false
        reloadCount += 1
        applySnapshotToPanel()
    }

    /// Rule 2/3: the new tab or window has an empty selection, or rule 7: the controlling tab
    /// navigated to another location. The panel closes.
    public func controllingSurfaceDidNavigate() {
        guard hasControl else { return }
        dataSource.setSnapshot(nil)
        close()
    }

    /// Rule 4: the controlling tab or window closes. The panel closes unless another surface
    /// takes control when the panel re-finds its controller.
    public func surfaceWillClose() {
        guard hasControl, let panel else { return }
        end()
        panel.updateController()
        if panel.dataSource == nil { panel.orderOut(nil) }
    }

    /// Rule 6: an item was renamed; the snapshot is rebuilt and the index kept.
    public func itemRenamed(_ itemID: ItemID, to newItem: QuickLookItem) {
        guard var snapshot = dataSource.snapshot, let index = snapshot.index(of: itemID) else { return }
        snapshot.items[index] = newItem
        dataSource.setSnapshot(snapshot)
        if hasControl, isPanelVisible {
            panel?.reloadData()
            if let currentIndex { panel?.currentPreviewItemIndex = currentIndex }
        }
    }

    /// Rule 6: items were deleted; they leave the snapshot, and the panel closes when nothing
    /// remains.
    public func itemsDeleted(_ itemIDs: Set<ItemID>) {
        guard var snapshot = dataSource.snapshot else { return }
        let currentID = currentItem?.itemID
        snapshot.items.removeAll { itemIDs.contains($0.itemID) }
        guard !snapshot.items.isEmpty else {
            dataSource.setSnapshot(nil)
            close()
            return
        }
        let index = currentID.flatMap { snapshot.index(of: $0) } ?? min(currentIndex ?? 0, snapshot.items.count - 1)
        snapshot = QuickLookSnapshot(items: snapshot.items, startIndex: index, model: snapshot.model)
        dataSource.setSnapshot(snapshot)
        currentIndex = index
        if hasControl, isPanelVisible { applySnapshotToPanel() }
    }

    /// Rule 6: the current file's content changed on disk (`DirectoryWatcher`).
    public func itemContentChanged(_ url: URL) {
        guard hasControl, isPanelVisible, currentItem?.url?.standardizedFileURL == url.standardizedFileURL else { return }
        panel?.refreshCurrentPreviewItem()
    }

    /// Rule 6: a volume will unmount; the panel closes before the handler returns if it shows
    /// anything on it, so Quick Look holds no file open.
    public func volumeWillUnmount(_ mountPoint: URL) {
        let prefix = mountPoint.standardizedFileURL.path.hasSuffix("/") ? mountPoint.standardizedFileURL.path : mountPoint.standardizedFileURL.path + "/"
        guard let snapshot = dataSource.snapshot,
              snapshot.items.contains(where: { $0.url.map { $0.standardizedFileURL.path.hasPrefix(prefix) } ?? false }) else { return }
        dataSource.setSnapshot(nil)
        close()
        if hasControl { end() }
    }

    // MARK: - Index changes

    private func panelIndexChanged(isPrior: Bool) {
        guard hasControl, let panel else { return }
        if isPrior {
            storeDisplayState()
            return
        }
        let index = panel.currentPreviewItemIndex
        guard index != currentIndex, let snapshot = dataSource.snapshot, snapshot.items.indices.contains(index) else { return }
        currentIndex = index
        notifyWillShow()
        announceCurrentItem()
        host?.quickLookPanel(self, didShow: snapshot.items[index], at: index)
    }

    private func storeDisplayState() {
        guard let panel, hasControl, let item = currentItem else { return }
        dataSource.storeDisplayState(panel.displayState, for: item.url)
    }

    private func notifyWillShow() {
        guard let url = currentItem?.url else { return }
        NotificationCenter.default.post(name: Self.willShowItemNotification, object: self, userInfo: [Self.urlKey: url])
    }

    /// "%@, %lld of %lld" at medium priority (MAC-G012, A11Y-G017).
    private func announceCurrentItem() {
        guard let item = currentItem, let snapshot = dataSource.snapshot, let currentIndex else { return }
        let text = loc("quickLook.announcement \(item.title) \(currentIndex + 1) \(snapshot.items.count)")
        lastAnnouncement = text
        feedback.announce(text, .medium)
    }

    // MARK: - QLPreviewPanelDelegate

    public nonisolated func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        // The panel calls its delegate on the main thread.
        nonisolated(unsafe) let event = event
        return MainActor.assumeIsolated { handle(event) }
    }

    /// The panel did not handle a key: ⎋ leaves full screen and closes (MAC-G006), Space and ⌘W
    /// close (MAC-G005), everything else goes to the view (MAC-G003).
    func handle(_ event: NSEvent?) -> Bool {
        guard let event, event.type == .keyDown else { return false }
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if event.keyCode == 53 || (event.keyCode == 49 && modifiers.isEmpty) || Self.isCloseChord(event) {
            close()
            return true
        }
        return host?.quickLookPanel(self, handle: event) ?? false
    }

    public nonisolated func previewPanel(_ panel: QLPreviewPanel!, sourceFrameOnScreenFor item: (any QLPreviewItem)!) -> NSRect {
        let itemID = (item as? PreviewEntry)?.itemID
        return MainActor.assumeIsolated { sourceFrame(for: itemID) }
    }

    /// The zoom origin; `.zero` (fade) with Reduce Motion (MAC-G004, A11Y-G017).
    func sourceFrame(for itemID: ItemID?) -> NSRect {
        guard !conditions.reduceMotion(), let itemID, let item = dataSource.snapshot?.items.first(where: { $0.itemID == itemID }) else { return .zero }
        return host?.quickLookPanel(self, sourceFrameOnScreenFor: item) ?? .zero
    }

    public nonisolated func previewPanel(_ panel: QLPreviewPanel!, transitionImageFor item: (any QLPreviewItem)!,
                                         contentRect: UnsafeMutablePointer<NSRect>!) -> Any! {
        let itemID = (item as? PreviewEntry)?.itemID
        nonisolated(unsafe) let contentRect = contentRect
        let box = MainActor.assumeIsolated { () -> UncheckedSendableBox<NSImage?> in
            guard let itemID, let entry = dataSource.snapshot?.items.first(where: { $0.itemID == itemID }) else { return UncheckedSendableBox(nil) }
            var rect = contentRect?.pointee ?? .zero
            let image = host?.quickLookPanel(self, transitionImageFor: entry, contentRect: &rect)
            contentRect?.pointee = rect
            return UncheckedSendableBox(image)
        }
        return box.value
    }

    // MARK: - Menu titles (MAC-G001)

    /// "Quick Look", "Quick Look “report.pdf”", "Quick Look 3 Items" (German „Übersicht …“).
    public static func menuTitle(selectionCount: Int, singleName: String?) -> String {
        guard let descriptor = CommandCatalog.descriptor(for: .fileQuickLook) else { return CommandCatalog.title(of: .fileQuickLook) }
        if selectionCount == 1, let singleName { return descriptor.title(name: singleName) }
        if selectionCount > 1 { return descriptor.title(count: selectionCount) }
        return descriptor.title
    }
}
