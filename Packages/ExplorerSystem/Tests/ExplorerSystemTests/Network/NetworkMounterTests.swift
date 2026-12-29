import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerSystem

/// DEV-043 … DEV-048, DEV-051, DEV-053, DEV-201, DEVICES-G1: NetFS mounts with a fake that records
/// the options.
@Suite(.timeLimit(.minutes(3)))
struct NetworkMounterTests {
    struct Harness {
        let directory: TemporaryDirectory
        let netFS = DeviceFakeNetFS()
        let unmounter = DeviceFakeUnmounter()
        /// The test's own Local Network privacy state (never the process-wide one).
        let privacy = LocalNetworkPrivacyMonitor()
        let mounter: NetworkMounter

        /// - Parameter access: the known Local Network access; `nil` reads it from `privacy`.
        init(installed: [NetworkFileSystem] = [.smb, .nfs, .webdav, .ftp], mounted: [NetworkPathParser.MountedShare] = [],
             access: LocalNetworkAccess? = .unknown) throws {
            directory = try TemporaryDirectory()
            let support = try DeviceFakeProtocolSupport.make(in: directory.url, installed: installed)
            let provider: NetworkMounter.AccessProvider? = access.map { access in { @Sendable in access } }
            mounter = NetworkMounter(netFS: netFS, support: support, unmounter: unmounter, mountedShares: { mounted },
                                     localNetworkAccess: provider, privacy: privacy)
        }

        /// A network browser that follows the harness's privacy state, the source of the
        /// DEV-042 banner (`NetworkModel.access` mirrors its access events).
        func makeBrowser() -> (browser: NetworkBrowser, bonjour: DeviceFakeBonjour) {
            let bonjour = DeviceFakeBonjour()
            let clock = DeviceManualClock()
            let browser = NetworkBrowser(bonjour: bonjour, deviceDiscovery: nil,
                                         rdpProber: RemoteDesktopProber(prober: DeviceFakeTCPProber(), clock: clock, privacy: privacy),
                                         clock: clock, configuration: .init(browsesAFP: false, debounce: .milliseconds(10)), privacy: privacy)
            return (browser, bonjour)
        }
    }

    static func address(_ text: String) throws -> NetworkPathParser.Address {
        guard case .address(let address)? = NetworkPathParser.parse(text) else { throw DeviceTestError.scripted("not an address: \(text)") }
        return address
    }

    // MARK: Options (DEV-045, DEV-046)

    @Test func theDefaultMountAllowsTheSystemDialogAndSoftMounts() async throws {
        let harness = try Harness()
        harness.netFS.setFallback(.success([URL(fileURLWithPath: "/Volumes/share", isDirectory: true)]))
        let result = try await harness.mounter.mount(Self.address("smb://server/share/sub/dir"))
        let call = try #require(harness.netFS.calls.first)
        #expect(call.url.absoluteString == "smb://server/share")
        #expect(call.options.openOptions[NetFSKeys.uiOptionKey] as? String == "AllowUI")
        #expect(call.options.mountOptions[NetFSKeys.softMount] as? Bool == true)
        #expect(call.options.openOptions[NetFSKeys.forceNewSession] == nil)
        #expect(call.mountPath == nil)
        #expect(result.mountPoint.path == "/Volumes/share")
        #expect(result.navigationURL.path == "/Volumes/share/sub/dir", "navigation continues at the sub-path")
        #expect(!result.wasAlreadyMounted)
    }

    @Test func reconnectMountsWithoutUI() {
        let options = NetFSMountOptions(mode: .noUI)
        #expect(options.openOptions[NetFSKeys.uiOptionKey] as? String == "NoUI")
        #expect(options.mountOptions[NetFSKeys.softMount] as? Bool == true)
    }

    @Test func connectAsForcesTheDialogAndANewSession() async throws {
        let harness = try Harness()
        _ = try await harness.mounter.connectAs(host: "mini.local")
        let call = try #require(harness.netFS.calls.first)
        #expect(call.url.absoluteString == "smb://mini.local")
        #expect(call.options.openOptions[NetFSKeys.uiOptionKey] as? String == "ForceUI")
        #expect(call.options.openOptions[NetFSKeys.forceNewSession] as? Bool == true)
        #expect(call.options.mountOptions[NetFSKeys.forceNewSession] as? Bool == true)
        let different = NetFSMountOptions(mode: .forceUI)
        #expect(different.forcesNewSession)
    }

