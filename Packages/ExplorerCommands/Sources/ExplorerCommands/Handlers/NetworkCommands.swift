import ExplorerCore
import ExplorerModel
import ExplorerStores
import ExplorerSystem
import Foundation

/// The network commands (DEV-043 … DEV-057, DEVICES-G1 … DEVICES-G5, PANE-163): Map Network
/// Drive…, Disconnect Network Drive…, Add a Network Location…, Remove Network Location, and for a
/// computer or share Disconnect, Connect As…, Forget Password…, Share Screen…, Remote Desktop…,
/// Connect with SSH…, Open Device Webpage, Copy Server Address, Reconnect at Login and Network
/// Settings…. Connect to Server… is a Go command (``GoCommands``).
///
/// Connect As… uses the system's authentication dialog, the remote-access apps authenticate
/// themselves. Only the servers of the list can have a password saved here (SRV-011).
final class NetworkCommands: CommandHandler {
    let environment: CommandEnvironment

    init(environment: CommandEnvironment) {
        self.environment = environment
    }

    let commandIDs: [CommandID] = [
        .networkMenu, .networkMapNetworkDrive, .networkDisconnectNetworkDrive, .networkAddNetworkLocation, .networkRemoveNetworkLocation,
        .networkDisconnect, .networkConnectAs, .networkForgetPassword, .networkShareScreen, .networkRemoteDesktop, .networkConnectSSH,
        .networkOpenDeviceWebpage, .networkCopyServerAddress, .networkReconnectAtLogin, .networkSettings,
    ]

    // MARK: Targets

    /// The computer a command acts on: the clicked or selected host, else the host the tab shows.
    static func host(in context: CommandContext) -> NetworkHost? {
        if case .networkHost(let host)? = context.clickedLocation { return host }
        if let item = context.clickedItem ?? context.singleItem, case .location(.networkHost(let host))? = VirtualItems.target(of: item) { return host }
        if context.items.isEmpty, case .networkHost(let host)? = context.tab?.location { return host }
        return nil
    }

    /// The computer whose alias Create Alias makes (DEVICES-G5): a clicked or selected host item
    /// or navigation node; `nil` for every other target.
    static func aliasHost(in context: CommandContext) -> NetworkHost? {
        if case .networkHost(let host)? = context.clickedLocation, context.items.isEmpty { return host }
        guard context.items.count == 1, let item = context.items.first, case .location(.networkHost(let host))? = VirtualItems.target(of: item) else { return nil }
        return host
    }

    /// The alias kinds Create Alias offers for a computer, the default first (DEVICES-G5): its
    /// shares (unless it is known to offer none), Screen Sharing and Remote Desktop where offered.
    static func aliasKinds(for host: NetworkHost, in app: AppModel) -> [RemoteAliasKind] {
        guard let discovered = app.network.host(for: host) else { return [.shares] }
        var kinds: [RemoteAliasKind] = []
        if discovered.hasFileSharing { kinds.append(.shares) }
        if discovered.capabilities.screenSharing { kinds.append(.screenSharing) }
        if discovered.capabilities.rdp == .capable { kinds.append(.remoteDesktop) }
        return kinds.isEmpty ? [.shares] : kinds
    }

    /// Create Alias on a computer (DEVICES-G5): with several kinds the user chooses (the shares
    /// first), then the alias file is created on the desktop, selected and undoable.
    static func createHostAlias(_ host: NetworkHost, in context: CommandContext) async -> CommandResult {
        let app = context.app
        let kinds = aliasKinds(for: host, in: app)
        var kind = kinds[0]
        if kinds.count > 1 {
            guard let dialogs = app.dialogs else { return .unavailable }
            var buttons = kinds.map { AlertButton(id: $0.rawValue, title: $0.localizedTitle) }
            buttons[0].role = .default
            buttons.append(.cancel)
            let request = AlertRequest(message: CommandTexts.hostAliasQuestion(host.name), buttons: buttons)
            guard let chosen = RemoteAliasKind(rawValue: await dialogs.showAlert(request, anchor: context.dialogAnchor).buttonID) else { return .cancelled }
            kind = chosen
        }
        let file: (fileName: String, data: Data)
        do {
            file = try RemoteAccessLauncher.aliasFile(kind, hostName: app.network.connectionHost(for: host), displayName: host.name)
        } catch {
            context.report(error)
            return .performed
        }
        let desktop = app.homeDirectory.appending(component: "Desktop", directoryHint: .isDirectory)
        let intent = FileOperationIntent.newDocument(in: desktop, name: file.fileName, content: .data(file.data), kind: .createAlias)
        return .submitted(await app.operations.submit(intent, origin: context.origin()))
    }

