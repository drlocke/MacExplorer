import AppKit
import ExplorerChromeUI
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerOperations
import ExplorerSearch
import ExplorerStores
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
import UserNotifications
@testable import MacExplorer

/// Every hosted app test runs inside this serialized suite: the tests share one `NSApplication`
/// (its main menu, key window, delegate and Apple Event handlers), so they must not run in parallel.
/// Every nested suite carries its own time limit (usually 2 minutes), so a test that waits for
/// something that never happens fails instead of blocking the whole run. This suite sets none:
/// Swift Testing applies the shortest limit of a test and its suites, so a limit here would cap
/// the longer scenarios (the descriptor stress test, the 20 × 100k models, the dialog audits).
@Suite(.serialized) @MainActor struct AppE2E {}

/// A fixed accessibility state (no dependency on the machine's settings).
final class FixedAccessibilitySource: AccessibilityEnvironment.Source {
    var values: AccessibilityEnvironment.Snapshot

    init(_ values: AccessibilityEnvironment.Snapshot = .standard) {
        self.values = values
    }

    func snapshot() -> AccessibilityEnvironment.Snapshot { values }

    func observeChanges(_ handler: @escaping @MainActor () -> Void) -> AnyObject { NSObject() }
}

/// Records menus instead of tracking them.
final class RecordingMenuPopper: ContextMenuPresenter.MenuPopping {
    private(set) var menus: [NSMenu] = []

    func popUpContextMenu(_ menu: NSMenu, with event: NSEvent, for view: NSView) { menus.append(menu) }
    func popUp(_ menu: NSMenu, at location: NSPoint, in view: NSView, highlightsFirstItem: Bool) { menus.append(menu) }
}

/// Records notification requests instead of the system center (no permission prompt in tests).
final class RecordingNotificationCenter: UserNotificationCentering {
    var status: UNAuthorizationStatus = .notDetermined
    var grantsAuthorization = true
    private(set) var authorizationRequests = 0
    private(set) var added: [UNNotificationRequest] = []
    private(set) var registeredCategories: Set<UNNotificationCategory> = []
    var delegate: (any UNUserNotificationCenterDelegate)?

    func authorizationStatus() async -> UNAuthorizationStatus { status }

    func requestAuthorization() async throws -> Bool {
        authorizationRequests += 1
        status = grantsAuthorization ? .authorized : .denied
        return grantsAuthorization
    }

    func setCategories(_ categories: Set<UNNotificationCategory>) { registeredCategories = categories }

    func categories() async -> Set<UNNotificationCategory> { registeredCategories }

    func add(_ request: UNNotificationRequest) async throws { added.append(request) }
}

extension AppConfiguration {
    /// The configuration of hosted tests: stores, home and support folders below `root`, an
    /// in-memory settings document, a private pasteboard, silent sounds, recorded announcements,
    /// no discovery, no Spotlight (searches crawl the fixture), no Dock tile, no system
    /// notification center, and a recording dialog presenter: no dialog ever appears on screen
    /// (an app-modal alert would hold the main queue until someone clicks it).
    static func testing(root: URL, home: URL, pasteboard: NSPasteboard, accessibility: AccessibilityEnvironment,
                        menuPopper: RecordingMenuPopper) -> AppConfiguration {
        let stores = root.appending(component: "Stores", directoryHint: .isDirectory)
        let environment = StoreEnvironment(directory: StoreDirectory(url: stores), homeDirectory: home, coalescingInterval: .milliseconds(20))
        let options = StoreSet.Options(
            settings: SettingsStore.Options(storage: InMemorySettingsStorage(), managedPreferences: StaticManagedPreferences(), launchArguments: [],
                                            finderPreferences: FinderPreferencesReader(domains: StaticPreferenceDomains([:])), seedsFromFinder: false,
                                            coalescingInterval: .milliseconds(20)),
            quickAccess: QuickAccessStore.Options(defaultFolders: ["Desktop", "Downloads", "Documents"].map { home.appending(component: $0, directoryHint: .isDirectory) }),
            recentItems: RecentItemsStore.Options(excludedRoots: []),
            tagColorResolver: StaticTagColorResolver(),
            savedSearchDirectory: root.appending(component: "Saved Searches", directoryHint: .isDirectory)
        )
        var configuration = AppConfiguration(
            purpose: .testing,
            storeEnvironment: environment,
            storeOptions: options,
            applicationSupportDirectory: root.appending(component: "Support", directoryHint: .isDirectory),
            pasteboard: pasteboard,
            customizeServices: { services in
                services.pasteboard = SystemPasteboard(pasteboard)
                services.sounds = FakeSounds()
                services.announcementSink = RecordingAnnouncementSink()
                services.locations.network = FakeNetworkBrowser()
                services.locations.devices = FakeDeviceBrowser()
                services.locations.trash = nil
                services.locations.recentFiles = nil
                services.locations.tagUsage = nil
                services.locations.screenshots = nil
                services.servers = ServerServices()
                services.serverPasswords = ServerPasswords(store: FakePasswordStore())
                services.knownFolders = .fixture(home: home)
                services.useCrawlerSearch()
            },
            dockTile: nil,
            notificationCenter: nil,
            menuPopper: menuPopper,
            showsMenus: false,
            accessibility: accessibility,
            arguments: LaunchArguments([]),
            diagnosticsDestination: root.appending(component: "Desktop", directoryHint: .isDirectory)
        )
        // Search suggestions never query the machine's Spotlight index; Git starts no watchers.
        configuration.spotlight = FakeSpotlight()
        configuration.gitStatus = GitStatusService(watchesMetadata: false)
        configuration.makeDialogs = { _ in RecordingDialogPresenter() }
        // Move to Trash, Empty Trash and Restore work on a Trash folder of the fixture.
        let trash = root.appending(component: "Trash", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        configuration.trashFolder = trash
        configuration.suggestionVolumes = StaticVolumeProvider([])
        return configuration
    }
}

/// One app environment on temporary folders: a home folder "alex" with the standard folders,
/// its own stores and a private pasteboard. ``tearDown()`` closes every window.
@MainActor
final class AppTestFixture {
    let directory: TemporaryDirectory
    let home: URL
    let pasteboard: TestPasteboard
    let popper: RecordingMenuPopper
    let environment: AppEnvironment
    private var previousMainMenu: NSMenu?
    private(set) var menuBuilder: MainMenuBuilder?
    private var adopted = false

