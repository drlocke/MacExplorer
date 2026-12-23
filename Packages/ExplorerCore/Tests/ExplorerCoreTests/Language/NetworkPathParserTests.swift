import Foundation
import Testing
@testable import ExplorerCore

/// UNC and network addresses (DEV-050, NAV-049, DEVICES-G5).
@Suite("Network path parser")
struct NetworkPathParserTests {
    typealias P = NetworkPathParser

    func address(_ text: String) -> P.Address? {
        if case .address(let address)? = P.parse(text) { return address }
        return nil
    }

    static let conversions: [(String, String, String, String)] = [
        // input, mount URL, inner path, full URL
        ("\\\\host\\share\\p", "smb://host/share", "p", "smb://host/share/p"),
        ("\\\\host\\share\\sub\\dir", "smb://host/share", "sub/dir", "smb://host/share/sub/dir"),
        ("\\\\host@SSL@443\\DavWWWRoot\\p", "https://host:443/", "p", "https://host:443/p"),
        ("\\\\host@8080\\DavWWWRoot\\p", "http://host:8080/", "p", "http://host:8080/p"),
        ("\\\\host\\DavWWWRoot\\p", "http://host/", "p", "http://host/p"),
        ("\\\\host@SSL\\DavWWWRoot\\p\\q", "https://host/", "p/q", "https://host/p/q"),
        ("file://host/share", "smb://host/share", "", "smb://host/share"),
        ("cifs://host/share", "smb://host/share", "", "smb://host/share"),
        ("smb://host/share/sub", "smb://host/share", "sub", "smb://host/share/sub"),
        ("smb://alex@host/share", "smb://alex@host/share", "", "smb://alex@host/share"),
        ("afp://mac.local/Public/x", "afp://mac.local/Public", "x", "afp://mac.local/Public/x"),
        ("nfs://server/export/home", "nfs://server/export", "home", "nfs://server/export/home"),
        ("ftp://ftp.example.com/pub", "ftp://ftp.example.com/", "pub", "ftp://ftp.example.com/pub"),
        ("https://dav.example.com/files", "https://dav.example.com/", "files", "https://dav.example.com/files"),
        ("\\\\server\\C$\\Users", "smb://server/C$", "Users", "smb://server/C$/Users"),
        ("\\\\host\\share with space\\a b", "smb://host/share%20with%20space", "a b", "smb://host/share%20with%20space/a%20b"),
        ("//host/share", "", "", ""),
    ]

    @Test(arguments: conversions)
    func conversion(_ input: String, _ mount: String, _ inner: String, _ full: String) {
        guard let address = address(input) else {
            #expect(mount.isEmpty, "\(input) should parse")
            return
        }
        #expect(address.mountURL?.absoluteString == mount, "\(input)")
        #expect(address.innerPath == inner, "\(input)")
        #expect(address.fullURL?.absoluteString == full, "\(input)")
    }

    @Test(arguments: [
        ("smb://host/share/sub", "smb://host/share", "sub"),
        ("nfs://nas/volume1/media", "nfs://nas/volume1/media", ""),
        ("https://cloud/dav/files", "https://cloud/dav/files", ""),
        ("https://cloud", "https://cloud/", ""),
        ("ftp://ftp.example.com/pub", "ftp://ftp.example.com/", "pub"),
    ])
    func connectionURLs(_ input: String, _ url: String, _ below: String) {
        #expect(address(input)?.connectionURL?.absoluteString == url)
        #expect(address(input)?.pathBelowConnection == below)
    }

    @Test func hostOnlyAddresses() {
        for input in ["\\\\server", "\\\\192.168.1.10", "smb://server", "smb://server/"] {
            let parsed = address(input)
            #expect(parsed?.isHostOnly == true, "\(input)")
            #expect(parsed?.mountURL == nil, "\(input)")
        }
        #expect(address("\\\\server")?.hostURL?.absoluteString == "smb://server")
        #expect(address("\\\\192.168.1.10")?.host == "192.168.1.10")
    }

    @Test func devicePathsAreRejected() {
        #expect(P.parse("\\\\?\\C:\\x") == .rejectedDevicePath)
        #expect(P.parse("\\\\.\\PhysicalDrive0") == .rejectedDevicePath)
        LocalizationOverride.withLanguage("en") {
            #expect(P.devicePathMessage == "Windows device paths aren’t supported on macOS.")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(P.devicePathMessage == "Windows-Gerätepfade werden unter macOS nicht unterstützt.")
        }
    }

