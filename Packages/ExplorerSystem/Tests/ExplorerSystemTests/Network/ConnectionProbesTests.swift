import dnssd
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Network
import Testing
@testable import ExplorerSystem

/// DEVICES-G3, DEVICES-G4, DEV-053, DEV-201: TCP probes for Remote Desktop and [Diagnose].
@Suite(.timeLimit(.minutes(3)))
struct ConnectionProbesTests {
    static func windowsHost(_ name: String) -> DiscoveredHost {
        DiscoveredHost(id: name, name: name, category: .computer, symbolName: "pc", hostNames: [name.lowercased() + ".local"],
                       discoveryMethods: [.wsDiscovery], isWindows: true)
    }

    @Test func eligibility() {
        let windows = Self.windowsHost("OFFICE")
        #expect(RemoteDesktopProber.isEligible(windows, explicit: false))
        let mac = DiscoveredHost(id: "m", name: "Mac", category: .computer, symbolName: "desktopcomputer", hostNames: ["mac.local"],
                                 discoveryMethods: [.bonjour])
        #expect(!RemoteDesktopProber.isEligible(mac, explicit: false), "only Windows-classified or typed hosts")
        #expect(RemoteDesktopProber.isEligible(mac, explicit: true))
        let remote = DiscoveredHost(id: "r", name: "server", category: .computer, symbolName: "pc", hostNames: ["rdp.example.com"],
                                    discoveryMethods: [.typed], isWindows: true)
        #expect(!RemoteDesktopProber.isEligible(remote, explicit: false), "non-local hosts only on an explicit action")
        #expect(RemoteDesktopProber.isEligible(remote, explicit: true))
    }

    @Test func probesUsePort3389AndMapTheResult() async {
        let prober = DeviceFakeTCPProber(answers: ["open.local": .open, "closed.local": .closed, "slow.local": .timedOut])
        let rdp = RemoteDesktopProber(prober: prober, clock: DeviceManualClock(), privacy: LocalNetworkPrivacyMonitor())
        #expect(await rdp.capability(ofHost: "open.local") == .capable)
        #expect(await rdp.capability(ofHost: "closed.local") == .notCapable)
        #expect(await rdp.capability(ofHost: "slow.local") == .notCapable)
        #expect(prober.probes.allSatisfy { $0.port == 3389 })
        #expect(RemoteDesktopProber.timeout == .milliseconds(1_500))
        #expect(await rdp.capability(of: Self.windowsHost("OPEN")) == .capable, "the host connects as open.local, already cached")
        #expect(prober.probes.count == 3)
    }

    @Test func resultsAreCachedForFiveMinutes() async {
        let clock = DeviceManualClock()
        let prober = DeviceFakeTCPProber(answers: ["pc.local": .open])
        let rdp = RemoteDesktopProber(prober: prober, clock: clock, privacy: LocalNetworkPrivacyMonitor())
        #expect(await rdp.capability(ofHost: "PC.local") == .capable)
        clock.advance(by: .seconds(299))
        #expect(await rdp.capability(ofHost: "pc.local") == .capable)
        #expect(prober.probes.count == 1)
        #expect(await rdp.cachedCapability(ofHost: "pc.local") == .capable)
        #expect(await rdp.cachedCapabilities == ["pc.local": .capable])
        clock.advance(by: .seconds(1))
        #expect(await rdp.cachedCapability(ofHost: "pc.local") == nil)
        #expect(await rdp.capability(ofHost: "pc.local") == .capable)
        #expect(prober.probes.count == 2)
    }

    @Test func atMostFourProbesRunInParallel() async {
        let prober = DeviceFakeTCPProber(delay: .milliseconds(80))
        let rdp = RemoteDesktopProber(prober: prober, clock: DeviceManualClock(), privacy: LocalNetworkPrivacyMonitor())
        await withTaskGroup(of: RDPCapability.self) { group in
            for index in 0..<12 { group.addTask { await rdp.capability(ofHost: "pc\(index).local") } }
            for await _ in group {}
        }
        #expect(prober.probes.count == 12)
        #expect(prober.peakConcurrency <= 4)
        #expect(await rdp.peakConcurrency <= RemoteDesktopProber.maximumConcurrentProbes)
        #expect(prober.peakConcurrency >= 2, "probes do run in parallel")
    }

    @Test func aLocalNetworkDenialLeavesTheCapabilityUnknown() async {
        let prober = DeviceFakeTCPProber(answers: ["pc.local": .policyDenied])
        let rdp = RemoteDesktopProber(prober: prober, clock: DeviceManualClock(), privacy: LocalNetworkPrivacyMonitor())
        #expect(await rdp.capability(ofHost: "pc.local") == .unknown, "the command stays enabled")
        #expect(await rdp.sawPolicyDenial)
        #expect(await rdp.cachedCapability(ofHost: "pc.local") == nil, "a denial is not cached")
    }

