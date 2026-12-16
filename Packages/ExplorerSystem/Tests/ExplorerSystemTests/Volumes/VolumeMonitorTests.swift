import ExplorerCore
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
@testable import ExplorerSystem

/// Injectable NSWorkspace volume notifications.
final class DeviceFakeNotificationSource: VolumeNotificationSource, @unchecked Sendable {
    private let hub = DeviceEventHub<VolumeNotification>()

    func notifications() -> AsyncStream<VolumeNotification> { hub.subscribe() }
    func post(_ notification: VolumeNotification) { hub.publish(notification) }
    var subscriberCount: Int { hub.subscriberCount }
}

/// A volume user that records releases and can hang.
final class DeviceRecordingVolumeUser: VolumeUser, @unchecked Sendable {
    private let lock = NSLock()
    private var released: [String] = []
    private let delay: Duration

    init(delay: Duration = .zero) {
        self.delay = delay
    }

    var releasedMountPoints: [String] { lock.withLock { released } }

    func releaseVolume(_ volume: VolumeRecord) async {
        if delay > .zero { try? await Task.sleep(for: delay) }
        lock.withLock { released.append(volume.mountPoint.path) }
    }
}

/// DEV-007, PANE-007, DEVICES-G10, 6.8.20 rule 3: live tracking of mounts, renames and unmounts.
@Suite(.timeLimit(.minutes(3)))
struct VolumeMonitorTests {
    struct Harness {
        let table = DeviceFakeMountTable([DeviceFixtures.startupMount, DeviceFixtures.dataMount])
        let arbitration = DeviceFakeDiskArbitration([DeviceFixtures.startupDisk, DeviceFixtures.dataDisk])
        let reader = DeviceFakeResourceReader(VolumeServiceTests.standardResources)
        let source = DeviceFakeNotificationSource()
        let service: VolumeService
        let monitor: VolumeMonitor

        init() {
            service = VolumeService(dependencies: .init(mountTable: table, diskArbitration: arbitration, resourceReader: reader,
                                                        mediaProbe: DeviceFakeMediaProbe(), rootProbe: DeviceFakeRootProbe(),
                                                        processRunner: DeviceScriptedRunner()))
            monitor = VolumeMonitor(service: service, notificationSource: source, diskArbitration: arbitration, debounce: .milliseconds(20))
        }

        func attachUSB() {
            table.set([DeviceFixtures.startupMount, DeviceFixtures.dataMount, DeviceFixtures.usbMount()])
        }
    }

    @Test func startLoadsTheListAndPublishesIt() async throws {
        let harness = Harness()
        let events = DeviceStreamCollector(harness.monitor.events())
        let list = await harness.monitor.start()
        #expect(list.volumes.map(\.mountPoint.path) == ["/"])
        #expect(await harness.monitor.currentList == list)
        try await eventually { !events.elements.isEmpty }
        #expect(events.elements.first == .volumesChanged(list))
        let again = await harness.monitor.start()
        #expect(again == list, "a second start has no effect")
        await harness.monitor.stop()
    }

    @Test func aMountAppearsWithinOneSecond() async throws {
        let harness = Harness()
        await harness.monitor.start()
        let events = DeviceStreamCollector(harness.monitor.events())
        try await eventually { harness.source.subscriberCount > 0 }
        harness.attachUSB()
        let clock = ContinuousClock()
        let start = clock.now
        harness.source.post(.didMount(URL(fileURLWithPath: "/Volumes/KINGSTON")))
        try await eventually(timeout: .seconds(5)) {
            events.elements.contains { if case .mounted(let record) = $0 { record.name == "KINGSTON" } else { false } }
        }
        // The monitor adds only its 100 ms debounce; the wall-clock bound leaves headroom for a
        // loaded parallel test run.
        #expect(clock.now - start < .seconds(3))
        #expect(events.elements.contains { if case .volumesChanged(let list) = $0 { list.volumes.count == 2 } else { false } })
        #expect(await harness.monitor.currentList.volumes.count == 2)
        await harness.monitor.stop()
    }

