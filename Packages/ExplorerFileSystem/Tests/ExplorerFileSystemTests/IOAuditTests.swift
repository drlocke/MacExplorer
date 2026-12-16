import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerFileSystem

/// The I/O audit ("zero wake-ups", VIEWS-G265): after the initial load a sleeping disk and an
/// unreachable server receive no calls during 15 minutes of accelerated idle time, and an idle
/// poll that sneaks in is caught by the audit.
@Suite(.timeLimit(.minutes(3)))
struct IOAuditTests {
    /// 15 minutes of test time take 90 ms.
    static let idleTime = Duration.seconds(15 * 60)

    struct Setup {
        let directory: TemporaryDirectory
        let disk: URL
        let server: URL
        let clock: AcceleratedSleepingClock
        let shim: LatencyInjectingFileSystem

        init() throws {
            directory = try TemporaryDirectory()
            disk = try directory.createFolder("HDD")
            server = try directory.createFolder("NAS")
            for index in 0..<20 { try directory.createFile("HDD/file\(index).txt", contents: "x") }
            clock = AcceleratedSleepingClock(factor: 10_000)
            shim = LatencyInjectingFileSystem(
                volumes: [
                    disk.path: .init(name: "sleepingHDD", roundTripTime: .milliseconds(15), firstCallDelay: .seconds(3)),
                    server.path: .init(name: "unreachableNAS", isUnreachable: true, unreachableTimeout: .seconds(30)),
                ],
                clock: clock
            )
        }

        /// This Mac is visible: capacity and volume facts of both volumes, a listing of the disk.
        func initialLoad() async throws {
            _ = try await shim.volumeInfo(for: disk)
            _ = try await shim.capacity(of: disk)
            for try await _ in shim.enumerate(disk, options: DirectoryEnumerationOptions()) {}
            _ = try? await shim.volumeInfo(for: server)
            _ = try? await shim.capacity(of: server)
        }
    }

    @Test func idleVolumesReceiveNoCallsAfterTheInitialLoad() async throws {
        let setup = try Setup()
        try await setup.initialLoad()
        let initial = setup.shim.report()
        #expect(initial.calls(toVolume: "sleepingHDD") == 3)
        #expect(initial.calls(toVolume: "unreachableNAS") == 2)
        // Idle: the folder stays watched through FSEvents, which never touches the volume's
        // file system calls; nothing polls, nothing refreshes capacities.
        let idleStart = ContinuousClock.now
        let hub = DirectoryWatchHub()
        let watch = await hub.watchContents(of: setup.disk, tier: .warm)
        try await setup.clock.sleep(for: Self.idleTime)
        await hub.release(watch)
        let idle = setup.shim.report(since: idleStart)
        #expect(idle.calls(toVolume: "sleepingHDD") == 0, "\(idle)")
        #expect(idle.calls(toVolume: "unreachableNAS") == 0, "\(idle)")
        // The unreachable server is never called from the main thread.
        #expect(setup.shim.report().mainThreadCalls == 0)
    }

    @Test func anInjectedIdlePollMakesTheAuditFail() async throws {
        let setup = try Setup()
        try await setup.initialLoad()
        let idleStart = ContinuousClock.now
        // A deliberately injected poll of the sleeping disk while nothing is visible.
        let stream = DirectoryWatcher.watch(setup.disk, options: DirectoryWatcherOptions(mechanism: .polling, pollInterval: .seconds(5)),
                                            lister: setup.shim, clock: setup.clock)
        let task = Task { for await _ in stream {} }
        try await setup.clock.sleep(for: Self.idleTime)
        task.cancel()
        let idle = setup.shim.report(since: idleStart)
        #expect(idle.calls(toVolume: "sleepingHDD") > 0)
        #expect(idle.calls(toVolume: "unreachableNAS") == 0)
        #expect(idle.description.contains("sleepingHDD directory background"))
    }

    @Test func theReportListsCallsPerVolumeClassAndThread() async throws {
        let setup = try Setup()
        try await setup.initialLoad()
        let report = setup.shim.report()
        let keys = Set(report.counts.keys)
        #expect(keys.contains(IOAuditReport.Key(volume: "sleepingHDD", callClass: .volumeInfo, onMainThread: false)))
        #expect(keys.contains(IOAuditReport.Key(volume: "sleepingHDD", callClass: .directory, onMainThread: false)))
        #expect(keys.contains(IOAuditReport.Key(volume: "unreachableNAS", callClass: .capacity, onMainThread: false)))
        let lines = report.description.split(separator: "\n")
        #expect(lines.count == keys.count)
        #expect(lines == lines.sorted())
    }
}
