import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerPreview
import ExplorerTestSupport
import Foundation
import Quartz
import Testing
@testable import ExplorerBrowserUI

/// A scroller style the tests switch (A11Y-G102).
@MainActor
final class FixedScrollerSource: ScrollerStyleObserver.Source {
    var style: NSScroller.Style
    init(_ style: NSScroller.Style) { self.style = style }
    func preferredStyle() -> NSScroller.Style { style }
    func jumpsToClickedSpot() -> Bool { false }
}

/// An accessibility source with settable values.
@MainActor
final class FakeAccessibilitySource: AccessibilityEnvironment.Source {
    var current: AccessibilityEnvironment.Snapshot
    private var handler: (@MainActor () -> Void)?

    init(_ snapshot: AccessibilityEnvironment.Snapshot = .standard) {
        current = snapshot
    }

    func snapshot() -> AccessibilityEnvironment.Snapshot { current }

    func observeChanges(_ handler: @escaping @MainActor () -> Void) -> AnyObject {
        self.handler = handler
        return self
    }

    func change(_ update: (inout AccessibilityEnvironment.Snapshot) -> Void) {
        update(&current)
        handler?()
    }
}

/// Records context menus instead of tracking them.
@MainActor
final class RecordingMenuPopper: ContextMenuPresenter.MenuPopping {
    private(set) var menus: [NSMenu] = []
    private(set) var keyboardLocations: [NSPoint] = []
    /// Whether each keyboard-opened menu highlighted its first item (A11Y-G045).
    private(set) var highlightedFirstItem: [Bool] = []
    /// The views keyboard-opened menus were positioned in.
    private(set) var keyboardViews: [NSView] = []

    func popUpContextMenu(_ menu: NSMenu, with event: NSEvent, for view: NSView) {
        menus.append(menu)
    }

    func popUp(_ menu: NSMenu, at location: NSPoint, in view: NSView, highlightsFirstItem: Bool) {
        menus.append(menu)
        keyboardLocations.append(location)
        highlightedFirstItem.append(highlightsFirstItem)
        keyboardViews.append(view)
    }

    var lastMenu: NSMenu? { menus.last }
}

/// A Quick Look panel that records calls.
@MainActor
final class FakeQuickLookPanel: QuickLookPanelProtocol {
    var isVisible = false
    var dataSource: (any QLPreviewPanelDataSource)?
    var delegate: (any QLPreviewPanelDelegate)?
    var currentPreviewItemIndex = 0
    var displayState: Any?
    var isInFullScreenMode = false
    var onCurrentIndexChange: ((Bool) -> Void)?
    private(set) var reloads = 0
    /// How often the current item was refreshed (its file changed, MAC-G001).
    private(set) var refreshes = 0
    /// How often the panel looked for its controller again (MAC-G001).
    private(set) var controllerUpdates = 0

    func reloadData() { reloads += 1 }
    func refreshCurrentPreviewItem() { refreshes += 1 }
    func updateController() { controllerUpdates += 1 }
    func makeKeyAndOrderFront(_ sender: Any?) { isVisible = true }
    func orderOut(_ sender: Any?) { isVisible = false }
    func enterFullScreen() -> Bool {
        isInFullScreenMode = true
        isVisible = true
        return true
    }
    func exitFullScreen() { isInFullScreenMode = false }
}

/// Decides application drops from a table.
@MainActor
final class FakeDropValidator: ApplicationDropValidating {
    var accepts = true
    func canOpen(_ urls: [URL], with application: URL) -> Bool { accepts }
}

/// Records performed commands of chosen IDs.
@MainActor
final class CommandRecorder {
    var performed: [(CommandID, CommandContext)] = []
    var result: CommandResult = .performed

    var commands: [CommandID] { performed.map(\.0) }
}

/// An app model over fakes with an offscreen browser window (never shown), stores in a
/// temporary folder and a private pasteboard. Paths of the fake file system live under ``root``.
@MainActor
final class BrowserFixture {
    let temp: TemporaryDirectory
    let testPasteboard: TestPasteboard
    let fakes: FakeServices
    let app: AppModel
    let dialogs = RecordingDialogPresenter()
    let accessibilitySource: FakeAccessibilitySource
    let accessibility: AccessibilityEnvironment
    let popper = RecordingMenuPopper()
    let panel = FakeQuickLookPanel()
    let dropValidator = FakeDropValidator()
    let environment: BrowserEnvironment
    /// *Show scroll bars* as the views see it (overlay by default, whatever the Mac's setting).
    let scrollerSource = FixedScrollerSource(.overlay)
    let root: String
    private(set) var window: WindowModel?
    private(set) var controller: BrowserViewController?
    private(set) var hostWindow: NSWindow?
    private var recorders: [CommandRecorder] = []

