import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerSystem

/// A capacity reader with call counting, per-path answers, failures and delays.
final class DeviceFakeCapacityReader: VolumeCapacityReading, @unchecked Sendable {
    private let lock = NSLock()
    private var statistics: [String: MountEntry] = [:]
    private var important: [String: Int64] = [:]
    private var failing: Set<String> = []
    private var delays: [String: TimeInterval] = [:]
    private var statisticsLog: [String] = []
    private var importantLog: [String] = []
    private var threads: [Bool] = []
    private var completed = 0

    func set(_ entry: MountEntry, important value: Int64? = nil) {
        lock.withLock {
            statistics[entry.mountPoint] = entry
            if let value { important[entry.mountPoint] = value }
        }
    }

    func setFailing(_ path: String, _ fails: Bool) { lock.withLock { if fails { failing.insert(path) } else { failing.remove(path) } } }
    func setDelay(_ path: String, _ seconds: TimeInterval) { lock.withLock { delays[path] = seconds } }

    var statisticsCalls: [String] { lock.withLock { statisticsLog } }
    var importantUsageCalls: [String] { lock.withLock { importantLog } }
    /// Whether each call ran on the main thread.
    var callsOnMainThread: [Bool] { lock.withLock { threads } }
    /// The statistics calls that returned (after their delay).
    var completedStatisticsCalls: Int { lock.withLock { completed } }

    func statistics(ofMountPoint path: String) throws -> MountEntry {
        let (entry, fails, delay) = lock.withLock { () -> (MountEntry?, Bool, TimeInterval) in
            statisticsLog.append(path)
            threads.append(Thread.isMainThread)
            return (statistics[path], failing.contains(path), delays[path] ?? 0)
        }
        if delay > 0 { Thread.sleep(forTimeInterval: delay) }
        lock.withLock { completed += 1 }
        if fails { throw ExplorerError.posix(ETIMEDOUT) }
        guard let entry else { throw ExplorerError.posix(ENOENT) }
        return entry
    }

    func availableCapacityForImportantUsage(ofVolumeAt mountPoint: URL) throws -> Int64? {
        lock.withLock {
            importantLog.append(mountPoint.path)
            return important[mountPoint.path]
        }
    }
}

/// VIEWS-G261, VIEWS-G264, DEV-002, DEV-052: the persisted capacity cache and its refresh rules.
@Suite(.timeLimit(.minutes(3)))
struct VolumeCapacityCacheTests {
    static let local = DeviceFixtures.record(.usbDrive, name: "KINGSTON", type: "exfat", uuid: "UUID-K")
    static let network = DeviceFixtures.record(.network, name: "Photos", type: "smbfs", local: false,
                                               remount: URL(string: "smb://nas.local/Photos"))
    static let localEntry = DeviceFixtures.usbMount(total: 1_000_000, available: 400_000)
    static let networkEntry = DeviceFixtures.smbMount()

    struct Harness {
        let reader = DeviceFakeCapacityReader()
        let clock = DeviceManualClock()
        let cache: VolumeCapacityCache

        init(fileURL: URL? = nil, networkTimeout: Duration = .seconds(3)) {
            reader.set(VolumeCapacityCacheTests.localEntry, important: 1_000_000 * 4096 / 2)
            reader.set(VolumeCapacityCacheTests.networkEntry)
            cache = VolumeCapacityCache(fileURL: fileURL, reader: reader, clock: clock, saveDelay: .milliseconds(10),
                                        networkTimeout: networkTimeout)
        }
    }

    // MARK: Launch (no I/O)

