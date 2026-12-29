import AppKit
import ExplorerCore
import ExplorerDialogsUITestSupport
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// What the editor of a server makes of its fields (SRV-006, SRV-007).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct ServerEditorModelTests {
    private func newServer(groupName: String = "") -> ServerEditorModel {
        let ways = ServerSystem.linux.suggestedWays.map { ServerWay(kind: $0) }
        return ServerEditorModel(request: ServerEditorRequest(server: ServerEntry(name: "", address: "", system: .linux, ways: ways), isNew: true,
                                                              groups: ["Office"], groupName: groupName))
    }

    @Test func theSystemProposesTheWaysUntilTheyAreChanged() {
        let model = newServer()
        #expect(model.ways.map(\.kind) == [.ssh])
        model.setSystem(.windows)
        #expect(model.ways.map(\.kind) == [.remoteDesktop, .smb])
        model.setSystem(.mac)
        #expect(model.ways.map(\.kind) == [.smb, .screenSharing, .ssh])
        model.moveWay(model.ways[2].id, by: -1)
        model.setSystem(.nas)
        #expect(model.ways.map(\.kind) == [.smb, .ssh, .screenSharing], "changed ways stay")
    }

    @Test func aPastedLinkFillsInTheFields() throws {
        let model = newServer()
        model.setAddress("ssh://deploy@web.example.com:2222")
        #expect(model.takeOverAddress())
        #expect(model.address == "web.example.com" && model.name == "web.example.com" && model.system == .linux)
        #expect(model.ways.count == 1 && model.ways[0].userName == "deploy" && model.ways[0].port == 2222)
        let share = newServer()
        share.setAddress(#"\\nas\photos\2026"#)
        share.takeOverAddress()
        #expect(share.address == "nas" && share.system == .nas)
        #expect(share.ways.map(\.kind) == [.smb] && share.ways[0].path == "photos/2026")
    }

    @Test func aPasswordInALinkIsNeverKept() throws {
        let model = newServer()
        model.setAddress("smb://alex:geheim@nas.local/share")
        let result = try #require(model.result)
        #expect(!String(describing: result).contains("geheim"))
        #expect(!String(decoding: try JSONEncoder().encode(result.server), as: UTF8.self).contains("geheim"))
        #expect(result.server.ways[0].userName == "alex")
    }

    @Test func aLinkCompletesAServerThatExists() {
        let existing = ServerEntry(name: "NAS", address: "nas", system: .nas, ways: [ServerWay(kind: .smb), ServerWay(kind: .ssh, userName: "root")])
        let model = ServerEditorModel(request: ServerEditorRequest(server: existing, isNew: false))
        model.setAddress("smb://nas/photos")
        model.takeOverAddress()
        #expect(model.name == "NAS" && model.ways.map(\.kind) == [.smb, .ssh], "the plain way gets the details")
        #expect(model.ways[0].id == existing.ways[0].id && model.ways[0].path == "photos")
        model.setAddress("ssh://admin@nas:2222")
        model.takeOverAddress()
        #expect(model.ways.map(\.kind) == [.smb, .ssh, .ssh], "another user and port is one more way")
    }

    @Test func problemsNameTheirField() throws {
        let model = newServer()
        #expect(model.result == nil)
        #expect(model.firstProblem?.field == .address)
        model.setAddress("-oProxyCommand=x")
        #expect(model.problems[.address] == .invalidAddress)
        model.setAddress("web1")
        let way = model.ways[0].id
        model.setPort("ssh", way: way)
        #expect(model.problems[.way(way)] == .invalidPort && model.portText(of: model.ways[0]) == "ssh")
        model.setPort("70000", way: way)
        #expect(model.problems[.way(way)] == .invalidPort)
        model.setPort("22", way: way)
        #expect(model.ways[0].port == nil, "the usual port is not kept")
        model.setUserName("-l", way: way)
        #expect(model.problems[.way(way)] == .invalidUser)
        model.setUserName("", way: way)
        #expect(model.result?.server.name == "web1", "without a name the address is the name")
        model.removeWay(way)
        #expect(model.problems[.ways] == .noWays && model.result == nil)
    }

    @Test func aPasswordBelongsToItsUserAndServer() throws {
        let way = ServerWay(kind: .smb, userName: "alex", path: "media"), shell = ServerWay(kind: .ssh)
        let existing = ServerEntry(name: "NAS", address: "nas", system: .nas, ways: [way, shell])
        let key = try #require(ServerPasswordKey(host: "nas", way: way))
        let model = ServerEditorModel(request: ServerEditorRequest(server: existing, isNew: false, savedPasswords: [key]))
        #expect(model.passwordState(of: model.ways[0]) == .saved && model.passwordState(of: model.ways[1]) == .needsUser)
        #expect(model.result?.passwordChanges.isEmpty == true, "saving without touching it leaves it alone")
        model.setAddress("other")
        #expect(model.passwordState(of: model.ways[0]) == .empty, "it is not taken along to another server")
        model.setAddress("nas")
        model.setPassword("neu", way: way.id)
        #expect(model.passwordState(of: model.ways[0]) == .typed)
        #expect(model.result?.passwordChanges == [key: .save(try #require(ServerPassword("neu")))])
        model.setPassword("", way: way.id)
        #expect(model.passwordState(of: model.ways[0]) == .saved)
        model.removePassword(way: way.id)
        #expect(model.passwordState(of: model.ways[0]) == .empty && model.result?.passwordChanges == [key: .remove])
        // The user typed after the password counts.
        model.setPassword("geheim", way: shell.id)
        model.setUserName("root", way: shell.id)
        let root = try #require(ServerPasswordKey(host: "nas", way: ServerWay(kind: .ssh, userName: "root")))
        let result = try #require(model.result)
        #expect(result.passwordChanges[root] == .save(try #require(ServerPassword("geheim"))))
        #expect(!String(decoding: try JSONEncoder().encode(result.server), as: UTF8.self).contains("geheim"))
    }

    @Test func waysOfANewerVersionStay() throws {
        let sftp = ServerWay(kind: ServerWayKind(rawValue: "sftp"))
        let existing = ServerEntry(name: "NAS", address: "nas", system: ServerSystem(rawValue: "bsd"), ways: [sftp, ServerWay(kind: .smb)])
        let model = ServerEditorModel(request: ServerEditorRequest(server: existing, isNew: false))
        model.setName("Storage")
        let saved = try #require(model.result?.server)
        #expect(saved.ways.first == sftp && saved.system.rawValue == "bsd" && saved.name == "Storage")
    }
}