    private init(directory: TemporaryDirectory, home: URL, pasteboard: TestPasteboard, popper: RecordingMenuPopper, environment: AppEnvironment) {
        self.directory = directory
        self.home = home
        self.pasteboard = pasteboard
        self.popper = popper
        self.environment = environment
    }

    /// The model.
    var app: AppModel { environment.app }

    /// The recording dialog presenter of the environment (answers with the safe defaults).
    var dialogs: RecordingDialogPresenter {
        guard let presenter = app.dialogs as? RecordingDialogPresenter else {
            Issue.record("the fixture's dialog presenter is not the recording presenter")
            return RecordingDialogPresenter()
        }
        return presenter
    }

    /// A fixture; `configure` adjusts the configuration before the environment is built.
    static func make(configure: (inout AppConfiguration) -> Void = { _ in }) async throws -> AppTestFixture {
        let directory = try TemporaryDirectory(prefix: "MacExplorerAppTests")
        let home = directory.url.appending(components: "Users", "alex", directoryHint: .isDirectory)
        for name in ["Desktop", "Documents", "Downloads", "Pictures", "Music", "Movies"] {
            try FileManager.default.createDirectory(at: home.appending(component: name, directoryHint: .isDirectory), withIntermediateDirectories: true)
        }
        let pasteboard = TestPasteboard()
        let popper = RecordingMenuPopper()
        var configuration = AppConfiguration.testing(root: directory.url, home: home, pasteboard: pasteboard.pasteboard,
                                                     accessibility: AccessibilityEnvironment(source: FixedAccessibilitySource()), menuPopper: popper)
        configure(&configuration)
        let environment = await AppEnvironment.make(configuration)
        environment.windowFactory.activateApplication = {}
        environment.panels.showsWindows = false
        return AppTestFixture(directory: directory, home: home, pasteboard: pasteboard, popper: popper, environment: environment)
    }

