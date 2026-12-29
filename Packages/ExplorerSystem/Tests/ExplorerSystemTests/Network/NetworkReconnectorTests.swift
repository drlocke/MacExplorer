import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerSystem

/// Injectable reconnect triggers.
final class DeviceFakeTriggerSource: ReconnectTriggerSource, @unchecked Sendable {
    private let hub = DeviceEventHub<ReconnectTrigger>()
    func triggers() -> AsyncStream<ReconnectTrigger> { hub.subscribe() }
    func fire(_ trigger: ReconnectTrigger) { hub.publish(trigger) }
    var subscriberCount: Int { hub.subscriberCount }
}

/// DEV-044, DEV-045, DEV-052: mappings and silent reconnects.
@Suite(.timeLimit(.minutes(3)))
struct NetworkReconnectorTests {
    static let photos = NetworkMapping(url: URL(string: "smb://nas.local/Photos")!, label: "Z:")
    static let music = NetworkMapping(url: URL(string: "smb://nas.local/Music")!)
    static let office = NetworkMapping(url: URL(string: "smb://office.local/Share")!)
    static let manual = NetworkMapping(url: URL(string: "smb://nas.local/Manual")!, reconnectAtLogin: false)

    struct Harness {
        let directory: TemporaryDirectory
        let netFS = DeviceFakeNetFS()
        let clock = DeviceManualClock()
        let notifier = DeviceRecordingNotifier()
        let mounted: DeviceValueRecorder<NetworkPathParser.MountedShare>
        let reconnector: NetworkReconnector

        init(mappings: [NetworkMapping], passwords: ServerPasswords? = nil, notifies: Bool = true, notifier withNotifier: Bool = true) throws {
            directory = try TemporaryDirectory()
            let support = try DeviceFakeProtocolSupport.make(in: directory.url, installed: [.smb])
            let mounted = DeviceValueRecorder<NetworkPathParser.MountedShare>()
            self.mounted = mounted
            let mounter = NetworkMounter(netFS: netFS, support: support, unmounter: DeviceFakeUnmounter(), mountedShares: { mounted.values },
                                         privacy: LocalNetworkPrivacyMonitor())
            reconnector = NetworkReconnector(mounter: mounter, passwords: passwords, mountedShares: { mounted.values }, mappings: { mappings },
                                             notifiesFailures: { notifies }, notifier: withNotifier ? notifier : nil, clock: clock)
        }
    }

