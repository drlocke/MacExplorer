import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerOperations
import ExplorerStores
import ExplorerSystem
import Foundation

// The services the command handlers need beyond ``AppServices`` (plan §4.5): app-level AppKit
// actions, system integration and the text scale. Each is a protocol so that tests inject
// recording fakes; ``CommandEnvironment/live(stores:applications:)`` builds the production
// adapters over the service packages. Nothing here is reached from a model or view package.

// MARK: - Application and window actions

/// App-level actions that need AppKit objects the model does not own: the application and the
/// `NSWindow` of a browser window (identified by its ``WindowModel`` id).
///
/// The app may inject its own implementation; ``AppKitApplicationActions`` finds the windows
/// through the identifier convention ``AppKitApplicationActions/windowIdentifier(for:)``.
public protocol ApplicationActionPerforming: AnyObject {
    /// Brings the app to the front (global shortcuts).
    func activate()
    /// Hide MacExplorer (⌘H).
    func hide()
    /// Hide Others (⌥⌘H).
    func hideOthers()
    /// Show All.
    func unhideAll()
    /// Quit (⌘Q); the app delegate asks about running operations (OPS-049).
    func terminate()
    /// Minimize (⌘M).
    func minimize(windowID: UUID)
    /// Minimize All (⌥⌘M).
    func minimizeAll()
    /// Zoom (the green button's action).
    func zoom(windowID: UUID)
    /// Enter or exit full screen (⌃⌘F).
    func toggleFullScreen(windowID: UUID)
    /// Whether the window is in full screen (the title of `window.fullScreen`).
    func isFullScreen(windowID: UUID) -> Bool
    /// Move Window to Main Display (TABS-G9): fitted onto the menu-bar display, cascaded 20 pt
    /// when it would coincide with another window.
    func moveToMainDisplay(windowID: UUID)
    /// Gather Windows (TABS-G9): every browser window onto the main display.
    func gatherWindows()
    /// Bring All to Front.
    func bringAllToFront()
    /// Makes a window key and brings it to the front (the Window menu's window list).
    func bringToFront(windowID: UUID)
    /// Quits and starts the app again (Reset All Settings…, MAC-G074).
    func relaunch()
    /// A PNG of a browser window's contents (Render Window Snapshot), `nil` without the window.
    func snapshotPNG(windowID: UUID) -> Data?
    /// The browser windows from the frontmost to the backmost (Merge All Windows, TAB-081);
    /// windows without an `NSWindow` are left out.
    func frontToBackWindowIDs() -> [UUID]
    /// Places the browser window `windowID` cascaded 20 pt right of and below the window
    /// `sourceID`, with the source's size, kept inside the source's screen (Move Tab to New
    /// Window, TAB-081). Returns `false` while one of the two `NSWindow`s does not exist yet.
    func cascade(windowID: UUID, from sourceID: UUID) -> Bool
}

public extension ApplicationActionPerforming {
    /// No window order known: Merge All Windows follows the opening order. An app that finds
    /// its windows through its own registry implements this with
    /// ``AppKitApplicationActions/frontToBackWindowIDs(of:window:)``.
    func frontToBackWindowIDs() -> [UUID] { [] }
    /// No window frames known: nothing to place. An app that finds its windows through its own
    /// registry implements this with ``AppKitApplicationActions/cascade(_:from:)``.
    func cascade(windowID: UUID, from sourceID: UUID) -> Bool { true }
}

/// The production ``ApplicationActionPerforming`` over `NSApplication`.
///
/// Browser windows are found by their `NSWindow.identifier`, which the window controller sets
/// to ``windowIdentifier(for:)`` of its ``WindowModel``.
public final class AppKitApplicationActions: ApplicationActionPerforming {
    /// The distance between cascaded windows (TABS-G9).
    public nonisolated static let cascadeOffset: CGFloat = 20

    /// An adapter over `NSApplication.shared`.
    public init() {}

    /// The `NSWindow.identifier` of a browser window.
    public nonisolated static func windowIdentifier(for windowID: UUID) -> NSUserInterfaceItemIdentifier {
        NSUserInterfaceItemIdentifier("de.macexplorer.browserWindow." + windowID.uuidString)
    }

    private func window(_ id: UUID) -> NSWindow? {
        let identifier = Self.windowIdentifier(for: id)
        return NSApplication.shared.windows.first { $0.identifier == identifier }
    }

    private var browserWindows: [NSWindow] {
        NSApplication.shared.orderedWindows.filter { $0.identifier?.rawValue.hasPrefix("de.macexplorer.browserWindow.") == true }
    }