    /// A folder below the home folder (created).
    func folder(_ relativePath: String) throws -> URL {
        let url = home.appending(path: relativePath, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// A file below the home folder (created with `contents`).
    @discardableResult
    func file(_ relativePath: String, contents: String = "content") throws -> URL {
        let url = home.appending(path: relativePath)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(contents.utf8).write(to: url)
        return url
    }

    /// Sets a setting and waits until the model mirrors it.
    func set<Value: Equatable>(_ key: SettingKey<Value>, _ value: Value) async throws {
        _ = app.stores.settings.set(value, for: key)
        try await eventuallyOnMain(timeout: .seconds(5), "setting \(key.name) propagates") { self.app.settings[key] == value }
    }

    /// Opens a window at a folder and waits until its tab listed the folder.
    @discardableResult
    func openWindow(at url: URL) async throws -> WindowModel {
        let window = await app.openWindow(at: .appFolder(url))
        try await waitUntilLoaded(window.activeTab)
        return window
    }

    /// Waits until a tab's location is listed and arranged.
    func waitUntilLoaded(_ tab: TabModel?) async throws {
        let tab = try #require(tab)
        try await eventuallyOnMain(timeout: .seconds(10), "tab loads") { tab.directory != nil }
        if let directory = tab.directory { _ = await directory.firstResponse() }
        await tab.contents.waitForArrangement()
    }

    /// The assembly of a window.
    func assembly(of window: WindowModel) throws -> WindowAssembly {
        try #require(environment.windowFactory.assembly(for: window.id))
    }

    /// Builds and installs the menu bar of this environment (restored by ``tearDown()``).
    @discardableResult
    func installMainMenu(showsDebugMenu: Bool = false) -> MainMenuBuilder {
        previousMainMenu = NSApp.mainMenu
        let builder = MainMenuBuilder(app: app, target: environment.menuTarget, dynamic: environment.dynamicMenus, showsDebugMenu: showsDebugMenu)
        builder.install()
        menuBuilder = builder
        return builder
    }

    /// Makes the app delegate serve this environment (responder-chain fallbacks, Dock menu).
    func adoptInDelegate() throws {
        let delegate = try #require(NSApp.delegate as? AppDelegate)
        delegate.adopt(environment)
        adopted = true
    }

    /// Makes a window key (as far as an inactive test host allows) and tells the model.
    func makeKey(_ window: WindowModel) throws {
        let nsWindow = try #require(try assembly(of: window).window)
        nsWindow.makeKeyAndOrderFront(nil)
        app.keyWindowID = window.id
    }

    /// Sends a key press the way `NSApplication.sendEvent` handles one in the active app: the
    /// window's key equivalents, then (for keys with ⌘ or ⌃) the menu bar's, else
    /// `NSApp.sendEvent` addressed to the window. The hosted test app is usually not active
    /// (another app is frontmost while the tests run), and AppKit then offers no key equivalent
    /// of the menu bar for an event it is sent, so they are offered directly. While AppKit handles the key-down, the menu target sees
    /// it as the current event, as it sees the event the run loop dequeued in the running app
    /// (`NSApp.currentEvent` is not set by `sendEvent`): the command reports the keyboard surface
    /// and the editing field's own keys stay in the field (MENUS-G9).
    func sendKey(_ characters: String, keyCode: UInt16, modifiers: NSEvent.ModifierFlags, to window: WindowModel?) throws {
        let nsWindow = try window.flatMap { try assembly(of: $0).window }
        let number = nsWindow?.windowNumber ?? 0
        let target = environment.menuTarget
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            let event = try #require(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
                                                      windowNumber: number, context: nil, characters: characters, charactersIgnoringModifiers: characters,
                                                      isARepeat: false, keyCode: keyCode))
            let previous = target.currentEvent
            defer { target.currentEvent = previous }
            guard type == .keyDown else {
                NSApp.sendEvent(event)
                continue
            }
            target.currentEvent = { event }
            // MacExplorer's application object runs its digit-row fallback before AppKit's menu
            // matching (MENUS-G7).
            if let application = NSApp as? ExplorerApplication, application.handleDigitRowFallback(event) { continue }
            if nsWindow?.performKeyEquivalent(with: event) == true { continue }
            // Keys with ⌘ or ⌃ are the menu bar's; other keys (F2, ⎋, type-ahead) go to the
            // window's first responder first, as before.
            if NSApp.keyWindow == nil, !modifiers.isDisjoint(with: [.command, .control]), let menu = NSApp.mainMenu {
                if menu.performKeyEquivalent(with: event) { continue }
                // The menu bar matches the key equivalents of keys without a character (⌫ as
                // "\u{8}", ⌦, arrows, F-keys) and the key equivalents AppKit localizes for the
                // input source (⌘[ on German) only for events of the window server's kind: the
                // physical key's event stands in for them.
                let physical = try physicalKeyEvent(.keyDown, keyCode: keyCode, modifiers: modifiers)
                if Self.isLayoutIndependentKey(characters) || physical.charactersIgnoringModifiers != characters {
                    target.currentEvent = { physical }
                    if menu.performKeyEquivalent(with: physical) { continue }
                    target.currentEvent = { event }
                }
            }
            NSApp.sendEvent(event)
        }
    }

    /// Whether a key's characters are the same on every keyboard layout: ⌫, ⎋, ↩, ⇥ and the
    /// function keys (arrows, ⌦, F-keys, Home, End …).
    static func isLayoutIndependentKey(_ characters: String) -> Bool {
        guard characters.unicodeScalars.count == 1, let scalar = characters.unicodeScalars.first else { return false }
        return [0x7F, 0x1B, 0x0D, 0x09, 0x08].contains(scalar.value) || (0xF700...0xF8FF).contains(scalar.value)
    }

