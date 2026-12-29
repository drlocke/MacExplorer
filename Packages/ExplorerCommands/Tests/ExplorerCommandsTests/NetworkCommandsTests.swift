import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerStores
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerCommands

/// The network commands (DEV-044 … DEV-057, DEVICES-G1 … DEVICES-G5) against the recording
/// network services.
@MainActor
@Suite(.timeLimit(.minutes(10)), .limitedConcurrency) struct NetworkCommandsTests {
    private static let share = FakeVolumeEvents.volume(name: "share", mountPoint: "/Volumes/share", uuid: "SHARE", kind: .network,
                                                       fileSystemType: "smbfs", remountURL: URL(string: "smb://nas.local/share"), volumeClass: .network)
    private static let nasHost = NetworkHost(name: "NAS", hostName: "nas.local", serviceTypes: ["_smb._tcp"])

    private static func nas(capabilities: RemoteCapabilities = RemoteCapabilities(), presentationURL: URL? = nil) -> DiscoveredHost {
        DiscoveredHost(id: "nas", name: "NAS", category: .computer, symbolName: "server.rack", hostNames: ["nas.local"],
                       services: [BonjourServiceRecord(id: BonjourServiceID(name: "NAS", type: "_smb._tcp"))], discoveryMethods: [.bonjour],
                       capabilities: capabilities, presentationURL: presentationURL)
    }

    private func setup(volumes: [VolumeRecord] = [share]) async throws -> (CommandFixture, WindowModel) {
        let fixture = try await CommandFixture.make()
        try await fixture.setVolumes(volumes)
        let window = try await fixture.openWindow(at: "Documents")
        return (fixture, window)
    }

    /// Publishes a discovered host and waits until the model knows it.
    private func discover(_ host: DiscoveredHost, in fixture: CommandFixture) async throws -> ObserverToken {
        fixture.fakes.networkBrowser.setHosts([host])
        let token = fixture.app.network.beginBrowsing()
        try await eventuallyOnMain("the host is discovered") { fixture.app.network.host(for: Self.nasHost) != nil }
        return token
    }

    private func volumeContext(_ fixture: CommandFixture, _ window: WindowModel, _ volume: VolumeRecord = share) -> CommandContext {
        let item = FileItem(url: volume.mountPoint, kind: .volume)
        return CommandContext(app: fixture.app, window: window, surface: .contextMenu, targetKind: .networkVolume, clickedItem: item, items: [item])
    }

    private func hostContext(_ fixture: CommandFixture, _ window: WindowModel) -> CommandContext {
        fixture.app.dispatcher.contextMenuContext(tab: window.activeTab, window: window, targetKind: .networkHost, clickedLocation: .networkHost(Self.nasHost))
    }

    // MARK: DEVICES-G5

    @Test func remoteAccessAddressesJoinRecentServers() async throws {
        let (fixture, _) = try await setup()
        let address = try #require(URL(string: "vnc://studio.local"))
        fixture.dialogs.connectToServerResult = ConnectToServerResult(url: address, reconnectsAtLogin: false, usesOtherCredentials: false)
        #expect(await fixture.perform(.networkConnectToServer) == .performed)
        #expect(fixture.network.state.current.openedAddresses == [address])
        #expect(fixture.app.stores.networkLocations.recentServers.first == address)
    }

    @Test func aFailedRemoteAddressIsNotRecorded() async throws {
        let (fixture, _) = try await setup()
        fixture.network.state.update { $0.remoteFailure = .noHandler("vnc://studio.local") }
        fixture.dialogs.connectToServerResult = ConnectToServerResult(url: URL(string: "vnc://studio.local")!, reconnectsAtLogin: false, usesOtherCredentials: false)
        await fixture.perform(.networkConnectToServer)
        #expect(fixture.app.stores.networkLocations.recentServers.isEmpty)
    }

    /// DEVICES-G5: Create Alias on a computer with Screen Sharing and Remote Desktop offers the
    /// three kinds (the shares first) and creates the chosen alias on the desktop.
    @Test func createAliasOnAComputerOffersTheRemoteKinds() async throws {
        let (fixture, window) = try await setup()
        let token = try await discover(Self.nas(capabilities: RemoteCapabilities(screenSharing: true, rdp: .capable)), in: fixture)
        defer { token.cancel() }
        let context = hostContext(fixture, window)
        #expect(fixture.app.dispatcher.state(of: .fileCreateAlias, in: context).isEnabled)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: RemoteAliasKind.screenSharing.rawValue) }
        #expect(await fixture.app.dispatcher.perform(.fileCreateAlias, in: context) == .performed)
        guard case .showAlert(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the choice of alias kinds")
            return
        }
        #expect(request.message == CommandTexts.hostAliasQuestion("NAS"))
        #expect(request.buttons.map(\.id) == [RemoteAliasKind.shares, .screenSharing, .remoteDesktop].map(\.rawValue) + ["cancel"])
        #expect(request.buttons.first?.role == .default)
        guard case .newDocument(let folder, let name, .data(let data), .createAlias)? = fixture.lastIntent else {
            Issue.record("expected the alias file, got \(String(describing: fixture.lastIntent))")
            return
        }
        #expect(folder.commandPath == fixture.folderURL("Desktop").commandPath)
        #expect(name == "NAS.vncloc")
        let plist = try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String])
        #expect(plist["URL"]?.hasPrefix("vnc://nas.local") == true)
        let intents = fixture.jobs.intents.count
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "cancel") }
        #expect(await fixture.app.dispatcher.perform(.fileCreateAlias, in: context) == .cancelled)
        #expect(fixture.jobs.intents.count == intents, "a cancelled choice creates nothing")
    }

    @Test func createAliasOnAComputerWithOnlySharesAsksNothing() async throws {
        let (fixture, window) = try await setup()
        let token = try await discover(Self.nas(), in: fixture)
        defer { token.cancel() }
        #expect(await fixture.app.dispatcher.perform(.fileCreateAlias, in: hostContext(fixture, window)) == .performed)
        #expect(!fixture.dialogs.calls.contains { $0.name == "showAlert" })
        guard case .newDocument(_, let name, _, .createAlias)? = fixture.lastIntent else {
            Issue.record("expected the shares alias")
            return
        }
        #expect(name == "NAS.inetloc")
    }

    // MARK: DEV-048

    @Test func disconnectUnmountsTheShareAndRemovesItsMapping() async throws {
        let (fixture, window) = try await setup()
        let store = fixture.app.stores.networkLocations
        let drive = store.saveMapping(NetworkLocationStore.MappedDrive(url: URL(string: "smb://nas.local/share")!, label: "Z"))
        store.recordConnection(of: drive.id, mountPath: "/Volumes/share")
        let context = volumeContext(fixture, window)
        #expect(fixture.app.dispatcher.state(of: .networkDisconnect, in: context).isEnabled)
        #expect(await fixture.app.dispatcher.perform(.networkDisconnect, in: context) == .performed)
        #expect(fixture.network.calls == ["disconnect:share"])
        #expect(store.mappedDrives.isEmpty)
    }

    @Test func aShareWithOpenFilesAsksBeforeAForcedDisconnect() async throws {
        let (fixture, window) = try await setup()
        fixture.network.state.update { $0.disconnectFailures[Self.share.id] = ExplorerError(.fileInUse) }
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "disconnect") }
        await fixture.app.dispatcher.perform(.networkDisconnect, in: volumeContext(fixture, window))
        #expect(fixture.network.calls == ["disconnect:share", "disconnect:share:force"])
        guard case .showAlert(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the open-files warning")
            return
        }
        #expect(request.message == NetworkMounter.openFilesWarning(share: VolumeNaming.displayName(for: Self.share)))
        #expect(request.buttons.first { $0.id == "disconnect" }?.role == .destructive)
        #expect(request.buttons.first?.id == "cancel", "Cancel is the default")
    }

    @Test func disconnectNetworkDriveListsEveryShareAndMapping() async throws {
        let (fixture, _) = try await setup()
        let store = fixture.app.stores.networkLocations
        _ = store.saveMapping(NetworkLocationStore.MappedDrive(url: URL(string: "smb://backup.local/archive")!, label: "Y"))
        #expect(fixture.state(.networkDisconnectNetworkDrive).isEnabled)
        let style = fixture.app.settings[AppSettings.Keys.navigationAddressBarNetworkPathStyle]
        let archiveTitle = try #require(store.mappedDrives.first).title(style: style)
        #expect(await fixture.perform(.networkDisconnectNetworkDrive) == .performed)
        guard case .chooseNetworkDrivesToDisconnect(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the list")
            return
        }
        #expect(request.drives.map(\.title) == [VolumeNaming.displayName(for: Self.share, options: VolumeNaming.Options(networkPathStyle: style)), archiveTitle])
        #expect(request.drives.first?.isMounted == true && request.drives.last?.isMounted == false && request.drives.last?.isMapping == true)
        #expect(request.drives.allSatisfy { $0.isChecked }, "every drive starts checked")
        #expect(fixture.network.calls == ["disconnect:share"])
        #expect(store.mappedDrives.isEmpty)
    }

    @Test func disconnectNetworkDriveOnlyDisconnectsTheCheckedDrives() async throws {
        let (fixture, _) = try await setup()
        let store = fixture.app.stores.networkLocations
        let archive = store.saveMapping(NetworkLocationStore.MappedDrive(url: URL(string: "smb://backup.local/archive")!, label: "Y"))
        fixture.dialogs.networkDrivesToDisconnect = { request in request.drives.filter { !$0.isMounted }.map(\.id) }
        #expect(await fixture.perform(.networkDisconnectNetworkDrive) == .performed)
        #expect(fixture.network.calls.isEmpty, "the unchecked share stays connected")
        #expect(!store.mappedDrives.contains { $0.id == archive.id }, "the checked mapping is removed")
        fixture.dialogs.networkDrivesToDisconnect = { _ in nil }
        #expect(await fixture.perform(.networkDisconnectNetworkDrive) == .cancelled)
        #expect(fixture.network.calls.isEmpty)
    }

    @Test func disconnectNetworkDriveKeepsTheMappingOfAShareThatStaysConnected() async throws {
        let (fixture, _) = try await setup()
        let store = fixture.app.stores.networkLocations
        let mounted = store.saveMapping(NetworkLocationStore.MappedDrive(url: URL(string: "smb://nas.local/share")!, label: "Z"))
        store.recordConnection(of: mounted.id, mountPath: "/Volumes/share")
        _ = store.saveMapping(NetworkLocationStore.MappedDrive(url: URL(string: "smb://backup.local/archive")!, label: "Y"))
        fixture.network.state.update { $0.disconnectFailures[Self.share.id] = ExplorerError(.fileInUse) }
        // The open-files warning that follows the failed disconnect is declined.
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "cancel") }
        await fixture.perform(.networkDisconnectNetworkDrive)
        #expect(store.mappedDrives.map(\.id) == [mounted.id], "the share with open files stays connected and mapped")
    }

    @Test func disconnectNetworkDriveIsDisabledWithoutShares() async throws {
        let (fixture, _) = try await setup(volumes: [])
        #expect(!fixture.state(.networkDisconnectNetworkDrive).isEnabled)
    }

    // MARK: DEV-044, DEV-045

    @Test func mapNetworkDriveSavesTheMappingAndOpensTheShare() async throws {
        let (fixture, window) = try await setup(volumes: [])
        let url = URL(string: "smb://nas.local/projects")!
        fixture.fileSystem.addFolder("/Volumes/projects")
        fixture.dialogs.connectToServerResult = ConnectToServerResult(url: url, reconnectsAtLogin: false, usesOtherCredentials: false, driveLetter: "P")
        #expect(await fixture.perform(.networkMapNetworkDrive) == .performed)
        #expect(fixture.fakes.mounter.mounted == [url])
        let drive = try #require(fixture.app.stores.networkLocations.mappedDrives.first)
        #expect(drive.url == url && drive.label == "P" && !drive.reconnectAtLogin)
        #expect(drive.lastMountPath == "/Volumes/projects")
        try await eventuallyOnMain("the share opens") {
            window.activeTab?.location.isSameLocation(as: .folder(at: URL(filePath: "/Volumes/projects", directoryHint: .isDirectory))) == true
        }
        fixture.dialogs.connectToServerResult = nil
        #expect(await fixture.perform(.networkMapNetworkDrive) == .cancelled)
    }

    @Test func reconnectAtLoginTogglesTheMapping() async throws {
        let (fixture, window) = try await setup()
        let store = fixture.app.stores.networkLocations
        let drive = store.saveMapping(NetworkLocationStore.MappedDrive(url: URL(string: "smb://nas.local/share")!, label: "Z"))
        store.recordConnection(of: drive.id, mountPath: "/Volumes/share")
        let context = volumeContext(fixture, window)
        #expect(fixture.app.dispatcher.state(of: .networkReconnectAtLogin, in: context).isChecked)
        await fixture.app.dispatcher.perform(.networkReconnectAtLogin, in: context)
        #expect(store.mappedDrives.first?.reconnectAtLogin == false)
        #expect(!fixture.app.dispatcher.state(of: .networkReconnectAtLogin, in: context).isChecked)
    }

    // MARK: DEV-049, DEV-050

    @Test func networkLocationsAreAddedAndRemoved() async throws {
        let (fixture, window) = try await setup()
        let url = URL(string: "https://dav.example.com/files")!
        fixture.dialogs.addNetworkLocationResult = AddNetworkLocationResult(url: url, name: "Team Files")
        #expect(await fixture.perform(.networkAddNetworkLocation) == .performed)
        let store = fixture.app.stores.networkLocations
        #expect(store.networkLocations.map(\.name) == ["Team Files"])
        var item = FileItem(url: URL(filePath: "/virtual/Team Files"), kind: .virtual)
        item.extra[.networkLocation] = .string(url.absoluteString)
        let context = CommandContext(app: fixture.app, window: window, surface: .contextMenu, targetKind: .savedNetworkLocation, clickedItem: item, items: [item])
        #expect(fixture.app.dispatcher.state(of: .networkRemoveNetworkLocation, in: context).isEnabled)
        await fixture.app.dispatcher.perform(.networkRemoveNetworkLocation, in: context)
        #expect(store.networkLocations.isEmpty)
        #expect(fixture.app.dispatcher.state(of: .networkRemoveNetworkLocation, in: context).isHidden)
    }

    @Test func aNewNetworkLocationOpensWhenAsked() async throws {
        // DEV-049: "Open this network location when I click Finish".
        let (fixture, window) = try await setup(volumes: [])
        let web = try #require(URL(string: "https://dav.example.com/files"))
        fixture.dialogs.addNetworkLocationResult = AddNetworkLocationResult(url: web, name: "Team Files", opensWhenDone: false)
        #expect(await fixture.perform(.networkAddNetworkLocation) == .performed)
        #expect(fixture.fakes.applications.openedAddresses.isEmpty, "not opened unless asked")
        #expect(fixture.fakes.mounter.mounted.isEmpty)
        let other = try #require(URL(string: "https://dav.example.com/other/plans"))
        fixture.fileSystem.addFolder("/Volumes/plans")
        fixture.dialogs.addNetworkLocationResult = AddNetworkLocationResult(url: other, name: "Team Files 2", opensWhenDone: true)
        #expect(await fixture.perform(.networkAddNetworkLocation) == .performed)
        #expect(fixture.fakes.applications.openedAddresses.isEmpty, "a WebDAV address is mounted, not opened in the browser")
        #expect(fixture.fakes.mounter.mounted == [other])
        try await eventuallyOnMain("the WebDAV folder opens") {
            window.activeTab?.location.isSameLocation(as: .folder(at: URL(filePath: "/Volumes/plans", directoryHint: .isDirectory))) == true
        }
        let share = try #require(URL(string: "smb://nas.local/archive"))
        fixture.fileSystem.addFolder("/Volumes/archive")
        fixture.fakes.mounter.setMountPoint(URL(filePath: "/Volumes/archive", directoryHint: .isDirectory), for: share)
        fixture.dialogs.addNetworkLocationResult = AddNetworkLocationResult(url: share, name: "Archive", opensWhenDone: true)
        #expect(await fixture.perform(.networkAddNetworkLocation) == .performed)
        #expect(fixture.fakes.mounter.mounted == [other, share])
        try await eventuallyOnMain("the share opens") {
            window.activeTab?.location.isSameLocation(as: .folder(at: URL(filePath: "/Volumes/archive", directoryHint: .isDirectory))) == true
        }
        #expect(fixture.app.stores.networkLocations.networkLocations.map(\.name) == ["Team Files", "Team Files 2", "Archive"])
    }

    // MARK: DEVICES-G1

    @Test func disconnectOnAComputerUnmountsItsSharesAndKeepsMappings() async throws {
        let (fixture, window) = try await setup()
        let token = try await discover(Self.nas(), in: fixture)
        let store = fixture.app.stores.networkLocations
        let drive = store.saveMapping(NetworkLocationStore.MappedDrive(url: URL(string: "smb://nas.local/share")!))
        store.recordConnection(of: drive.id, mountPath: "/Volumes/share")
        let context = hostContext(fixture, window)
        #expect(fixture.app.dispatcher.state(of: .networkDisconnect, in: context).isEnabled)
        await fixture.app.dispatcher.perform(.networkDisconnect, in: context)
        #expect(fixture.network.calls == ["disconnect:share"])
        #expect(store.mappedDrives.count == 1, "the mapping stays")
        token.cancel()
    }

    @Test func connectAsOpensTheNewSession() async throws {
        let (fixture, window) = try await setup()
        let token = try await discover(Self.nas(), in: fixture)
        fixture.fileSystem.addFolder("/Volumes/share-1")
        fixture.network.state.update { $0.connectAsResult = [URL(filePath: "/Volumes/share-1", directoryHint: .isDirectory)] }
        #expect(await fixture.app.dispatcher.perform(.networkConnectAs, in: hostContext(fixture, window)) == .performed)
        #expect(fixture.network.calls == ["connectAs:nas.local"])
        try await eventuallyOnMain("the session opens") {
            window.activeTab?.location.isSameLocation(as: .folder(at: URL(filePath: "/Volumes/share-1", directoryHint: .isDirectory))) == true
        }
        token.cancel()
    }

    // MARK: DEV-046

    @Test func forgetPasswordConfirmsOrReportsThatNothingIsSaved() async throws {
        let (fixture, window) = try await setup()
        let context = volumeContext(fixture, window)
        await fixture.app.dispatcher.perform(.networkForgetPassword, in: context)
        #expect(fixture.app.feedback.message(for: window.id)?.text == CommandTexts.noSavedPassword("nas.local"))
        #expect(fixture.network.calls.isEmpty)
        fixture.network.state.update { $0.savedPasswords = ["smb://nas.local"] }
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "forget") }
        await fixture.app.dispatcher.perform(.networkForgetPassword, in: context)
        #expect(fixture.network.calls == ["forget:smb://nas.local"])
        guard case .showAlert(let request)? = fixture.dialogs.calls.last else { return }
        #expect(request.message == NetworkCredentials.forgetPasswordConfirmation(server: "nas.local"))
        #expect(request.buttons.first?.role == .destructive)
    }

    /// A password saved for the server in the list (SRV-011) is forgotten as well; the one for its
    /// Terminal login is not.
    @Test func forgetPasswordAlsoDeletesTheOneOfTheServerList() async throws {
        let (fixture, window) = try await setup()
        let server = ServerEntry(name: "NAS", address: "nas.local", system: .nas,
                                 ways: [ServerWay(kind: .smb, userName: "alex"), ServerWay(kind: .ssh, userName: "alex")])
        fixture.app.servers.update(.addServer) { $0.save(server) }
        let password = try #require(ServerPassword("geheim"))
        try await fixture.app.services.serverPasswords?.apply(Dictionary(uniqueKeysWithValues: server.passwordKeys.map { ($0, .save(password)) }))
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "forget") }
        await fixture.app.dispatcher.perform(.networkForgetPassword, in: volumeContext(fixture, window))
        #expect(fixture.fakes.passwordStore.serverPasswords.keys.sorted() == ["ssh://alex@nas.local:22"])
        #expect(fixture.network.calls.isEmpty, "the keychain of macOS had none")
    }

    // MARK: DEVICES-G2, DEVICES-G3, DEVICES-G4

    @Test func shareScreenNeedsTheCapability() async throws {
        let (fixture, window) = try await setup()
        var token = try await discover(Self.nas(), in: fixture)
        let state = fixture.app.dispatcher.state(of: .networkShareScreen, in: hostContext(fixture, window))
        #expect(!state.isEnabled)
        #expect(state.unavailableMessage == RemoteAccessLauncher.screenSharingUnavailableTooltip)
        token.cancel()
        fixture.fakes.networkBrowser.setHosts([Self.nas(capabilities: RemoteCapabilities(screenSharing: true))])
        token = fixture.app.network.beginBrowsing()
        try await eventuallyOnMain("capabilities arrive") { fixture.app.network.host(for: Self.nasHost)?.capabilities.screenSharing == true }
        #expect(await fixture.app.dispatcher.perform(.networkShareScreen, in: hostContext(fixture, window)) == .performed)
        #expect(fixture.network.calls == ["shareScreen:1"])
        token.cancel()
    }

    @Test func remoteDesktopWithoutAClientOffersTheAppStore() async throws {
        let (fixture, window) = try await setup()
        let token = try await discover(Self.nas(capabilities: RemoteCapabilities(rdp: .capable)), in: fixture)
        fixture.network.state.update { $0.remoteFailure = .noRemoteDesktopClient }
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "appStore") }
        await fixture.app.dispatcher.perform(.networkRemoteDesktop, in: hostContext(fixture, window))
        #expect(fixture.network.calls == ["rdp:nas.local"])
        #expect(fixture.fakes.applications.openedAddresses == [RemoteAccessLauncher.windowsAppStoreURL])
        token.cancel()
    }

    @Test func sshAndTheDeviceWebpageOpenTheirAddresses() async throws {
        let (fixture, window) = try await setup()
        let page = URL(string: "http://nas.local:5000")!
        let token = try await discover(Self.nas(capabilities: RemoteCapabilities(ssh: true, deviceWebpage: true), presentationURL: page), in: fixture)
        let context = hostContext(fixture, window)
        #expect(fixture.app.dispatcher.state(of: .networkConnectSSH, in: context).isEnabled)
        await fixture.app.dispatcher.perform(.networkConnectSSH, in: context)
        #expect(fixture.network.state.current.openedAddresses.first?.scheme == "ssh")
        #expect(fixture.network.state.current.openedAddresses.first?.host() == "nas.local")
        #expect(fixture.app.dispatcher.state(of: .networkOpenDeviceWebpage, in: context).isEnabled)
        await fixture.app.dispatcher.perform(.networkOpenDeviceWebpage, in: context)
        #expect(fixture.fakes.applications.openedAddresses == [page])
        token.cancel()
    }

    // MARK: DEVICES-G5, PANE-163

    @Test func copyServerAddressFollowsTheNetworkPathStyle() async throws {
        let (fixture, window) = try await setup()
        let context = volumeContext(fixture, window)
        await fixture.app.dispatcher.perform(.networkCopyServerAddress, in: context)
        #expect(fixture.testPasteboard.pasteboard.string(forType: .string) == "smb://nas.local/share")
        try await fixture.set(.unc, for: AppSettings.Keys.navigationAddressBarNetworkPathStyle)
        await fixture.app.dispatcher.perform(.networkCopyServerAddress, in: context)
        #expect(fixture.testPasteboard.pasteboard.string(forType: .string) == "\\\\nas.local\\share")
    }

    @Test func propertiesOfTheNetworkNodeOpenTheNetworkSettings() async throws {
        let (fixture, window) = try await setup()
        let context = fixture.app.dispatcher.contextMenuContext(tab: window.activeTab, window: window, targetKind: .navigationNetwork,
                                                                clickedLocation: .network)
        #expect(fixture.app.dispatcher.state(of: .fileProperties, in: context).isEnabled)
        #expect(await fixture.app.dispatcher.perform(.fileProperties, in: context) == .performed)
        #expect(fixture.systemLinks.opened.current == ["pane:" + SystemSettingsPane.network.rawValue])
        #expect(!fixture.dialogs.calls.contains { if case .showProperties = $0 { true } else { false } }, "no Properties window")
        LocalizationOverride.withLanguage("de") {
            #expect(CommandCatalog.title(of: .networkSettings).replacingOccurrences(of: "\u{00A0}", with: " ") == "Netzwerkeinstellungen …")
        }
    }

    @Test func networkSettingsOpensSystemSettings() async throws {
        let (fixture, _) = try await setup()
        await fixture.perform(.networkSettings)
        #expect(fixture.systemLinks.opened.current == ["pane:" + SystemSettingsPane.network.rawValue])
    }
}