    public func activate() { NSApplication.shared.activate() }
    public func hide() { NSApplication.shared.hide(nil) }
    public func hideOthers() { NSApplication.shared.hideOtherApplications(nil) }
    public func unhideAll() { NSApplication.shared.unhideAllApplications(nil) }
    public func terminate() { NSApplication.shared.terminate(nil) }
    public func minimize(windowID: UUID) { window(windowID)?.miniaturize(nil) }
    public func minimizeAll() { NSApplication.shared.miniaturizeAll(nil) }
    public func zoom(windowID: UUID) { window(windowID)?.zoom(nil) }
    public func toggleFullScreen(windowID: UUID) { window(windowID)?.toggleFullScreen(nil) }
    public func isFullScreen(windowID: UUID) -> Bool { window(windowID)?.styleMask.contains(.fullScreen) ?? false }
    public func bringAllToFront() { NSApplication.shared.arrangeInFront(nil) }

    public func relaunch() {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        let bundle = Bundle.main.bundleURL
        NSWorkspace.shared.openApplication(at: bundle, configuration: configuration) { _, _ in
            Task { @MainActor in NSApplication.shared.terminate(nil) }
        }
    }

    public func frontToBackWindowIDs() -> [UUID] {
        let prefix = "de.macexplorer.browserWindow."
        return browserWindows.compactMap { window in
            guard let raw = window.identifier?.rawValue, raw.hasPrefix(prefix) else { return nil }
            return UUID(uuidString: String(raw.dropFirst(prefix.count)))
        }
    }

    public func cascade(windowID: UUID, from sourceID: UUID) -> Bool {
        guard let moved = window(windowID), let source = window(sourceID) else { return false }
        Self.cascade(moved, from: source)
        return true
    }

    /// The browser windows `ids` from the frontmost to the backmost (`NSApp.orderedWindows`);
    /// ids without a window (`window` returns `nil`) are left out. An app that finds its windows
    /// through its own registry implements ``ApplicationActionPerforming/frontToBackWindowIDs()``
    /// with it (TAB-081).
    public static func frontToBackWindowIDs(of ids: [UUID], window: (UUID) -> NSWindow?) -> [UUID] {
        let windows = ids.compactMap { id in window(id).map { (id: id, window: $0) } }
        return NSApplication.shared.orderedWindows.compactMap { ordered in windows.first { $0.window === ordered }?.id }
    }

    /// Places `moved` cascaded 20 pt from `source` (``cascadedFrame(from:in:)`` on the source's
    /// screen); a window that is there already is not moved again, so a placement the window
    /// controller applied is not changed a second time (TAB-081).
    public static func cascade(_ moved: NSWindow, from source: NSWindow) {
        let visible = (source.screen ?? NSScreen.screens.first)?.visibleFrame ?? source.frame
        let frame = cascadedFrame(from: source.frame, in: visible)
        guard !framesMatch(moved.frame, frame) else { return }
        moved.setFrame(frame, display: true)
    }

    /// Whether two window frames are the same within AppKit's backing alignment (0.5 pt).
    public nonisolated static func framesMatch(_ lhs: CGRect, _ rhs: CGRect) -> Bool {
        abs(lhs.minX - rhs.minX) <= 0.5 && abs(lhs.minY - rhs.minY) <= 0.5 && abs(lhs.width - rhs.width) <= 0.5
            && abs(lhs.height - rhs.height) <= 0.5
    }

    /// The frame of a window cascaded from `source`: 20 pt right and 20 pt down, the same size,
    /// moved back inside `visible` (wrapping to its left or top edge like the system cascade).
    public nonisolated static func cascadedFrame(from source: CGRect, in visible: CGRect) -> CGRect {
        var frame = source.offsetBy(dx: cascadeOffset, dy: -cascadeOffset)
        frame.size.width = min(frame.width, visible.width)
        frame.size.height = min(frame.height, visible.height)
        if frame.maxX > visible.maxX { frame.origin.x = visible.minX }
        if frame.minY < visible.minY { frame.origin.y = visible.maxY - frame.height }
        frame.origin.x = min(max(frame.minX, visible.minX), visible.maxX - frame.width)
        frame.origin.y = min(max(frame.minY, visible.minY), visible.maxY - frame.height)
        return frame
    }