    /// How long a folder may take to load: generous, because the suites run in parallel on the
    /// main actor and large fixtures of other suites delay the Model's batches (the condition is
    /// polled, so fast loads do not wait).
    static let loadTimeout: Duration = .seconds(30)

    /// The fake home folder (`<root>/Users/alex`).
    var home: String { root + "/Users/alex" }

    private init(temp: TemporaryDirectory, testPasteboard: TestPasteboard, fakes: FakeServices, app: AppModel, root: String, doubleClickInterval: TimeInterval) {
        self.temp = temp
        self.testPasteboard = testPasteboard
        self.fakes = fakes
        self.app = app
        self.root = root
        accessibilitySource = FakeAccessibilitySource()
        accessibility = AccessibilityEnvironment(source: accessibilitySource)
        let panel = self.panel
        environment = BrowserEnvironment(
            accessibility: accessibility, textScale: TextScale(), menuPopper: popper,
            timing: InteractionTiming(doubleClickInterval: { doubleClickInterval }, keyRepeatDelay: { 0.25 }, toolTipDelay: { 0.05 }),
            applicationDropValidator: dropValidator, quickLookPanelProvider: { panel }, previewConditions: PreviewSystemConditions(),
            scrollerStyle: ScrollerStyleObserver(source: scrollerSource, notificationCenter: NotificationCenter()),
            swipeTrackingEnabled: { true }
        )
        app.dialogs = dialogs
        environment.visibleQuickLookPanel = { panel.isVisible ? panel : nil }
    }

    isolated deinit {
        hostWindow?.close()
        app.tearDown()
    }

    /// A fixture; `settings` are stored before the model starts, `configure` scripts the fakes.
    static func make(settings: [String: SettingValue] = [:], doubleClickInterval: TimeInterval = 0.05,
                     configure: (FakeServices, String) -> Void = { _, _ in }) async throws -> BrowserFixture {
        let temp = try TemporaryDirectory(prefix: "ExplorerBrowserUITests")
        let root = try temp.createFolder("root").path(percentEncoded: false).trimmingSuffix("/")
        let pasteboard = TestPasteboard()
        let fakes = FakeServices(homeDirectory: URL(filePath: root + "/Users/alex", directoryHint: .isDirectory), pasteboard: pasteboard.pasteboard)
        fakes.fileSystem.addFolder(root + "/Users/alex")
        for folder in ["Desktop", "Documents", "Downloads", "Pictures", "Music", "Movies"] {
            fakes.fileSystem.addFolder(root + "/Users/alex/" + folder)
        }
        configure(fakes, root)
        let app = await ModelTestHarness.makeApp(fakes: fakes, storeDirectory: temp.url("store"), settings: settings)
        return BrowserFixture(temp: temp, testPasteboard: pasteboard, fakes: fakes, app: app, root: root, doubleClickInterval: doubleClickInterval)
    }

    var fileSystem: FakeFileSystem { fakes.fileSystem }

    // MARK: Files

    /// Adds files to a folder under home.
    @discardableResult
    func files(_ names: [String], in folder: String, size: Int64 = 1_024, modified: Date? = nil) -> [FileItem] {
        fileSystem.addFolder(home + "/" + folder)
        return names.map { fileSystem.addFile(home + "/" + folder + "/" + $0, size: size, modified: modified) }
    }

    /// Adds folders to a folder under home.
    @discardableResult
    func folders(_ names: [String], in folder: String) -> [FileItem] {
        fileSystem.addFolder(home + "/" + folder)
        return names.map { fileSystem.addFolder(home + "/" + folder + "/" + $0) }
    }

    /// A folder location under home.
    func location(_ relativePath: String) -> Location {
        .folder(URL(filePath: relativePath.isEmpty ? home : home + "/" + relativePath, directoryHint: .isDirectory))
    }

