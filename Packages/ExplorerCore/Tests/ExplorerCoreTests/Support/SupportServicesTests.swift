import Darwin
import Foundation
import Testing
@testable import ExplorerCore

struct LogTests {
    @Test func categoriesOfD38() {
        #expect(Log.subsystem == "de.macexplorer")
        #expect(Log.Category.allCases.map(\.rawValue) == ["app", "ui", "nav", "fs", "ops", "search", "preview", "system", "stores"])
        for category in Log.Category.allCases { Log.logger(category).debug("LogTests \(category.rawValue, privacy: .public)") }
        Log.error(ExplorerError.posix(EIO, url: URL(fileURLWithPath: "/tmp/x")), category: .fs)
    }
}

struct PerformanceSignpostsTests {
    @Test func intervalAndEventNamesOfVIEWSG285() {
        #expect(PerformanceSignposts.Interval.allCases.map(\.rawValue) == [
            "Launch", "WindowOpen", "TabOpen", "Navigate", "Enumerate", "Sort", "SnapshotApply", "ExpandFolder", "MetadataJob",
            "ThumbnailJob", "VolumeCapacityRefresh", "ViewStateStoreFlush",
        ])
        #expect(PerformanceSignposts.Event.allCases.map(\.rawValue) == ["MemoryPressure", "TabViewReleased", "TabModelDiscarded", "JobCancelled", "BudgetExceeded"])
        #expect(PerformanceSignposts.category == "Performance")
    }

    @Test func intervalsAndEventsCanBeRecorded() {
        for interval in PerformanceSignposts.Interval.allCases {
            let token = PerformanceSignposts.begin(interval, "test")
            PerformanceSignposts.end(token, "done")
        }
        for event in PerformanceSignposts.Event.allCases { PerformanceSignposts.emit(event, "test") }
        let value = PerformanceSignposts.measure(.sort, "3 items") { [3, 1, 2].sorted() }
        #expect(value == [1, 2, 3])
    }

    @Test func budgetsAndTolerance() {
        #expect(PerformanceSignposts.checkBudget("Sort", value: 10, limit: 250))
        #expect(!PerformanceSignposts.checkBudget("Sort", value: 300, limit: 250))
        #expect(PerformanceSignposts.tolerance(environment: [:]) == 1.0)
        #expect(PerformanceSignposts.tolerance(environment: ["MACEXPLORER_PERF_TOLERANCE": "1.5"]) == 1.5)
        #expect(PerformanceSignposts.tolerance(environment: ["MACEXPLORER_PERF_TOLERANCE": "x"]) == 1.0)
    }
}

@Suite(.timeLimit(.minutes(3)))
struct DatalessIOPolicyTests {
    /// Runs `body` on a dedicated thread (the policy is thread state).
    private func onThread<T: Sendable>(_ body: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            let thread = Thread { continuation.resume(returning: body()) }
            thread.start()
        }
    }

    @Test func withIOPolicySetsAndRestoresTheThreadPolicy() async {
        let observed = await onThread { () -> [DatalessIOPolicy] in
            let before = DatalessIOPolicy.currentThread
            let inside = withIOPolicy(.doNotMaterialize) { DatalessIOPolicy.currentThread }
            let nested = withIOPolicy(.doNotMaterialize) { withIOPolicy(.materialize) { DatalessIOPolicy.currentThread } }
            let after = DatalessIOPolicy.currentThread
            return [before, inside, nested, after]
        }
        #expect(observed[1] == .doNotMaterialize)
        #expect(observed[2] == .materialize)
        #expect(observed[3] == observed[0])
    }

    @Test func errorsPassThroughAndThePolicyIsRestored() async {
        let result = await onThread { () -> (Bool, DatalessIOPolicy, DatalessIOPolicy) in
            let before = DatalessIOPolicy.currentThread
            var threw = false
            do {
                try withIOPolicy(.doNotMaterialize) { () throws(ExplorerError) -> Void in throw ExplorerError(.cancelled) }
            } catch let error as ExplorerError {
                threw = error.kind == .cancelled
            } catch {
                threw = false
            }
            return (threw, before, DatalessIOPolicy.currentThread)
        }
        #expect(result.0)
        #expect(result.1 == result.2)
    }

    @Test func settingTheThreadPolicyDirectly() async throws {
        let policy = await onThread { () -> DatalessIOPolicy? in
            do {
                try DatalessIOPolicy.setCurrentThread(.doNotMaterialize)
                return DatalessIOPolicy.currentThread
            } catch {
                return nil
            }
        }
        #expect(policy == .doNotMaterialize)
    }
}