    public func snapshotPNG(windowID: UUID) -> Data? {
        guard let view = window(windowID)?.contentView, let representation = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: representation)
        return representation.representation(using: .png, properties: [:])
    }

    public func bringToFront(windowID: UUID) {
        guard let window = window(windowID) else { return }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate()
    }

    public func moveToMainDisplay(windowID: UUID) {
        guard let window = window(windowID), let screen = NSScreen.screens.first else { return }
        let others = browserWindows.filter { $0 !== window }.map(\.frame)
        window.setFrame(Self.fittedFrame(window.frame, in: screen.visibleFrame, avoiding: others), display: true)
    }

    public func gatherWindows() {
        guard let screen = NSScreen.screens.first else { return }
        var placed: [CGRect] = []
        for window in browserWindows.reversed() {
            let frame = Self.fittedFrame(window.frame, in: screen.visibleFrame, avoiding: placed)
            window.setFrame(frame, display: true)
            placed.append(frame)
        }
    }

    /// A frame moved and shrunk to lie fully inside `visible`, cascaded by 20 pt while its origin
    /// coincides with one of `others` (TABS-G2, TABS-G9).
    public nonisolated static func fittedFrame(_ frame: CGRect, in visible: CGRect, avoiding others: [CGRect]) -> CGRect {
        var result = frame
        result.size.width = min(result.width, visible.width)
        result.size.height = min(result.height, visible.height)
        result.origin.x = min(max(result.minX, visible.minX), visible.maxX - result.width)
        result.origin.y = min(max(result.minY, visible.minY), visible.maxY - result.height)
        var attempts = 0
        while others.contains(where: { abs($0.minX - result.minX) < 1 && abs($0.maxY - result.maxY) < 1 }), attempts < 50 {
            attempts += 1
            let x = result.minX + cascadeOffset
            let y = result.minY - cascadeOffset
            result.origin.x = x + result.width > visible.maxX ? visible.minX : x
            result.origin.y = y < visible.minY ? visible.maxY - result.height : y
        }
        return result
    }
}

// MARK: - Default file browser (DEV-191 … DEV-193)

/// Whether MacExplorer is the default file browser, and the explicit changes of `app.makeDefaultFileBrowser`.
public protocol DefaultFileBrowserControlling: AnyObject {
    /// The last known state (`nil` before the first ``refresh()``); menus read it synchronously.
    var isDefault: Bool? { get }
    /// Why this copy may not change system defaults (MAC-G077: it runs from a disk image or an
    /// App Translocation path), as of the last ``refresh()``; `nil` when it may.
    var launchLocationIssue: LaunchLocationIssue? { get }
    /// Re-reads the state from the system (app activation, before the menu opens).
    func refresh() async
    /// Makes MacExplorer the folder handler and the `NSFileViewer` (only after the user confirmed).
    func makeDefault() async throws(ExplorerError)
    /// Restores Finder as the folder handler.
    func restoreFinder() async throws(ExplorerError)
}

/// The production ``DefaultFileBrowserControlling`` over ExplorerSystem's `DefaultFileViewerService`.
public final class LiveDefaultFileBrowser: DefaultFileBrowserControlling {
    private let service: DefaultFileViewerService
    public private(set) var isDefault: Bool?
    public private(set) var launchLocationIssue: LaunchLocationIssue?
    /// Reads the launch location (a volume property of the app bundle) off the main actor.
    private let queue = DispatchQueue(label: "de.macexplorer.commands.defaultBrowser")

    /// An adapter over a service (the running copy by default).
    public init(service: DefaultFileViewerService = DefaultFileViewerService()) {
        self.service = service
    }

    public func refresh() async {
        launchLocationIssue = await Self.readLaunchLocationIssue(of: service, on: queue)
        isDefault = await service.status().isDefault
    }

    /// `DefaultFileViewerService.launchLocationIssue()` on `queue` (it reads the bundle's volume).
    private nonisolated static func readLaunchLocationIssue(of service: DefaultFileViewerService, on queue: DispatchQueue) async -> LaunchLocationIssue? {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: service.launchLocationIssue()) }
        }
    }

    public func makeDefault() async throws(ExplorerError) {
        try await service.makeDefault()
        await refresh()
    }

    public func restoreFinder() async throws(ExplorerError) {
        try await service.restoreFinder()
        await refresh()
    }
}

// MARK: - Updates (MAC-G070)

