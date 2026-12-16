import ExplorerCore
import Foundation
import Testing
@testable import ExplorerSystem

/// DEV-043, DEVICES-G1, PANE-153: the share list of a server and the connection status.
@Suite(.timeLimit(.minutes(3)))
struct ShareListingTests {
    static let recorded = """
    Share                                           Type    Comments
    -------------------------------
    Photos                                          Disk
    IPC$                                            Pipe    IPC Service (NAS)
    Public Share                                    Disk    Public files
    HP LaserJet                                     Printer HP LaserJet 400
    ADMIN$                                          Disk    Remote Admin
    A share name that is longer than the share column Disk Long
    C$                                              Disk    Default share

    7 shares listed
    """

    @Test func recordedOutputIsParsed() {
        let shares = SMBShareListParser.parse(Self.recorded)
        #expect(shares.map(\.name) == ["Photos", "IPC$", "Public Share", "HP LaserJet", "ADMIN$", "A share name that is longer than the share column", "C$"])
        #expect(shares.map(\.kind) == [.disk, .pipe, .disk, .printer, .disk, .disk, .disk])
        #expect(shares[0].comment == nil)
        #expect(shares[2].comment == "Public files")
        #expect(shares[3].comment == "HP LaserJet 400")
        #expect(shares[5].comment == "Long")
        #expect(shares.filter(\.isHidden).map(\.name) == ["IPC$", "ADMIN$", "C$"])
        #expect(SMBShareListParser.parse("smbutil: server connection failed").isEmpty)
    }