    @Test func guestMounts() {
        let options = NetFSMountOptions(mode: .guest)
        #expect(options.openOptions[NetFSKeys.useGuest] as? Bool == true)
        #expect(options.openOptions[NetFSKeys.uiOptionKey] as? String == "NoUI")
        let loopback = NetFSMountOptions(mode: .allowUI, softMount: false, allowsLoopback: true, mountsAtMountDirectory: true)
        #expect(loopback.openOptions[NetFSKeys.allowLoopback] as? Bool == true)
        #expect(loopback.mountOptions[NetFSKeys.softMount] == nil)
        #expect(loopback.mountOptions[NetFSKeys.mountAtMountDirectory] as? Bool == true)
    }

    /// DEV-046: the system asks for the password; only a login saved for a server brings one (SRV-011).
    @Test func noModeBringsAPassword() {
        #expect(NetworkAuthenticationMode.allCases.allSatisfy { NetFSMountOptions(mode: $0).credentials == nil })
        #expect(NetFSKeys.uiOptionKey == "UIOption")
        #expect([NetFSKeys.noUI, NetFSKeys.allowUI, NetFSKeys.forceUI] == ["NoUI", "AllowUI", "ForceUI"])
        #expect(NetFSKeys.forceNewSession == "ForceNewSession")
        #expect(NetFSKeys.useGuest == "Guest")
        #expect(NetFSKeys.softMount == "SoftMount")
    }

    // MARK: Reuse (DEV-043, DEV-053)

    @Test func anAlreadyMountedShareIsReused() async throws {
        let mounted = [NetworkPathParser.MountedShare(mountPoint: URL(fileURLWithPath: "/Volumes/share", isDirectory: true),
                                                      remountURL: URL(string: "smb://alex@server/share")!)]
        let harness = try Harness(mounted: mounted)
        let result = try await harness.mounter.mount(Self.address("\\\\SERVER\\Share\\sub"))
        #expect(result.wasAlreadyMounted)
        #expect(result.navigationURL.path == "/Volumes/share/sub")
        #expect(result.mountPoint.path == "/Volumes/share")
        #expect(harness.netFS.calls.isEmpty)
        _ = try await harness.mounter.mount(Self.address("smb://server/share"), mode: .forceUI)
        #expect(harness.netFS.calls.count == 1, "Connect As… always opens a new session")
    }

    /// A WebDAV collection and an NFS export mount as the folder they name; the root of such a
    /// server is often not shared at all (`https://cloud/remote.php/dav/files/me`).
    @Test func webDAVAndNFSMountTheNamedFolder() async throws {
        let harness = try Harness()
        harness.netFS.setFallback(.success([URL(fileURLWithPath: "/Volumes/me", isDirectory: true)]))
        let dav = try await harness.mounter.mount(Self.address("https://cloud.example.com:8443/remote.php/dav/files/me"))
        #expect(harness.netFS.calls.last?.url.absoluteString == "https://cloud.example.com:8443/remote.php/dav/files/me")
        #expect(dav.navigationURL.path == "/Volumes/me")
        let nfs = try await harness.mounter.mount(Self.address("nfs://nas/volume1/media"))
        #expect(harness.netFS.calls.last?.url.absoluteString == "nfs://nas/volume1/media")
        #expect(nfs.navigationURL.path == "/Volumes/me")
        let ftp = try await harness.mounter.mount(Self.address("ftp://ftp.example.com/pub"))
        #expect(harness.netFS.calls.last?.url.absoluteString == "ftp://ftp.example.com/")
        #expect(ftp.navigationURL.path == "/Volumes/me/pub")
    }

    @Test func aFolderBelowAMountedCollectionReusesTheMount() async throws {
        let mounted = [NetworkPathParser.MountedShare(mountPoint: URL(fileURLWithPath: "/Volumes/files", isDirectory: true),
                                                      remountURL: URL(string: "https://cloud.example.com/dav/files")!)]
        let harness = try Harness(mounted: mounted)
        let result = try await harness.mounter.mount(Self.address("https://cloud.example.com/dav/files/Plans/2026"))
        #expect(result.wasAlreadyMounted)
        #expect(result.mountPoint.path == "/Volumes/files")
        #expect(result.navigationURL.path == "/Volumes/files/Plans/2026")
        #expect(harness.netFS.calls.isEmpty)
    }