/// Checks GitHub for a newer MacExplorer and installs it the way this copy was installed.
public protocol UpdateControlling: AnyObject {
    /// Whether this copy can update itself (a signed release build; local builds cannot).
    var supportsUpdates: Bool { get }
    /// The running version.
    var currentVersion: String? { get }
    /// How this copy updates (Homebrew or the disk image).
    func installation() async -> UpdateInstallation
    /// The latest release if it is newer than the running copy.
    func availableUpdate() async throws(UpdateFailure) -> AvailableUpdate?
    /// Downloads and checks the update, then starts the installer that waits until MacExplorer
    /// has quit, replaces it and opens it again. The caller quits the app afterwards.
    func install(_ update: AvailableUpdate) async throws(UpdateFailure)
    /// Opens the release page in the browser.
    func openReleasePage(_ update: AvailableUpdate)
}

/// The production ``UpdateControlling`` over ExplorerSystem's `UpdateService`.
public final class LiveUpdater: UpdateControlling {
    private let service: UpdateService
    /// Reading the running copy's signature once is enough.
    public private(set) lazy var supportsUpdates: Bool = service.supportsUpdates

    /// An adapter over a service (the running copy by default).
    public init(service: UpdateService = UpdateService()) {
        self.service = service
    }

    public var currentVersion: String? { service.version?.description }

    public func installation() async -> UpdateInstallation { await service.installation() }

    public func availableUpdate() async throws(UpdateFailure) -> AvailableUpdate? { try await service.availableUpdate() }

    public func install(_ update: AvailableUpdate) async throws(UpdateFailure) {
        let prepared = try await service.prepare(update)
        try service.launchInstaller(prepared, waitingFor: ProcessInfo.processInfo.processIdentifier)
    }

    public func openReleasePage(_ update: AvailableUpdate) {
        NSWorkspace.shared.open(update.releasePage)
    }
}

// MARK: - Folders the user cannot read (DEV-162)

/// "Open as Administrator (Read-Only)" (DEV-162): shows a folder the user has no permission to
/// read in a tab, listed read-only through the administrator helper (D-55,
/// `PrivilegedExecuting.listDirectory`); copying out of it uses elevated rights. The app
/// connects it to the model's read-only administrator listing of the folder.
public protocol AdministratorFolderBrowsing: AnyObject {
    /// Shows `folder` read-only in `tab`. Throws `cancelled` when the user declines the
    /// authentication.
    func showReadOnly(_ folder: URL, in tab: TabModel) async throws(ExplorerError)
}

// MARK: - Terminal (NAV-047)

/// Opens the configured terminal app (`integrations.terminalApp`).
public protocol TerminalLaunching: AnyObject {
    /// Opens a terminal window at a folder (`cmd`, `terminal`, `zsh` typed into the address bar).
    func openWindow(at folder: URL, terminalBundleIdentifier: String) async throws(ExplorerError)
    /// Opens a new terminal tab at a folder (Terminal's and iTerm's services, a window when the
    /// service fails; MAC-G091).
    func openTab(at folder: URL, terminalBundleIdentifier: String) async throws(ExplorerError)
    /// Runs a command line in a terminal at a folder (NAV-047: a 0700 `.command` file).
    func runCommand(_ commandLine: String, in folder: URL, terminalBundleIdentifier: String) async throws(ExplorerError)
    /// Opens an SSH login and answers its password question with the saved password (SRV-011).
    func openSSH(_ key: ServerPasswordKey, port: Int?, password: ServerPassword, terminalBundleIdentifier: String) async throws(ExplorerError)
}

/// The production ``TerminalLaunching`` over ExplorerSystem's `TerminalLauncher`.
public final class LiveTerminalLauncher: TerminalLaunching {
    private let launcher: TerminalLauncher

    /// An adapter over a launcher.
    public init(launcher: TerminalLauncher = TerminalLauncher()) {
        self.launcher = launcher
    }

    public func openWindow(at folder: URL, terminalBundleIdentifier: String) async throws(ExplorerError) {
        _ = try await launcher.openWindow(at: folder, terminalBundleIdentifier: terminalBundleIdentifier)
    }

    public func openTab(at folder: URL, terminalBundleIdentifier: String) async throws(ExplorerError) {
        _ = try await launcher.openTab(at: folder, terminalBundleIdentifier: terminalBundleIdentifier)
    }

    public func runCommand(_ commandLine: String, in folder: URL, terminalBundleIdentifier: String) async throws(ExplorerError) {
        _ = try await launcher.runCommand(commandLine, in: folder, terminalBundleIdentifier: terminalBundleIdentifier)
    }

    public func openSSH(_ key: ServerPasswordKey, port: Int?, password: ServerPassword, terminalBundleIdentifier: String) async throws(ExplorerError) {
        _ = try await launcher.openSSH(key, port: port, password: password, terminalBundleIdentifier: terminalBundleIdentifier)
    }
}

