import ExplorerCore
import ExplorerModelTestSupport
import ExplorerStores
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// The server list of the model (SRV-001, SRV-002, SRV-004, SRV-008, SRV-010).
@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct ServerCenterTests {
    private let office = ServerGroup(name: "Office")

    private var nas: ServerEntry {
        ServerEntry(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, name: "NAS", address: "nas.local", system: .nas, groupID: office.id,
                    ways: [ServerWay(kind: .smb), ServerWay(kind: .ssh)])
    }

    private var web: ServerEntry {
        ServerEntry(id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!, name: "Web", address: "web1", system: .linux, ways: [ServerWay(kind: .ssh, sshAlias: "web1")])
    }

    private func setup() async throws -> ModelFixture {
        let fixture = try await ModelFixture.make()
        let list = ServerList(groups: [office], servers: [nas, web])
        fixture.app.servers.update(.importServers) { $0 = list }
        return fixture
    }

    @Test func nothingIsCheckedUntilSomebodyAsks() async throws {
        let fixture = try await setup()
        let window = try await fixture.openWindow(at: "Documents")
        window.navigationTree.activate()
        await window.navigationTree.waitUntilReady()
        fixture.scheduler.advance(by: 3_600)
        #expect(fixture.fakes.serverChecker.checks.isEmpty)
        #expect(fixture.app.servers.status(of: fixture.app.servers.list.servers[0]).ways.isEmpty)
    }

    @Test func aCheckReportsEveryWayAndRunsOnce() async throws {
        let fixture = try await setup()
        let servers = fixture.app.servers
        let checker = fixture.fakes.serverChecker
        checker.set(.answers, host: "nas.local", port: 445)
        checker.set(.refused, host: "nas.local", port: 22)
        checker.hold()
        let server = try #require(servers.list.servers.first)
        servers.check([server])
        servers.check([server])
        #expect(servers.status(of: server).reachability(of: server) == .checking)
        try await eventuallyOnMain("both ways are asked") { checker.checks.count == 2 }
        checker.release()
        let status = await servers.finishedStatus(of: server)
        #expect(status.reachability(of: server) == .reachable)
        #expect(status.ways[server.ways[1].id] == .refused)
        servers.check([server], again: true)
        _ = await servers.finishedStatus(of: server)
        #expect(checker.checks.filter { $0.hasSuffix("!") }.count == 2)
        let alias = try #require(servers.list.servers.last)
        #expect(await servers.finishedStatus(of: alias).reachability(of: alias) == .unknown, "names of the SSH configuration are not asked")
    }

    @Test func anotherAddressForgetsTheStatus() async throws {
        let fixture = try await setup()
        let servers = fixture.app.servers
        let server = try #require(servers.list.servers.first)
        _ = await servers.finishedStatus(of: server)
        #expect(!servers.status(of: server).ways.isEmpty)
        servers.rename(.server(server.id), to: "Storage")
        #expect(!servers.status(of: server).ways.isEmpty, "a new name changes nothing")
        servers.update(.editServer) { $0.servers[0].address = "other.local" }
        #expect(servers.status(of: server).ways.isEmpty)
    }

    @Test func undoBringsServersAndTheirGroupBack() async throws {
        let fixture = try await setup()
        let servers = fixture.app.servers
        let before = servers.list
        let window = try await fixture.openWindow(at: "Documents")
        servers.update(.remove, windowID: window.id) { $0.removeGroup(office.id, keepingServers: false) }
        #expect(servers.list.servers.map(\.name) == ["Web"])
        _ = await fixture.app.undo.undo()
        #expect(servers.list == before)
        _ = await fixture.app.undo.redo()
        #expect(servers.list.groups.isEmpty)
    }

    @Test func movingStopsAtTheEnds() async throws {
        let fixture = try await setup()
        let servers = fixture.app.servers
        servers.update(.addServer) { $0.save(ServerEntry(name: "PC", address: "pc", system: .windows, groupID: office.id, ways: [ServerWay(kind: .remoteDesktop)])) }
        let target = ServerTarget.server(nas.id)
        #expect(servers.move(target, by: 1)?.index == 1)
        #expect(servers.list.servers(in: office.id).map(\.name) == ["PC", "NAS"])
        #expect(servers.move(target, by: 1) == nil)
        #expect(servers.move(target, by: -1)?.index == 0)
    }

    @Test func keepingAnAddressAddsAWayOrAServer() async throws {
        let fixture = try await setup()
        let servers = fixture.app.servers
        servers.keep(try #require(URL(string: "smb://alex:secret@NAS.local/media")))
        #expect(servers.list.servers.count == 2)
        let ways = try #require(servers.list.server(nas.id)).ways
        #expect(ways.count == 3 && ways.last?.path == "media" && ways.last?.userName == "alex")
        servers.keep(try #require(URL(string: "smb://nas.local/media")))
        #expect(servers.list.server(nas.id)?.ways.count == 3, "the same place is kept once")
        servers.keep(try #require(URL(string: "vnc://mini.local")))
        #expect(servers.list.servers.last?.address == "mini.local")
        #expect(servers.list.servers.last?.system == .mac)
    }

    @Test func theOverviewsListTheServers() async throws {
        let fixture = try await setup()
        let window = await fixture.app.openWindow(at: .servers(group: nil))
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain("all servers") { tab.contents.snapshot.items.map(\.name) == ["NAS", "Web"] }
        #expect(ServerItems.target(of: tab.contents.snapshot.items[0]) == .server(nas.id))
        _ = await tab.navigate(to: .servers(group: office.id))
        try await eventuallyOnMain("one group") { tab.contents.snapshot.items.map(\.name) == ["NAS"] }
        #expect(tab.titleInfo.baseTitle == "Office")
        fixture.app.servers.update(.addServer) { $0.save(ServerEntry(name: "PC", address: "pc", system: .windows, groupID: office.id, ways: [])) }
        try await eventuallyOnMain("the page follows the list") {
            fixture.scheduler.advance(by: 1)
            return tab.contents.snapshot.items.map(\.name) == ["NAS", "PC"]
        }
    }

    @Test func theNavigationPaneShowsGroupsServersAndWays() async throws {
        let fixture = try await setup()
        let window = try await fixture.openWindow(at: "Documents")
        let tree = window.navigationTree
        tree.activate()
        await tree.waitUntilReady()
        let heading = NavigationTreeModel.serversHeadingID
        #expect(tree.children(of: heading).map(\.title) == ["Office", "Web"])
        let group = try #require(tree.children(of: heading).first)
        #expect(group.kind == .serverGroup && group.location == .servers(group: office.id))
        let server = try #require(tree.children(of: group.id).first)
        #expect(server.kind == .server && server.serverTarget == .server(nas.id))
        tree.expand(server.id)
        #expect(tree.children(of: server.id).map(\.kind) == [.serverWay, .serverWay])
        let single = try #require(tree.children(of: heading).last)
        #expect(!single.isExpandable, "one way in needs no chevron")
        tree.collapse(group.id)
        #expect(fixture.app.servers.list.group(office.id)?.isCollapsed == true)
        #expect(fixture.app.stores.servers.list.group(office.id)?.isCollapsed == true)
        #expect(fixture.fakes.serverChecker.checks.isEmpty, "opening rows checks nothing")
        try await fixture.set(false, for: AppSettings.Keys.navigationPaneShowServers)
        try await fixture.advance(until: "the section hides") { !tree.rootNodes.contains { $0.id == heading } }
        #expect(tree.node(heading) == nil)
    }

    @Test func findCommandOrFolderFindsServers() async throws {
        let fixture = try await setup()
        let window = try await fixture.openWindow(at: "Documents")
        let finder = fixture.app.makeCommandFinder(for: fixture.app.dispatcher.context(for: window, surface: .menuBar, focus: .window), text: "nas")
        try await eventuallyOnMain("the server is found") { finder.results.contains { $0.id == .init(.server, nas.id.uuidString) } }
    }
}
