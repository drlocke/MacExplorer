import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerPreview
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// An app model over fakes (stores in a temporary folder, a private pasteboard), chrome
/// dependencies over fakes, and command handlers that record every invocation. Paths of the fake
/// file system live under ``root``; the fake home folder is `<root>/Users/alex`.
@MainActor
final class ChromeFixture {
    let temp: TemporaryDirectory
    let testPasteboard: TestPasteboard
    let fakes: FakeServices
    let app: AppModel
    let dialogs = RecordingDialogPresenter()
    let root: String
    let icons = FakeLocationIcons()
    let screens = FakeScreens()
    let titleBar = FakeTitleBarActions()
    let popper = RecordingMenuPopper()
    let events = FakeEventState()
    let accessibility = FakeAccessibilitySource()
    let environment: AccessibilityEnvironment
    let dependencies: ChromeDependencies
    let log = CommandLog()
    private var hostWindows: [NSWindow] = []

    var home: String { root + "/Users/alex" }
    var fileSystem: FakeFileSystem { fakes.fileSystem }
    var scheduler: ManualScheduler { fakes.scheduler }

    private init(temp: TemporaryDirectory, testPasteboard: TestPasteboard, fakes: FakeServices, app: AppModel, root: String) {
        self.temp = temp
        self.testPasteboard = testPasteboard
        self.fakes = fakes
        self.app = app
        self.root = root
        environment = AccessibilityEnvironment(source: accessibility)
        dependencies = ChromeDependencies(environment: environment, icons: icons, screens: screens, titleBarActions: titleBar, menuPopper: popper,
                                          functionKeys: KeyEquivalentFormatter(usesStandardFunctionKeys: false), events: events,
                                          pasteboard: testPasteboard.pasteboard, showsMenus: false)
        app.dialogs = dialogs
    }

    isolated deinit {
        for window in hostWindows { window.close() }
        for controller in ExplorerWindowController.controllers where controller.app === app { controller.window?.close() }
        app.tearDown()
    }

    /// A fixture; `settings` are stored before the model starts, `configure` scripts the fakes.
    static func make(settings: [String: SettingValue] = [:], installsHandlers: Bool = true,
                     configure: (FakeServices, String) -> Void = { _, _ in }) async throws -> ChromeFixture {
        _ = NSApplication.shared
        let temp = try TemporaryDirectory(prefix: "ExplorerChromeUITests")
        let rootURL = try temp.createFolder("root")
        let root = rootURL.chromePath
        let pasteboard = TestPasteboard()
        let fakes = FakeServices(homeDirectory: URL(filePath: root + "/Users/alex", directoryHint: .isDirectory), pasteboard: pasteboard.pasteboard)
        fakes.fileSystem.addFolder(root + "/Users/alex")
        for folder in ["Desktop", "Documents", "Downloads", "Pictures", "Music", "Movies"] {
            fakes.fileSystem.addFolder(root + "/Users/alex/" + folder)
            // Quick access pins are bookmarks: their folders must exist on disk.
            try FileManager.default.createDirectory(atPath: root + "/Users/alex/" + folder, withIntermediateDirectories: true)
        }
        configure(fakes, root)
        let app = await ModelTestHarness.makeApp(fakes: fakes, storeDirectory: temp.url("store"), settings: settings)
        let fixture = ChromeFixture(temp: temp, testPasteboard: pasteboard, fakes: fakes, app: app, root: root)
        if installsHandlers { fixture.installHandlers() }
        return fixture
    }

    // MARK: Locations

    /// A folder location under the fake home.
    func location(_ relativePath: String) -> Location {
        .folder(URL(filePath: relativePath.isEmpty ? home : home + "/" + relativePath, directoryHint: .isDirectory))
    }

    /// A folder URL under the fake home.
    func url(_ relativePath: String) -> URL {
        URL(filePath: home + "/" + relativePath)
    }

    /// Creates folders under the fake home.
    func folders(_ names: [String]) {
        for name in names { fileSystem.addFolder(home + "/" + name) }
    }