    /// The mounted network volumes among the targets.
    static func networkVolumes(in context: CommandContext) -> [VolumeRecord] {
        DriveCommands.volumes(in: context).filter(\.isNetworkVolume)
    }

    /// The share address of a selected mapping or network location item (This Mac ▸ Network
    /// locations), or of a mounted network volume.
    static func shareURL(in context: CommandContext) -> URL? {
        if let item = context.clickedItem ?? context.singleItem, case .string(let raw)? = item.extra[.networkLocation], let url = URL(string: raw) {
            return url
        }
        return networkVolumes(in: context).first?.remountURL
    }

    /// The mapping ("network drive") of the target.
    static func mapping(in context: CommandContext) -> NetworkLocationStore.MappedDrive? {
        let store = context.app.stores.networkLocations
        if let volume = networkVolumes(in: context).first, let drive = store.mapping(mountedAt: volume.mountPoint.commandPath) { return drive }
        return shareURL(in: context).flatMap(store.mapping(for:))
    }

    /// The saved network location of the target (not a mapping).
    static func networkLocation(in context: CommandContext) -> NetworkLocationStore.NetworkLocation? {
        guard let url = shareURL(in: context) else { return nil }
        return context.app.stores.networkLocations.networkLocations.first { $0.url.absoluteString == url.absoluteString }
    }

    /// The server address of the target: the host, or the share's server.
    static func serverURL(in context: CommandContext) -> URL? {
        if let host = host(in: context) {
            return URL(string: "smb://" + context.app.network.connectionHost(for: host))
        }
        guard let share = shareURL(in: context), let server = share.host(percentEncoded: false) else { return nil }
        return URL(string: (share.scheme ?? "smb") + "://" + server)
    }

    // MARK: Validation

    func state(for command: CommandID, in context: CommandContext) -> CommandState {
        let app = context.app
        let network = environment.network
        switch command {
        case .networkMenu:
            return .enabled
        case .networkMapNetworkDrive:
            return .enabledIf(app.dialogs != nil && app.services.networkMounter != nil)
        case .networkDisconnectNetworkDrive:
            let hasDrives = !app.volumes.networkVolumes.isEmpty || !app.stores.networkLocations.mappedDrives.isEmpty
            return .enabledIf(network != nil && hasDrives)
        case .networkAddNetworkLocation:
            return .enabledIf(app.dialogs != nil)
        case .networkRemoveNetworkLocation:
            guard Self.networkLocation(in: context) != nil else { return context.surface == .contextMenu ? .hidden : .disabled }
            return .enabled
        case .networkDisconnect:
            if let host = Self.host(in: context) { return .enabledIf(network != nil && !app.network.mountedVolumes(of: host).isEmpty) }
            return .enabledIf(network != nil && !Self.networkVolumes(in: context).isEmpty)
        case .networkConnectAs:
            return .enabledIf(network != nil && Self.host(in: context) != nil)
        case .networkForgetPassword:
            return .enabledIf(network != nil && Self.serverURL(in: context) != nil)
        case .networkShareScreen:
            guard let host = Self.host(in: context) else { return .disabled }
            guard app.network.host(for: host)?.capabilities.screenSharing == true else {
                return .unavailable(RemoteAccessLauncher.screenSharingUnavailableTooltip)
            }
            return .enabledIf(network != nil)
        case .networkRemoteDesktop:
            guard let host = Self.host(in: context) else { return .disabled }
            return .enabledIf(network != nil && app.network.host(for: host)?.capabilities.rdp != .notCapable)
        case .networkConnectSSH:
            guard let host = Self.host(in: context) else { return .disabled }
            return .enabledIf(network != nil && app.network.host(for: host)?.capabilities.ssh == true)
        case .networkOpenDeviceWebpage:
            guard let host = Self.host(in: context), let url = app.network.host(for: host)?.presentationURL else { return .hidden }
            return .enabledIf(["http", "https"].contains(url.scheme?.lowercased() ?? ""))
        case .networkCopyServerAddress:
            return .enabledIf(Self.serverURL(in: context) != nil || Self.shareURL(in: context) != nil)
        case .networkReconnectAtLogin:
            guard let drive = Self.mapping(in: context) else { return context.surface == .contextMenu ? .hidden : .disabled }
            return .toggle(drive.reconnectAtLogin)
        case .networkSettings:
            return .enabledIf(environment.systemLinks != nil)
        default:
            return .disabled
        }
    }

