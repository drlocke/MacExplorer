import ExplorerCore
import ExplorerModel
import ExplorerStores
import Foundation

/// The Go menu (NAV-070 … NAV-084, NAV-076, NAV-141, D-33, D-35): Back, Forward, Up, Enclosing
/// Folder in New Tab, History ▸, Recent/Frequent/Pinned Folders ▸, the destinations and Go to
/// Folder… and Connect to Server… (DEV-044). Destinations navigate the active tab (⌘ opens a
/// new tab); without a window they open one.
final class GoCommands: CommandHandler {
    let environment: CommandEnvironment

    init(environment: CommandEnvironment) {
        self.environment = environment
    }

    /// The AirDrop window's app (Finder's AirDrop, `go.airDrop`, DEV-139).
    static let airDropApplication = URL(filePath: "/System/Library/CoreServices/Finder.app/Contents/Applications/AirDrop.app", directoryHint: .isDirectory)

    /// The folder of each home-folder destination.
    static let homeSubfolders: [CommandID: String] = [
        .goDesktop: "Desktop", .goDocuments: "Documents", .goDownloads: "Downloads", .goPictures: "Pictures", .goMusic: "Music",
        .goMovies: "Movies", .goLibrary: "Library",
    ]

    /// The fixed virtual destinations.
    static let virtualDestinations: [CommandID: Location] = [
        .goHome: .home, .goGallery: .gallery, .goThisMac: .thisMac, .goLibraries: .libraries, .goNetwork: .network, .goTrash: .trash,
        .goApplications: .special(.applications), .goUtilities: .special(.utilities),
    ]

    var commandIDs: [CommandID] {
        [.goBack, .goForward, .goUp, .goEnclosingInNewTab, .goHistory, .goRecentFolders, .goClearRecentFolders, .goFrequentFolders,
         .goPinnedFolders, .goHomeFolder, .goTags, .goICloudDrive, .goCloudStorage, .goAirDrop, .goGoToFolder, .networkConnectToServer, .goRecents]
            + Array(Self.homeSubfolders.keys).sorted() + Array(Self.virtualDestinations.keys).sorted()
    }

    // MARK: Validation

    func state(for command: CommandID, in context: CommandContext) -> CommandState {
        let app = context.app
        switch command {
        case .goBack:
            return .enabledIf(context.tab?.canGoBack ?? false)
        case .goForward:
            return .enabledIf(context.tab?.canGoForward ?? false)
        case .goUp:
            return .enabledIf(context.tab?.canGoUp ?? false)
        case .goEnclosingInNewTab:
            return .enabledIf(context.tab?.canGoUp ?? false && context.window != nil)
        case .goHistory:
            guard let tab = context.tab else { return .disabled }
            if case .historyEntry(let id)? = context.payload { return .toggle(tab.history.current.id == id) }
            return .enabledIf(tab.canGoBack || tab.canGoForward)
        case .goRecentFolders, .goClearRecentFolders:
            return .enabledIf(app.settings[AppSettings.Keys.privacyShowFrequentFolders])
        case .goFrequentFolders:
            return .enabledIf(app.settings[AppSettings.Keys.privacyShowFrequentFolders])
        case .goPinnedFolders:
            return .enabledIf(!app.stores.quickAccess.pins.isEmpty)
        case .goICloudDrive:
            return .enabledIf(app.providedFolders()[.iCloudDrive] != nil)
        case .goCloudStorage:
            if case .url = context.payload { return .enabled }
            return .enabledIf(!app.cloudRoots.isEmpty)
        case .goGoToFolder:
            return .enabledIf(context.payload != nil || app.dialogs != nil)
        case .goRecents:
            return .enabledIf(app.home.isRecentAvailable)
        case .networkConnectToServer:
            return .enabledIf(app.dialogs != nil && app.services.networkMounter != nil)
        default:
            return .enabled
        }
    }

    // MARK: Performing