// MARK: - Launching apps with arguments (NAV-047)

/// Launches an app with command-line arguments (`notepad file.txt` typed into the address bar).
public protocol ApplicationLaunching: AnyObject {
    /// Launches the app with the arguments.
    func launch(_ applicationURL: URL, arguments: [String]) async throws(ExplorerError)
}

/// The production ``ApplicationLaunching`` over ExplorerSystem's `ApplicationService`.
public final class LiveApplicationLauncher: ApplicationLaunching {
    private let service: ApplicationService

    /// An adapter over Launch Services.
    public init(service: ApplicationService = ApplicationService()) {
        self.service = service
    }

    public func launch(_ applicationURL: URL, arguments: [String]) async throws(ExplorerError) {
        try await service.launch(applicationURL, arguments: arguments)
    }
}

// MARK: - Templates (OPS-096 … OPS-098, D-44)

/// The New ▸ templates.
public protocol TemplateProviding: AnyObject {
    /// The templates in menu order (built-ins and user templates).
    func templates() async throws -> [NewItemTemplate]
    /// The Templates folder, created when missing (`file.openTemplatesFolder`).
    func ensureTemplatesFolder() async throws -> URL
}

/// The production ``TemplateProviding`` over ExplorerOperations' `TemplateStore`.
public final class LiveTemplates: TemplateProviding {
    private let store: TemplateStore

    /// An adapter over a store.
    public init(store: TemplateStore) {
        self.store = store
    }

    public func templates() async throws -> [NewItemTemplate] { try await store.templates() }
    public func ensureTemplatesFolder() async throws -> URL { try await store.ensureFolderExists() }
}

// MARK: - Finder (DEV-203)

/// Show in Finder.
public protocol FinderRevealing: AnyObject {
    /// Opens the items' folders in Finder and selects the items when Automation allows it.
    func showInFinder(_ urls: [URL]) async throws(ExplorerError)
    /// Empties the Trash through Finder (without Full Disk Access, DEV-106).
    func emptyTrashWithFinder() async throws(ExplorerError)
    /// Brings Finder to the front with a window (an iPhone's app documents, DEV-029).
    func openFinder() async throws(ExplorerError)
}

/// The production ``FinderRevealing`` over ExplorerSystem's `FinderBridge`.
public final class LiveFinderBridge: FinderRevealing {
    private let bridge: FinderBridge

    /// An adapter over a bridge.
    public init(bridge: FinderBridge = FinderBridge()) {
        self.bridge = bridge
    }

    public func showInFinder(_ urls: [URL]) async throws(ExplorerError) {
        _ = try await bridge.showInFinder(urls)
    }

    public func emptyTrashWithFinder() async throws(ExplorerError) {
        try await bridge.emptyTrashWithFinder()
    }

    public func openFinder() async throws(ExplorerError) {
        guard let finder = await InstalledApplications.url(forBundleIdentifier: Self.finderBundleIdentifier) else {
            throw ExplorerError(.notFound, itemName: "Finder")
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        do {
            _ = try await NSWorkspace.shared.openApplication(at: finder, configuration: configuration)
        } catch {
            throw ExplorerError(error, url: finder)
        }
    }

    /// Finder's bundle identifier.
    nonisolated static let finderBundleIdentifier = "com.apple.finder"
}

// MARK: - Printing (DEV-147)

/// Prints documents.
public protocol DocumentPrinting: AnyObject {
    /// Prints documents: PDFs, images and plain text in MacExplorer with the print panel, the
    /// others with their default apps (the print Apple Event per app).
    func printDocuments(_ urls: [URL]) async throws(ExplorerError)
}

/// The production ``DocumentPrinting`` (DEV-147): PDFs, images and plain text print in-process
/// through the standard print panel (images with the layout accessory); the other documents are
/// grouped by default app and each app gets one print event. Documents without an app report
/// `notFound`.
public final class LiveDocumentPrinter: DocumentPrinting {
    private let appleEvents: AppleEventsClient
    private let applications: any ApplicationOpening
    /// Runs a prepared print operation (the print panel); tests record instead.
    var runOperation: (NSPrintOperation) async -> Void = { await InProcessPrinting.run($0) }

    /// An adapter over the Apple Events client and Launch Services.
    public init(appleEvents: AppleEventsClient = AppleEventsClient(), applications: any ApplicationOpening) {
        self.appleEvents = appleEvents
        self.applications = applications
    }