    /// Opens a window at a folder under home and waits until it loaded.
    @discardableResult
    func openWindow(at relativePath: String, tabs extra: [String] = []) async throws -> WindowModel {
        let window = await app.openWindow(at: location(relativePath))
        try await waitUntilLoaded(window.activeTab)
        for path in extra {
            let tab = window.openTab(at: location(path), activate: false)
            try await waitUntilLoaded(tab)
        }
        await settle()
        return window
    }

    /// Opens a window at any location.
    @discardableResult
    func openWindow(at location: Location) async throws -> WindowModel {
        let window = await app.openWindow(at: location)
        try await waitUntilLoaded(window.activeTab)
        return window
    }

    /// Waits until a tab shows its loaded contents.
    func waitUntilLoaded(_ tab: TabModel?) async throws {
        guard let tab else { return }
        if !tab.hasStarted { tab.start(origin: .user) }
        // Generous: suites run in parallel on one main actor.
        try await eventuallyOnMain(timeout: .seconds(30), "tab loads \(tab.location)") {
            guard let directory = tab.directory else { return tab.placeholder != nil }
            switch directory.loadState {
            case .loaded, .failed, .stopped: return !tab.contents.isArranging && !tab.isNavigating
            default: return false
            }
        }
    }

    /// Lets main-actor tasks run.
    func settle() async {
        for _ in 0..<5 { await Task.yield() }
        try? await Task.sleep(for: .milliseconds(30))
        for _ in 0..<5 { await Task.yield() }
    }

    /// Changes a setting and waits until the model mirrors it.
    func set<Value: Equatable>(_ value: Value, for key: SettingKey<Value>) async throws {
        _ = app.stores.settings.set(value, for: key)
        try await eventuallyOnMain("setting \(key.name) propagates") { self.app.settings[key] == value }
    }

    // MARK: Views

    /// An off-screen window that hosts a view (the view fills the content view).
    @discardableResult
    func host(_ view: NSView, size: NSSize = NSSize(width: 900, height: 44), flipped: Bool = true) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: 100, y: 100), size: size), styleMask: [.titled, .resizable],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let container = FlippedView(frame: NSRect(origin: .zero, size: size))
        window.contentView = container
        view.frame = container.bounds
        view.autoresizingMask = [.width, .height]
        container.addSubview(view)
        hostWindows.append(window)
        view.layoutSubtreeIfNeeded()
        return window
    }

    /// A tab strip for a window, hosted off-screen.
    func makeStrip(_ window: WindowModel, width: CGFloat = 900) -> TabStripView {
        let strip = TabStripView(windowModel: window, dependencies: dependencies)
        strip.leadingInset = 80
        host(strip, size: NSSize(width: width, height: 40))
        strip.synchronize()
        strip.layoutSubtreeIfNeeded()
        return strip
    }

    /// A window controller for a window model (not shown).
    func makeController(_ window: WindowModel, isRestored: Bool = false) -> ExplorerWindowController {
        let controller = ExplorerWindowController(windowModel: window, dependencies: dependencies, isRestored: isRestored)
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        return controller
    }

    // MARK: Commands

    /// Registers recording handlers for the commands the chrome invokes; tab, history and view
    /// commands also act on the model like the real handlers.
    func installHandlers() {
        let log = log
        let app = app
        let actions: [CommandID] = [
            .tabNew, .tabClose, .tabCloseOthers, .tabCloseToRight, .tabDuplicate, .tabReopenClosed, .tabMoveToNewWindow, .tabMoveLeft,
            .tabMoveRight, .tabMergeAllWindows, .viewAlwaysShowTabBar, .goBack, .goForward, .goUp, .viewRefresh, .viewStop,
            .addressCopyAddress, .addressCopyAddressAsText, .addressEdit, .addressClearHistory, .addressShowHistory, .addressPasteAndGo,
            .fileOpenInNewTab, .fileOpenInNewWindow, .fileOpenFileLocation, .toolsOpenInTerminal, .fileShowInFinder, .filePinToQuickAccess,
            .fileProperties, .searchFind, .searchInNewTab, .windowFocusNextArea,
        ]
        let handler = BlockCommandHandler(actions, state: { command, context in
            if let state = log.states[command] { return state }
            let tab = context.tab
            switch command {
            case .goBack: return tab?.canGoBack == true ? .enabled : .disabled
            case .goForward: return tab?.canGoForward == true ? .enabled : .disabled
            case .goUp: return tab?.canGoUp == true ? .enabled : .disabled
            case .viewStop: return tab?.isNavigating == true ? .enabled : .disabled
            case .tabCloseOthers, .tabMoveToNewWindow: return (context.window?.tabs.count ?? 0) > 1 ? .enabled : .disabled
            default: return .enabled
            }
        }, perform: { command, context in
            log.record(command, context: context)
            let window = context.window
            let target = context.clickedTabID.flatMap { window?.tab(withID: $0) } ?? context.tab
            switch command {
            case .tabNew: _ = await window?.newTab()
            case .tabClose: if let target { window?.closeTab(target) }
            case .tabCloseOthers: if let target { window?.closeOtherTabs(except: target) }
            case .tabCloseToRight: if let target { window?.closeTabsToRight(of: target) }
            case .tabDuplicate: if let target { window?.duplicateTab(target) }
            case .tabMoveLeft, .tabMoveRight:
                if let target, let window, let index = window.tabs.firstIndex(where: { $0 === target }) {
                    window.moveTab(target, to: index + (command == .tabMoveLeft ? -1 : 1))
                }
            case .goBack: _ = await context.tab?.goBack()
            case .goForward: _ = await context.tab?.goForward()
            case .goUp: _ = await context.tab?.goUp()
            case .viewRefresh: context.tab?.refresh()
            case .viewStop: context.tab?.stop()
            default: break
            }
            _ = app
            return .performed
        })
        app.commands.register(handler)
    }
}