    func perform(_ command: CommandID, in context: CommandContext) async -> CommandResult {
        let app = context.app
        if let location = Self.virtualDestinations[command] {
            await go(to: location, in: context)
            return .performed
        }
        if let name = Self.homeSubfolders[command] {
            await go(to: .folder(at: app.homeDirectory.appending(component: name, directoryHint: .isDirectory)), in: context) // posix-name: standard home folder
            return .performed
        }
        switch command {
        case .goBack:
            guard let tab = context.tab else { return .unavailable }
            await tab.goBack()
        case .goForward:
            guard let tab = context.tab else { return .unavailable }
            await tab.goForward()
        case .goUp:
            guard let tab = context.tab else { return .unavailable }
            await tab.goUp()
        case .goEnclosingInNewTab:
            guard let tab = context.tab, let window = context.window,
                  let up = NavigationHistory.upTarget(from: tab.location, in: app.volumeSnapshot, serversUnderNetwork: app.serversUnderNetwork) else {
                return .unavailable
            }
            window.openTab(at: up.location, activate: true, selecting: up.selecting.map { [$0] } ?? [])
        case .goHistory:
            guard case .historyEntry(let id)? = context.payload, let tab = context.tab else { return .performed }
            await tab.jump(toEntry: id)
        case .goRecentFolders, .goFrequentFolders, .goPinnedFolders, .goCloudStorage:
            switch context.payload {
            case .url(let url)?: await go(to: .folder(at: url), in: context)
            case .location(let location)?: await go(to: location, in: context)
            default: break
            }
        case .goClearRecentFolders:
            app.stores.recentItems.clearRecentFolders()
        case .goHomeFolder:
            await go(to: .folder(at: app.homeDirectory), in: context)
        case .goTags:
            if case .tag(let tag)? = context.payload {
                await go(to: .tag(tag), in: context)
            } else {
                await go(to: .allTags, in: context)
            }
        case .goICloudDrive:
            guard let folder = app.providedFolders()[.iCloudDrive] else { return .unavailable }
            await go(to: .folder(at: folder), in: context)
        case .goAirDrop:
            await app.openIntents.openFiles([Self.airDropApplication], window: context.window)
        case .goGoToFolder:
            return await goToFolder(in: context)
        case .goRecents:
            return await showRecents(in: context)
        case .networkConnectToServer:
            return await connectToServer(in: context)
        default:
            return .unhandled
        }
        return .performed
    }

    /// Navigates the active tab (the Go menu never follows `general.browseFolders`, TAB-033);
    /// ⌘ opens a new tab, no window opens one.
    func go(to location: Location, in context: CommandContext) async {
        let app = context.app
        let gesture: OpenGesture = context.modifiers.contains(.command) ? .commandClick : .primary
        let intent = app.openIntents.intent(for: location, gesture: gesture, surface: .goMenu, modifiers: context.modifiers)
        if context.tab == nil, context.window == nil {
            await app.openWindow(at: location)
            return
        }
        await app.openIntents.perform(intent, in: context.tab)
    }

    /// Recents (⇧⌘F, D-33, NAV-076): Home with the Recent section expanded and focused; ⌘ opens
    /// it in a new tab, no window opens one. Nothing happens while the section cannot be shown.
    private func showRecents(in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard app.home.isRecentAvailable else { return .unavailable }
        let tab: TabModel
        if let window = context.window ?? context.tab?.window, let current = context.tab ?? window.activeTab {
            tab = context.modifiers.contains(.command) ? window.openTab(at: .home, activate: true) : current
        } else {
            let window = await app.openWindow(at: .home)
            guard let active = window.activeTab else { return .unavailable }
            tab = active
        }
        return await app.home.focusRecent(in: tab) ? .performed : .unavailable
    }

    /// Connect to Server… (⌘K, DEV-044): the sheet with recent and favorite servers; the share is
    /// mounted with the system authentication UI and opened. "Reconnect at login" keeps a mapping
    /// for the reconnect at launch (DEV-045).
    private func connectToServer(in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let dialogs = app.dialogs, app.services.networkMounter != nil else { return .unavailable }
        let store = app.stores.networkLocations
        let request = ConnectToServerRequest(recentServers: store.recentServers, favoriteServers: store.favoriteServers)
        guard let result = await dialogs.connectToServer(request, anchor: context.dialogAnchor) else { return .cancelled }
        let connection = await NetworkCommands.connect(to: result.url, usingDifferentCredentials: result.usesOtherCredentials, in: context, environment: environment)
        if result.keepsAsServer, connection != .cancelled, connection != .failed { app.servers.keep(result.url, windowID: context.window?.id, tabID: context.tab?.id) }
        switch connection {
        case .cancelled:
            return .cancelled
        case .failed, .openedRemoteAccess:
            return .performed
        case .mounted(let mountPoint, let folder):
            if result.reconnectsAtLogin {
                let drive = store.saveMapping(NetworkLocationStore.MappedDrive(url: result.url, label: result.driveLetter, reconnectAtLogin: true,
                                                                              useDifferentCredentials: result.usesOtherCredentials))
                store.recordConnection(of: drive.id, mountPath: mountPoint.commandPath)
            }
            await go(to: .folder(at: folder), in: context)
            return .performed
        }
    }

    /// Go to Folder… (D-35): the sheet with completion and history, or the text of the payload
    /// (the address bar commits typed text this way); the address resolution runs through
    /// ``AddressCommands/perform(_:text:in:)``.
    private func goToFolder(in context: CommandContext) async -> CommandResult {
        let app = context.app
        let text: String
        if case .string(let payload)? = context.payload {
            text = payload
        } else {
            guard let dialogs = app.dialogs else { return .unavailable }
            let current = context.tab?.location ?? .home
            let request = GoToFolderRequest(initialText: "", history: app.stores.addressHistory.entries.map(\.text), currentLocation: current)
            guard let typed = await dialogs.goToFolder(request, anchor: context.dialogAnchor) else { return .cancelled }
            text = typed
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .cancelled }
        return await AddressCommands.go(to: trimmed, in: context, environment: environment)
    }
}
