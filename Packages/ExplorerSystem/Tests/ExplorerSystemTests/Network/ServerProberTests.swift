import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerSystem

/// SRV-008: reachability checks over fake connections.
@Suite(.timeLimit(.minutes(3)))
struct ServerProberTests {
    private func make(_ prober: DeviceFakeTCPProber, clock: DeviceManualClock = DeviceManualClock()) -> ServerProber {
        ServerProber(prober: prober, clock: clock, privacy: LocalNetworkPrivacyMonitor())
    }

    @Test func thePortsOfTheWaysAreAsked() async {
        let prober = DeviceFakeTCPProber(answers: ["nas.local": .open, "off.local": .timedOut, "blocked.local": .policyDenied, "nowhere": .nameNotFound])
        let checker = make(prober)
        #expect(await checker.status(of: ServerWay(kind: .smb), host: "nas.local") == .answers)
        #expect(await checker.status(of: ServerWay(kind: .ssh, port: 2222), host: "other.local") == .refused)
        #expect(await checker.status(of: ServerWay(kind: .webDAV, isSecure: false), host: "off.local") == .noAnswer)
        #expect(await checker.status(of: ServerWay(kind: .screenSharing), host: "blocked.local") == .accessDenied)
        #expect(await checker.status(of: ServerWay(kind: .remoteDesktop), host: "nowhere") == .nameNotFound)
        #expect(prober.probes.map(\.port) == [445, 2222, 80, 5900, 3389])
    }

    @Test func sshConfigurationNamesAndInvalidHostsAreNotAsked() async {
        let prober = DeviceFakeTCPProber()
        let checker = make(prober)
        #expect(await checker.status(of: ServerWay(kind: .ssh, sshAlias: "web1"), host: "web1.example.com") == .notCheckable)
        #expect(await checker.status(of: ServerWay(kind: .ssh), host: "-oX") == .notCheckable)
        #expect(await checker.status(of: ServerWay(kind: ServerWayKind(rawValue: "sftp")), host: "web1") == .notCheckable)
        #expect(prober.probes.isEmpty)
    }

    @Test func answersAreReusedForAMoment() async {
        let prober = DeviceFakeTCPProber(answers: ["nas.local": .open])
        let clock = DeviceManualClock()
        let checker = make(prober, clock: clock)
        let way = ServerWay(kind: .smb)
        _ = await checker.status(of: way, host: "nas.local")
        _ = await checker.status(of: way, host: "NAS.local")
        #expect(prober.probes.count == 1)
        prober.set(.closed, for: "nas.local")
        #expect(await checker.status(of: way, host: "nas.local", ignoringCache: true) == .refused)
        #expect(prober.probes.count == 2)
        clock.advance(by: ServerProber.cacheLifetime + .seconds(1))
        _ = await checker.status(of: way, host: "nas.local")
        #expect(prober.probes.count == 3)
    }

    @Test func onlyAFewConnectionsOpenAtOnce() async {
        let prober = DeviceFakeTCPProber(delay: .milliseconds(20))
        let checker = make(prober)
        await withTaskGroup(of: Void.self) { group in
            for index in 0 ..< 24 { group.addTask { _ = await checker.status(of: ServerWay(kind: .ssh), host: "host\(index).local") } }
        }
        #expect(prober.probes.count == 24)
        #expect(prober.peakConcurrency <= ServerProber.maximumConcurrentProbes)
    }

    @Test func theSSHConfigurationIsReadFromTheGivenHomeOnly() async throws {
        let home = try TemporaryDirectory()
        let reader = SSHConfigReader(homeDirectory: home.url)
        #expect(try await reader.hosts().isEmpty, "no file, no hosts")
        let folder = home.url.appending(components: ".ssh", "conf.d", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("Include conf.d/*.conf\nHost web1\n  User alex\n".utf8).write(to: reader.configURL)
        try Data("Host db\n  Port 2222\n".utf8).write(to: folder.appending(component: "db.conf"))
        try Data("Host ignored\n".utf8).write(to: folder.appending(component: "note.txt"))
        let before = try FileManager.default.attributesOfItem(atPath: reader.configURL.path)[.modificationDate] as? Date
        #expect(try await reader.hosts() == [SSHConfigHost(alias: "db", port: 2222), SSHConfigHost(alias: "web1", user: "alex")])
        #expect(try FileManager.default.attributesOfItem(atPath: reader.configURL.path)[.modificationDate] as? Date == before)
    }
}
