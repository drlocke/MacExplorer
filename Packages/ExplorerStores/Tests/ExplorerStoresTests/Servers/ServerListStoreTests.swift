import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerStores

/// `ServerListStore` (SRV-001, SRV-010).
@Suite(.timeLimit(.minutes(3)))
struct ServerListStoreTests {
    private func server(_ name: String, group: ServerGroup? = nil) -> ServerEntry {
        ServerEntry(name: name, address: name + ".local", system: .nas, groupID: group?.id, ways: [ServerWay(kind: .smb)])
    }

    @Test func theListSurvivesARestart() async throws {
        let fixture = try StoreFixture()
        let store = await ServerListStore.open(fixture.environment)
        #expect(store.list.isEmpty)
        let office = ServerGroup(name: "Office", isCollapsed: true)
        let list = ServerList(groups: [office], servers: [server("nas", group: office), server("web")])
        store.update { $0 = list }
        await store.flush()
        let reopened = await ServerListStore.open(fixture.environment)
        #expect(reopened.list == list)
    }

    @Test func everyChangeCanBeUndoneAndRedone() async throws {
        let fixture = try StoreFixture()
        let store = await ServerListStore.open(fixture.environment)
        let nas = server("nas"), web = server("web")
        store.update { $0.servers = [nas, web] }
        #expect(store.update { _ in } == nil, "nothing changed")
        let undo = try #require(store.update { $0.removeServer(nas.id) })
        store.update { $0.save(server("db")) }
        let redo = try #require(store.apply(undo))
        #expect(store.list.servers.map(\.name) == ["nas", "web", "db"], "later entries stay")
        store.apply(redo)
        #expect(store.list.servers.map(\.name) == ["web", "db"])
    }

    @Test func aDamagedEntryDoesNotTakeTheOthersAlong() async throws {
        let fixture = try StoreFixture()
        try fixture.folder("store")
        let json = #"{"version":1,"servers":[{"address":"nas.local"},{"name":"no address"},7],"groups":[{"name":"no identity"}],"future":true}"#
        try Data(json.utf8).write(to: fixture.directory.fileURL(StoreFileName.servers))
        let store = await ServerListStore.open(fixture.environment)
        #expect(store.list.servers.map(\.name) == ["nas.local"])
        #expect(store.list.groups.isEmpty)
        store.update { $0.save(server("web")) }
        await store.flush()
        let text = try String(contentsOf: fixture.directory.fileURL(StoreFileName.servers), encoding: .utf8)
        #expect(text.contains("future"), "fields of a newer version stay")
    }

    @Test func anImportJoinsGroupsWithTheSameName() async throws {
        let fixture = try StoreFixture()
        let store = await ServerListStore.open(fixture.environment)
        let mine = ServerGroup(name: "Office"), theirs = ServerGroup(name: "office")
        store.update { $0 = ServerList(groups: [mine], servers: [server("nas", group: mine)]) }
        store.importList(ServerList(groups: [theirs], servers: [server("web", group: theirs)]), replacing: false)
        #expect(store.list.groups == [mine])
        #expect(store.list.servers(in: mine.id).map(\.name) == ["nas", "web"])
        store.importList(ServerList(servers: [server("only")]), replacing: true)
        #expect(store.list.servers.map(\.name) == ["only"])
        #expect(store.list.groups.isEmpty)
    }
}