    /// The key event a keyboard sends for a physical key with this Mac's input source: an event
    /// of the window server's own kind (`NSEvent(cgEvent:)`, never posted), so AppKit computes
    /// its characters from the layout and matches localized key equivalents as for a real key
    /// press (⇧⌘ on the key right of L is "ä"/"Ä" on German and answers ⇧⌘Ä, ⌘⌫ carries DEL).
    func physicalKeyEvent(_ type: NSEvent.EventType, keyCode: UInt16, modifiers: NSEvent.ModifierFlags) throws -> NSEvent {
        let source = try #require(CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(keyCode), keyDown: type == .keyDown), "a keyboard event")
        source.flags = CGEventFlags(rawValue: UInt64(modifiers.rawValue))
        return try #require(NSEvent(cgEvent: source), "the event of key \(keyCode)")
    }

    /// The physical key whose event matches a menu key equivalent with this Mac's input source
    /// (AppKit localizes key equivalents such as ⌘[ for the layout), found with a menu of its own
    /// that performs nothing else; `nil` when no key of the layout types it.
    func physicalKeyCode(firing keyEquivalent: String, modifiers: NSEvent.ModifierFlags) -> UInt16? {
        final class Probe: NSObject {
            var fired = false
            @objc func fire(_ sender: Any?) { fired = true }
        }
        let probe = Probe()
        let menu = NSMenu()
        let item = NSMenuItem(title: "Probe", action: #selector(Probe.fire(_:)), keyEquivalent: keyEquivalent)
        item.keyEquivalentModifierMask = modifiers
        item.target = probe
        menu.addItem(item)
        for keyCode in UInt16(0)..<UInt16(51) {
            guard let event = try? physicalKeyEvent(.keyDown, keyCode: keyCode, modifiers: modifiers) else { continue }
            if menu.performKeyEquivalent(with: event), probe.fired { return keyCode }
        }
        return nil
    }

    /// Presses a physical key in a window the way `NSApplication.sendEvent` handles a key press
    /// of the active app: the window's key equivalents, then the menu bar's (matched with the
    /// layout's characters), else the key goes to the window's first responder. The hosted test
    /// app is never active (AppKit has no key window to route to), so the key equivalents are
    /// offered to the window and the menu bar directly, and a key no equivalent takes is sent
    /// through `NSApp.sendEvent` addressed to the window. While the key-down is handled the menu
    /// target sees it as the current event.
    func sendPhysicalKey(_ keyCode: UInt16, modifiers: NSEvent.ModifierFlags, to window: WindowModel) throws {
        let nsWindow = try #require(try assembly(of: window).window)
        let target = environment.menuTarget
        let down = try physicalKeyEvent(.keyDown, keyCode: keyCode, modifiers: modifiers)
        func addressed(_ event: NSEvent) throws -> NSEvent {
            try #require(NSEvent.keyEvent(with: event.type, location: .zero, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
                                          windowNumber: nsWindow.windowNumber, context: nil, characters: event.characters ?? "",
                                          charactersIgnoringModifiers: event.charactersIgnoringModifiers ?? "", isARepeat: false, keyCode: keyCode))
        }
        let previous = target.currentEvent
        target.currentEvent = { down }
        if !nsWindow.performKeyEquivalent(with: down), !(NSApp.mainMenu?.performKeyEquivalent(with: down) ?? false) {
            let event = try addressed(down)
            target.currentEvent = { event }
            NSApp.sendEvent(event)
        }
        target.currentEvent = previous
        NSApp.sendEvent(try addressed(try physicalKeyEvent(.keyUp, keyCode: keyCode, modifiers: modifiers)))
    }

    /// Waits for the command the menu target dispatched last.
    func waitForDispatch() async {
        _ = await environment.menuTarget.lastDispatch?.value
    }

    /// Closes every window, restores the menu bar and the delegate and releases the model.
    func tearDown() {
        menuBuilder?.uninstall()
        if let previousMainMenu { NSApp.mainMenu = previousMainMenu }
        if adopted { (NSApp.delegate as? AppDelegate)?.detach(environment) }
        let windows = environment.windowFactory.assemblies.values.compactMap(\.window)
        environment.tearDown()
        for window in windows where window.isVisible || window.isMiniaturized { window.close() }
    }
}

extension TabModel {
    /// The names of the listed items in display order.
    var listedNames: [String] { contents.snapshot.items.map(\.name) }
}

/// Records privileged requests instead of running them (no password prompt, nothing runs as root).
nonisolated final class RecordingPrivilegedExecutor: PrivilegedExecuting {
    private let recorded = Mutex<[PrivilegedRequest]>([])

    /// The requests in order.
    var requests: [PrivilegedRequest] { recorded.withLock { $0 } }

    func execute(_ request: PrivilegedRequest) async throws -> String {
        recorded.withLock { $0.append(request) }
        return ""
    }
}

/// Runs the main run loop briefly (menus, observation trackers and AppKit layout settle).
@MainActor
func settle(_ milliseconds: Int = 50) async {
    try? await Task.sleep(for: .milliseconds(milliseconds))
}