    @Test func persistedValuesAreAvailableAtLaunchWithoutQueries() async throws {
        let directory = try TemporaryDirectory()
        let file = VolumeCapacityCache.fileURL(inSupportDirectory: directory.url("Support"))
        #expect(file.lastPathComponent == "volume-capacity.json")
        let first = Harness(fileURL: file)
        await first.cache.refresh(Self.local, reason: .mounted)
        await first.cache.flush()
        #expect(FileManager.default.fileExists(atPath: file.path))

        let reader = DeviceFakeCapacityReader()
        let second = VolumeCapacityCache(fileURL: file, reader: reader, clock: DeviceManualClock())
        let cached = try #require(await second.capacity(for: Self.local))
        #expect(cached.total == Int64(1_000_000 * 4096))
        #expect(cached.available == Int64(400_000 * 4096))
        #expect(cached.availableForImportantUsage == Int64(1_000_000 * 4096 / 2))
        #expect(await second.capacity(forKey: "UUID-K") == cached)
        #expect(await second.allCapacities.count == 1)
        #expect(reader.statisticsCalls.isEmpty && reader.importantUsageCalls.isEmpty, "0 capacity queries before the first frame")
    }

    @Test func theFileIsVersionedJSON() async throws {
        let directory = try TemporaryDirectory()
        let file = directory.url("volume-capacity.json")
        let harness = Harness(fileURL: file)
        await harness.cache.refresh(Self.local, reason: .mounted)
        await harness.cache.flush()
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any]
        #expect(object?["version"] as? Int == 1)
        #expect((object?["volumes"] as? [String: Any])?.keys.sorted() == ["UUID-K"])
    }

    @Test func anUnreadableFileIsRebuilt() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("volume-capacity.json", contents: "{ not json")
        let harness = Harness(fileURL: file)
        #expect(await harness.cache.capacity(for: Self.local) == nil)
        await harness.cache.refresh(Self.local, reason: .userRefresh)
        await harness.cache.flush()
        let reloaded = VolumeCapacityCache(fileURL: file, reader: DeviceFakeCapacityReader())
        #expect(await reloaded.capacity(for: Self.local)?.available == Int64(400_000 * 4096))
    }

    @Test func refreshedValuesWinOverTheFileLoadedLater() async throws {
        let directory = try TemporaryDirectory()
        let file = directory.url("volume-capacity.json")
        let old = Harness(fileURL: file)
        await old.cache.refresh(Self.local, reason: .mounted)
        await old.cache.flush()
        let harness = Harness(fileURL: file)
        harness.reader.set(DeviceFixtures.usbMount(total: 1_000_000, available: 10))
        let fresh = await harness.cache.refresh(Self.local, reason: .userRefresh)
        #expect(fresh?.available == Int64(10 * 4096))
        #expect(await harness.cache.capacity(for: Self.local)?.available == Int64(10 * 4096))
    }

    @Test func onlyTheNewestEntriesAreKept() async throws {
        let directory = try TemporaryDirectory()
        let file = directory.url("volume-capacity.json")
        let harness = Harness(fileURL: file)
        for index in 0..<(VolumeCapacityCache.maximumEntries + 10) {
            let mount = DeviceFixtures.usbMount(name: "V\(index)", bsd: "disk\(index + 100)s1")
            harness.reader.set(mount)
            harness.clock.advance(by: .seconds(1))
            await harness.cache.refresh(DeviceFixtures.record(.usbDrive, name: "V\(index)", uuid: "U\(index)"), reason: .mounted)
        }
        await harness.cache.flush()
        let reloaded = VolumeCapacityCache(fileURL: file, reader: DeviceFakeCapacityReader())
        let all = await reloaded.allCapacities
        #expect(all.count == VolumeCapacityCache.maximumEntries)
        #expect(all["U0"] == nil, "the oldest values are dropped")
        #expect(all["U\(VolumeCapacityCache.maximumEntries + 9)"] != nil)
    }

    // MARK: Local volumes

    @Test func importantUsageIsQueriedAtMostOncePer60Seconds() async {
        let harness = Harness()
        await harness.cache.refresh(Self.local, reason: .mounted)
        harness.clock.advance(by: .seconds(30))
        harness.reader.set(DeviceFixtures.usbMount(total: 1_000_000, available: 300_000))
        let carried = await harness.cache.refresh(Self.local, reason: .operationFinished)
        harness.clock.advance(by: .seconds(31))
        await harness.cache.refresh(Self.local, reason: .userRefresh)
        #expect(harness.reader.statisticsCalls.count == 3, "the plain capacity is read on every trigger")
        #expect(harness.reader.importantUsageCalls.count == 2, "important usage at most once per 60 s")
        // Between two important-usage reads the purgeable amount is carried forward.
        let purgeable: Int64 = 1_000_000 * 4096 / 2 - 400_000 * 4096
        #expect(carried?.available == Int64(300_000 * 4096))
        #expect(carried?.availableForImportantUsage == Int64(300_000 * 4096) + purgeable)
        #expect(carried?.capacity.purgeable == purgeable)
        #expect(harness.reader.callsOnMainThread.allSatisfy { !$0 }, "never on the main thread")
    }

    @Test func refreshReasonsAllTriggerOneQuery() async {
        let harness = Harness()
        for reason in CapacityRefreshReason.allCases {
            await harness.cache.refresh(Self.local, reason: reason)
        }
        #expect(harness.reader.statisticsCalls.count == CapacityRefreshReason.allCases.count)
    }

    @Test func capacityEventsArePublishedOnlyForChanges() async throws {
        let harness = Harness()
        let events = DeviceStreamCollector(harness.cache.events())
        await harness.cache.refresh(Self.local, reason: .mounted)
        harness.clock.advance(by: .seconds(61))
        await harness.cache.refresh(Self.local, reason: .userRefresh)
        try await eventually { events.elements.count >= 1 }
        try await Task.sleep(for: .milliseconds(50))
        #expect(events.elements.count == 1, "an unchanged value publishes nothing")
        if case .capacityChanged(let key, let value)? = events.elements.first {
            #expect(key == "UUID-K")
            #expect(value.total == Int64(1_000_000 * 4096))
        } else {
            Issue.record("expected a capacity event")
        }
    }

    @Test func aFailingLocalQueryKeepsTheCachedValue() async {
        let harness = Harness()
        let first = await harness.cache.refresh(Self.local, reason: .mounted)
        harness.reader.setFailing("/Volumes/KINGSTON", true)
        #expect(await harness.cache.refresh(Self.local, reason: .userRefresh) == first)
    }

    // MARK: Network volumes

    @Test func networkVolumesNeverQueryImportantUsage() async {
        let harness = Harness()
        let value = await harness.cache.refresh(Self.network, reason: .becameVisible)
        #expect(value?.available == Int64(1_000_000 * 4096))
        #expect(value?.availableForImportantUsage == nil)
        #expect(harness.reader.importantUsageCalls.isEmpty)
        #expect(harness.reader.statisticsCalls == ["/Volumes/Photos"])
    }

    @Test func aServerWithoutCapacityShowsNoBar() async {
        let harness = Harness()
        harness.reader.set(MountEntry(mountPoint: "/Volumes/Photos", mountedFrom: "//nas.local/Photos", fileSystemType: "smbfs", flags: []))
        #expect(await harness.cache.refresh(Self.network, reason: .userRefresh) == nil)
    }

    @Test func aSlowNetworkQueryIsAbandonedAndItsLateResultIgnored() async throws {
        let harness = Harness(networkTimeout: .milliseconds(100))
        harness.reader.setDelay("/Volumes/Photos", 5)
        let events = DeviceStreamCollector(harness.cache.events())
        let clock = ContinuousClock()
        let start = clock.now
        let value = await harness.cache.refresh(Self.network, reason: .userRefresh)
        #expect(clock.now - start < .seconds(3), "abandoned after the 100 ms limit, long before the 5 s answer")
        #expect(value == nil)
        guard case .notResponding = await harness.cache.responsiveness(of: Self.network) else {
            Issue.record("the server is marked not responding after one failed probe")
            return
        }
        try await eventually(timeout: .seconds(20)) { harness.reader.completedStatisticsCalls >= 1 }
        try await Task.sleep(for: .milliseconds(100))
        #expect(await harness.cache.capacity(for: Self.network) == nil, "the late result is ignored")
        #expect(events.elements.contains { if case .responsivenessChanged(_, .notResponding) = $0 { true } else { false } })
        #expect(LocalizationOverride.withLanguage("en") { ServerResponsiveness.message(host: "nas.local") }
            == "The server “nas.local” isn’t responding.")
        #expect(LocalizationOverride.withLanguage("de") { ServerResponsiveness.message(host: "nas.local") }
            == "Der Server „nas.local“ antwortet nicht.")
    }

    @Test func probesBackOffFrom30SecondsTo5Minutes() async {
        let harness = Harness()
        harness.reader.setFailing("/Volumes/Photos", true)
        var backoffs: [Duration] = []
        for _ in 0..<7 {
            await harness.cache.refresh(Self.network, reason: .userRefresh)
            backoffs.append(await harness.cache.probeBackoff(of: Self.network) ?? .zero)
        }
        #expect(backoffs == [.seconds(30), .seconds(60), .seconds(120), .seconds(240), .seconds(300), .seconds(300), .seconds(300)])
        harness.reader.setFailing("/Volumes/Photos", false)
        await harness.cache.refresh(Self.network, reason: .userRefresh)
        #expect(await harness.cache.responsiveness(of: Self.network) == .responding)
        #expect(await harness.cache.probeBackoff(of: Self.network) == nil)
    }

    @Test func networkQueriesWaitTenSecondsAfterWake() async {
        let harness = Harness()
        await harness.cache.noteWake()
        await harness.cache.refresh(Self.network, reason: .becameVisible)
        #expect(harness.reader.statisticsCalls.isEmpty)
        harness.clock.advance(by: .seconds(9))
        await harness.cache.refresh(Self.network, reason: .userRefresh)
        #expect(harness.reader.statisticsCalls.isEmpty)
        harness.clock.advance(by: .seconds(1))
        await harness.cache.refresh(Self.network, reason: .userRefresh)
        #expect(harness.reader.statisticsCalls.count == 1)
        await harness.cache.refresh(Self.local, reason: .userRefresh)
        #expect(harness.reader.statisticsCalls.count == 2, "local volumes are not delayed")
    }

    @Test func oneNetworkQueryInFlightPerVolume() async {
        let harness = Harness()
        harness.reader.setDelay("/Volumes/Photos", 0.3)
        async let first = harness.cache.refresh(Self.network, reason: .userRefresh)
        async let second = harness.cache.refresh(Self.network, reason: .userRefresh)
        _ = await (first, second)
        #expect(harness.reader.statisticsCalls.count == 1)
    }

    @Test func periodicNetworkRefreshesAreSpacedBy60Seconds() async {
        let harness = Harness()
        await harness.cache.refresh(Self.network, reason: .periodic)
        harness.clock.advance(by: .seconds(30))
        await harness.cache.refresh(Self.network, reason: .periodic)
        #expect(harness.reader.statisticsCalls.count == 1)
        harness.clock.advance(by: .seconds(30))
        await harness.cache.refresh(Self.network, reason: .periodic)
        #expect(harness.reader.statisticsCalls.count == 2)
    }

    // MARK: Visibility

    @Test func visibleVolumesAreRefreshedEvery60SecondsAndHiddenOnesNever() async throws {
        let harness = Harness()
        await harness.cache.setVisibleVolumes([Self.local])
        #expect(harness.reader.statisticsCalls.count == 1, "becoming visible refreshes once")
        #expect(await harness.cache.visibleVolumeKeys == ["UUID-K"])
        try await harness.clock.waitForSleepers()
        harness.clock.advance(by: .seconds(30))
        try await Task.sleep(for: .milliseconds(30))
        #expect(harness.reader.statisticsCalls.count == 1)
        harness.clock.advance(by: .seconds(30))
        try await eventually { harness.reader.statisticsCalls.count == 2 }
        try await harness.clock.waitForSleepers()
        harness.clock.advance(by: .seconds(60))
        try await eventually { harness.reader.statisticsCalls.count == 3 }

        await harness.cache.setVisibleVolumes([])
        #expect(await harness.cache.visibleVolumeKeys.isEmpty)
        try await eventually { harness.clock.sleeperCount == 0 }
        harness.clock.advance(by: .seconds(15 * 60))
        try await Task.sleep(for: .milliseconds(50))
        #expect(harness.reader.statisticsCalls.count == 3, "no timer touches a volume while nothing shows it")
    }

    @Test func alreadyVisibleVolumesAreNotRefreshedAgain() async {
        let harness = Harness()
        await harness.cache.setVisibleVolumes([Self.local])
        await harness.cache.setVisibleVolumes([Self.local, Self.local])
        #expect(harness.reader.statisticsCalls.count == 1)
        await harness.cache.setVisibleVolumes([])
    }

    @Test func notRespondingServersAreProbedWithBackOffWhileVisible() async throws {
        let harness = Harness()
        harness.reader.setFailing("/Volumes/Photos", true)
        await harness.cache.setVisibleVolumes([Self.network])
        #expect(harness.reader.statisticsCalls.count == 1)
        try await harness.clock.waitForSleepers()
        harness.clock.advance(by: .seconds(30))
        try await eventually { await harness.cache.probeBackoff(of: Self.network) == .seconds(60) }
        #expect(harness.reader.statisticsCalls.count == 2)
        try await harness.clock.waitForSleepers()
        harness.clock.advance(by: .seconds(59))
        try await Task.sleep(for: .milliseconds(30))
        #expect(harness.reader.statisticsCalls.count == 2)
        harness.clock.advance(by: .seconds(1))
        try await eventually { await harness.cache.probeBackoff(of: Self.network) == .seconds(120) }
        #expect(harness.reader.statisticsCalls.count == 3)
        await harness.cache.setVisibleVolumes([])
    }

    // MARK: Texts and values (DEV-002)

    @Test func staleValuesSayWhenTheyWereUpdated() {
        let updated = Date(timeIntervalSince1970: 1_000_000)
        let value = CachedCapacity(total: 100, available: 50, updated: updated)
        #expect(!value.isStale(now: updated.addingTimeInterval(300)))
        #expect(value.updatedText(now: updated.addingTimeInterval(300)) == nil)
        #expect(value.isStale(now: updated.addingTimeInterval(301)))
        #expect(LocalizationOverride.withLanguage("en") { value.updatedText(now: updated.addingTimeInterval(7 * 60)) } == "Updated 7 minutes ago")
        #expect(LocalizationOverride.withLanguage("de") { value.updatedText(now: updated.addingTimeInterval(7 * 60)) } == "Vor 7 Minuten aktualisiert")
        #expect(LocalizationOverride.withLanguage("en") { value.updatedText(now: updated.addingTimeInterval(3 * 3600)) } == "Updated 3 hours ago")
        #expect(LocalizationOverride.withLanguage("de") { value.updatedText(now: updated.addingTimeInterval(3 * 3600)) } == "Vor 3 Stunden aktualisiert")
        #expect(LocalizationOverride.withLanguage("en") { value.updatedText(now: updated.addingTimeInterval(49 * 3600)) } == "Updated 2 days ago")
        #expect(LocalizationOverride.withLanguage("de") { value.updatedText(now: updated.addingTimeInterval(24 * 3600 * 3)) } == "Vor 3 Tagen aktualisiert")
    }

    @Test func freeSpaceTextFollowsTheSizeUnits() {
        let gib: Int64 = 1_073_741_824
        let capacity = VolumeCapacity(total: 465 * gib, available: 100 * gib, availableForImportantUsage: 123 * gib)
        #expect(LocalizationOverride.withLanguage("en") { capacity.freeOfTotalText() } == "123 GB free of 465 GB")
        #expect(LocalizationOverride.withLanguage("de") { capacity.freeOfTotalText() } == "123 GB frei von 465 GB")
        let decimal = LocalizationOverride.withLanguage("en") { capacity.freeOfTotalText(units: .decimal) }
        #expect(decimal != "123 GB free of 465 GB", "switching to decimal updates the text")
        #expect(decimal.contains("free of"))
    }

    @Test func theBarTurnsRedBelowTenPercentFree() {
        #expect(VolumeCapacity(total: 1_000, available: 99).isLowOnSpace, "9.9 % free")
        #expect(!VolumeCapacity(total: 1_000, available: 100).isLowOnSpace, "10 % free")
        #expect(!VolumeCapacity(total: 1_000, available: 50, availableForImportantUsage: 150).isLowOnSpace, "important usage counts as free")
        #expect(!VolumeCapacity(total: 0, available: 0).isLowOnSpace)
    }

    @Test func accessibilityValueNamesThePercentUsed() {
        let capacity = VolumeCapacity(total: 100, available: 27)
        #expect(LocalizationOverride.withLanguage("en") { capacity.accessibilityValue } == "73 percent used")
        #expect(LocalizationOverride.withLanguage("de") { capacity.accessibilityValue } == "73 Prozent belegt")
    }

    @Test func tooltipShowsStrictlyAvailableAndPurgeable() {
        let gib: Int64 = 1_073_741_824
        let capacity = VolumeCapacity(total: 465 * gib, available: 100 * gib, availableForImportantUsage: 123 * gib)
        let lines = LocalizationOverride.withLanguage("en") { capacity.tooltipLines() }
        #expect(lines == ["123 GB free of 465 GB", "100 GB available", "23.0 GB purgeable"])
        let german = LocalizationOverride.withLanguage("de") { capacity.tooltipLines() }
        #expect(german == ["123 GB frei von 465 GB", "100 GB verfügbar", "23,0 GB löschbar"])
        let updated = Date(timeIntervalSince1970: 0)
        let stale = LocalizationOverride.withLanguage("en") { capacity.tooltipLines(updated: updated, now: updated.addingTimeInterval(600)) }
        #expect(stale.last == "Updated 10 minutes ago")
        let noPurgeable = VolumeCapacity(total: 465 * gib, available: 100 * gib)
        #expect(LocalizationOverride.withLanguage("en") { noPurgeable.tooltipLines() }.count == 2)
    }

    @Test func propertyValuesOfAVolume() {
        let gib: Int64 = 1_073_741_824
        var volume = DeviceFixtures.record(.usbDrive, name: "KINGSTON", type: "exfat", uuid: "UUID-K", bsd: "disk4s1", protocol: "USB")
        volume.formatDescription = "ExFAT"
        let values = volume.propertyValues(capacity: VolumeCapacity(total: 100 * gib, available: 25 * gib, availableForImportantUsage: 30 * gib))
        #expect(values[.fileSystem] == .string("ExFAT"))
        #expect(values[.device] == .string("disk4s1"))
        #expect(values[.protocol] == .string("USB"))
        #expect(values[.volumeUUID] == .string("UUID-K"))
        #expect(values[.mountPoint] == .string("/Volumes/KINGSTON"))
        #expect(values[.isReadOnly] == .bool(false))
        #expect(values[.encryptionStatus] == .string("notEncrypted"))
        #expect(values[.thisMacGroup] == .string("devicesAndDrives"))
        #expect(values[.totalSize] == .size(100 * gib))
        #expect(values[.freeSpace] == .size(30 * gib))
        #expect(values[.purgeableSpace] == .size(5 * gib))
        #expect(values[.percentFull] == .number(0.7))
        let share = DeviceFixtures.record(.network, name: "S", type: "smbfs", local: false, remount: URL(string: "smb://h/S"), encrypted: true)
        let shareValues = share.propertyValues()
        #expect(shareValues[.thisMacGroup] == .string("networkLocations"))
        #expect(shareValues[.encryptionStatus] == .string("encrypted"))
        #expect(shareValues[.totalSize] == nil, "a server without a capacity shows no size")
    }
}