/// The commands the chrome performed.
@MainActor
final class CommandLog {
    struct Entry {
        var command: CommandID
        var surface: CommandSurface
        var clickedTabID: UUID?
        var clickedLocation: Location?
        var modifiers: CommandModifiers
        var payload: CommandPayload?
        var targetKind: ContextMenuLayout.TargetKind? = nil
        var items: [FileItem] = []
    }

    private(set) var entries: [Entry] = []
    /// Fixed states by command (tests override).
    var states: [CommandID: CommandState] = [:]

    func record(_ command: CommandID, context: CommandContext) {
        entries.append(Entry(command: command, surface: context.surface, clickedTabID: context.clickedTabID, clickedLocation: context.clickedLocation,
                             modifiers: context.modifiers, payload: context.payload, targetKind: context.targetKind, items: context.items))
    }

    var commands: [CommandID] { entries.map(\.command) }

    func last(_ command: CommandID) -> Entry? { entries.last { $0.command == command } }
}

/// A flipped container.
final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

// MARK: - Fakes

/// Location icons that never touch the file system: a symbol for virtual locations, a solid
/// image for folders; counts folder icon requests.
final class FakeLocationIcons: LocationIconProviding {
    private(set) var folderRequests: [URL] = []
    /// The badges asked for with each folder icon, in order.
    private(set) var folderBadges: [(url: URL, badges: [IconBadge])] = []
    static let folderImage: NSImage = {
        let image = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { rect in
            NSColor.systemBlue.setFill()
            rect.fill()
            return true
        }
        image.accessibilityDescription = "fake folder"
        return image
    }()

    func immediateIcon(for location: Location, pointSize: CGFloat) -> NSImage {
        LocationSymbols.immediateIcon(for: location, pointSize: pointSize) { NSImage(size: NSSize(width: pointSize, height: pointSize)) }
    }

    func folderIcon(for url: URL, pointSize: CGFloat, appearance: NSAppearance, badges: [IconBadge]) async -> NSImage? {
        folderRequests.append(url)
        folderBadges.append((url, badges))
        return Self.folderImage
    }

    func itemIcon(for url: URL, isFolder: Bool, pointSize: CGFloat, appearance: NSAppearance) async -> NSImage? {
        Self.folderImage
    }