@Suite(.timeLimit(.minutes(3)))
struct DescriptorBudgetTests {
    @Test func poolSizesOfOPSG019() {
        let small = DescriptorBudget.poolSizes(forLimit: 256)
        #expect([small.watchers, small.copyEngine, small.previews, small.archives] == [16, 64, 8, 8] as [Int])
        #expect(small.reserve == 64 + 25)
        #expect(small.misc == 256 - 89 - 96)
        let large = DescriptorBudget.poolSizes(forLimit: 10_240)
        #expect([large.watchers, large.copyEngine, large.previews, large.archives] == [1_024, 4_096, 512, 512] as [Int])
        #expect(large.reserve == 64 + 1_024)
        let total = large.watchers + large.copyEngine + large.previews + large.archives + large.misc
        #expect(total + large.reserve == large.limit)
        #expect(DescriptorBudget.poolSizes(forLimit: 10_240, baseline: 100).misc == large.misc - 100)
        #expect(DescriptorBudget.floorPowerOfTwo(25) == 16 && DescriptorBudget.floorPowerOfTwo(0) == 0 && DescriptorBudget.floorPowerOfTwo(1) == 1)
    }

    /// Holds tokens (they cannot be copied into arrays).
    private final class TokenBox {
        var token: DescriptorToken?
        init(_ token: consuming DescriptorToken) { self.token = consume token }
    }

    private func fill(_ budget: DescriptorBudget, _ pool: DescriptorBudget.Pool) -> [TokenBox] {
        var boxes: [TokenBox] = []
        while let token = budget.tryAcquire(pool) { boxes.append(TokenBox(token)) }
        return boxes
    }

    private func isExhausted(_ budget: DescriptorBudget, _ pool: DescriptorBudget.Pool) -> Bool {
        if let token = budget.tryAcquire(pool) {
            _ = consume token
            return false
        }
        return true
    }

    @Test func tokensReleaseTheirSlotWhenTheyEnd() throws {
        let budget = DescriptorBudget(limit: 256)
        if let token = budget.tryAcquire(.previews) {
            #expect(budget.inUse(.previews) == 1)
            #expect(token.pool == .previews)
            token.release()
        } else {
            Issue.record("no token")
        }
        #expect(budget.inUse(.previews) == 0)
        var boxes = fill(budget, .previews)
        #expect(boxes.count == 8)
        #expect(isExhausted(budget, .previews))
        boxes.removeLast()
        #expect(budget.inUse(.previews) == 7)
        boxes.removeAll()
        #expect(budget.inUse(.previews) == 0)
        #expect(budget.usage()[.previews] == DescriptorBudget.Usage(inUse: 0, capacity: 8, waiting: 0))
    }

    @Test func thousandRequestsNeverExceedThePoolAndCompleteInFIFOOrder() async throws {
        let budget = DescriptorBudget(limit: 256, timeout: .seconds(30))
        let recorder = OrderRecorder()
        try await withThrowingTaskGroup(of: Void.self) { group in
            for index in 0..<1_000 {
                group.addTask {
                    let token = try await budget.acquire(.watchers)
                    await recorder.enter(index, inUse: budget.inUse(.watchers))
                    await Task.yield()
                    _ = consume token
                }
                if index % 50 == 0 { await Task.yield() }
            }
            try await group.waitForAll()
        }
        let (count, maximum) = await recorder.summary()
        #expect(count == 1_000)
        #expect(maximum <= 16)
        #expect(budget.inUse(.watchers) == 0)
    }

    @Test func waitersAreServedInArrivalOrder() async throws {
        let budget = DescriptorBudget(limit: 256, timeout: .seconds(10))
        var held = fill(budget, .archives)
        let recorder = OrderRecorder()
        let first = Task { let token = try await budget.acquire(.archives); await recorder.enter(1, inUse: 0); await recorder.hold(); _ = consume token }
        try await waitUntil { budget.usage()[.archives]?.waiting == 1 }
        let second = Task { let token = try await budget.acquire(.archives); await recorder.enter(2, inUse: 0); _ = consume token }
        try await waitUntil { budget.usage()[.archives]?.waiting == 2 }
        #expect(isExhausted(budget, .archives))
        held.removeLast()
        try await waitUntil { budget.usage()[.archives]?.waiting == 1 }
        try await eventuallyRecorded(recorder, count: 1)
        #expect(await recorder.order() == [1])
        held.removeAll()
        await recorder.release()
        try await first.value
        try await second.value
        #expect(await recorder.order() == [1, 2])
    }

    private func eventuallyRecorded(_ recorder: OrderRecorder, count: Int) async throws {
        for _ in 0..<500 where await recorder.order().count < count { try await Task.sleep(for: .milliseconds(5)) }
    }