    public func printDocuments(_ urls: [URL]) async throws(ExplorerError) {
        let inProcess = urls.filter { PrintRoute.route(for: $0) != .application }
        let others = urls.filter { PrintRoute.route(for: $0) == .application }
        var failure: ExplorerError?
        if !others.isEmpty {
            do throws(ExplorerError) {
                try await printWithApplications(others)
            } catch {
                failure = error
            }
        }
        if !inProcess.isEmpty {
            let contents = await InProcessPrinting.read(inProcess)
            if let unreadable = inProcess.first(where: { contents[$0] == nil }), failure == nil {
                failure = ExplorerError(.notFound, url: unreadable)
            }
            for prepared in InProcessPrinting.operations(for: inProcess, contents: contents, printInfo: InProcessPrinting.printInfo()) {
                await runOperation(prepared.operation)
            }
        }
        if let failure { throw failure }
    }

    /// One print event per default app.
    private func printWithApplications(_ urls: [URL]) async throws(ExplorerError) {
        let plan = await applications.openPlan(for: urls)
        if let missing = plan.unassociated.first { throw ExplorerError(.notFound, url: missing) }
        for group in plan.groups {
            guard let bundleIdentifier = group.application.bundleIdentifier else { continue }
            try await appleEvents.send(.printDocuments(group.urls, bundleIdentifier: bundleIdentifier))
        }
    }
}

// MARK: - Text scale (A11Y-G081, D-66)

/// The app-wide text scale that View ▸ Text Size steps (ExplorerDesign's `TextScale` has exactly
/// these members; the app declares the conformance). The handlers persist the returned factor in
/// `accessibility.textSize`.
public protocol TextScaleControlling: AnyObject {
    /// Whether *Bigger* is possible (disabled at 225 %).
    var canIncrease: Bool { get }
    /// Whether *Smaller* is possible (disabled at 85 %).
    var canDecrease: Bool { get }
    /// Whether the scale follows the system text size (*Default Size*).
    var followsSystem: Bool { get }
    /// The next larger step; returns the new factor, `nil` at the maximum.
    func increase() -> Double?
    /// The next smaller step; returns the new factor, `nil` at the minimum.
    func decrease() -> Double?
    /// Follows the system again.
    func resetToDefault()
}

// MARK: - The environment

/// The injectable services of the command handlers beyond ``AppServices``. A missing optional
/// service disables the commands that need it.
public final class CommandEnvironment {
    /// App and window actions.
    public var application: any ApplicationActionPerforming
    /// The default file browser integration.
    public var defaultFileBrowser: (any DefaultFileBrowserControlling)?
    /// The terminal launcher.
    public var terminal: (any TerminalLaunching)?
    /// The New ▸ templates.
    public var templates: (any TemplateProviding)?
    /// Show in Finder.
    public var finder: (any FinderRevealing)?
    /// Printing.
    public var printer: (any DocumentPrinting)?
    /// System services performed with a folder (Services ▸ of the background menu).
    public var services: (any ServicePerforming)?
    /// The app-wide text scale.
    public var textScale: (any TextScaleControlling)?
    /// Launching apps with arguments.
    public var launcher: (any ApplicationLaunching)?
    /// Ejecting volumes, disk images and discs (`drive.*`).
    public var drives: (any DriveServicing)?
    /// Network shares and remote access (`network.*`).
    public var network: (any NetworkServicing)?
    /// Cloud files (`cloud.*`).
    public var cloud: (any CloudServicing)?
    /// Network sharing of folders (Give Access To ▸); the app injects it with its administrator path.
    public var folderSharing: (any FolderSharingServicing)?
    /// The archive name encodings (`nil`: the archive reader of the location services).
    public var archiveEncodings: (any ArchiveNameEncodingControlling)?
    /// Image actions (`image.*`).
    public var images: (any ImageServicing)?
    /// System Settings panes and system apps.
    public var systemLinks: (any SystemLinking)?
    /// The Tools menu integrations.
    public var tools: (any ToolServicing)?
    /// Quick Actions and custom actions.
    public var quickActions: (any QuickActionServicing)?
    /// The on-device AI actions.
    public var ai: (any AIServicing)?
    /// Adding media to Music.
    public var music: (any MusicLibraryAdding)?
    /// The slide show.
    public var slideShow: (any SlideShowPresenting)?
    /// Panels without a ``DialogPresenting`` method (help, tags, AI, Home and Gallery sheets).
    public var panels: (any CommandPanelPresenting)?
    /// The engine's services for jobs the model has no intent for (hard links, imports); `nil`
    /// uses those of the production job factory.
    public var operationServices: OperationServices?
    /// Deleting and importing the files of cameras and phones (DEV-028, DEV-031); `nil` uses
    /// the app's device browser (``deviceContent(in:)``).
    public var deviceContent: (any DeviceContentManaging)?
    /// The editors of Edit with (DEV-150).
    public var editorResolver: any EditorResolving = LiveEditorResolver()
    /// The administrator path of ExplorerSystem (the vetted allow-list of D-55): renaming the
    /// startup volume (DEV-016) and turning on Spotlight indexing (SRCH-102); the app injects it.
    public var administrator: (any AdministratorCommandRunning)?
    /// The administrator helper of ExplorerOperations (D-55) that Get Access Permanently… hands
    /// to `PermissionsJob.grantAccessPermanently` (DEV-162); the app injects the engine's
    /// executor. `nil` disables the command.
    public var privileged: (any PrivilegedExecuting)?
    /// The read-only administrator listing of Open as Administrator (Read-Only) (DEV-162); `nil`
    /// disables the command.
    public var administratorFolders: (any AdministratorFolderBrowsing)?
    /// The Spotlight state of volumes (Turn On Indexing for This Volume…, SRCH-102).
    public var indexStatus: (any VolumeIndexStatusReading)?
    /// Checking for and installing updates (MAC-G070); `nil` hides Check for Updates…. The app
    /// injects ``LiveUpdater`` only for the running app on the user's data.
    public var updates: (any UpdateControlling)?
    /// Finder's sidebar for the experimental pin mirroring (MAC-G032); `nil` turns it off.
    public var finderSidebar: (any FinderSidebarPinning)?
    /// The previous-versions probe of Restore Previous Versions… (PANE-131); `nil` keeps the
    /// command enabled for every local item.
    public var versionProbe: (any PreviousVersionProbing)?
    /// Whether the default mail app can take items (Mail Recipient, CMD-216); the production
    /// check asks the Compose Email sharing service.
    public var canComposeMail: ([URL]) -> Bool = { CommandEnvironment.systemCanComposeMail($0) }
    /// Whether a key press is being handled now (key-equivalent matching), as opposed to a menu
    /// opened with the pointer (MENUS-G9); tests inject it.
    public var isHandlingKeyEvent: () -> Bool = { NSApp?.currentEvent?.type == .keyDown }
    /// Forwards the delete key being handled to the key window's editing field editor (⌘⌫
    /// deletes to the start of the line, ⌦ forward; MENUS-G9); returns whether a field editor
    /// took it. Tests inject it.
    public var forwardDeleteKeyToFieldEditor: () -> Bool = { CommandEnvironment.forwardCurrentDeleteKeyToFieldEditor() }