    /// A saved password signs in; a refused one is tried once, because servers lock accounts.
    @Test func theSavedPasswordOfAServerIsUsedOncePerRound() async throws {
        let url = try #require(URL(string: "smb://alex@nas/photos"))
        let passwords = ServerPasswords(store: DeviceMemoryPasswordStore())
        try await passwords.apply([try #require(ServerPasswordKey(address: url)): .save(try #require(ServerPassword("geheim")))])
        let mapping = NetworkMapping(url: url)
        let harness = try Harness(mappings: [mapping], passwords: passwords)
        #expect(await harness.reconnector.reconnect(trigger: .launch).connected == [mapping.id])
        #expect(harness.netFS.calls.map(\.options.credentials?.password.value) == ["geheim"] && harness.netFS.calls[0].options.uiOption == NetFSKeys.noUI)
        let refusing = try Harness(mappings: [mapping], passwords: passwords)
        refusing.netFS.refuseCredentials(status: EAUTH)
        async let round = refusing.reconnector.reconnect(trigger: .launch)
        try await refusing.clock.waitForSleepers()
        refusing.clock.advance(by: NetworkReconnector.attemptSpacing)
        _ = await round
        #expect(refusing.netFS.calls.count { $0.options.credentials != nil } == 1)
    }

    @Test func atLaunchMappingsAreMountedWithoutUI() async throws {
        let harness = try Harness(mappings: [Self.photos, Self.manual])
        let report = await harness.reconnector.reconnect(trigger: .launch)
        #expect(report.connected == [Self.photos.id])
        #expect(report.failed.isEmpty)
        #expect(!report.postedNotification)
        #expect(harness.netFS.calls.count == 1, "mappings without “Reconnect at login” are skipped")
        let call = try #require(harness.netFS.calls.first)
        #expect(call.options.openOptions[NetFSKeys.uiOptionKey] as? String == "NoUI")
        #expect(call.url.absoluteString == "smb://nas.local/Photos")
    }

    @Test func mountedMappingsAreSkipped() async throws {
        let harness = try Harness(mappings: [Self.photos])
        harness.mounted.append(NetworkPathParser.MountedShare(mountPoint: URL(fileURLWithPath: "/Volumes/Photos", isDirectory: true),
                                                             remountURL: URL(string: "smb://alex@nas.local/Photos")!))
        let report = await harness.reconnector.reconnect(trigger: .networkAvailable)
        #expect(harness.netFS.calls.isEmpty)
        #expect(report.connected.isEmpty && report.failed.isEmpty)
    }

    @Test func twoFailingMappingsPostExactlyOneNotification() async throws {
        let harness = try Harness(mappings: [Self.photos, Self.music])
        harness.netFS.setFallback(.failure(NetFSMountFailure(status: EHOSTUNREACH)))
        let round = Task { await harness.reconnector.reconnect(trigger: .launch) }
        for _ in 0..<4 {
            try await harness.clock.waitForSleepers()
            harness.clock.advance(by: NetworkReconnector.attemptSpacing)
        }
        let report = await round.value
        #expect(report.failed.count == 2)
        #expect(report.postedNotification)
        #expect(harness.notifier.posted.count == 1)
        #expect(harness.netFS.calls.count == 6, "three attempts per mapping")
        #expect(await harness.reconnector.failures.count == 2)
        let notification = try #require(harness.notifier.posted.first)
        #expect(notification.id == "network.reconnect")
    }

    @Test func noNotificationWhenTheSettingIsOff() async throws {
        let harness = try Harness(mappings: [Self.photos], notifies: false)
        harness.netFS.setFallback(.failure(NetFSMountFailure(status: ETIMEDOUT)))
        let round = Task { await harness.reconnector.reconnect(trigger: .launch) }
        for _ in 0..<2 {
            try await harness.clock.waitForSleepers()
            harness.clock.advance(by: .seconds(5))
        }
        let report = await round.value
        #expect(!report.postedNotification)
        #expect(harness.notifier.posted.isEmpty)
    }

    @Test func attemptsAreSpacedFiveSecondsApart() async throws {
        let harness = try Harness(mappings: [Self.photos])
        harness.netFS.setFallback(.failure(NetFSMountFailure(status: EHOSTUNREACH)))
        let round = Task { await harness.reconnector.reconnect(trigger: .launch) }
        try await harness.clock.waitForSleepers()
        #expect(harness.netFS.calls.count == 1)
        harness.clock.advance(by: .seconds(4))
        try await Task.sleep(for: .milliseconds(30))
        #expect(harness.netFS.calls.count == 1)
        harness.clock.advance(by: .seconds(1))
        try await eventually { harness.netFS.calls.count == 2 }
        try await harness.clock.waitForSleepers()
        harness.clock.advance(by: .seconds(5))
        _ = await round.value
        #expect(harness.netFS.calls.count == NetworkReconnector.maximumAttempts)
    }

    @Test func unsupportedServersAreNotRetried() async throws {
        let afp = NetworkMapping(url: URL(string: "afp://mini.local/Share")!)
        let harness = try Harness(mappings: [afp])
        let report = await harness.reconnector.reconnect(trigger: .launch)
        #expect(report.failed[afp.id]?.kind == .network(.unsupportedServer))
        #expect(harness.netFS.calls.isEmpty)
    }

    @Test func aSuccessfulRetryClearsTheFailure() async throws {
        let harness = try Harness(mappings: [Self.photos])
        harness.netFS.setFallback(.failure(NetFSMountFailure(status: EHOSTUNREACH)))
        let round = Task { await harness.reconnector.reconnect(trigger: .launch) }
        try await harness.clock.waitForSleepers()
        harness.netFS.setFallback(.success([URL(fileURLWithPath: "/Volumes/Photos", isDirectory: true)]))
        harness.clock.advance(by: .seconds(5))
        let report = await round.value
        #expect(report.connected == [Self.photos.id])
        #expect(await harness.reconnector.failures.isEmpty)
    }

    @Test func wakeWaitsTenSecondsBeforeNetworkIO() async throws {
        let harness = try Harness(mappings: [Self.photos])
        let round = Task { await harness.reconnector.reconnect(trigger: .wake) }
        try await harness.clock.waitForSleepers()
        #expect(harness.netFS.calls.isEmpty)
        harness.clock.advance(by: .seconds(9))
        try await Task.sleep(for: .milliseconds(30))
        #expect(harness.netFS.calls.isEmpty)
        harness.clock.advance(by: .seconds(1))
        _ = await round.value
        #expect(harness.netFS.calls.count == 1)
    }

    @Test func triggersStartRounds() async throws {
        let harness = try Harness(mappings: [Self.photos])
        let source = DeviceFakeTriggerSource()
        let reports = DeviceStreamCollector(harness.reconnector.reports())
        await harness.reconnector.observe(source)
        try await eventually { source.subscriberCount > 0 }
        source.fire(.networkAvailable)
        try await eventually { reports.elements.contains { $0.trigger == .networkAvailable } }
        source.fire(.wake)
        try await harness.clock.waitForSleepers()
        harness.clock.advance(by: .seconds(10))
        try await eventually { reports.elements.contains { $0.trigger == .wake } }
        #expect(harness.netFS.calls.count == 2)
        await harness.reconnector.stopObserving()
        try await eventually { source.subscriberCount == 0 }
    }

    @Test func userOpenedMappingsDoNotNotify() async throws {
        let harness = try Harness(mappings: [Self.photos])
        harness.netFS.setFallback(.failure(NetFSMountFailure(status: EHOSTUNREACH)))
        let round = Task { await harness.reconnector.reconnect(trigger: .userOpened) }
        for _ in 0..<2 {
            try await harness.clock.waitForSleepers()
            harness.clock.advance(by: .seconds(5))
        }
        #expect(!(await round.value).postedNotification, "the user sees the mount error instead")
    }

    @Test func failureNotificationText() {
        let english = LocalizationOverride.withLanguage("en") { NetworkReconnector.failureNotification() }
        #expect(english.title == "Couldn’t reconnect all network drives.")
        let german = LocalizationOverride.withLanguage("de") { NetworkReconnector.failureNotification() }
        #expect(german.title == "Nicht alle Netzlaufwerke konnten wieder verbunden werden.")
        #expect(german.body == "Öffne „Dieser Mac“, um sie erneut zu verbinden.")
    }

    // MARK: Mappings (DEV-044, DEV-052)

    @Test func mappingNamesInBothPathStyles() {
        let mapping = NetworkMapping(url: URL(string: "smb://server/share/sub")!, label: "Z:")
        #expect(LocalizationOverride.withLanguage("en") { mapping.displayName(style: .unc) } == "share (\\\\server) (Z:)")
        #expect(LocalizationOverride.withLanguage("en") { mapping.displayName(style: .url) } == "share on server (Z:)")
        #expect(LocalizationOverride.withLanguage("de") { mapping.displayName(style: .url) } == "share auf server (Z:)")
        #expect(mapping.networkPath(style: .url) == "smb://server/share/sub")
        #expect(mapping.networkPath(style: .unc) == "\\\\server\\share\\sub")
        let unlabeled = NetworkMapping(url: URL(string: "smb://server/share")!)
        #expect(LocalizationOverride.withLanguage("en") { unlabeled.displayName(style: .url) } == "share on server")
        #expect(unlabeled.reconnectAtLogin, "Reconnect at login is on by default")
        #expect(!unlabeled.usesDifferentCredentials)
        let spaced = NetworkMapping(url: URL(string: "smb://server/My%20Photos")!)
        #expect(spaced.networkPath(style: .url) == "smb://server/My Photos")
    }

    @Test func mappingsAreCodable() throws {
        let data = try JSONEncoder().encode(Self.photos)
        #expect(try JSONDecoder().decode(NetworkMapping.self, from: data) == Self.photos)
    }

    @Test func mappingStatus() {
        let mounts = [NetworkPathParser.MountedShare(mountPoint: URL(fileURLWithPath: "/Volumes/Photos", isDirectory: true),
                                                     remountURL: URL(string: "smb://alex@nas.local/Photos")!)]
        #expect(NetworkMappingStatus.status(of: Self.photos, mounts: mounts) == .connected(URL(fileURLWithPath: "/Volumes/Photos", isDirectory: true)))
        #expect(NetworkMappingStatus.status(of: Self.music, mounts: mounts) == .disconnected)
        #expect(LocalizationOverride.withLanguage("en") { NetworkMappingStatus.disconnected.localizedDescription } == "Disconnected")
        #expect(LocalizationOverride.withLanguage("de") { NetworkMappingStatus.disconnected.localizedDescription } == "Getrennt")
        #expect(LocalizationOverride.withLanguage("de") { NetworkMappingStatus.connected(URL(fileURLWithPath: "/")).localizedDescription } == "Verbunden")
        #expect(NetworkMappingStatus.disconnectedBadgeSymbol == "xmark.circle.fill")
    }

    @Test func systemTriggerSourceCanBeCreatedAndCancelled() async {
        let source = SystemReconnectTriggerSource()
        let stream = source.triggers()
        let task = Task { for await _ in stream {} }
        task.cancel()
        _ = await task.value
    }
}