    /// The badges of the generic folder icons drawn without file access (TABS-G14).
    private(set) var placeholderRequests: [(pointSize: CGFloat, badges: [IconBadge])] = []
    static let placeholderImage: NSImage = {
        let image = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { rect in
            NSColor.systemGray.setFill()
            rect.fill()
            return true
        }
        image.accessibilityDescription = "fake placeholder"
        return image
    }()

    func placeholderFolderIcon(pointSize: CGFloat, appearance: NSAppearance, badges: [IconBadge]) -> NSImage? {
        placeholderRequests.append((pointSize, badges))
        return Self.placeholderImage
    }
}

/// A fixed display arrangement (one 1440 × 900 screen by default).
final class FakeScreens: ScreenProviding {
    var screens: [WindowPlacer.ScreenSnapshot] = [
        WindowPlacer.ScreenSnapshot(uuid: "SCREEN-A", name: "Built-in", frame: WindowPlacer.Rect(x: 0, y: 0, width: 1440, height: 900),
                                    visibleFrame: WindowPlacer.Rect(x: 0, y: 0, width: 1440, height: 875), backingScale: 2, isPrimary: true),
    ]
    var pointerScreenUUID: String? = "SCREEN-A"
    /// "Displays have separate Spaces" (the macOS default on).
    var screensHaveSeparateSpaces = true

    func snapshot(of screen: NSScreen) -> WindowPlacer.ScreenSnapshot? { screens.first }

    /// Two 1440 × 900 displays side by side (menu bar 25 pt, no Dock): A (primary) and B right of it.
    static let sideBySide = [
        WindowPlacer.ScreenSnapshot(uuid: "SCREEN-A", name: "Built-in", frame: WindowPlacer.Rect(x: 0, y: 0, width: 1440, height: 900),
                                    visibleFrame: WindowPlacer.Rect(x: 0, y: 0, width: 1440, height: 875), backingScale: 2, isPrimary: true),
        WindowPlacer.ScreenSnapshot(uuid: "SCREEN-B", name: "External", frame: WindowPlacer.Rect(x: 1440, y: 0, width: 1440, height: 900),
                                    visibleFrame: WindowPlacer.Rect(x: 1440, y: 0, width: 1440, height: 875), backingScale: 2),
    ]
}

/// A window that a tab tear-out moves (TAB-017, TABS-G4): it records ordering and key requests
/// instead of showing itself, and keeps every frame it is given (AppKit would constrain frames
/// to the test Mac's real displays).
final class RecordingFloatingWindow: NSWindow {
    private(set) var makeKeyCount = 0
    private(set) var orderFrontCount = 0

    convenience init(size: NSSize = NSSize(width: 600, height: 400)) {
        self.init(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .resizable], backing: .buffered, defer: true)
        isReleasedWhenClosed = false
    }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override func makeKeyAndOrderFront(_ sender: Any?) { makeKeyCount += 1 }
    override func orderFront(_ sender: Any?) { orderFrontCount += 1 }
}

/// A settable title-bar double-click action.
final class FakeTitleBarActions: TitleBarActionReading {
    var action: TitleBarDoubleClickAction = .zoom
    func doubleClickAction() -> TitleBarDoubleClickAction { action }
}

/// Records menus instead of showing them.
final class RecordingMenuPopper: ContextMenuPresenter.MenuPopping {
    private(set) var menus: [NSMenu] = []
    private(set) var highlightedFirstItem: [Bool] = []
    /// Where each menu opened: the point and the view of `popUp`, `nil` for pointer menus.
    private(set) var placements: [(location: NSPoint, view: NSView)?] = []
    var lastMenu: NSMenu? { menus.last }

    func popUpContextMenu(_ menu: NSMenu, with event: NSEvent, for view: NSView) {
        menus.append(menu)
        highlightedFirstItem.append(false)
        placements.append(nil)
    }

    func popUp(_ menu: NSMenu, at location: NSPoint, in view: NSView, highlightsFirstItem: Bool) {
        menus.append(menu)
        highlightedFirstItem.append(highlightsFirstItem)
        placements.append((location, view))
    }
}