/// The sheets of the server list (SRV-006, SRV-009).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct ServerSheetsTests {
    private static let ways = [ServerWay(kind: .smb, userName: "alex", path: "media"), ServerWay(kind: .webDAV), ServerWay(kind: .ssh, port: 2222)]
    private static let server = ServerEntry(name: "NAS", address: "nas.local", system: .nas, ways: ways)

    private func start(_ fixture: CoordinatorFixture, _ request: ServerEditorRequest) async throws -> (Task<ServerEditorResult?, Never>, ServerEditorSheet) {
        let coordinator = fixture.coordinator, anchor = fixture.anchor
        let task = Task { await coordinator.editServer(request, anchor: anchor) }
        _ = try await fixture.base.waitForPresentation()
        return (task, try #require(coordinator.network.currentServerSheet))
    }

    @Test func pastingAnAddressAndAddSaves() async throws {
        let fixture = try await CoordinatorFixture.make()
        try await inLanguage("en") {
            let ways = [ServerWay(kind: .ssh)]
            let (task, sheet) = try await start(fixture, ServerEditorRequest(server: ServerEntry(name: "", address: "", system: .linux, ways: ways), isNew: true, groups: ["Office"]))
            #expect(sheet.addressProblem.isHidden, "nothing is wrong before something was typed")
            sheet.setAddress("rdp://pc.example.com:3390", isPasted: true)
            #expect(sheet.addressField.stringValue == "pc.example.com" && sheet.nameField.stringValue == "pc.example.com")
            #expect(sheet.systemControl.selectedSegment == ServerEditorSheet.systems.firstIndex(of: .windows))
            #expect(sheet.wayRows.map(\.way.kind) == [.remoteDesktop] && sheet.wayRows[0].portField?.stringValue == "3390")
            sheet.groupBox.stringValue = "Hosting"
            sheet.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: sheet.groupBox))
            sheet.saveButton.performClick(nil)
            let result = try #require(await task.value)
            #expect(result.groupName == "Hosting" && result.server.address == "pc.example.com" && result.server.ways[0].port == 3390)
        }
    }

    @Test func aProblemShowsBelowItsFieldAndKeepsTheSheetOpen() async throws {
        let fixture = try await CoordinatorFixture.make()
        try await inLanguage("de") {
            let (task, sheet) = try await start(fixture, ServerEditorRequest(server: Self.server, isNew: false))
            let port = try #require(sheet.wayRows[2].portField)
            port.stringValue = "zwei"
            sheet.wayRows[2].controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: port))
            sheet.saveButton.performClick(nil)
            #expect(!sheet.wayRows[2].problemLabel.isHidden)
            #expect(sheet.wayRows[2].problemLabel.stringValue == ServerFieldProblem.invalidPort.message)
            #expect(sheet.addressProblem.isHidden)
            deliver(Keys.escape, to: sheet.window)
            #expect(await task.value == nil)
        }
    }

    @Test func theOrderOfTheWaysIsTheirPriority() async throws {
        let fixture = try await CoordinatorFixture.make()
        let (task, sheet) = try await start(fixture, ServerEditorRequest(server: Self.server, isNew: false))
        #expect(!sheet.wayRows[0].upButton.isEnabled && !sheet.wayRows[2].downButton.isEnabled)
        sheet.wayRows[2].upButton.performClick(nil)
        sheet.wayRows[1].upButton.performClick(nil)
        #expect(sheet.wayRows.map(\.way.kind) == [.ssh, .smb, .webDAV])
        sheet.wayRows[2].removeButton.performClick(nil)
        sheet.saveButton.performClick(nil)
        let saved = try #require(await task.value).server
        #expect(saved.ways.map(\.id) == [Self.ways[2].id, Self.ways[0].id])
        #expect(saved.id == Self.server.id)
    }

    @Test func thePasswordFieldFollowsTheUserAndNeverShowsASavedOne() async throws {
        let fixture = try await CoordinatorFixture.make()
        try await inLanguage("de") {
            let key = try #require(ServerPasswordKey(host: "nas.local", way: Self.ways[0]))
            let (task, sheet) = try await start(fixture, ServerEditorRequest(server: Self.server, isNew: false, savedPasswords: [key]))
            let files = sheet.wayRows[0], shell = sheet.wayRows[2]
            let saved = try #require(files.passwordField), empty = try #require(shell.passwordField)
            #expect(saved.stringValue.isEmpty && saved.placeholderString == "Im Schlüsselbund gesichert" && files.removePasswordButton?.isHidden == false)
            #expect(!empty.isEnabled && shell.removePasswordButton?.isHidden == true)
            let user = try #require(shell.userField)
            user.stringValue = "root"
            shell.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: user))
            #expect(empty.isEnabled)
            empty.stringValue = "geheim"
            shell.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: empty))
            shell.upButton.performClick(nil)
            #expect(sheet.wayRows[1].passwordField?.stringValue == "geheim", "moving the way keeps what was typed")
            files.removePasswordButton?.performClick(nil)
            sheet.wayRows[0].removePasswordButton?.performClick(nil)
            #expect(sheet.wayRows[0].removePasswordButton?.isHidden == true)
            sheet.saveButton.performClick(nil)
            let changes = try #require(await task.value).passwordChanges
            let login = try #require(ServerPasswordKey(host: "nas.local", way: ServerWay(kind: .ssh, userName: "root", port: 2222)))
            #expect(changes == [key: .remove, login: .save(try #require(ServerPassword("geheim")))])
        }
    }

    @Test func appsWithTheirOwnPasswordsHaveNoField() async throws {
        let fixture = try await CoordinatorFixture.make()
        let ways = [ServerWay(kind: .remoteDesktop), ServerWay(kind: .screenSharing), ServerWay(kind: .nfs, path: "x"), ServerWay(kind: .ssh, sshAlias: "web")]
        let (task, sheet) = try await start(fixture, ServerEditorRequest(server: ServerEntry(name: "A", address: "a", system: .mac, ways: ways), isNew: false))
        #expect(sheet.wayRows.allSatisfy { $0.passwordField == nil })
        sheet.cancelButton.performClick(nil)
        #expect(await task.value == nil)
    }

    @Test func theImportReturnsTheCheckedHosts() async throws {
        let fixture = try await CoordinatorFixture.make()
        let coordinator = fixture.coordinator, anchor = fixture.anchor
        try await inLanguage("en") {
            let hosts = [SSHConfigHost(alias: "web", hostName: "web.example.com", user: "deploy", port: 2222), SSHConfigHost(alias: "db"), SSHConfigHost(alias: "old")]
            let task = Task { await coordinator.chooseSSHHosts(SSHImportRequest(hosts: hosts, existing: ["old"], groups: ["Office"]), anchor: anchor) }
            _ = try await fixture.base.waitForPresentation()
            let sheet = try #require(coordinator.network.currentImportSheet)
            #expect(sheet.checkedHosts.map(\.alias) == ["web", "db"], "hosts of the list are not proposed again")
            #expect(SSHImportSheet.detail(of: hosts[0], exists: false).contains("deploy@web.example.com"))
            #expect(sheet.allBox.state == .mixed)
            for box in sheet.checkboxes { box.state = .off }
            sheet.allBox.performClick(nil)
            #expect(sheet.checkedHosts.count == 3, "a click on the mixed box checks all")
            sheet.checkboxes[0].performClick(nil)
            sheet.groupBox.stringValue = "Hosting "
            sheet.importButton.performClick(nil)
            let result = try #require(await task.value)
            #expect(result.hosts.map(\.alias) == ["db", "old"] && result.groupName == "Hosting")
        }
    }

    @Test func connectToServerCanKeepTheServer() throws {
        let model = ConnectToServerModel(request: ConnectToServerRequest())
        model.address = "smb://nas/share"
        #expect(model.result?.keepsAsServer == false)
        model.keepsAsServer = true
        #expect(model.result?.keepsAsServer == true)
    }
}
