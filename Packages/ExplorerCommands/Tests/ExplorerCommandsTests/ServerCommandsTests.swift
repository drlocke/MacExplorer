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

/// The server list (SRV-001 … SRV-010) against recording network services: nothing connects, and
/// no other app opens.
@MainActor
@Suite(.timeLimit(.minutes(10)), .limitedConcurrency) struct ServerCommandsTests {
    private let office = ServerGroup(name: "Office")
    private let files = ServerWay(kind: .smb, userName: "alex", path: "media/films")
    private let shell = ServerWay(kind: .ssh, userName: "root", port: 2222)
    private let desktop = ServerWay(kind: .remoteDesktop, userName: "WORK\\alex", port: 3390)
    private let screen = ServerWay(kind: .screenSharing)
    private let serverID = UUID()

    private var server: ServerEntry {
        ServerEntry(id: serverID, name: "Box", address: "box.local", system: .nas, groupID: office.id, ways: [files, shell, desktop, screen])
    }

    private func setup(_ change: (inout ServerEntry) -> Void = { _ in }) async throws -> (CommandFixture, WindowModel) {
        let fixture = try await CommandFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        var entry = server
        change(&entry)
        fixture.app.servers.update(.importServers) { $0 = ServerList(groups: [office], servers: [entry]) }
        return (fixture, window)
    }

    private func context(_ fixture: CommandFixture, _ window: WindowModel, _ target: ServerTarget, payload: CommandPayload? = nil) throws -> CommandContext {
        var context = fixture.app.dispatcher.contextMenuContext(tab: window.activeTab, window: window, targetKind: target.menuKind)
        let list = fixture.app.servers.list
        context.clickedItem = switch target {
        case .server(let id): ServerItems.item(for: try #require(list.server(id)))
        case .way(let way, let id): ServerItems.item(for: try #require(list.server(id)?.way(way)), of: try #require(list.server(id)))
        case .group(let id): ServerItems.item(for: try #require(list.group(id)))
        }
        context.payload = payload
        return context
    }

    @discardableResult
    private func perform(_ command: CommandID, on target: ServerTarget, in fixture: CommandFixture, _ window: WindowModel, payload: CommandPayload? = nil) async throws -> CommandResult {
        await fixture.app.dispatcher.perform(command, in: try context(fixture, window, target, payload: payload))
    }

    private func message(_ fixture: CommandFixture, _ window: WindowModel) -> String? { fixture.app.feedback.message(for: window.id)?.text }

    // MARK: Connecting (SRV-003)

    @Test func aClickMountsTheFirstWayAndShowsTheStartFolder() async throws {
        let (fixture, window) = try await setup()
        fixture.fileSystem.addFolder("/Volumes/media")
        fixture.fileSystem.addFolder("/Volumes/media/films")
        // The mounter gets the whole address and mounts its share (NetworkMounterTests).
        let share = try #require(URL(string: "smb://alex@box.local/media/films"))
        fixture.fakes.mounter.setMountPoint(URL(filePath: "/Volumes/media", directoryHint: .isDirectory), for: share)
        #expect(try await perform(.serverOpen, on: .server(serverID), in: fixture, window) == .performed)
        #expect(fixture.fakes.mounter.mounted == [share])
        try await eventuallyOnMain("the start folder opens") {
            window.activeTab?.location.isSameLocation(as: .folder(at: URL(filePath: "/Volumes/media/films", directoryHint: .isDirectory))) == true
        }
        #expect(fixture.network.calls.isEmpty, "no other app")
    }

    @Test func everyOtherWayOpensItsApp() async throws {
        let (fixture, window) = try await setup()
        try await perform(.serverOpen, on: .way(shell.id, server: serverID), in: fixture, window)
        try await perform(.serverOpen, on: .way(desktop.id, server: serverID), in: fixture, window)
        // Connect Using ▸ names the way in the payload.
        try await perform(.serverOpen, on: .server(serverID), in: fixture, window, payload: .string(screen.id.uuidString))
        #expect(fixture.network.calls == ["open:ssh://root@box.local:2222", "rdp:box.local:3390 as WORK\\alex", "open:vnc://box.local"])
        #expect(fixture.fakes.mounter.mounted.isEmpty)
        #expect(window.tabs.count == 1)
    }

    @Test func filesWithoutAShareShowTheSharesOfTheComputer() async throws {
        let (fixture, window) = try await setup { $0.ways = [ServerWay(kind: .smb)] }
        #expect(try await perform(.serverOpenInNewTab, on: .server(serverID), in: fixture, window) == .performed)
        #expect(window.tabs.count == 2)
        guard case .networkHost(let host)? = window.activeTab?.location else {
            Issue.record("expected the computer, got \(String(describing: window.activeTab?.location))")
            return
        }
        #expect(host.hostName == "box.local")
        #expect(fixture.fakes.mounter.mounted.isEmpty)
    }

    @Test func anEntryOfTheSSHConfigurationIsPassedByItsName() async throws {
        let (fixture, window) = try await setup { $0.ways = [ServerWay(kind: .ssh, userName: "root", port: 2222, sshAlias: "box-prod")] }
        try await perform(.serverOpen, on: .server(serverID), in: fixture, window)
        #expect(fixture.network.calls == ["open:ssh://box-prod"], "user, port and keys come from the file")
        #expect(fixture.fakes.serverChecker.checks.isEmpty)
    }

    @Test func valuesThatCouldBeOptionsNeverReachAnotherApp() async throws {
        for (address, user) in [("-oProxyCommand=open", nil), ("box.local", "-l"), ("box local", nil), ("box.local\nprompt:i:0", nil), ("box.local", "a\nb")] as [(String, String?)] {
            let (fixture, window) = try await setup { server in
                server.address = address
                server.ways = [ServerWay(kind: .ssh, userName: user), ServerWay(kind: .remoteDesktop, userName: user), ServerWay(kind: .smb, userName: user, path: "x")]
            }
            for way in fixture.app.servers.list.servers[0].ways { try await perform(.serverOpen, on: .way(way.id, server: serverID), in: fixture, window) }
            #expect(fixture.network.calls.isEmpty, "\(address) \(user ?? "")")
            #expect(fixture.fakes.mounter.mounted.isEmpty)
            #expect(fixture.app.feedback.message(for: window.id)?.kind == .error)
            let copied = try context(fixture, window, .way(fixture.app.servers.list.servers[0].ways[0].id, server: serverID))
            #expect(ServerCommands.url(of: fixture.app.servers.list.servers[0].ways[0], in: fixture.app.servers.list.servers[0]) == nil)
            #expect(fixture.app.dispatcher.state(of: .serverEdit, in: copied).isEnabled, "the entry can be corrected")
        }
    }

    // MARK: Saved passwords (SRV-011)

    private var filesKey: ServerPasswordKey { get throws { try #require(ServerPasswordKey(host: "box.local", way: files)) } }
    private var shellKey: ServerPasswordKey { get throws { try #require(ServerPasswordKey(host: "box.local", way: shell)) } }

    private func save(_ keys: [ServerPasswordKey], in fixture: CommandFixture) async throws {
        let password = try #require(ServerPassword("geheim"))
        try await fixture.app.services.serverPasswords?.apply(Dictionary(uniqueKeysWithValues: keys.map { ($0, .save(password)) }))
    }

    @Test func terminalSignsInWithTheSavedPassword() async throws {
        let (fixture, window) = try await setup()
        try await save([try shellKey], in: fixture)
        try await perform(.serverOpen, on: .way(shell.id, server: serverID), in: fixture, window)
        let login = try #require(fixture.terminal.logins.first)
        #expect(login.account == "ssh://root@box.local:2222" && login.port == 2222 && login.password.value == "geheim")
        #expect(fixture.network.calls.isEmpty, "not opened a second time through the link")
        // A keychain that may not be read opens the login as before.
        fixture.fakes.passwordStore.setFailure(ExplorerError(.cancelled))
        try await perform(.serverOpen, on: .way(shell.id, server: serverID), in: fixture, window)
        #expect(fixture.terminal.logins.count == 1 && fixture.network.calls == ["open:ssh://root@box.local:2222"])
    }

    @Test func aRefusedPasswordIsNamed() async throws {
        let (fixture, window) = try await setup()
        fixture.fakes.mounter.setRefusesPassword(true)
        try await perform(.serverOpen, on: .server(serverID), in: fixture, window)
        #expect(message(fixture, window) == CommandTexts.savedPasswordRefused("box.local"))
    }

    @Test func theEditorKnowsWhichPasswordsAreSavedAndChangesThem() async throws {
        let (fixture, window) = try await setup()
        try await save([try filesKey, try shellKey], in: fixture)
        let files = try filesKey, shell = try shellKey
        let new = try #require(ServerPassword("neu"))
        fixture.dialogs.editServerAnswer = { request in
            #expect(request.savedPasswords == [files, shell])
            var changed = request.server
            changed.ways.removeAll { $0.kind == .ssh }
            return ServerEditorResult(server: changed, groupName: "Office", passwordChanges: [files: .save(new)])
        }
        try await perform(.serverEdit, on: .server(serverID), in: fixture, window)
        #expect(fixture.fakes.passwordStore.serverPasswords == [files.account: "neu"], "the password of the removed way is gone")
        // Another host is another login: its old password goes too.
        fixture.dialogs.editServerAnswer = { request in
            var changed = request.server
            changed.address = "other.local"
            return ServerEditorResult(server: changed, groupName: "Office")
        }
        try await perform(.serverEdit, on: .server(serverID), in: fixture, window)
        #expect(fixture.fakes.passwordStore.serverPasswords.isEmpty)
    }

    @Test func removingAServerDeletesItsPasswordsUnlessAnotherUsesThem() async throws {
        let (fixture, window) = try await setup()
        try await save([try filesKey, try shellKey], in: fixture)
        let twin = ServerEntry(name: "Twin", address: "box.local", system: .nas, ways: [ServerWay(kind: .smb, userName: "alex", path: "photos")])
        fixture.app.servers.update(.importServers) { $0.save(twin) }
        var text: String?
        fixture.dialogs.alertResponse = { request in
            text = request.informativeText
            return AlertResponse(buttonID: "remove")
        }
        try await perform(.serverRemove, on: .server(serverID), in: fixture, window)
        #expect(text?.contains(CommandTexts.removeServerPasswords) == true)
        #expect(fixture.fakes.passwordStore.serverPasswords.keys.sorted() == [try filesKey.account])
    }

    // MARK: Reachability (SRV-008)

    @Test func connectingChecksTheServerAndNamesTheReason() async throws {
        let (fixture, window) = try await setup()
        let checker = fixture.fakes.serverChecker
        checker.set(.answers, host: "box.local", port: 445)
        checker.set(.refused, host: "box.local", port: 3390)
        checker.hold()
        try await perform(.serverOpen, on: .way(desktop.id, server: serverID), in: fixture, window)
        #expect(fixture.network.calls.count == 1, "the connection does not wait for the check")
        checker.release()
        try await eventuallyOnMain("the reason") { message(fixture, window)?.contains("3390") == true }
        #expect(message(fixture, window)?.contains("Box") == true)
    }

    @Test func aFailedMountNamesTheReason() async throws {
        let (fixture, window) = try await setup()
        fixture.fakes.mounter.setFailure(ExplorerError(.network(.unreachable)))
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "cancel") }
        try await perform(.serverOpen, on: .server(serverID), in: fixture, window)
        let reason = try #require(fixture.app.servers.status(of: server).failureReason(of: files, in: server))
        let alert = fixture.dialogs.calls.compactMap { call -> AlertRequest? in if case .showAlert(let request) = call { request } else { nil } }.last
        #expect(alert?.informativeText?.contains(reason) == true || message(fixture, window)?.contains(reason) == true)
    }

    @Test func checkAgainAsksAnewAndReports() async throws {
        let (fixture, window) = try await setup()
        let checker = fixture.fakes.serverChecker
        checker.set(.answers, host: "box.local", port: 445)
        #expect(try await perform(.serverCheckAgain, on: .group(office.id), in: fixture, window) == .performed)
        try await eventuallyOnMain("the result") { message(fixture, window) != nil }
        #expect(Set(checker.checks) == ["box.local:445!", "box.local:2222!", "box.local:3390!", "box.local:5900!"])
        #expect(message(fixture, window)?.contains("Box") == true)
    }

    // MARK: Managing (SRV-002, SRV-006, SRV-010)

    @Test func aNewServerIsSavedInItsGroupAndUndone() async throws {
        let (fixture, window) = try await setup()
        let created = ServerEntry(name: "Web", address: "web1", system: .linux, ways: [ServerWay(kind: .ssh)])
        fixture.dialogs.editServerAnswer = { request in
            #expect(request.isNew && request.groups == ["Office"])
            return ServerEditorResult(server: created, groupName: "Hosting")
        }
        #expect(await fixture.perform(.serverNew) == .performed)
        let list = fixture.app.servers.list
        #expect(list.groups.map(\.name) == ["Office", "Hosting"])
        #expect(list.server(created.id)?.groupID == list.groups.last?.id)
        #expect(message(fixture, window) == CommandTexts.serverAdded("Web"))
        _ = await fixture.app.undo.undo()
        #expect(fixture.app.servers.list.groups.map(\.name) == ["Office"])
        #expect(fixture.app.servers.list.servers.count == 1)
        fixture.dialogs.editServerAnswer = nil
        #expect(await fixture.perform(.serverNew) == .cancelled)
        #expect(!fixture.state(.serverEdit).isEnabled, "the menu bar shows it dimmed without a server")
    }

    @Test func editingMovesBetweenGroups() async throws {
        let (fixture, window) = try await setup()
        fixture.dialogs.editServerAnswer = { request in
            #expect(!request.isNew && request.groupName == "Office")
            var changed = request.server
            changed.name = "Storage"
            return ServerEditorResult(server: changed, groupName: "")
        }
        try await perform(.serverEdit, on: .way(files.id, server: serverID), in: fixture, window)
        let changed = try #require(fixture.app.servers.list.server(serverID))
        #expect(changed.name == "Storage" && changed.groupID == nil)
        _ = await fixture.app.undo.undo()
        #expect(fixture.app.servers.list.server(serverID)?.groupID == office.id)
    }

    @Test func duplicateDefaultWayAndRename() async throws {
        let (fixture, window) = try await setup()
        try await perform(.serverDuplicate, on: .server(serverID), in: fixture, window)
        let list = fixture.app.servers.list
        #expect(list.servers.map(\.name) == ["Box", "Box (2)"])
        #expect(Set(list.servers.flatMap(\.ways).map(\.id)).count == 8, "the copy has its own ways")
        try await perform(.serverMakeDefault, on: .way(shell.id, server: serverID), in: fixture, window)
        #expect(fixture.app.servers.list.server(serverID)?.defaultWay?.id == shell.id)
        #expect(!fixture.app.dispatcher.state(of: .serverMakeDefault, in: try context(fixture, window, .way(shell.id, server: serverID))).isEnabled)
        #expect(try await perform(.serverRename, on: .group(office.id), in: fixture, window, payload: .string("Work")) == .performed)
        #expect(fixture.app.servers.list.groups.map(\.name) == ["Work"])
        try await perform(.serverRename, on: .server(serverID), in: fixture, window)
        #expect(fixture.chrome(window).renamedServerEntries == [.server(serverID)])
    }

    @Test func aNewGroupIsNamedInThePane() async throws {
        let (fixture, window) = try await setup()
        #expect(await fixture.perform(.serverNewGroup) == .performed)
        #expect(await fixture.perform(.serverNewGroup) == .performed)
        let names = fixture.app.servers.list.groups.map(\.name)
        #expect(names == ["Office", CommandTexts.newServerGroupName, CommandTexts.newServerGroupName + " (2)"])
        #expect(fixture.chrome(window).renamedServerEntries.count == 2)
    }

    @Test func removingAsksAndLeavesTheOverviewOfTheGroup() async throws {
        let (fixture, window) = try await setup()
        try await perform(.serverOpen, on: .group(office.id), in: fixture, window)
        #expect(window.activeTab?.location == .servers(group: office.id))
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "cancel") }
        #expect(await fixture.perform(.serverRemove) == .cancelled)
        #expect(!fixture.app.servers.list.isEmpty)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "remove") }
        #expect(await fixture.perform(.serverRemove) == .performed)
        #expect(fixture.app.servers.list.isEmpty)
        #expect(window.activeTab?.location == .servers(group: nil))
        _ = await fixture.app.undo.undo()
        #expect(fixture.app.servers.list.servers.map(\.name) == ["Box"])
    }

    @Test func removingAGroupCanKeepItsServers() async throws {
        let (fixture, window) = try await setup()
        try await perform(.serverOpen, on: .group(office.id), in: fixture, window)
        var buttons: [String] = []
        fixture.dialogs.alertResponse = { request in
            buttons = request.buttons.map(\.id)
            return AlertResponse(buttonID: "keepServers")
        }
        #expect(await fixture.perform(.serverRemove) == .performed)
        #expect(buttons == ["keepServers", "remove", AlertButton.cancel.id])
        #expect(fixture.app.servers.list.groups.isEmpty)
        #expect(fixture.app.servers.list.servers(in: nil).map(\.name) == ["Box"])
        #expect(window.activeTab?.location == .servers(group: nil))
        _ = await fixture.app.undo.undo()
        #expect(fixture.app.servers.list.servers(in: office.id).map(\.name) == ["Box"])
    }

    @Test func removingAnEmptyGroupAsksOnlyOnce() async throws {
        let (fixture, window) = try await setup()
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "remove") }
        try await perform(.serverRemove, on: .server(serverID), in: fixture, window)
        var buttons: [String] = []
        fixture.dialogs.alertResponse = { request in
            buttons = request.buttons.map(\.id)
            return AlertResponse(buttonID: "remove")
        }
        try await perform(.serverRemove, on: .group(office.id), in: fixture, window)
        #expect(buttons == ["remove", AlertButton.cancel.id])
        #expect(fixture.app.servers.list.isEmpty)
    }

    @Test func copyAddressCopiesTheLinkOfAWay() async throws {
        let (fixture, window) = try await setup()
        let pasteboard = fixture.testPasteboard.pasteboard
        try await perform(.serverCopyAddress, on: .server(serverID), in: fixture, window)
        #expect(pasteboard.string(forType: .string) == "box.local")
        try await perform(.serverCopyAddress, on: .way(files.id, server: serverID), in: fixture, window)
        #expect(pasteboard.string(forType: .string) == "smb://alex@box.local/media/films")
    }

    @Test func menusLeaveOutWhatDoesNotApply() async throws {
        let (fixture, window) = try await setup()
        let dispatcher = fixture.app.dispatcher
        let group = try context(fixture, window, .group(office.id)), way = try context(fixture, window, .way(shell.id, server: serverID))
        #expect(dispatcher.state(of: .serverEdit, in: group).isHidden)
        #expect(dispatcher.state(of: .serverConnect, in: group).isHidden)
        #expect(dispatcher.state(of: .serverOpenInNewTab, in: way).isHidden, "Terminal opens no tab")
        #expect(dispatcher.state(of: .serverRemove, in: way).isHidden)
        let whole = try context(fixture, window, .server(serverID))
        #expect(dispatcher.state(of: .serverDisconnect, in: whole).isHidden, "nothing is mounted")
        let ways = await fixture.handlers.menus.entries(for: .serverWays, parent: .serverConnect, in: whole)
        #expect(ways.map(\.payload) == [files, shell, desktop, screen].map { .string($0.id.uuidString) })
    }

    // MARK: Taking over (SRV-009)

    @Test func aComputerOfTheNetworkIsAdded() async throws {
        let (fixture, window) = try await setup()
        let host = NetworkHost(name: "Studio", hostName: "studio.local", serviceTypes: ["_smb._tcp"])
        fixture.fakes.networkBrowser.setHosts([
            DiscoveredHost(id: "studio", name: "Studio", category: .computer, symbolName: "desktopcomputer", hostNames: ["studio.local"],
                           services: [BonjourServiceRecord(id: BonjourServiceID(name: "Studio", type: "_smb._tcp"))], discoveryMethods: [.bonjour],
                           capabilities: RemoteCapabilities(screenSharing: true)),
        ])
        let token = fixture.app.network.beginBrowsing()
        defer { token.cancel() }
        try await eventuallyOnMain("the host is discovered") { fixture.app.network.host(for: host) != nil }
        var proposal: ServerEntry?
        fixture.dialogs.editServerAnswer = { request in
            proposal = request.server
            return ServerEditorResult(server: request.server)
        }
        let context = fixture.app.dispatcher.contextMenuContext(tab: window.activeTab, window: window, targetKind: .networkHost, clickedLocation: .networkHost(host))
        #expect(await fixture.app.dispatcher.perform(.serverAdd, in: context) == .performed)
        #expect(proposal?.address == "studio.local")
        #expect(proposal?.system == .mac)
        #expect(proposal?.ways.map(\.kind) == [.smb, .screenSharing])
        #expect(fixture.app.servers.list.servers.map(\.name) == ["Box", "Studio"])
    }

    @Test func aMountedShareIsAdded() async throws {
        let (fixture, window) = try await setup()
        let volume = FakeVolumeEvents.volume(name: "media", mountPoint: "/Volumes/media", uuid: "M", kind: .network, fileSystemType: "smbfs",
                                             remountURL: URL(string: "smb://alex@nas.local/media"), volumeClass: .network)
        try await fixture.setVolumes([volume])
        let item = FileItem(url: volume.mountPoint, kind: .volume)
        let context = CommandContext(app: fixture.app, window: window, surface: .contextMenu, targetKind: .networkVolume, clickedItem: item, items: [item])
        fixture.dialogs.editServerAnswer = { ServerEditorResult(server: $0.server) }
        #expect(await fixture.app.dispatcher.perform(.serverAdd, in: context) == .performed)
        let added = try #require(fixture.app.servers.list.servers.last)
        #expect(added.address == "nas.local")
        #expect(added.ways.map(\.path) == ["media"] && added.ways.map(\.userName) == ["alex"])
    }

    @Test func connectToServerKeepsTheAddressWhenAsked() async throws {
        let (fixture, _) = try await setup()
        let address = try #require(URL(string: "vnc://mini.local"))
        fixture.dialogs.connectToServerResult = ConnectToServerResult(url: address, reconnectsAtLogin: false, usesOtherCredentials: false)
        await fixture.perform(.networkConnectToServer)
        #expect(fixture.app.servers.list.servers.count == 1)
        fixture.dialogs.connectToServerResult = ConnectToServerResult(url: address, reconnectsAtLogin: false, usesOtherCredentials: false, keepsAsServer: true)
        await fixture.perform(.networkConnectToServer)
        #expect(fixture.app.servers.list.servers.last?.address == "mini.local")
    }

    @Test func importTakesOnlyTheChosenHosts() async throws {
        let (fixture, _) = try await setup()
        await fixture.perform(.serverImportSSH)
        guard case .showAlert(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the note that there are no hosts")
            return
        }
        #expect(request.message == CommandTexts.noSSHHosts)
        fixture.fakes.sshConfig.set([SSHConfigHost(alias: "web", hostName: "web.example.com", user: "deploy", port: 2222), SSHConfigHost(alias: "db"),
                                     SSHConfigHost(alias: "-oProxyCommand=x")])
        fixture.dialogs.sshHostsAnswer = { request in
            #expect(request.hosts.map(\.alias) == ["web", "db"], "a name that would be an option is not offered")
            return SSHImportResult(hosts: [request.hosts[0]], groupName: "Office")
        }
        #expect(await fixture.perform(.serverImportSSH) == .performed)
        let imported = try #require(fixture.app.servers.list.servers.last)
        #expect(imported.name == "web" && imported.address == "web.example.com" && imported.groupID == office.id)
        #expect(imported.ways.first?.sshAlias == "web")
        #expect(fixture.app.servers.list.servers.count == 2)
    }

    // MARK: Overview (SRV-004)

    @Test func theOverviewHasNoFileCommands() async throws {
        let (fixture, window) = try await setup()
        #expect(await fixture.perform(.serverShowAll) == .performed)
        #expect(window.activeTab?.location == .servers(group: nil))
        for command in [CommandID.editPaste, .fileNewFolder, .fileRename, .selectAll, .viewLayoutDetails] {
            #expect(!fixture.state(command).isEnabled, "\(command.rawValue)")
        }
    }
}