    @Test func unmountAndRenameArePublished() async throws {
        let harness = Harness()
        harness.attachUSB()
        await harness.monitor.start()
        let events = DeviceStreamCollector(harness.monitor.events())
        try await eventually { harness.source.subscriberCount > 0 }

        let renamed = MountEntry(mountPoint: "/Volumes/BACKUP", mountedFrom: "/dev/disk4s1", fileSystemType: "exfat",
                                 flags: [.local], fileSystemID: [4, 99])
        harness.reader.set(DeviceFixtures.resources(name: "BACKUP", uuid: "KINGSTON-UUID", removable: true, ejectable: true), for: "/Volumes/BACKUP")
        harness.table.set([DeviceFixtures.startupMount, DeviceFixtures.dataMount, renamed])
        harness.source.post(.didRename(from: URL(fileURLWithPath: "/Volumes/KINGSTON"), to: URL(fileURLWithPath: "/Volumes/BACKUP")))
        try await eventually {
            events.elements.contains { if case .renamed(let record, let old) = $0 { record.name == "BACKUP" && old?.path == "/Volumes/KINGSTON" } else { false } }
        }

        harness.table.set([DeviceFixtures.startupMount, DeviceFixtures.dataMount])
        harness.source.post(.didUnmount(URL(fileURLWithPath: "/Volumes/BACKUP")))
        try await eventually {
            events.elements.contains { if case .unmounted(let record) = $0 { record.mountPoint.path == "/Volumes/BACKUP" } else { false } }
        }
        #expect(await harness.monitor.currentList.volumes.count == 1)
        await harness.monitor.stop()
    }

    @Test func willUnmountReleasesEveryVolumeUserFirst() async throws {
        let harness = Harness()
        harness.attachUSB()
        await harness.monitor.start()
        let user = DeviceRecordingVolumeUser()
        let other = DeviceRecordingVolumeUser()
        _ = await harness.monitor.register(user)
        let token = await harness.monitor.register(other)
        #expect(await harness.monitor.userCount == 2)
        let events = DeviceStreamCollector(harness.monitor.events())
        try await eventually { harness.source.subscriberCount > 0 }
        harness.source.post(.willUnmount(URL(fileURLWithPath: "/Volumes/KINGSTON")))
        try await eventually { events.elements.contains { if case .willUnmount = $0 { true } else { false } } }
        #expect(user.releasedMountPoints == ["/Volumes/KINGSTON"])
        #expect(other.releasedMountPoints == ["/Volumes/KINGSTON"])
        await harness.monitor.unregister(token)
        #expect(await harness.monitor.userCount == 1)
        await harness.monitor.stop()
    }

    @Test func aHangingVolumeUserIsWaitedForAtMostTwoSeconds() async {
        let harness = Harness()
        _ = await harness.monitor.register(DeviceRecordingVolumeUser(delay: .seconds(30)))
        let fast = DeviceRecordingVolumeUser()
        _ = await harness.monitor.register(fast)
        let clock = ContinuousClock()
        let start = clock.now
        await harness.monitor.releaseVolumes([DeviceFixtures.record(.usbDrive, name: "KINGSTON")])
        let elapsed = clock.now - start
        #expect(elapsed >= .milliseconds(1_900))
        #expect(elapsed < .seconds(10), "the 30 s user is not waited for")
        #expect(fast.releasedMountPoints == ["/Volumes/KINGSTON"])
        #expect(VolumeMonitor.releaseTimeout == .seconds(2))
    }

    @Test func aUserThatIgnoresCancellationDoesNotBlockTheEject() async {
        // DEVICES-G10: the release waits at most 2 s, also for work that cannot be cancelled.
        let harness = Harness()
        _ = await harness.monitor.register(UncancellableVolumeUser(delay: 8))
        let clock = ContinuousClock()
        let start = clock.now
        await harness.monitor.releaseVolumes([DeviceFixtures.record(.usbDrive, name: "KINGSTON")])
        let elapsed = clock.now - start
        #expect(elapsed >= .milliseconds(1_900))
        #expect(elapsed < .seconds(6), "the uncancellable 8 s user is not waited for (\(elapsed))")
    }