    /// DEV-201: blocked probes and successful local connections reach the privacy state that
    /// the DEV-042 banner follows; loopback and public hosts say nothing about it.
    @Test func probesReportLocalNetworkAccess() async {
        let privacy = LocalNetworkPrivacyMonitor()
        let prober = DeviceFakeTCPProber(answers: ["pc.local": .policyDenied, "nas.local": .open, "127.0.0.1": .open,
                                                   "rdp.example.com": .open])
        let rdp = RemoteDesktopProber(prober: prober, clock: DeviceManualClock(), privacy: privacy)
        #expect(await rdp.capability(ofHost: "127.0.0.1") == .capable)
        #expect(await rdp.capability(ofHost: "rdp.example.com", explicit: true) == .capable)
        #expect(privacy.latestObservation == nil, "loopback and public hosts prove nothing about Local Network access")
        #expect(await rdp.capability(ofHost: "pc.local") == .unknown)
        #expect(privacy.latestObservation == .denied(.connectionProbe))
        #expect(privacy.access == .denied)
        #expect(await rdp.capability(ofHost: "nas.local") == .capable)
        #expect(privacy.latestObservation == .granted(.connectionProbe))
        #expect(!(await rdp.sawPolicyDenial))
    }

    @Test func nonLocalHostsNeedAnExplicitAction() async {
        let prober = DeviceFakeTCPProber(answers: ["rdp.example.com": .open])
        let rdp = RemoteDesktopProber(prober: prober, clock: DeviceManualClock(), privacy: LocalNetworkPrivacyMonitor())
        #expect(await rdp.capability(ofHost: "rdp.example.com", explicit: false) == .unknown)
        #expect(prober.probes.isEmpty)
        #expect(await rdp.capability(ofHost: "rdp.example.com", explicit: true) == .capable)
    }

    @Test func ineligibleHostsKeepTheirCapability() async {
        let prober = DeviceFakeTCPProber()
        let rdp = RemoteDesktopProber(prober: prober, clock: DeviceManualClock(), privacy: LocalNetworkPrivacyMonitor())
        let mac = DiscoveredHost(id: "m", name: "Mac", category: .computer, symbolName: "desktopcomputer", discoveryMethods: [.bonjour],
                                 capabilities: RemoteCapabilities(rdp: .notCapable))
        #expect(await rdp.capability(of: mac) == .notCapable)
        #expect(prober.probes.isEmpty)
    }

    @Test func diagnoseMessages() async {
        let prober = DeviceFakeTCPProber(answers: ["nas.local": .open])
        let check = ServerReachabilityCheck(prober: prober, privacy: LocalNetworkPrivacyMonitor())
        #expect(await check.check(host: "nas.local") == .open)
        #expect(prober.probes.first?.port == 445)
        #expect(ServerReachabilityCheck.timeout == .seconds(3))
        #expect(LocalizationOverride.withLanguage("en") { ServerReachabilityCheck.message(for: .open, host: "nas") }
            == "“nas” is reachable. The problem may be the share name or your permissions.")
        #expect(LocalizationOverride.withLanguage("de") { ServerReachabilityCheck.message(for: .timedOut, host: "nas") }
            == "„nas“ antwortet nicht. Überprüfe, ob der Computer eingeschaltet und mit dem Netzwerk verbunden ist.")
        #expect(LocalizationOverride.withLanguage("en") { ServerReachabilityCheck.message(for: .closed, host: "nas") }
            == "“nas” is reachable but refuses file sharing connections.")
        #expect(LocalizationOverride.withLanguage("de") { ServerReachabilityCheck.message(for: .policyDenied, host: "nas") }
            == "Der Zugriff auf das lokale Netzwerk ist für MacExplorer deaktiviert.")
    }

    @Test func policyDenialOfConnections() {
        #expect(NWConnectionProber.isPolicyDenied(.dns(DNSServiceErrorType(dnsServicePolicyDenied)), isLocal: false))
        #expect(NWConnectionProber.isPolicyDenied(.posix(.EHOSTUNREACH), isLocal: true), "EHOSTUNREACH for a local address")
        #expect(!NWConnectionProber.isPolicyDenied(.posix(.EHOSTUNREACH), isLocal: false), "never for public hosts")
        #expect(!NWConnectionProber.isPolicyDenied(.posix(.ECONNREFUSED), isLocal: true))
    }

    /// A real TCP connection to a listener on the loopback interface.
    @Test func realProbeAgainstALoopbackListener() async throws {
        let listener = try NWListener(using: .tcp, on: .any)
        let queue = DispatchQueue(label: "test.listener")
        let ready = DeviceValueRecorder<UInt16>()
        listener.newConnectionHandler = { @Sendable connection in
            connection.start(queue: queue)
            connection.cancel()
        }
        listener.stateUpdateHandler = { @Sendable state in
            if case .ready = state, let port = listener.port?.rawValue { ready.append(port) }
        }
        listener.start(queue: queue)
        defer { listener.cancel() }
        try await eventually(timeout: .seconds(5)) { !ready.values.isEmpty }
        let port = try #require(ready.values.first)
        let prober = NWConnectionProber()
        #expect(await prober.probe(host: "127.0.0.1", port: port, timeout: .seconds(3)) == .open)
        listener.cancel()
        try await Task.sleep(for: .milliseconds(100))
        let result = await prober.probe(host: "127.0.0.1", port: port, timeout: .seconds(3))
        #expect(result == .closed || result == .timedOut, "\(result)")
    }
}

