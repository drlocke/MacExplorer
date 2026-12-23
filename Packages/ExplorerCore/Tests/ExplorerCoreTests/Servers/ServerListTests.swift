import Foundation
import Testing
@testable import ExplorerCore

/// SRV-001, SRV-002, SRV-005, SRV-010: the entries, their order and their file format.
struct ServerListTests {
    private let web = ServerGroup(name: "Web")
    private let office = ServerGroup(name: "Office")

    private func server(_ name: String, _ group: ServerGroup? = nil, ways: [ServerWay] = [ServerWay(kind: .ssh)]) -> ServerEntry {
        ServerEntry(name: name, address: name + ".example.com", system: .linux, groupID: group?.id, ways: ways)
    }

    private func names(_ servers: [ServerEntry]) -> [String] { servers.map(\.name) }

    @Test func groupsComeFirstAndServersWithoutAGroupLast() {
        let list = ServerList(groups: [web, office], servers: [server("a"), server("b", office), server("c", web), server("d", office)])
        #expect(names(list.serversInOrder) == ["c", "b", "d", "a"])
        #expect(names(list.servers(in: nil)) == ["a"])
        var orphan = server("e")
        orphan.groupID = UUID()
        #expect(names(ServerList(servers: [orphan]).servers(in: nil)) == ["e"], "a missing group counts as none")
    }

    @Test func serversMoveWithinAndBetweenGroups() {
        var list = ServerList(groups: [web, office], servers: [server("a", web), server("b", web), server("c", web), server("d", office)])
        let ids = Dictionary(uniqueKeysWithValues: list.servers.map { ($0.name, $0.id) })
        list.moveServer(ids["a"]!, toGroup: web.id, at: 2)
        #expect(names(list.servers(in: web.id)) == ["b", "a", "c"])
        list.moveServer(ids["c"]!, toGroup: web.id, at: 0)
        #expect(names(list.servers(in: web.id)) == ["c", "b", "a"])
        list.moveServer(ids["b"]!, toGroup: office.id, at: 0)
        #expect(names(list.servers(in: office.id)) == ["b", "d"])
        list.moveServer(ids["d"]!, toGroup: nil)
        #expect(names(list.serversInOrder) == ["c", "a", "b", "d"])
        list.moveGroup(web.id, to: 2)
        #expect(list.groups.map(\.name) == ["Office", "Web"])
        list.moveGroup(web.id, to: 0)
        #expect(list.groups.map(\.name) == ["Web", "Office"])
    }

    @Test func aTypedGroupIsFoundOrCreated() {
        var list = ServerList(groups: [web])
        #expect(list.groupID(named: " web ") == web.id)
        #expect(list.groupID(named: "") == nil)
        let new = list.groupID(named: "Lab")
        #expect(list.groups.last?.id == new)
        #expect(list.groups.count == 2)
    }

    @Test func aChangeTurnsBackOnlyWhatItChanged() {
        let first = server("a", web), second = server("b", web), third = server("c")
        let before = ServerList(groups: [web], servers: [first, second, third])
        var after = before
        after.removeGroup(web.id, keepingServers: false)
        #expect(names(after.servers) == ["c"])
        let undo = after.changes(to: before)
        // Meanwhile another entry was added and one renamed.
        var now = after
        now.save(server("d"))
        now.servers[0].name = "renamed"
        now.apply(undo)
        #expect(now.groups == [web])
        #expect(names(now.servers(in: web.id)) == ["a", "b"])
        #expect(names(now.servers(in: nil)) == ["renamed", "d"])
        #expect(before.changes(to: before).isEmpty)
    }

    @Test func theServersOfARemovedGroupCanStay() {
        let before = ServerList(groups: [web], servers: [server("a", web), server("c"), server("b", web)])
        var list = before
        list.removeGroup(web.id, keepingServers: true)
        #expect(list.groups.isEmpty)
        #expect(names(list.servers(in: nil)) == ["a", "c", "b"])
        let undo = list.changes(to: before)
        list.apply(undo)
        #expect(list == before)
    }

    @Test func namesStayUnique() {
        let list = ServerList(servers: [server("web1"), server("web1 (2)")])
        #expect(list.uniqueName("Web1") == "Web1 (3)")
        #expect(list.uniqueName("db") == "db")
    }

    @Test func valuesOfANewerVersionSurviveReadingAndWriting() throws {
        let json = """
        {"id":"0A0A0A0A-0000-0000-0000-000000000001","name":"NAS","address":"nas.local","system":"mainframe","color":"red","ways":[
          {"id":"0A0A0A0A-0000-0000-0000-000000000002","kind":"sftp","user":"alex","chunk":4},
          {"id":"0A0A0A0A-0000-0000-0000-000000000003","kind":"smb","path":"media","cache":{"size":1}}]}
        """
        let server = try JSONDecoder().decode(ServerEntry.self, from: Data(json.utf8))
        #expect(server.system.rawValue == "mainframe")
        #expect(server.ways.map(\.kind.isKnown) == [false, true])
        #expect(server.defaultWay?.kind == .smb, "an unknown way is never used")
        let written = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(server)) as? NSDictionary)
        let original = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? NSDictionary)
        #expect(written == original)
        // Edits keep the fields as well.
        var edited = server
        edited.name = "Media"
        edited.ways[1].path = "photos"
        let again = try JSONDecoder().decode(ServerEntry.self, from: JSONEncoder().encode(edited))
        #expect(again == edited)
    }

    @Test func titlesTellWaysOfOneKindApart() {
        LocalizationOverride.withLanguage("en") {
            let files = ServerWay(kind: .smb, path: "media"), other = ServerWay(kind: .smb, path: "backup"), web = ServerWay(kind: .webDAV)
            #expect(server("a", ways: [files]).title(of: files) == "Files")
            #expect(server("a", ways: [files, web]).title(of: web) == "Files (WebDAV)")
            #expect(server("a", ways: [files, other]).title(of: other) == "Files (backup)")
        }
    }

    @Test func aCopyHasItsOwnIdentities() {
        let original = server("a", ways: [ServerWay(kind: .ssh, userName: "root"), ServerWay(kind: .smb)])
        let copy = original.duplicated(name: "a (2)")
        #expect(copy.id != original.id)
        #expect(Set(copy.ways.map(\.id)).isDisjoint(with: original.ways.map(\.id)))
        #expect(copy.ways.map(\.userName) == ["root", nil])
    }

    @Test func fileAddresses() {
        #expect(ServerWay(kind: .smb, userName: "CORP\\alex", port: 1445, path: "media/2026").fileAddress(host: "nas")?.fullURL?.absoluteString
            == "smb://CORP;alex@nas:1445/media/2026")
        #expect(ServerWay(kind: .webDAV, path: "dav", isSecure: false).fileAddress(host: "nas")?.fullURL?.absoluteString == "http://nas/dav")
        #expect(ServerWay(kind: .ftp).fileAddress(host: "fd00::5")?.fullURL?.absoluteString.hasPrefix("ftp://[fd00::5]") == true)
        #expect(ServerWay(kind: .ssh).fileAddress(host: "nas") == nil)
    }
}