    // MARK: Performing

    func perform(_ command: CommandID, in context: CommandContext) async -> CommandResult {
        let app = context.app
        switch command {
        case .networkMenu:
            return .performed
        case .networkMapNetworkDrive:
            return await mapNetworkDrive(in: context)
        case .networkDisconnectNetworkDrive:
            return await disconnectNetworkDrives(in: context)
        case .networkAddNetworkLocation:
            guard let dialogs = app.dialogs else { return .unavailable }
            guard let result = await dialogs.addNetworkLocation(anchor: context.dialogAnchor) else { return .cancelled }
            _ = app.stores.networkLocations.addNetworkLocation(NetworkLocationStore.NetworkLocation(url: result.url, name: result.name))
            // "Open this network location when I click Finish" (DEV-049).
            if result.opensWhenDone { await openNetworkLocation(result.url, in: context) }
        case .networkRemoveNetworkLocation:
            guard let location = Self.networkLocation(in: context) else { return .unavailable }
            _ = app.stores.networkLocations.removeNetworkLocation(location.id)
        case .networkDisconnect:
            if let host = Self.host(in: context) {
                // DEVICES-G1: every volume of the computer; the saved mappings stay.
                return await Self.disconnect(app.network.mountedVolumes(of: host), removingMappings: false, in: context, environment: environment)
            }
            // DEV-048: Disconnect removes the mapping, Eject keeps it.
            return await Self.disconnect(Self.networkVolumes(in: context), removingMappings: true, in: context, environment: environment)
        case .networkConnectAs:
            return await connectAs(in: context)
        case .networkForgetPassword:
            return await forgetPassword(in: context)
        case .networkShareScreen:
            return await shareScreen(in: context)
        case .networkRemoteDesktop:
            return await remoteDesktop(in: context)
        case .networkConnectSSH:
            guard let host = Self.host(in: context), let network = environment.network,
                  let url = RemoteAccessLauncher.sshURL(host: app.network.connectionHost(for: host), user: nil) else { return .unavailable }
            do throws(RemoteAccessFailure) {
                try await network.openRemoteAddress(url, screenSharingApp: app.settings[AppSettings.Keys.integrationsScreenSharingApp])
            } catch {
                context.report(error.message, error: true)
            }
        case .networkOpenDeviceWebpage:
            guard let host = Self.host(in: context), let url = app.network.host(for: host)?.presentationURL,
                  ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return .unavailable }
            _ = await app.services.applications.openWithDefaultHandler(url)
        case .networkCopyServerAddress:
            guard let text = Self.serverAddressText(in: context) else { return .unavailable }
            app.clipboard.copyText(text)
            app.feedback.report(CommandTexts.addressCopied, category: .clipboard, windowID: context.window?.id)
        case .networkReconnectAtLogin:
            guard let drive = Self.mapping(in: context) else { return .unavailable }
            app.stores.networkLocations.setReconnectAtLogin(!drive.reconnectAtLogin, for: drive.id)
        case .networkSettings:
            guard let links = environment.systemLinks else { return .unavailable }
            await links.open(.network)
        default:
            return .unhandled
        }
        return .performed
    }

    /// The address Copy Server Address copies: the share of a volume or mapping, else the
    /// computer, in the style of `navigation.addressBar.networkPathStyle` (smb:// or \\server).
    static func serverAddressText(in context: CommandContext) -> String? {
        let style = context.app.settings[AppSettings.Keys.navigationAddressBarNetworkPathStyle]
        guard let url = shareURL(in: context) ?? serverURL(in: context) else { return nil }
        guard style == .unc, let host = url.host(percentEncoded: false) else { return url.absoluteString }
        let path = url.path(percentEncoded: false).split(separator: "/").joined(separator: "\\")
        return "\\\\" + host + (path.isEmpty ? "" : "\\" + path)
    }

    // MARK: Map and disconnect (DEV-044 … DEV-048)

    /// Map Network Drive… (DEV-044, DEV-045): Connect to Server with the drive options; the
    /// mapping is saved and the share opens (at the folder below the share when the address
    /// names one). A remote-access address (vnc://, rdp://, ssh://) opens its app instead.
    private func mapNetworkDrive(in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let dialogs = app.dialogs, app.services.networkMounter != nil else { return .unavailable }
        let store = app.stores.networkLocations
        let request = ConnectToServerRequest(recentServers: store.recentServers, favoriteServers: store.favoriteServers)
        guard let result = await dialogs.connectToServer(request, anchor: context.dialogAnchor) else { return .cancelled }
        let connection = await Self.connect(to: result.url, usingDifferentCredentials: result.usesOtherCredentials, in: context, environment: environment)
        if result.keepsAsServer, connection != .cancelled, connection != .failed { app.servers.keep(result.url, windowID: context.window?.id, tabID: context.tab?.id) }
        switch connection {
        case .cancelled:
            return .cancelled
        case .failed, .openedRemoteAccess:
            return .performed
        case .mounted(let mountPoint, let folder):
            let drive = store.saveMapping(NetworkLocationStore.MappedDrive(url: result.url, label: result.driveLetter, reconnectAtLogin: result.reconnectsAtLogin,
                                                                          useDifferentCredentials: result.usesOtherCredentials))
            store.recordConnection(of: drive.id, mountPath: mountPoint.commandPath)
            if let tab = context.tab {
                await tab.navigate(to: .folder(at: folder))
            } else {
                await app.openWindow(at: .folder(at: folder))
            }
            return .performed
        }
    }

    /// Opens a network location that was just added (DEV-049): it mounts and opens like the saved
    /// entry does later, WebDAV (http, https) and FTP addresses included.
    private func openNetworkLocation(_ url: URL, in context: CommandContext) async {
        guard case .mounted(_, let folder) = await Self.connect(to: url, in: context, environment: environment) else { return }
        if let tab = context.tab {
            await tab.navigate(to: .folder(at: folder))
        } else {
            await context.app.openWindow(at: .folder(at: folder))
        }
    }

    /// What connecting to a Connect to Server address did.
    enum ServerConnection: Equatable {
        /// The user cancelled the authentication.
        case cancelled
        /// Mounting failed (reported).
        case failed
        /// A remote-access address opened its app (DEVICES-G5).
        case openedRemoteAccess
        /// The share is mounted at `mountPoint`; `folder` is the folder the address names below
        /// the share (the mount point when it names none, DEV-044).
        case mounted(mountPoint: URL, folder: URL)
    }

    /// Connects to an address of Connect to Server or Map Network Drive: vnc://, rdp:// and
    /// ssh:// open Screen Sharing, the RDP client or Terminal (DEVICES-G5); file-sharing
    /// addresses are recorded as recent servers and mounted with the system authentication UI,
    /// and the path below the share is kept (`smb://nas/share/Projects/2026`). `explanation` can
    /// name a likely reason of a failure instead of the plain error (SRV-008).
    static func connect(to url: URL, usingDifferentCredentials: Bool = false, in context: CommandContext, environment: CommandEnvironment,
                        explanation: ((ExplorerError) async -> String?)? = nil) async -> ServerConnection {
        let app = context.app
        if case .remoteAccess(let remote)? = NetworkPathParser.parse(url.absoluteString) {
            guard let network = environment.network else {
                context.report(ExplorerError(.unsupported, url: remote))
                return .failed
            }
            do throws(RemoteAccessFailure) {
                try await network.openRemoteAddress(remote, screenSharingApp: app.settings[AppSettings.Keys.integrationsScreenSharingApp])
                // DEVICES-G5: remote-access addresses join Recent Servers too.
                app.stores.networkLocations.recordRecentServer(remote)
                return .openedRemoteAccess
            } catch {
                context.report(error.message, error: true)
                return .failed
            }
        }
        guard let mounter = app.services.networkMounter else { return .failed }
        app.stores.networkLocations.recordRecentServer(url)
        do {
            let mounted = try await ConnectionProgress.mount(url, usingDifferentCredentials: usingDifferentCredentials, mounter: mounter,
                                                             environment: environment, anchor: context.dialogAnchor)
            if mounted.refusedPassword { context.report(CommandTexts.savedPasswordRefused(ConnectionProgress.serverName(of: url))) }
            return .mounted(mountPoint: mounted.mountPoint, folder: mounted.folder)
        } catch {
            let failure = error.asExplorerError
            if failure.kind == .network(.userCancelled) || failure.kind == .cancelled { return .cancelled }
            if let reason = await explanation?(failure) { context.report(reason, error: true) } else { context.report(failure) }
            return .failed
        }
    }

    /// Disconnect Network Drive… (DEV-048): the selected network drives, otherwise the drives
    /// checked in the list of every mounted share and every saved mapping (all start checked).
    private func disconnectNetworkDrives(in context: CommandContext) async -> CommandResult {
        let app = context.app
        let selected = Self.networkVolumes(in: context)
        if !selected.isEmpty { return await Self.disconnect(selected, removingMappings: true, in: context, environment: environment) }
        let store = app.stores.networkLocations
        var volumes = app.volumes.networkVolumes
        // Mappings whose share is not mounted: only the saved mapping is removed.
        var unmounted = store.mappedDrives.filter { drive in !volumes.contains { store.mapping(mountedAt: $0.mountPoint.commandPath)?.id == drive.id } }
        guard !volumes.isEmpty || !unmounted.isEmpty else { return .unavailable }
        if let dialogs = app.dialogs {
            let request = Self.disconnectRequest(volumes: volumes, unmounted: unmounted, in: app)
            guard let chosen = await dialogs.chooseNetworkDrivesToDisconnect(request, anchor: context.dialogAnchor) else { return .cancelled }
            let ids = Set(chosen)
            volumes = volumes.filter { ids.contains(Self.driveID(of: $0)) }
            unmounted = unmounted.filter { ids.contains(Self.driveID(of: $0)) }
            guard !volumes.isEmpty || !unmounted.isEmpty else { return .cancelled }
        }
        // The mappings of shares that stay connected (a failed or declined disconnect) are kept.
        let result = volumes.isEmpty ? .performed : await Self.disconnect(volumes, removingMappings: true, in: context, environment: environment)
        for drive in unmounted { _ = store.removeMapping(drive.id) }
        return result
    }

    /// The identity of a mounted share in the drive list (its mount point).
    static func driveID(of volume: VolumeRecord) -> String { "volume:" + volume.mountPoint.commandPath }

    /// The identity of a saved mapping without mounted share.
    static func driveID(of drive: NetworkLocationStore.MappedDrive) -> String { "mapping:" + drive.id.uuidString }

    /// The list of Disconnect Network Drive…: the mounted shares (with their mapping label),
    /// then the saved mappings that are not connected.
    static func disconnectRequest(volumes: [VolumeRecord], unmounted: [NetworkLocationStore.MappedDrive], in app: AppModel) -> DisconnectNetworkDrivesRequest {
        let store = app.stores.networkLocations
        let style = app.settings[AppSettings.Keys.navigationAddressBarNetworkPathStyle]
        var drives = volumes.map { volume in
            let mapping = store.mapping(mountedAt: volume.mountPoint.commandPath)
            let title = VolumeNaming.displayName(for: volume, options: VolumeNaming.Options(networkPathStyle: style, mappingLabel: mapping?.label))
            return DisconnectNetworkDrivesRequest.Drive(id: driveID(of: volume), title: title, url: volume.remountURL, isMounted: true, isMapping: mapping != nil)
        }
        drives += unmounted.map { drive in
            DisconnectNetworkDrivesRequest.Drive(id: driveID(of: drive), title: drive.title(style: style), url: drive.url, isMounted: false, isMapping: true)
        }
        return DisconnectNetworkDrivesRequest(drives: drives)
    }

    /// Unmounts network volumes; a share with open files asks before a forced disconnect
    /// (DEV-048). `removingMappings` also deletes their saved mappings.
    static func disconnect(_ volumes: [VolumeRecord], removingMappings: Bool, in context: CommandContext,
                           environment: CommandEnvironment) async -> CommandResult {
        let app = context.app
        guard let network = environment.network, !volumes.isEmpty else { return .unavailable }
        var failures = await network.disconnect(volumes, force: false)
        let busy = volumes.filter { failures[$0.id]?.kind == .fileInUse }
        if !busy.isEmpty, let dialogs = app.dialogs {
            for volume in busy {
                let request = AlertRequest(message: NetworkMounter.openFilesWarning(share: VolumeNaming.displayName(for: volume)), buttons: [
                    AlertButton(id: "cancel", title: AlertButton.cancel.title, role: .default),
                    AlertButton(id: "disconnect", title: NetworkMounter.disconnectButtonTitle, role: .destructive),
                ], style: .warning)
                guard await dialogs.showAlert(request, anchor: context.dialogAnchor).buttonID == "disconnect" else { continue }
                let retry = await network.disconnect([volume], force: true)
                failures[volume.id] = retry[volume.id]
            }
        }
        let store = app.stores.networkLocations
        for volume in volumes where failures[volume.id] == nil {
            if removingMappings, let drive = store.mapping(mountedAt: volume.mountPoint.commandPath) { _ = store.removeMapping(drive.id) }
        }
        for (_, error) in failures where error.kind != .fileInUse { context.report(error) }
        return .performed
    }

    // MARK: Computers (DEVICES-G1 … DEVICES-G5)

    /// Connect As… (DEVICES-G1): a new session with the system's authentication dialog.
    private func connectAs(in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let host = Self.host(in: context), let network = environment.network else { return .unavailable }
        let mountPoints: [URL]
        do throws(ExplorerError) {
            mountPoints = try await network.connectAs(host: app.network.connectionHost(for: host))
        } catch {
            if error.kind == .network(.userCancelled) || error.kind == .cancelled { return .cancelled }
            context.report(error)
            return .performed
        }
        if let mountPoint = mountPoints.first, let tab = context.tab {
            await tab.navigate(to: .folder(at: mountPoint))
        }
        return .performed
    }

    /// Forget Password… (DEV-046): removes the keychain passwords of the server after a
    /// confirmation; "no saved password" otherwise.
    private func forgetPassword(in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let network = environment.network, let server = Self.serverURL(in: context) else { return .unavailable }
        let name = server.host(percentEncoded: false) ?? server.absoluteString
        let passwords = app.services.serverPasswords
        // Those saved for the server in the list (SRV-011), whichever user they belong to.
        let logins = app.servers.list.passwordKeys.union(Self.shareURL(in: context).flatMap { ServerPasswordKey(address: $0) }.map { [$0] } ?? [])
        let host = server.host()?.lowercased(), scheme = (server.scheme ?? "smb") + "://"
        let own = await passwords?.saved(among: logins.filter { $0.host == host && $0.account.hasPrefix(scheme) }) ?? []
        let inSystem = await network.hasSavedPassword(for: server)
        guard inSystem || !own.isEmpty else {
            context.report(CommandTexts.noSavedPassword(name))
            return .performed
        }
        if let dialogs = app.dialogs {
            let request = AlertRequest(message: NetworkCredentials.forgetPasswordConfirmation(server: name), buttons: [
                AlertButton(id: "forget", title: NetworkCredentials.forgetPasswordButtonTitle, role: .destructive), .cancel,
            ], style: .warning)
            guard await dialogs.showAlert(request, anchor: context.dialogAnchor).buttonID == "forget" else { return .cancelled }
        }
        do {
            if inSystem { _ = try await network.forgetPassword(for: server) }
            try await passwords?.apply(Dictionary(uniqueKeysWithValues: own.map { ($0, .remove) }))
        } catch {
            context.report(error)
        }
        return .performed
    }

    /// Share Screen… (DEVICES-G2): one session per selected capable computer; more than four ask.
    private func shareScreen(in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let network = environment.network else { return .unavailable }
        var hosts: [DiscoveredHost] = []
        let candidates = context.items.compactMap { item -> NetworkHost? in
            if case .location(.networkHost(let host))? = VirtualItems.target(of: item) { return host }
            return nil
        }
        for candidate in candidates.isEmpty ? [Self.host(in: context)].compactMap({ $0 }) : candidates {
            if let host = app.network.host(for: candidate), host.capabilities.screenSharing { hosts.append(host) }
        }
        let urls = hosts.compactMap { host in
            RemoteAccessLauncher.screenSharingURL(for: host, endpoint: host.screenSharingEndpoint,
                                                  sessionUser: app.network.mountedVolumes(of: host.networkHost).first?.sessionUser)
        }
        guard !urls.isEmpty else { return .unavailable }
        if RemoteAccessLauncher.needsConfirmation(forSessionCount: urls.count), let dialogs = app.dialogs {
            let request = AlertRequest(message: RemoteAccessLauncher.confirmationQuestion(count: urls.count),
                                       buttons: [AlertButton(id: "open", title: RemoteAccessLauncher.shareScreenTitle, role: .default), .cancel])
            guard await dialogs.showAlert(request, anchor: context.dialogAnchor).buttonID == "open" else { return .cancelled }
        }
        do throws(RemoteAccessFailure) {
            try await network.shareScreen(urls, app: app.settings[AppSettings.Keys.integrationsScreenSharingApp])
        } catch {
            context.report(error.message, error: true)
        }
        return .performed
    }

    /// Remote Desktop… (DEVICES-G3): an `.rdp` file opened with the installed client; without one
    /// the alert offers the client in the App Store.
    private func remoteDesktop(in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let host = Self.host(in: context), let network = environment.network else { return .unavailable }
        let user = app.network.mountedVolumes(of: host).first?.sessionUser
        do throws(RemoteAccessFailure) {
            try await network.remoteDesktop(host: app.network.connectionHost(for: host), port: nil, user: user)
        } catch {
            await Self.reportRemoteAccessFailure(error, in: context)
        }
        return .performed
    }

    /// Reports why an app did not open; without a Remote Desktop client the alert offers the one
    /// in the App Store.
    static func reportRemoteAccessFailure(_ failure: RemoteAccessFailure, in context: CommandContext) async {
        guard case .noRemoteDesktopClient = failure, let dialogs = context.app.dialogs else {
            context.report(failure.message, error: true)
            return
        }
        let request = AlertRequest(message: failure.message, buttons: [
            AlertButton(id: "appStore", title: RemoteAccessLauncher.openAppStoreTitle, role: .default), .cancel,
        ])
        if await dialogs.showAlert(request, anchor: context.dialogAnchor).buttonID == "appStore" {
            _ = await context.app.services.applications.openWithDefaultHandler(RemoteAccessLauncher.windowsAppStoreURL)
        }
    }
}