    @Test func hiddenSharesAreShownOnlyWhenEnabled() async throws {
        let runner = DeviceScriptedRunner()
        runner.on("smbutil", ["view"], output: Self.recorded)
        let lister = ShareLister(runner: runner)
        let shares = try await lister.shares(of: "nas.local")
        #expect(shares.map(\.name) == ["A share name that is longer than the share column", "HP LaserJet", "Photos", "Public Share"],
                "disk shares and printers, `$` shares hidden, natural order")
        let all = try await lister.shares(of: "nas.local", showsHiddenShares: true)
        #expect(all.map(\.name).contains("C$"))
        #expect(all.map(\.name).contains("ADMIN$"))
        #expect(!all.map(\.name).contains("IPC$"), "pipes are never listed")
    }

    @Test func requestReusesTheSessionAndNeverPrompts() {
        #expect(ShareLister.request(host: "nas.local", user: nil, domain: nil, allowsGuest: true).arguments == ["view", "-N", "-G", "//nas.local"])
        #expect(ShareLister.request(host: "nas", user: "alex", domain: "CORP", allowsGuest: false).arguments == ["view", "-N", "//CORP;alex@nas"])
        #expect(ShareLister.request(host: "nas", user: "", domain: "", allowsGuest: false).arguments == ["view", "-N", "//nas"])
        #expect(ShareLister.request(host: "nas", user: nil, domain: nil, allowsGuest: true).executable.path == "/usr/bin/smbutil")
    }

    @Test func failuresAreMapped() async {
        let runner = DeviceScriptedRunner()
        runner.on("smbutil", ["view"], output: "", error: "smbutil: server rejected the connection: Authentication error", status: 68)
        do {
            _ = try await ShareLister(runner: runner).shares(of: "nas")
            Issue.record("the listing fails")
        } catch let error as ExplorerError {
            #expect(error.kind == .network(.authenticationFailed))
            #expect(error.underlyingDescription == "smbutil: server rejected the connection: Authentication error")
        } catch {
            Issue.record("\(error)")
        }
        #expect(ShareLister.error(ProcessResult(exitStatus: 1, standardError: Data("guest access is not allowed".utf8)), host: "nas").kind
            == .network(.guestAccessDenied))
        #expect(ShareLister.error(ProcessResult(exitStatus: 1, standardError: Data("server connection failed: No route to host".utf8)), host: "nas").kind
            == .network(.unreachable))
    }

    @Test func shareURLsAndTypes() {
        let share = NetworkShare(name: "My Photos", kind: .disk)
        #expect(share.url(host: "nas.local")?.absoluteString == "smb://nas.local/My%20Photos")
        #expect(share.url(host: "nas.local", user: "alex")?.absoluteString == "smb://alex@nas.local/My%20Photos")
        #expect(LocalizationOverride.withLanguage("en") { NetworkShare.Kind.allCases.map(\.localizedTitle) }
            == ["Shared folder", "Printer", "Other", "Other", "Other"])
        #expect(LocalizationOverride.withLanguage("de") { NetworkShare.Kind.disk.localizedTitle } == "Freigegebener Ordner")
        #expect(LocalizationOverride.withLanguage("de") { NetworkShare.Kind.printer.localizedTitle } == "Drucker")
    }

    // MARK: Connection status (DEVICES-G1)

    static func share(_ remount: String, name: String = "Photos") -> VolumeRecord {
        DeviceFixtures.record(.network, name: name, type: "smbfs", local: false, remount: URL(string: remount))
    }

    @Test func connectionStatusFromMountedVolumes() {
        let host = DiscoveredHost(id: "h", name: "NAS", category: .computer, symbolName: "server.rack", hostNames: ["nas.local"])
        #expect(NetworkHostConnectionStatus.status(of: host, volumes: []) == .notConnected)
        #expect(NetworkHostConnectionStatus.status(of: host, volumes: [Self.share("smb://nas.local/Photos")]) == .guest)
        #expect(NetworkHostConnectionStatus.status(of: host, volumes: [Self.share("smb://guest@nas.local/Photos")]) == .guest)
        #expect(NetworkHostConnectionStatus.status(of: host, volumes: [Self.share("smb://GUEST:@nas.local/Photos")]) == .guest)
        #expect(NetworkHostConnectionStatus.status(of: host, volumes: [Self.share("smb://nas.local/Photos"), Self.share("smb://alex@NAS.local/Home")])
            == .user("alex"), "a registered session wins over a guest session")
        #expect(NetworkHostConnectionStatus.status(of: host, volumes: [Self.share("smb://alex@other.local/Photos")]) == .notConnected)
        #expect(NetworkHostConnectionStatus.status(knownNames: ["nas"], volumes: [Self.share("smb://alex@nas.local/Photos")]) == .user("alex"),
                "“nas.local” matches the name “nas”")
        #expect(NetworkHostConnectionStatus.mountedVolumes(knownNames: ["nas.local"], volumes: [
            Self.share("smb://nas.local/A", name: "A"), DeviceFixtures.record(.usbDrive, name: "USB"), Self.share("smb://x/B", name: "B"),
        ]).map(\.name) == ["A"])
        #expect(NetworkHostConnectionStatus.isGuestUser(""))
        #expect(NetworkHostConnectionStatus.isGuestUser("Guest"))
        #expect(NetworkHostConnectionStatus.isGuestUser("gast"))
        #expect(!NetworkHostConnectionStatus.isGuestUser("alex"))
    }

    @Test func headerTexts() {
        #expect(LocalizationOverride.withLanguage("en") { NetworkHostConnectionStatus.notConnected.localizedDescription } == "Not Connected")
        #expect(LocalizationOverride.withLanguage("de") { NetworkHostConnectionStatus.notConnected.localizedDescription } == "Nicht verbunden")
        #expect(LocalizationOverride.withLanguage("en") { NetworkHostConnectionStatus.guest.localizedDescription } == "Connected as: Guest")
        #expect(LocalizationOverride.withLanguage("de") { NetworkHostConnectionStatus.guest.localizedDescription } == "Verbunden als: Gast")
        #expect(LocalizationOverride.withLanguage("en") { NetworkHostConnectionStatus.user("alex").localizedDescription } == "Connected as: alex")
        #expect(LocalizationOverride.withLanguage("de") { NetworkHostConnectionStatus.user("alex").localizedDescription } == "Verbunden als: alex")
        #expect(NetworkHostConnectionStatus.notConnected.offersConnectAs)
        #expect(NetworkHostConnectionStatus.guest.offersConnectAs)
        #expect(!NetworkHostConnectionStatus.user("alex").offersConnectAs, "registered users get [Disconnect]")
        #expect(LocalizationOverride.withLanguage("en") { NetworkHostConnectionStatus.connectAsTitle } == "Connect As…")
        #expect(LocalizationOverride.withLanguage("de") { NetworkHostConnectionStatus.connectAsTitle } == "Verbinden als\u{00A0}…")
        #expect(LocalizationOverride.withLanguage("en") { NetworkHostConnectionStatus.disconnectTitle } == "Disconnect")
        #expect(LocalizationOverride.withLanguage("en") { NetworkHostConnectionStatus.connectAsAccessibilityLabel(host: "Alex's Mac mini") }
            .contains("Alex's Mac mini"))
        #expect(LocalizationOverride.withLanguage("de") { NetworkHostConnectionStatus.disconnectAccessibilityLabel(host: "NAS") } == "Von „NAS“ trennen")
    }
}
