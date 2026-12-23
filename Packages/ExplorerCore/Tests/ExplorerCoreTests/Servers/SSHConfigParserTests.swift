import Foundation
import Testing
@testable import ExplorerCore

/// SRV-009: the hosts of an SSH configuration.
struct SSHConfigParserTests {
    private func hosts(_ text: String, files: [String: String] = [:]) -> [SSHConfigHost] {
        SSHConfigParser.hosts(in: .init(id: "config", text: text)) { argument in files[argument].map { [.init(id: argument, text: $0)] } ?? [] }
    }

    @Test func plainHostsAreReadAndPatternsAreSkipped() {
        let hosts = hosts("""
        # servers
        Host web1 web2
            HostName %h.example.com
            Port=2222
        Host db
            User "admin"
            HostName 10.0.0.5
        Host *.lab !bad lab?
            User lab
        Host x.lab
        Host *
            User alex
        """)
        #expect(hosts == [
            SSHConfigHost(alias: "web1", hostName: "web1.example.com", user: "alex", port: 2222),
            SSHConfigHost(alias: "web2", hostName: "web2.example.com", user: "alex", port: 2222),
            SSHConfigHost(alias: "db", hostName: "10.0.0.5", user: "admin"),
            SSHConfigHost(alias: "x.lab", user: "lab"),
        ])
    }

    @Test func matchBlocksAreNotApplied() {
        #expect(hosts("Host a\nMatch host a exec \"touch /tmp/x\"\n  User evil\nHost b\n  User ben") == [SSHConfigHost(alias: "a"), SSHConfigHost(alias: "b", user: "ben")])
    }

    @Test func includedFilesBelongToTheirBlock() {
        let files = ["hosts/*": "Host inner\n  User ben\nInclude config", "loop": "Include loop\nHost once"]
        #expect(hosts("Include hosts/*\nInclude loop\nHost outer\n  Port 22", files: files).map(\.alias) == ["inner", "once", "outer"], "circles end")
        // Inside a block, the names of the included file must match the block too.
        #expect(hosts("Host a\n  Include more\n  User alex", files: ["more": "Host b\nHost a\n  Port 2200"]) == [SSHConfigHost(alias: "a", user: "alex", port: 2200)])
    }

    @Test func unsafeValuesAreLeftOut() {
        #expect(hosts("Host -oX\nHost ok\n  HostName -evil\n  User a;b\n  Port 99999") == [SSHConfigHost(alias: "ok")])
    }

    @Test func anImportedHostConnectsWithItsName() {
        let server = SSHConfigHost(alias: "web1", hostName: "web1.example.com", user: "alex", port: 2222).server
        #expect(server.name == "web1")
        #expect(server.address == "web1.example.com")
        #expect(server.ways.map(\.sshAlias) == ["web1"])
    }
}