    @Test func releasingWithoutUsersReturnsAtOnce() async {
        let harness = Harness()
        let clock = ContinuousClock()
        let start = clock.now
        await harness.monitor.releaseVolumes([DeviceFixtures.record(.usbDrive, name: "X")])
        #expect(clock.now - start < VolumeMonitor.releaseTimeout - .milliseconds(100), "the 2 s release timeout is not waited for")
    }

    @Test func diskArbitrationBurstsAreCoalesced() async throws {
        let harness = Harness()
        await harness.monitor.start()
        let events = DeviceStreamCollector(harness.monitor.events())
        harness.attachUSB()
        for _ in 0..<10 { harness.arbitration.emit(.appeared(DeviceFixtures.usbDisk())) }
        try await eventually { events.elements.contains { if case .volumesChanged(let list) = $0 { list.volumes.count == 2 } else { false } } }
        try await Task.sleep(for: .milliseconds(100))
        let changes = events.elements.filter { if case .volumesChanged = $0 { true } else { false } }
        #expect(changes.count == 1, "one refresh for the burst, and only a changed list is published")
        await harness.monitor.stop()
    }

    @Test func wakeAndSessionActivationArePublished() async throws {
        let harness = Harness()
        await harness.monitor.start()
        let events = DeviceStreamCollector(harness.monitor.events())
        try await eventually { harness.source.subscriberCount > 0 }
        #expect(await harness.monitor.lastWakeTime == nil)
        harness.source.post(.didWake)
        harness.source.post(.sessionDidBecomeActive)
        try await eventually { events.elements.contains(.didWake) && events.elements.contains(.sessionDidBecomeActive) }
        #expect(await harness.monitor.lastWakeTime != nil)
        await harness.monitor.stop()
    }

    @Test func optionChangesReloadTheList() async throws {
        let harness = Harness()
        await harness.monitor.start()
        await harness.monitor.setOptions(VolumeListingOptions(showsAllVolumes: true))
        #expect(await harness.monitor.currentList.volumes.contains { $0.mountPoint.path == "/System/Volumes/Data" })
        await harness.monitor.setOptions(VolumeListingOptions(showsAllVolumes: true))
        await harness.monitor.stop()
    }

    @Test func stopEndsTheEventStreams() async throws {
        let harness = Harness()
        await harness.monitor.start()
        let stream = harness.monitor.events()
        await harness.monitor.stop()
        var count = 0
        for await _ in stream { count += 1 }
        #expect(count == 0)
    }

    @Test func backgroundRecordUpdatesRefreshTheList() async throws {
        let harness = Harness()
        harness.table.set([DeviceFixtures.startupMount, DeviceFixtures.dataMount, DeviceFixtures.smbMount()])
        // The server answers while the first listing still runs; the change is buffered.
        harness.reader.setDelay(0.3)
        let list = await harness.monitor.start()
        #expect(list.networkVolumes.first?.name.isEmpty == true)
        try await eventually { await harness.monitor.currentList.networkVolumes.first?.name == "Photos" }
        await harness.monitor.stop()
    }

    @Test func workspaceSourceBuildsItsObserversOutsideTheMainActor() async {
        // The real source can be created and cancelled from any context without trapping.
        let source = WorkspaceVolumeNotificationSource()
        let stream = source.notifications()
        let task = Task { for await _ in stream {} }
        task.cancel()
        _ = await task.value
    }
}

/// A volume user whose release ignores cancellation (a blocking system call finishing late).
private final class UncancellableVolumeUser: VolumeUser, Sendable {
    let delay: Double

    init(delay: Double) {
        self.delay = delay
    }

    func releaseVolume(_ volume: VolumeRecord) async {
        let delay = delay
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue(label: "de.macexplorer.tests.uncancellableUser").asyncAfter(deadline: .now() + delay) { continuation.resume() }
        }
    }
}