    @Test func remoteAccessAddresses() {
        #expect(P.parse("vnc://host") == .remoteAccess(URL(string: "vnc://host")!))
        #expect(P.parse("vnc://host:5901") == .remoteAccess(URL(string: "vnc://host:5901")!))
        #expect(P.parse("ssh://alex@host") == .remoteAccess(URL(string: "ssh://alex@host")!))
        #expect(P.parse("rdp://full%20address=s:host") == .remoteAccess(URL(string: "rdp://full%20address=s%3Ahost")!))
        LocalizationOverride.withLanguage("en") {
            #expect(P.noHandlerMessage(for: "vnc://host") == "There’s no app on this Mac to open “vnc://host”.")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(P.noHandlerMessage(for: "vnc://host") == "Auf diesem Mac gibt es keine App zum Öffnen von „vnc://host“.")
        }
    }

    @Test func nonNetworkInput() {
        #expect(P.parse("/Users/alex") == nil)
        #expect(P.parse("report") == nil)
        #expect(P.parse("mailto:a@b.c") == nil)
        #expect(P.parse("file:///tmp") == nil)
        #expect(P.parse("file://localhost/tmp") == nil)
        #expect(P.isUNC("\\\\x"))
        #expect(!P.isUNC("\\x"))
    }

    @Test func uncFormatting() {
        #expect(address("smb://server/share/sub")?.uncPath == "\\\\server\\share\\sub")
        #expect(address("https://host:443/p")?.uncPath == "\\\\host@SSL@443\\DavWWWRoot\\p")
        #expect(address("http://host:8080/p")?.uncPath == "\\\\host@8080\\DavWWWRoot\\p")
        #expect(address("http://host/p")?.uncPath == "\\\\host\\DavWWWRoot\\p")
        #expect(address("afp://host/share")?.uncPath == nil)
        for input in ["\\\\host\\share\\p", "\\\\host@SSL@443\\DavWWWRoot\\p", "\\\\host@8080\\DavWWWRoot\\p"] {
            #expect(address(input)?.uncPath == input)
        }
    }

    @Test func mountedShares() {
        let mounts = [
            P.MountedShare(mountPoint: URL(fileURLWithPath: "/Volumes/share", isDirectory: true), remountURL: URL(string: "smb://alex@Host/Share")!),
            P.MountedShare(mountPoint: URL(fileURLWithPath: "/Volumes/dav", isDirectory: true), remountURL: URL(string: "https://dav.example.com/files")!),
        ]
        let smb = address("\\\\host\\share\\sub\\dir")!
        #expect(P.mountedURL(for: smb, mounts: mounts)?.path(percentEncoded: false) == "/Volumes/share/sub/dir")
        #expect(P.mountedURL(for: address("smb://host/other")!, mounts: mounts) == nil)
        #expect(P.mountedURL(for: address("https://dav.example.com/files/a")!, mounts: mounts)?.path(percentEncoded: false) == "/Volumes/dav/a")
        #expect(P.mountedURL(for: address("https://dav.example.com/elsewhere")!, mounts: mounts) == nil)
        let export = [P.MountedShare(mountPoint: URL(fileURLWithPath: "/Volumes/media", isDirectory: true), remountURL: URL(string: "nfs://nas/volume1/media")!)]
        #expect(P.mountedURL(for: address("nfs://nas/volume1/media/Films")!, mounts: export)?.path(percentEncoded: false) == "/Volumes/media/Films")
        #expect(P.mountedURL(for: address("nfs://nas/volume1/other")!, mounts: export) == nil)
        let forwarded = [P.MountedShare(mountPoint: URL(fileURLWithPath: "/Volumes/a", isDirectory: true), remountURL: URL(string: "smb://localhost:4450/a")!)]
        #expect(P.mountedURL(for: address("smb://localhost:4451/a")!, mounts: forwarded) == nil, "another port is another server")
        #expect(P.mountedURL(for: address("smb://localhost/a")!, mounts: forwarded) != nil)
        let file = URL(fileURLWithPath: "/Volumes/share/Projects/a b.txt")
        #expect(P.networkPath(for: file, mounts: mounts, style: .url) == "smb://Host/Share/Projects/a b.txt")
        #expect(P.networkPath(for: file, mounts: mounts, style: .unc) == "\\\\Host\\Share\\Projects\\a b.txt")
        #expect(P.networkPath(for: URL(fileURLWithPath: "/Volumes/share", isDirectory: true), mounts: mounts, style: .unc) == "\\\\Host\\Share")
        #expect(P.networkPath(for: URL(fileURLWithPath: "/Users/alex"), mounts: mounts, style: .url) == nil)
        #expect(P.networkPath(for: URL(fileURLWithPath: "/Volumes/sharedrive/x"), mounts: mounts, style: .url) == nil)
    }
}