    @Test func eexistReusesTheExistingMountSilently() async throws {
        let mounted = [NetworkPathParser.MountedShare(mountPoint: URL(fileURLWithPath: "/Volumes/share-1", isDirectory: true),
                                                      remountURL: URL(string: "smb://server/share")!)]
        let harness = try Harness()
        harness.netFS.setFallback(.failure(NetFSMountFailure(status: EEXIST)))
        let reused = NetworkMounter(netFS: harness.netFS, support: try DeviceFakeProtocolSupport.make(in: harness.directory.url, installed: [.smb]),
                                    unmounter: harness.unmounter, mountedShares: { harness.netFS.calls.isEmpty ? [] : mounted },
                                    privacy: harness.privacy)
        let result = try await reused.mount(Self.address("smb://server/share"))
        #expect(result.wasAlreadyMounted)
        #expect(result.mountPoint.path == "/Volumes/share-1")
    }

    // MARK: Saved passwords (SRV-011)

    @Test func aSavedPasswordSignsInWithoutADialog() async throws {
        let harness = try Harness()
        let password = try #require(ServerPassword("geheim"))
        let result = try await harness.mounter.mount("smb://WORK;alex@server/share/sub", password: password)
        let options = try #require(harness.netFS.calls.first?.options)
        #expect(harness.netFS.calls.count == 1 && options.uiOption == NetFSKeys.noUI && !options.usesGuest)
        #expect(options.credentials == NetFSCredentials(user: "WORK;alex", password: password))
        #expect(!result.refusedPassword && result.navigationURL.path == "/Volumes/share/sub")
        #expect(!"\(options)".contains("geheim"))
        // Another login on purpose, and an address without a user, never use it.
        _ = try await harness.mounter.mount("smb://alex@server/share", mode: .forceUI, password: password)
        _ = try await harness.mounter.mount("smb://server/share", password: password)
        #expect(harness.netFS.calls.dropFirst().allSatisfy { $0.options.credentials == nil })
    }

    @Test func aRefusedPasswordLeadsToTheDialog() async throws {
        let harness = try Harness()
        harness.netFS.refuseCredentials(status: EAUTH)
        let result = try await harness.mounter.mount("smb://alex@server/share", password: ServerPassword("alt"))
        #expect(result.refusedPassword)
        #expect(harness.netFS.calls.map(\.options.uiOption) == [NetFSKeys.noUI, NetFSKeys.allowUI])
        #expect(harness.netFS.calls.last?.options.credentials == nil)
    }

    @Test func aServerThatDoesNotAnswerIsNotAskedTwice() async throws {
        let harness = try Harness()
        harness.netFS.refuseCredentials(status: ETIMEDOUT)
        await #expect(throws: ExplorerError.self) { try await harness.mounter.mount("smb://alex@server/share", password: ServerPassword("p")) }
        #expect(harness.netFS.calls.count == 1)
        #expect(!NetworkMounter.asksAfterFailure(ExplorerError(.network(.userCancelled))), "Cancel is an answer")
    }

    /// `smb://alex@server`: the system lists the shares and asks which one.
    @Test func aUserWithoutAShareChoosesOne() async throws {
        let harness = try Harness()
        let password = try #require(ServerPassword("geheim"))
        let result = try await harness.mounter.mount("smb://alex@server", password: password)
        let call = try #require(harness.netFS.calls.first)
        #expect(call.url.absoluteString == "smb://alex@server" && call.options.uiOption == NetFSKeys.allowUI)
        #expect(call.options.credentials?.password == password && result.navigationURL.path == "/Volumes/share")
        await #expect(throws: ExplorerError.self) { try await harness.mounter.mount("smb://server") }
        harness.netFS.setFallback(.success([]))
        await #expect(throws: ExplorerError.network(.userCancelled, server: "server")) { try await harness.mounter.mount("smb://alex@server") }
    }