    /// The identity of a path under home.
    func id(_ relativePath: String) -> ItemID {
        ItemID(url: URL(filePath: home + "/" + relativePath))
    }

    // MARK: Opening

    /// Opens a window at a folder under home, builds its browser view in an offscreen window and
    /// waits until the contents are shown.
    @discardableResult
    func open(_ relativePath: String, size: NSSize = NSSize(width: 900, height: 600), loadTimeout: Duration = BrowserFixture.loadTimeout) async throws -> BrowserViewController {
        try await open(location: location(relativePath), size: size, loadTimeout: loadTimeout)
    }

    /// Opens a window at any location (Home, Gallery, This Mac …), builds its browser view in
    /// an offscreen window and waits until the contents are shown.
    @discardableResult
    func open(location: Location, size: NSSize = NSSize(width: 900, height: 600), loadTimeout: Duration = BrowserFixture.loadTimeout) async throws -> BrowserViewController {
        let window = await app.openWindow(at: location)
        self.window = window
        guard let tab = window.activeTab else { throw FixtureError.missingTab }
        try await waitUntilLoaded(tab, timeout: loadTimeout)
        return try await present(window, size: size)
    }

    /// Builds the browser view of a window's active tab in an offscreen window without waiting
    /// for its contents (states that never finish loading, such as a server that stopped
    /// responding).
    @discardableResult
    func present(_ window: WindowModel, size: NSSize = NSSize(width: 900, height: 600)) async throws -> BrowserViewController {
        self.window = window
        guard let tab = window.activeTab else { throw FixtureError.missingTab }
        let controller = environment.viewCache.controller(for: tab, environment: environment)
        let host = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        host.isReleasedWhenClosed = false
        host.contentViewController = controller
        host.setContentSize(size)
        controller.view.frame = NSRect(origin: .zero, size: size)
        controller.view.layoutSubtreeIfNeeded()
        hostWindow = host
        self.controller = controller
        await settle()
        return controller
    }

    /// Waits until a tab shows its loaded contents.
    func waitUntilLoaded(_ tab: TabModel, timeout: Duration = BrowserFixture.loadTimeout) async throws {
        try await eventuallyOnMain(timeout: timeout, "tab loads \(tab.location)") {
            guard let directory = tab.directory else { return tab.placeholder != nil }
            switch directory.loadState {
            case .loaded, .failed, .stopped: return !tab.contents.isArranging && !tab.isNavigating
            default: return false
            }
        }
    }

    /// Lets main-actor tasks and observation updates run.
    func settle() async {
        for _ in 0..<5 { await Task.yield() }
        try? await Task.sleep(for: .milliseconds(30))
        for _ in 0..<5 { await Task.yield() }
        controller?.view.layoutSubtreeIfNeeded()
        details?.outlineView.layoutSubtreeIfNeeded()
    }

    /// Changes a setting and waits until the model mirrors it.
    func set<Value: Equatable>(_ value: Value, for key: SettingKey<Value>) async throws {
        _ = app.stores.settings.set(value, for: key)
        try await eventuallyOnMain("setting \(key.name) propagates") { self.app.settings[key] == value }
        await settle()
    }

    /// Records the given commands (registers handlers that record instead of acting).
    func record(_ commands: [CommandID], result: CommandResult = .performed) -> CommandRecorder {
        let recorder = CommandRecorder()
        recorder.result = result
        app.commands.register(BlockCommandHandler(commands) { [recorder] id, context in
            recorder.performed.append((id, context))
            return recorder.result
        })
        recorders.append(recorder)
        return recorder
    }

    // MARK: Views

    var tab: TabModel {
        guard let tab = window?.activeTab else { preconditionFailure("no tab") }
        return tab
    }

    var context: BrowserContext {
        guard let controller else { preconditionFailure("no controller") }
        return controller.context
    }

    var details: DetailsViewController? { controller?.activeLayout as? DetailsViewController }

    var outline: DetailsOutlineView {
        guard let details else { preconditionFailure("no details") }
        return details.outlineView
    }

    /// The outline's rows as item names ("[Group]" for headers).
    var rowNames: [String] {
        guard let details else { return [] }
        return details.tree.rows.map { node in
            if let group = node.group { return "[\(group.label)]" }
            return details.tree.item(of: node)?.name ?? "?"
        }
    }