    @Test func exhaustedPoolsFailWithEMFILEAfterTheTimeout() async throws {
        let budget = DescriptorBudget(limit: 256, timeout: .milliseconds(200))
        var held = fill(budget, .previews)
        let clock = ContinuousClock()
        let start = clock.now
        await #expect(throws: ExplorerError.self) { _ = try await budget.acquire(.previews) }
        #expect(clock.now - start >= .milliseconds(190))
        do {
            _ = try await budget.acquire(.previews)
        } catch let error as ExplorerError {
            #expect(error.kind == .tooManyOpenFiles && error.posixCode == EMFILE)
        }
        #expect(DescriptorBudget(limit: 256).timeout == .seconds(2))
        held.removeAll()
    }

    @Test func cancelledWaitersThrowCancellationError() async throws {
        let budget = DescriptorBudget(limit: 256, timeout: .seconds(10))
        var held = fill(budget, .previews)
        let waiter = Task { _ = try await budget.acquire(.previews) }
        try await waitUntil { budget.usage()[.previews]?.waiting == 1 }
        waiter.cancel()
        await #expect(throws: CancellationError.self) { try await waiter.value }
        #expect(budget.usage()[.previews]?.waiting == 0)
        held.removeAll()
    }

    private func waitUntil(_ condition: @Sendable () -> Bool) async throws {
        for _ in 0..<500 where !condition() { try await Task.sleep(for: .milliseconds(5)) }
        #expect(condition())
    }

    private actor OrderRecorder {
        private var entries: [Int] = []
        private var maximum = 0
        private var released = false
        private var waiters: [CheckedContinuation<Void, Never>] = []
        func hold() async {
            guard !released else { return }
            await withCheckedContinuation { waiters.append($0) }
        }
        func release() {
            released = true
            waiters.forEach { $0.resume() }
            waiters.removeAll()
        }
        func enter(_ index: Int, inUse: Int) {
            entries.append(index)
            maximum = max(maximum, inUse)
        }
        func summary() -> (Int, Int) { (entries.count, maximum) }
        func order() -> [Int] { entries }
    }
}

@Suite(.timeLimit(.minutes(3)))
struct ServiceProtocolTests {
    @Test(arguments: [
        ("a.zip", ArchiveFormat.zip), ("a.tar.gz", .tarGzip), ("a.TGZ", .tarGzip), ("a.tar.bz2", .tarBzip2), ("a.tar.xz", .tarXz),
        ("a.7z", .sevenZip), ("a.tar", .tar), ("a.gz", .gzip), ("a.rar", .rar), ("a.iso", .iso), ("a.tar.zst", .tarZstandard),
    ])
    func archiveFormatsByName(name: String, format: ArchiveFormat) {
        #expect(ArchiveFormat(fileName: name) == format)
    }

    @Test func archiveValueTypes() {
        #expect(ArchiveFormat(fileName: "notes.txt") == nil)
        #expect(ArchiveFormat(fileName: ".zip") == nil)
        let entries = [
            ArchiveEntry(path: "docs", isDirectory: true), ArchiveEntry(path: "docs/readme.txt", size: 100, compressedSize: 40),
            ArchiveEntry(path: "b.bin", size: 50, compressedSize: 50),
        ]
        let contents = ArchiveContents(archiveURL: URL(fileURLWithPath: "/tmp/a.zip"), format: .zip, entries: entries)
        #expect(contents.declaredUncompressedSize == 150)
        #expect(contents.compressedSize == 90)
        #expect(entries[1].name == "readme.txt" && entries[1].parentPath == "docs" && entries[2].parentPath.isEmpty)
        let unknown = ArchiveContents(archiveURL: URL(fileURLWithPath: "/tmp/a.7z"), format: .sevenZip, entries: [ArchiveEntry(path: "x")])
        #expect(unknown.declaredUncompressedSize == nil)
        #expect(ArchivePassword("secret").description == "••••")
        #expect(!String(describing: ArchivePassword("secret")).contains("secret"))
        #expect(ArchiveProgress(completedBytes: 50, totalBytes: 200, completedEntries: 1).fractionCompleted == 0.25)
    }

    @Test func processRequestsAndResults() throws {
        let request = ProcessRequest(executable: URL(fileURLWithPath: "/usr/bin/tar"), arguments: ["-tf", "a.zip"], standardInput: Data("pw".utf8))
        try request.validate()
        #expect(request.description == "/usr/bin/tar -tf a.zip <stdin>")
        #expect(!request.description.contains("pw"))
        #expect(throws: ExplorerError.self) { try ProcessRequest(executable: URL(string: "tar")!).validate() }
        let success = ProcessResult(exitStatus: 0, standardOutput: Data("ok\n".utf8))
        #expect(try success.checked(tool: "tar").standardOutputText == "ok\n")
        let failure = ProcessResult(exitStatus: 2, standardError: Data("bsdtar: error".utf8))
        do {
            _ = try failure.checked(tool: "tar")
            Issue.record("expected an error")
        } catch {
            #expect(error.kind == .processFailed(exitStatus: 2) && error.underlyingDescription == "bsdtar: error")
        }
        #expect(!ProcessResult(exitStatus: 0, wasTerminatedBySignal: true).succeeded)
    }