    @Test func savedPasswordsAreKeptPerLogin() async throws {
        let store = DeviceMemoryPasswordStore()
        let passwords = ServerPasswords(store: store)
        let files = try #require(ServerPasswordKey(host: "nas", way: ServerWay(kind: .smb, userName: "alex", path: "media")))
        let shell = try #require(ServerPasswordKey(host: "nas", way: ServerWay(kind: .ssh, userName: "alex")))
        try await passwords.apply([files: .save(try #require(ServerPassword("geheim")))])
        #expect(store.label(service: DevicePasswordKeys.serverService, account: "smb://alex@nas:445") == "MacExplorer: alex@nas")
        #expect(await passwords.saved(among: [files, shell]) == [files])
        #expect(await passwords.password(forAddress: try #require(URL(string: "smb://alex@NAS/photos")))?.value == "geheim")
        #expect(await passwords.password(forAddress: try #require(URL(string: "smb://eva@nas/photos"))) == nil)
        try await passwords.apply([files: .remove, shell: .remove])
        #expect(store.count == 0)
        #expect(MacExplorerKeychain.services.contains(DevicePasswordKeys.serverService), "uninstalling removes them")
    }

    // MARK: Protocol support (DEV-051)

    @Test func afpNeedsTheAFPClientAndSFTPIsNeverSupported() async throws {
        let harness = try Harness(installed: [.smb])
        do {
            _ = try await harness.mounter.mount(Self.address("afp://mini.local/Share"))
            Issue.record("AFP is gone on this fake system")
        } catch let error as ExplorerError {
            #expect(error.kind == .network(.unsupportedServer))
        }
        do {
            _ = try await harness.mounter.mount("sftp://server/home")
            Issue.record("SFTP is not supported")
        } catch let error as ExplorerError {
            #expect(error.kind == .network(.unsupportedServer))
        }
        #expect(harness.netFS.calls.isEmpty)
        #expect(LocalizationOverride.withLanguage("en") { NetworkProtocolSupport.unsupportedMessage } == "This kind of server isn’t supported on this Mac.")
        #expect(LocalizationOverride.withLanguage("de") { NetworkProtocolSupport.unsupportedMessage }
            == "Diese Art von Server wird auf diesem Mac nicht unterstützt.")
        let withAFP = try Harness(installed: [.smb, .afp])
        _ = try await withAFP.mounter.mount(Self.address("afp://mini.local/Share"))
        #expect(withAFP.netFS.calls.count == 1)
    }

    @Test func supportDetectionNeedsBundleAndTool() throws {
        let directory = try TemporaryDirectory()
        let support = try DeviceFakeProtocolSupport.make(in: directory.url, installed: [.smb, .webdav])
        #expect(support.isSupported(.smb))
        #expect(support.isSupported(scheme: "https"))
        #expect(support.isSupported(scheme: "cifs"))
        #expect(!support.isSupported(.nfs))
        #expect(!support.isSupported(scheme: "sftp"))
        try FileManager.default.removeItem(at: support.toolsDirectory.appendingPathComponent("mount_smbfs"))
        #expect(!support.isSupported(.smb), "the file system bundle alone is not enough")
        #expect(NetworkFileSystem.ftp.isReadOnly, "FTP mounts are read-only (DEV-012 rules apply)")
        #expect(!NetworkFileSystem.smb.isReadOnly)
        #expect(NetworkFileSystem(scheme: "http") == .webdav)
        #expect(NetworkFileSystem(scheme: "vnc") == nil)
        let real = NetworkProtocolSupport.system()
        #expect(real.isSupported(.smb), "SMB is always present on macOS")
    }

    // MARK: Typed addresses

    @Test func typedAddresses() async throws {
        let harness = try Harness()
        _ = try await harness.mounter.mount("\\\\server\\share")
        #expect(harness.netFS.calls.last?.url.absoluteString == "smb://server/share")
        do {
            _ = try await harness.mounter.mount("\\\\server")
            Issue.record("a host needs a share")
        } catch let error as ExplorerError {
            #expect(error.kind == .network(.invalidAddress))
        }
        do {
            _ = try await harness.mounter.mount("vnc://mini.local")
            Issue.record("remote-access addresses are opened, not mounted")
        } catch let error as ExplorerError {
            #expect(error.kind == .unsupported)
        }
        do {
            _ = try await harness.mounter.mount("\\\\?\\C:\\Windows")
            Issue.record("device paths are rejected")
        } catch let error as ExplorerError {
            #expect(error.kind == .invalidName)
            #expect(LocalizationOverride.withLanguage("en") { error.underlyingDescription } != nil)
        }
        do {
            _ = try await harness.mounter.mount("not an address")
        } catch let error as ExplorerError {
            #expect(error.kind == .network(.invalidAddress))
        }
    }

    // MARK: Errors (DEV-053)

    struct ErrorCase: Sendable, CustomStringConvertible {
        var status: Int32
        var kind: ExplorerError.Kind
        var description: String { "\(status)" }
    }

    static let errorCases: [ErrorCase] = [
        ErrorCase(status: ENOENT, kind: .network(.unreachable)),
        ErrorCase(status: EHOSTUNREACH, kind: .network(.unreachable)),
        ErrorCase(status: ETIMEDOUT, kind: .network(.unreachable)),
        ErrorCase(status: ECONNREFUSED, kind: .network(.unreachable)),
        ErrorCase(status: EAUTH, kind: .network(.authenticationFailed)),
        ErrorCase(status: EACCES, kind: .network(.authenticationFailed)),
        ErrorCase(status: EINVAL, kind: .network(.invalidAddress)),
        ErrorCase(status: ENOTSUP, kind: .network(.unsupportedServer)),
        ErrorCase(status: -128, kind: .network(.userCancelled)),
        ErrorCase(status: ECANCELED, kind: .network(.userCancelled)),
        ErrorCase(status: -5045, kind: .network(.authenticationFailed)),
        ErrorCase(status: -5998, kind: .notFound),
        ErrorCase(status: -5997, kind: .network(.unsupportedServer)),
        ErrorCase(status: -6000, kind: .network(.unreachable)),
    ]

    @Test(arguments: errorCases)
    func netFSStatusesMapToTheSpecifiedErrors(_ item: ErrorCase) {
        let error = NetworkMounter.error(forStatus: item.status, host: "server")
        #expect(error.kind == item.kind)
    }

    @Test func messagesAndAlerts() {
        let unreachable = NetworkMounter.error(forStatus: EHOSTUNREACH, host: "server")
        #expect(unreachable.shouldPresentAlert)
        #expect(!NetworkMounter.error(forStatus: -128, host: "server").shouldPresentAlert, "a cancelled dialog shows no alert")
        let guest = NetworkMounter.error(forStatus: EAUTH, host: "server", mode: .guest)
        #expect(guest.kind == .network(.guestAccessDenied))
        #expect(NetworkMounter.error(forStatus: EACCES, host: "server", mode: .guest).kind == .network(.guestAccessDenied))
        #expect(!unreachable.technicalDetails.isEmpty, "the disclosure section shows the technical code")
    }

    @Test func mountFailuresAreThrownMapped() async throws {
        let harness = try Harness()
        harness.netFS.set(.failure(NetFSMountFailure(status: EAUTH)), forHost: "server")
        do {
            _ = try await harness.mounter.mount(Self.address("smb://server/share"))
            Issue.record("the mount fails")
        } catch let error as ExplorerError {
            #expect(error.kind == .network(.authenticationFailed))
        }
        harness.netFS.set(.success([]), forHost: "empty")
        await #expect(throws: ExplorerError.self) { _ = try await harness.mounter.mount(Self.address("smb://empty/share")) }
    }

    // MARK: Local Network privacy (DEV-201)

    @Test func policyDenialToALocalHostShowsTheBanner() async throws {
        let harness = try Harness(access: .unknown)
        harness.netFS.setFallback(.failure(NetFSMountFailure(status: EHOSTUNREACH)))
        let denied = await #expect(throws: ExplorerError.self) { try await harness.mounter.mount(Self.address("smb://nas.local/share")) }
        #expect(denied?.kind == .privacyDenied)
        #expect(LocalizationOverride.withLanguage("en") { denied?.underlyingDescription } != nil)
        #expect(harness.privacy.latestObservation == .denied(.mount), "the denial reaches the banner's state")

        let publicHost = try Harness(access: .unknown)
        publicHost.netFS.setFallback(.failure(NetFSMountFailure(status: EHOSTUNREACH)))
        let unreachable = await #expect(throws: ExplorerError.self) { try await publicHost.mounter.mount(Self.address("smb://files.example.com/share")) }
        #expect(unreachable?.kind == .network(.unreachable), "a public host is not a Local Network denial")
        #expect(publicHost.privacy.latestObservation == nil)

        let granted = try Harness(access: .granted)
        granted.netFS.setFallback(.failure(NetFSMountFailure(status: EHOSTUNREACH)))
        let plain = await #expect(throws: ExplorerError.self) { try await granted.mounter.mount(Self.address("smb://nas.local/share")) }
        #expect(plain?.kind == .network(.unreachable), "with access granted it is a plain network error")
        #expect(granted.privacy.latestObservation == nil)
        #expect(NetworkMounter.indicatesLocalNetworkDenial(status: dnsServicePolicyDenied, host: "files.example.com", knownAccess: .granted))
        #expect(NetworkMounter.indicatesLocalNetworkDenial(status: EHOSTUNREACH, host: "192.168.1.5", knownAccess: .denied))
        #expect(!NetworkMounter.indicatesLocalNetworkDenial(status: ETIMEDOUT, host: "nas.local", knownAccess: .denied))
    }

    /// DEV-201 → DEV-042: a mount that Local Network privacy blocked turns the network
    /// browser's access to denied (the Network page shows the banner), also when the browser
    /// is not browsing; the same error for a public host changes nothing.
    @Test func aDeniedMountToALocalHostShowsTheLocalNetworkBanner() async throws {
        let harness = try Harness(access: nil)
        let (browser, _) = harness.makeBrowser()
        let events = DeviceStreamCollector(browser.events())
        try await eventually { harness.privacy.followerCount == 1 }
        #expect(await browser.access == .unknown)
        harness.netFS.set(.failure(NetFSMountFailure(status: EHOSTUNREACH)), forHost: "files.example.com")
        harness.netFS.set(.failure(NetFSMountFailure(status: EHOSTUNREACH)), forHost: "nas.local")

        let publicError = await #expect(throws: ExplorerError.self) { try await harness.mounter.mount(Self.address("smb://files.example.com/share")) }
        #expect(publicError?.kind == .network(.unreachable))
        #expect(harness.privacy.access == .unknown, "a public host leaves the access unknown")

        let localError = await #expect(throws: ExplorerError.self) { try await harness.mounter.mount(Self.address("smb://nas.local/share")) }
        #expect(localError?.kind == .privacyDenied)
        try await eventually { await browser.access == .denied }
        try await eventually { events.elements.contains(.accessChanged(.denied)) }
        #expect(events.elements.filter { $0 == .accessChanged(.denied) }.count == 1, "only the local host's denial changed the access")
        #expect(!(await browser.isBrowsing), "the banner does not need a running browser")
        // The error was built outside a forced language: it carries the banner text of the process language.
        #expect(localError?.underlyingDescription == LocalNetworkAccess.bannerText)
        LocalizationOverride.withLanguage("en") {
            #expect(LocalNetworkAccess.bannerText.hasPrefix("Local network access is turned off."))
        }
        LocalizationOverride.withLanguage("de") {
            #expect(LocalNetworkAccess.bannerText.hasPrefix("Der Zugriff auf das lokale Netzwerk ist deaktiviert."))
        }
        #expect(LocalNetworkAccess.privacySettingsURL.absoluteString.hasSuffix("?Privacy_LocalNetwork"))
    }

    /// The DNS-SD policy code means a denial for every host, also with access known to be granted.
    @Test func thePolicyCodeIsADenialForEveryHost() async throws {
        let harness = try Harness(access: nil)
        harness.privacy.report(.granted(.discovery))
        harness.netFS.setFallback(.failure(NetFSMountFailure(status: dnsServicePolicyDenied)))
        let error = await #expect(throws: ExplorerError.self) { try await harness.mounter.mount(Self.address("smb://files.example.com/share")) }
        #expect(error?.kind == .privacyDenied)
        #expect(harness.privacy.latestObservation == .denied(.mount))
        let unreachable = try Harness(access: nil)
        unreachable.privacy.report(.granted(.discovery))
        unreachable.netFS.setFallback(.failure(NetFSMountFailure(status: EHOSTUNREACH)))
        let plain = await #expect(throws: ExplorerError.self) { try await unreachable.mounter.mount(Self.address("smb://nas.local/share")) }
        #expect(plain?.kind == .network(.unreachable), "access known as granted from browsing: EHOSTUNREACH is a network error")
    }

    /// DEV-201: a Remote Desktop probe that Local Network privacy blocked (the fake connection
    /// reports the policy state) shows the same banner; a later successful local connection
    /// removes it.
    @Test func aBlockedRemoteDesktopProbeShowsTheSameBanner() async throws {
        let harness = try Harness(access: nil)
        let (browser, _) = harness.makeBrowser()
        let events = DeviceStreamCollector(browser.events())
        try await eventually { harness.privacy.followerCount == 1 }
        // The fake connection's answer stands for this NWConnection state.
        #expect(NWConnectionProber.isPolicyDenied(.dns(dnsServicePolicyDenied), isLocal: true))
        let prober = DeviceFakeTCPProber(answers: ["pc.local": .policyDenied, "nas.local": .open])
        let rdp = RemoteDesktopProber(prober: prober, clock: DeviceManualClock(), privacy: harness.privacy)
        #expect(await rdp.capability(ofHost: "pc.local") == .unknown, "the command stays enabled")
        #expect(harness.privacy.latestObservation == .denied(.connectionProbe))
        try await eventually { await browser.access == .denied }
        try await eventually { events.elements.contains(.accessChanged(.denied)) }

        #expect(await rdp.capability(ofHost: "nas.local") == .capable)
        #expect(!(await rdp.sawPolicyDenial), "a successful local connection clears the denial")
        try await eventually { await browser.access == .granted }
        try await eventually { events.elements.contains(.accessChanged(.granted)) }
    }

    /// DEV-053 + DEV-201: [Diagnose] blocked by Local Network privacy also shows the banner.
    @Test func aBlockedDiagnoseCheckShowsTheBanner() async throws {
        let harness = try Harness(access: nil)
        let (browser, _) = harness.makeBrowser()
        try await eventually { harness.privacy.followerCount == 1 }
        let check = ServerReachabilityCheck(prober: DeviceFakeTCPProber(answers: ["nas.local": .policyDenied, "web.example.com": .open]),
                                            privacy: harness.privacy)
        #expect(await check.check(host: "web.example.com") == .open)
        #expect(harness.privacy.latestObservation == nil)
        #expect(await check.check(host: "nas.local") == .policyDenied)
        #expect(harness.privacy.latestObservation == .denied(.connectionProbe))
        try await eventually { await browser.access == .denied }
    }

    /// DEV-042/DEV-201: after access was allowed in System Settings, the next successful mount of
    /// a local host removes the banner, and a later `EHOSTUNREACH` is a plain network error
    /// again; mounts of public or loopback hosts say nothing about Local Network access.
    @Test func aSuccessfulLocalMountRemovesTheBanner() async throws {
        let harness = try Harness(access: nil)
        let (browser, _) = harness.makeBrowser()
        let events = DeviceStreamCollector(browser.events())
        try await eventually { harness.privacy.followerCount == 1 }
        harness.netFS.set(.failure(NetFSMountFailure(status: EHOSTUNREACH)), forHost: "nas.local")
        let denied = await #expect(throws: ExplorerError.self) { try await harness.mounter.mount(Self.address("smb://nas.local/share")) }
        #expect(denied?.kind == .privacyDenied)
        try await eventually { await browser.access == .denied }

        harness.netFS.set(.success([URL(fileURLWithPath: "/Volumes/public", isDirectory: true)]), forHost: "files.example.com")
        harness.netFS.set(.success([URL(fileURLWithPath: "/Volumes/loop", isDirectory: true)]), forHost: "127.0.0.1")
        _ = try await harness.mounter.mount(Self.address("smb://files.example.com/public"))
        _ = try await harness.mounter.mount(Self.address("smb://127.0.0.1/loop"), allowsLoopback: true)
        #expect(harness.privacy.latestObservation == .denied(.mount), "public and loopback mounts leave the state")

        harness.netFS.set(.success([URL(fileURLWithPath: "/Volumes/share", isDirectory: true)]), forHost: "nas.local")
        let result = try await harness.mounter.mount(Self.address("smb://nas.local/share"))
        #expect(!result.wasAlreadyMounted)
        #expect(harness.privacy.latestObservation == .granted(.mount))
        try await eventually { await browser.access == .granted }
        try await eventually { events.elements.contains(.accessChanged(.granted)) }

        harness.netFS.set(.failure(NetFSMountFailure(status: EHOSTUNREACH)), forHost: "192.168.1.20")
        let plain = await #expect(throws: ExplorerError.self) { try await harness.mounter.mount(Self.address("smb://192.168.1.20/share")) }
        #expect(plain?.kind == .network(.unreachable), "with access granted an unreachable local host is a network error")

        // Connect As… to a local host counts the same; nothing is reported twice.
        let reports = DeviceStreamCollector(harness.privacy.observations())
        _ = try await harness.mounter.connectAs(host: "mini.local")
        #expect(harness.privacy.latestObservation == .granted(.mount))
        try await Task.sleep(for: .milliseconds(50))
        #expect(reports.elements.isEmpty, "access is already granted: no new report")
    }

    @Test func connectAsToALocalHostReportsAccess() async throws {
        let harness = try Harness(access: nil)
        _ = try await harness.mounter.connectAs(host: "mini.local")
        #expect(harness.privacy.latestObservation == .granted(.mount))
        let other = try Harness(access: nil)
        _ = try await other.mounter.connectAs(host: "files.example.com")
        #expect(other.privacy.latestObservation == nil)
    }

    // MARK: Disconnect (DEV-048, DEVICES-G1)

    @Test func disconnectUnmountsNetworkVolumesAndCollectsFailures() async throws {
        let harness = try Harness()
        let photos = DeviceFixtures.record(.network, name: "Photos", type: "smbfs", uuid: "P", local: false)
        let music = DeviceFixtures.record(.network, name: "Music", type: "smbfs", uuid: "M", local: false)
        let usb = DeviceFixtures.record(.usbDrive, name: "USB")
        let failures = await harness.mounter.disconnect([photos, usb, music], force: true)
        #expect(failures.isEmpty)
        #expect(harness.unmounter.unmounts.map(\.path) == ["/Volumes/Photos", "/Volumes/Music"], "local volumes are not touched")
        #expect(harness.unmounter.unmounts.allSatisfy { $0.force })
        harness.unmounter.fail(with: ExplorerError(.fileInUse, posixCode: EBUSY))
        let busy = await harness.mounter.disconnect([photos])
        #expect(busy[VolumeID(rawValue: "P")]?.kind == .fileInUse)
    }

    @Test func texts() {
        #expect(LocalizationOverride.withLanguage("en") { NetworkMounter.connectingText(server: "nas") } == "Connecting to “nas”…")
        #expect(LocalizationOverride.withLanguage("de") { NetworkMounter.connectingText(server: "nas") } == "Verbindung zu „nas“ wird hergestellt\u{00A0}…")
        #expect(LocalizationOverride.withLanguage("en") { NetworkMounter.openFilesWarning(share: "share") }
            == "There are open files on “share”. Disconnecting can lose unsaved changes. Disconnect anyway?")
        #expect(LocalizationOverride.withLanguage("de") { NetworkMounter.openFilesWarning(share: "share") }
            == "Auf „share“ sind Dateien geöffnet. Beim Trennen können ungesicherte Änderungen verloren gehen. Trotzdem trennen?")
        #expect(LocalizationOverride.withLanguage("de") { NetworkMounter.disconnectButtonTitle } == "Trennen")
        #expect(LocalizationOverride.withLanguage("en") { NetworkMounter.guestDisconnectQuestion } == "Disconnect the shares mounted as “Guest”?")
        #expect(LocalizationOverride.withLanguage("de") { NetworkMounter.guestDisconnectQuestion } == "Die als „Gast“ aktivierten Freigaben trennen?")
        #expect(LocalizationOverride.withLanguage("en") { NetworkMounter.disconnectHelp } != LocalizationOverride.withLanguage("en") { NetworkMounter.ejectHelp })
    }

    @Test func appendingInnerPaths() {
        let base = URL(fileURLWithPath: "/Volumes/share", isDirectory: true)
        #expect(NetworkMounter.appending("a/b/", to: base).path == "/Volumes/share/a/b")
        #expect(NetworkMounter.appending("", to: base).path == "/Volumes/share")
    }
}
