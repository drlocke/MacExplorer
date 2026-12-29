import Foundation
import Testing
@testable import ExplorerCore

/// Which login a saved password belongs to (SRV-011).
struct ServerPasswordTests {
    private func account(_ way: ServerWay, host: String = "NAS.local.") -> String? { ServerPasswordKey(host: host, way: way)?.account }

    @Test func aLoginIsKindUserHostAndPort() {
        #expect(account(ServerWay(kind: .smb, userName: "alex", path: "media")) == "smb://alex@nas.local:445")
        #expect(account(ServerWay(kind: .smb, userName: "alex", path: "photos")) == "smb://alex@nas.local:445", "two shares have one login")
        #expect(account(ServerWay(kind: .ssh, userName: "root", port: 2222)) == "ssh://root@nas.local:2222")
        #expect(account(ServerWay(kind: .webDAV, userName: "a")) == "https://a@nas.local:443")
        #expect(account(ServerWay(kind: .webDAV, userName: "a", port: 443, isSecure: false)) == "http://a@nas.local:443", "never sent without encryption")
        #expect(account(ServerWay(kind: .ssh, userName: "root"), host: "[fe80::1]") == "ssh://root@[fe80::1]:22")
        #expect(ServerPasswordKey(host: "[fe80::1]", way: ServerWay(kind: .ssh, userName: "root"))?.host == "fe80::1")
    }

    @Test func waysWithoutALoginHaveNone() {
        #expect(account(ServerWay(kind: .smb)) == nil && account(ServerWay(kind: .smb, userName: "")) == nil)
        #expect(account(ServerWay(kind: .nfs, userName: "a", path: "x")) == nil)
        #expect(account(ServerWay(kind: .remoteDesktop, userName: "a")) == nil && account(ServerWay(kind: .screenSharing, userName: "a")) == nil)
        #expect(account(ServerWay(kind: .ssh, userName: "a", sshAlias: "web")) == nil)
        #expect(account(ServerWay(kind: .ssh, userName: "-l")) == nil && account(ServerWay(kind: .ssh, userName: "a"), host: "-x") == nil)
    }

    @Test func anAddressLeadsToTheSameLoginAsItsWay() throws {
        for way in [ServerWay(kind: .smb, userName: #"WORK\alex"#, path: "media"), ServerWay(kind: .webDAV, userName: "alex@example.com", port: 8443, path: "dav"),
                    ServerWay(kind: .ftp, userName: "alex")] {
            let url = try #require(way.fileAddress(host: "nas.local")?.fullURL)
            #expect(ServerPasswordKey(address: url) == ServerPasswordKey(host: "nas.local", way: way), "\(url)")
        }
        #expect(ServerPasswordKey(address: try #require(URL(string: "smb://nas.local/media"))) == nil)
    }

    @Test func aPasswordNeverShowsUp() throws {
        let password = try #require(ServerPassword("geheim"))
        var dumped = ""
        dump([password: ServerPasswordChange.save(password)], to: &dumped)
        #expect(!"\(password) \(String(reflecting: password)) \(dumped)".contains("geheim"))
        #expect(ServerPassword("") == nil && ServerPassword("a\nb") == nil)
        #expect(ServerPassword(" p ä$'\"\\ ")?.value == " p ä$'\"\\ ")
    }
}