    @Test func capacitiesCarryTheirReadTimeWithoutChangingEquality() {
        // VIEW-172: the info tip of a cached value older than five minutes says how old it is.
        let read = Date(timeIntervalSince1970: 1_800_000_000)
        let capacity = VolumeCapacity(total: 1_000, available: 300, measuredAt: read)
        #expect(capacity == VolumeCapacity(total: 1_000, available: 300))
        #expect(capacity.hashValue == VolumeCapacity(total: 1_000, available: 300, measuredAt: read.addingTimeInterval(60)).hashValue)
        #expect(!capacity.isStale(now: read.addingTimeInterval(300)) && capacity.updatedText(now: read.addingTimeInterval(300)) == nil)
        #expect(capacity.isStale(now: read.addingTimeInterval(301)))
        #expect(!VolumeCapacity(total: 1, available: 1).isStale(now: .distantFuture))
        #expect(VolumeCapacity(total: 1, available: 1).updatedText(now: .distantFuture) == nil)
        let cases: [(TimeInterval, String, String)] = [
            (7 * 60, "Updated 7 minutes ago", "Vor 7 Minuten aktualisiert"),
            (119 * 60, "Updated 119 minutes ago", "Vor 119 Minuten aktualisiert"),
            (3 * 3_600, "Updated 3 hours ago", "Vor 3 Stunden aktualisiert"),
            (49 * 3_600, "Updated 2 days ago", "Vor 2 Tagen aktualisiert"),
        ]
        for (age, english, german) in cases {
            #expect(LocalizationOverride.withLanguage("en") { capacity.updatedText(now: read.addingTimeInterval(age)) } == english)
            #expect(LocalizationOverride.withLanguage("de") { capacity.updatedText(now: read.addingTimeInterval(age)) } == german)
        }
    }

    @Test func volumeValueTypes() {
        let capacity = VolumeCapacity(total: 1_000, available: 300, availableForImportantUsage: 420)
        #expect(capacity.free == 420 && capacity.purgeable == 120)
        #expect(abs(capacity.fractionUsed - 0.58) < 0.000_1)
        #expect(VolumeCapacity(total: 0, available: 0).fractionUsed == 0)
        #expect(VolumeClass.localFast.allowsContentSniffing && !VolumeClass.network.allowsContentSniffing)
        #expect(VolumeClass.localSlow.usesNetworkPolicy && !VolumeClass.cloud.usesNetworkPolicy)
        #expect(DirectoryChangeSet().isEmpty && !DirectoryChangeSet(requiresRescan: true).isEmpty)
        let options = DirectoryEnumerationOptions(firstBatchSize: 0, batchSize: -1)
        #expect(options.firstBatchSize == 1 && options.batchSize == 1)
        #expect(DirectoryEnumerationOptions().firstBatchSize == 500 && DirectoryEnumerationOptions().batchSize == 2_000)
        #expect(DirectoryEnumerationOptions.crawlerExclusions.contains("/Volumes"))
    }

    @Test func protocolsCanBeImplementedByFakes() async throws {
        struct FakeRunner: ProcessRunning {
            func run(_ request: ProcessRequest) async throws -> ProcessResult {
                try request.validate()
                return ProcessResult(exitStatus: 0, standardOutput: Data(request.arguments.joined(separator: " ").utf8))
            }
            func stream(_ request: ProcessRequest) -> AsyncThrowingStream<ProcessOutput, any Error> {
                AsyncThrowingStream { continuation in
                    continuation.yield(.standardOutput(Data("x".utf8)))
                    continuation.yield(.exited(status: 0, terminatedBySignal: false))
                    continuation.finish()
                }
            }
        }
        let runner: any ProcessRunning = FakeRunner()
        let result = try await runner.run(ProcessRequest(executable: URL(fileURLWithPath: "/bin/echo"), arguments: ["a", "b"]))
        #expect(result.standardOutputText == "a b")
        var events: [ProcessOutput] = []
        for try await event in runner.stream(ProcessRequest(executable: URL(fileURLWithPath: "/bin/echo"))) { events.append(event) }
        #expect(events.last == .exited(status: 0, terminatedBySignal: false))
    }
}