/// Settable input state.
final class FakeEventState: ChromeEventState {
    var pressedMouseButtons = 0
    var modifierFlags: NSEvent.ModifierFlags = []
    var mouseLocation: NSPoint = .zero
}

/// An accessibility source with settable values.
final class FakeAccessibilitySource: AccessibilityEnvironment.Source {
    var current = AccessibilityEnvironment.Snapshot.standard
    private var handler: (@MainActor () -> Void)?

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

/// Dragging info over a private pasteboard.
final class FakeDraggingInfo: NSObject, NSDraggingInfo {
    let draggingPasteboard: NSPasteboard
    var draggingSourceOperationMask: NSDragOperation = .every
    var draggingLocation: NSPoint = .zero
    var draggingDestinationWindow: NSWindow?
    var draggedImageLocation: NSPoint = .zero
    var draggedImage: NSImage? { nil }
    var draggingSource: Any? { nil }
    var draggingSequenceNumber: Int = 1
    var draggingFormation: NSDraggingFormation = .default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    var springLoadingHighlight: NSSpringLoadingHighlight = .none

    init(pasteboard: NSPasteboard) {
        draggingPasteboard = pasteboard
    }

    /// Dragging info carrying file URLs.
    static func files(_ urls: [URL], pasteboard: NSPasteboard) -> FakeDraggingInfo {
        pasteboard.clearContents()
        pasteboard.writeObjects(urls.map { $0 as NSURL })
        return FakeDraggingInfo(pasteboard: pasteboard)
    }

    func slideDraggedImage(to screenPoint: NSPoint) {}
    func enumerateDraggingItems(options enumOpts: NSDraggingItemEnumerationOptions = [], for view: NSView?, classes classArray: [AnyClass],
                                searchOptions: [NSPasteboard.ReadingOptionKey: Any] = [:],
                                using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
    func resetSpringLoading() {}
}

/// A window that records zoom and minimize requests.
final class RecordingWindow: NSWindow {
    private(set) var zoomCount = 0
    private(set) var miniaturizeCount = 0
    override func zoom(_ sender: Any?) { zoomCount += 1 }
    override func miniaturize(_ sender: Any?) { miniaturizeCount += 1 }
    override func performDrag(with event: NSEvent) {}
}

// MARK: - Events

/// Synthesized events.
@MainActor
enum Events {
    /// A key-down event.
    static func key(_ keyCode: UInt16, characters: String = "", modifiers: NSEvent.ModifierFlags = [], window: NSWindow? = nil) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
                         windowNumber: window?.windowNumber ?? 0, context: nil, characters: characters, charactersIgnoringModifiers: characters,
                         isARepeat: false, keyCode: keyCode) ?? NSEvent()
    }

    /// A mouse event at a window location.
    static func mouse(_ type: NSEvent.EventType, at point: NSPoint, in window: NSWindow?, clickCount: Int = 1, modifiers: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: point, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
                           windowNumber: window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: clickCount, pressure: 1) ?? NSEvent()
    }

    /// A middle or extra mouse button event (button 2 = middle, 3/4 = back/forward) at a screen point.
    static func otherMouse(_ type: CGEventType, button: Int, atScreenPoint point: CGPoint = .zero) -> NSEvent? {
        guard let cgEvent = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .center) else { return nil }
        cgEvent.setIntegerValueField(.mouseEventButtonNumber, value: Int64(button))
        return NSEvent(cgEvent: cgEvent)
    }
}

// MARK: - Helpers

extension NSMenu {
    /// The titles of the items, "—" for separators.
    var itemTitles: [String] {
        items.map { $0.isSeparatorItem ? "—" : $0.title }
    }

    /// The titles of visible items.
    var visibleTitles: [String] {
        items.filter { !$0.isHidden }.map { $0.isSeparatorItem ? "—" : $0.title }
    }
}

/// Runs a body with a forced UI language.
@MainActor
func withLanguage<T>(_ language: String, _ body: () async throws -> T) async rethrows -> T {
    try await LocalizationOverride.$language.withValue(language) { try await body() }
}