    /// Makes the outline the first responder.
    func focusList() {
        hostWindow?.makeFirstResponder(outline)
    }

    // MARK: Events

    /// A key-down event.
    func key(_ keyCode: UInt16, _ characters: String = "", modifiers: NSEvent.ModifierFlags = [], isRepeat: Bool = false) -> NSEvent {
        let ignoring = modifiers.contains(.shift) ? characters.uppercased() : characters
        guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: hostWindow?.windowNumber ?? 0, context: nil, characters: characters,
                                           charactersIgnoringModifiers: ignoring, isARepeat: isRepeat, keyCode: keyCode) else {
            preconditionFailure("key event")
        }
        return event
    }

    /// Sends a key to the outline.
    func press(_ keyCode: UInt16, _ characters: String = "", modifiers: NSEvent.ModifierFlags = []) {
        outline.keyDown(with: key(keyCode, characters, modifiers: modifiers))
    }

    /// A mouse event at a point of the outline.
    func mouse(_ type: NSEvent.EventType, at point: NSPoint, modifiers: NSEvent.ModifierFlags = [], clickCount: Int = 1,
               timestamp: TimeInterval = ProcessInfo.processInfo.systemUptime) -> NSEvent {
        let windowPoint = outline.convert(point, to: nil)
        guard let event = NSEvent.mouseEvent(with: type, location: windowPoint, modifierFlags: modifiers, timestamp: timestamp,
                                             windowNumber: hostWindow?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: clickCount,
                                             pressure: type == .leftMouseUp || type == .rightMouseUp ? 0 : 1) else {
            preconditionFailure("mouse event")
        }
        return event
    }

    /// The centre of an item's name text in outline coordinates.
    func namePoint(of name: String) -> NSPoint? {
        guard let details, let row = details.tree.firstRow(of: rowID(name)),
              let cell = outline.view(atColumn: 0, row: row, makeIfNecessary: true) as? NameCellView else { return nil }
        let frame = outline.convert(cell.nameTextFrame, from: cell)
        return NSPoint(x: frame.minX + min(8, frame.width / 2), y: frame.midY)
    }

    /// A point on the empty part of an item's row (another column).
    func emptyRowPoint(of name: String) -> NSPoint? {
        guard let details, let row = details.tree.firstRow(of: rowID(name)) else { return nil }
        let rect = outline.rect(ofRow: row)
        return NSPoint(x: min(rect.maxX - 4, outline.tableColumns[0].width + 40), y: rect.midY)
    }

    /// The identity of an item of the open folder by name.
    func rowID(_ name: String) -> ItemID {
        ItemID(url: URL(filePath: (tab.folderURL?.path(percentEncoded: false).trimmingSuffix("/") ?? home) + "/" + name))
    }

    /// A secondary click (right button down and up) on an item's name: the release is queued
    /// first, so the right-button drag tracking (OPS-025) ends at once and the item's menu opens
    /// (VIEW-192).
    func rightClick(onNameOf name: String) throws {
        guard let point = namePoint(of: name) else { throw FixtureError.missingRow(name) }
        NSApplication.shared.postEvent(mouse(.rightMouseUp, at: point), atStart: false)
        outline.rightMouseDown(with: mouse(.rightMouseDown, at: point))
    }

    /// Clicks (down and up) at a point of the outline.
    func click(at point: NSPoint, modifiers: NSEvent.ModifierFlags = [], clickCount: Int = 1, timestamp: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        NSApplication.shared.postEvent(mouse(.leftMouseUp, at: point, modifiers: modifiers, clickCount: clickCount, timestamp: timestamp + 0.01), atStart: false)
        outline.mouseDown(with: mouse(.leftMouseDown, at: point, modifiers: modifiers, clickCount: clickCount, timestamp: timestamp))
    }

    /// The names of the selected items in display order.
    var selectedNames: [String] { tab.selection.selectedItems.map(\.name) }
}

enum FixtureError: Error {
    case missingTab
    case missingRow(String)
}

extension String {
    /// The string without a trailing suffix.
    func trimmingSuffix(_ suffix: String) -> String {
        hasSuffix(suffix) && count > suffix.count ? String(dropLast(suffix.count)) : self
    }
}
