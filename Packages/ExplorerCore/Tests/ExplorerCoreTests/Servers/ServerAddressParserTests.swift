import Foundation
import Testing
@testable import ExplorerCore

/// SRV-006, SRV-007: what a pasted address fills in, and what never reaches another app.
struct ServerAddressParserTests {
    private func reading(_ text: String) -> ServerAddressParser.Reading? {
        if case .reading(let reading) = ServerAddressParser.parse(text) { reading } else { nil }
    }

    private func problem(_ text: String) -> ServerFieldProblem? {
        if case .problem(let problem) = ServerAddressParser.parse(text) { problem } else { nil }
    }

    @Test(arguments: [
        ("smb://nas/share", "nas", ServerWayKind.smb, nil, nil, "share"),
        ("\\\\server\\share\\2026", "server", .smb, nil, nil, "share/2026"),
        ("smb://CORP;alex@nas:1445/media", "nas", .smb, "CORP\\alex", 1445, "media"),
        ("ssh://user@host:2222", "host", .ssh, "user", 2222, ""),
        ("ssh -p 2222 -l admin web1.example.com", "web1.example.com", .ssh, "admin", 2222, ""),
        ("admin@web1", "web1", .ssh, "admin", nil, ""),
        ("office-pc:3389", "office-pc", .remoteDesktop, nil, nil, ""),
        ("rdp://office-pc", "office-pc", .remoteDesktop, nil, nil, ""),
        ("rdp://full%20address=s:office-pc:3390&username=s:CORP%5Calex", "office-pc", .remoteDesktop, "CORP\\alex", 3390, ""),
        ("vnc://alex@mini.local:5901", "mini.local", .screenSharing, "alex", 5901, ""),
        ("https://cloud.example.com/remote.php/dav", "cloud.example.com", .webDAV, nil, nil, "remote.php/dav"),
        ("ftp://ftp.example.com/pub", "ftp.example.com", .ftp, nil, nil, "pub"),
        ("nfs://nas/volume1/media", "nas", .nfs, nil, nil, "volume1/media"),
        ("ssh://[fd00::5]:2222", "fd00::5", .ssh, nil, 2222, ""),
    ] as [(String, String, ServerWayKind, String?, Int?, String)])
    func addressesFillInTheFields(text: String, host: String, kind: ServerWayKind, user: String?, port: Int?, path: String) throws {
        let reading = try #require(reading(text))
        let way = try #require(reading.way)
        #expect(reading.host == host)
        #expect(way.kind == kind)
        #expect(way.userName == user)
        #expect(way.port == port)
        #expect(way.path == path)
    }

    @Test func plainHostsNameNoWay() {
        for host in ["nas.local", "192.168.1.20", "fd00::5", "web1"] {
            #expect(reading(host)?.host == host)
            #expect(reading(host)?.way == nil)
        }
    }

    @Test(arguments: ["ssh://alex:secret@host", "smb://alex:secret@nas/share", "ftp://alex:secret@host/pub", "https://alex:secret@host/dav", "vnc://alex:secret@mini", "alex:secret@host"])
    func aPasswordIsDropped(text: String) throws {
        let reading = try #require(reading(text))
        #expect(reading.way?.userName == "alex")
        let stored = try String(decoding: JSONEncoder().encode(reading.server), as: UTF8.self)
        #expect(!stored.contains("secret"))
    }

    @Test(arguments: ["-oProxyCommand=touch", "ssh://-oProxyCommand=touch/", "ssh://host%20-oX", "ho st", "host;rm", "..", "ssh://-l@host", "a\nb"])
    func namesThatCouldBeOptionsAreRefused(text: String) {
        #expect(reading(text) == nil)
    }

    @Test func problemsNameTheReason() {
        #expect(problem("  ") == .emptyAddress)
        #expect(problem("sftp://host") == .unsupportedAddress(scheme: "sftp"))
        #expect(problem("ho st") == .invalidAddress)
    }

    @Test func usersAndPortsAreChecked() {
        #expect(ServerValidation.isValidUser("alex.b-c_1", for: .ssh))
        for user in ["-oProxyCommand=x", "a b", "a\nb", "a;b", "$(x)", ""] { #expect(!ServerValidation.isValidUser(user, for: .ssh), "\(user)") }
        #expect(ServerValidation.isValidUser("CORP\\alex müller", for: .remoteDesktop))
        #expect(!ServerValidation.isValidUser("alex\r\ngatewayhostname:s:evil", for: .remoteDesktop))
        #expect(!ServerValidation.isValidPort(0))
        #expect(!ServerValidation.isValidPort(65_536))
        #expect(!ServerValidation.isValidPath("media/../secret"))
        #expect(ServerValidation.problem(of: ServerWay(kind: .nfs)) == .missingPath)
        // An entry of an imported file is checked before every connection.
        let server = ServerEntry(name: "x", address: "-oProxyCommand=x", system: .linux, ways: [ServerWay(kind: .ssh)])
        #expect(ServerValidation.problem(of: server, way: server.ways[0]) == .invalidAddress)
        #expect(ServerValidation.problem(of: ServerWay(kind: .ssh, sshAlias: "-F/tmp/x")) == .invalidAddress)
    }
}