    /// Sends `deleteToBeginningOfLine:` (⌘⌫) or `deleteForward:` (⌦, ⇧⌦) to the field editor of
    /// the key window, when one edits.
    public static func forwardCurrentDeleteKeyToFieldEditor() -> Bool {
        guard let editor = NSApp?.keyWindow?.firstResponder as? NSTextView, editor.isFieldEditor else { return false }
        let key = NSApp?.currentEvent?.charactersIgnoringModifiers?.unicodeScalars.first?.value
        let forward = key == UInt32(NSDeleteFunctionKey)
        editor.doCommand(by: forward ? #selector(NSResponder.deleteForward(_:)) : #selector(NSResponder.deleteToBeginningOfLine(_:)))
        return true
    }

    /// Whether the event being handled is a digit key on the numeric keypad (⌘ plus a keypad
    /// digit never selects a tab, TAB-014); tests inject it.
    public var isNumericKeypadKeyEvent: () -> Bool = { CommandEnvironment.currentEventIsNumericKeypadDigit() }

    /// Whether `NSApp.currentEvent` is a digit key pressed on the numeric keypad (arrow keys
    /// carry the keypad flag too, so the character must be a digit).
    public static func currentEventIsNumericKeypadDigit() -> Bool {
        guard let event = NSApp?.currentEvent, event.type == .keyDown, event.modifierFlags.contains(.numericPad),
              let characters = event.charactersIgnoringModifiers, characters.count == 1 else { return false }
        return characters.unicodeScalars.allSatisfy { ("0"..."9").contains($0) }
    }

    /// The number of connected displays (Set as Desktop Picture asks All Displays or This
    /// Display only with more than one, DEV-144); tests inject it.
    public var displayCount: () -> Int = { NSScreen.screens.count }
    /// Whether the user interface is laid out right to left (titles such as "Close Tabs to the
    /// Left", TAB-011); tests inject it.
    public var isRightToLeft: () -> Bool = { NSApp?.userInterfaceLayoutDirection == .rightToLeft }

    /// The Compose Email sharing service, created once.
    private static let composeService = NSSharingService(named: .composeEmail)

    /// Whether the system's Compose Email service can send items.
    public static func systemCanComposeMail(_ items: [URL]) -> Bool {
        composeService?.canPerform(withItems: items) ?? false
    }

    /// An environment; every optional service defaults to `nil`.
    public init(application: any ApplicationActionPerforming, defaultFileBrowser: (any DefaultFileBrowserControlling)? = nil,
                terminal: (any TerminalLaunching)? = nil, templates: (any TemplateProviding)? = nil, finder: (any FinderRevealing)? = nil,
                printer: (any DocumentPrinting)? = nil, services: (any ServicePerforming)? = nil, textScale: (any TextScaleControlling)? = nil,
                launcher: (any ApplicationLaunching)? = nil, drives: (any DriveServicing)? = nil, network: (any NetworkServicing)? = nil,
                cloud: (any CloudServicing)? = nil, folderSharing: (any FolderSharingServicing)? = nil, images: (any ImageServicing)? = nil, systemLinks: (any SystemLinking)? = nil,
                tools: (any ToolServicing)? = nil, quickActions: (any QuickActionServicing)? = nil, ai: (any AIServicing)? = nil,
                music: (any MusicLibraryAdding)? = nil, slideShow: (any SlideShowPresenting)? = nil,
                panels: (any CommandPanelPresenting)? = nil, operationServices: OperationServices? = nil) {
        self.launcher = launcher
        self.application = application
        self.defaultFileBrowser = defaultFileBrowser
        self.terminal = terminal
        self.templates = templates
        self.finder = finder
        self.printer = printer
        self.services = services
        self.textScale = textScale
        self.drives = drives
        self.network = network
        self.cloud = cloud
        self.folderSharing = folderSharing
        self.images = images
        self.systemLinks = systemLinks
        self.tools = tools
        self.quickActions = quickActions
        self.ai = ai
        self.music = music
        self.slideShow = slideShow
        self.panels = panels
        self.operationServices = operationServices
    }

    /// The production environment: AppKit actions, the service packages' integrations and the
    /// Templates folder `<stores directory>/Templates` (the folder `shell:Templates` names). The
    /// text scale and the panels are injected by the app (they live in the UI packages).
    ///
    /// - Parameters:
    ///   - stores: The opened stores.
    ///   - applications: Launch Services (printing).
    ///   - volumeReleaser: Releases MacExplorer's handles before an eject (the app's `VolumeMonitor`).
    ///   - notifier: Posts "can now be safely removed" after an eject.
    ///   - operationServices: The engine's services (hard links, imports).
    public static func live(stores: StoreSet, applications: any ApplicationOpening, volumeReleaser: (any VolumeReleasing)? = nil,
                            notifier: (any DeviceNotificationPosting)? = nil, operationServices: OperationServices? = nil) -> CommandEnvironment {
        let templatesFolder = stores.environment.directory.url.appending(component: "Templates", directoryHint: .isDirectory)
        let home = stores.environment.homeDirectory
        let runner = ProcessRunner()
        let environment = CommandEnvironment(
            application: AppKitApplicationActions(),
            defaultFileBrowser: LiveDefaultFileBrowser(),
            terminal: LiveTerminalLauncher(),
            templates: LiveTemplates(store: TemplateStore(folder: templatesFolder)),
            finder: LiveFinderBridge(),
            printer: LiveDocumentPrinter(applications: applications),
            services: SystemServicePerformer(),
            launcher: LiveApplicationLauncher(),
            drives: LiveDriveServices(runner: runner, releaser: volumeReleaser, notifier: notifier),
            network: LiveNetworkServices(runner: runner),
            cloud: LiveCloudServices(homeDirectory: home),
            images: LiveImageServices(),
            systemLinks: SystemLinks(),
            tools: LiveToolServices(homeDirectory: home),
            quickActions: QuickActionService(),
            ai: AIActions(),
            music: LiveMusicLibrary(),
            slideShow: LiveSlideShow(),
            operationServices: operationServices
        )
        environment.versionProbe = LivePreviousVersionProbe()
        environment.finderSidebar = LiveFinderSidebarPinning()
        environment.indexStatus = LiveVolumeIndexStatus()
        return environment
    }
}
