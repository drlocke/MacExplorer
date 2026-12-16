import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
@testable import ExplorerOperations

/// Bounded descriptors in the copy engine and descriptor exhaustion (OPS-G020, OPS-G021).
@Suite(.timeLimit(.minutes(3)))
struct DescriptorUsageTests {
    // MARK: Descriptors (OPS-G020)

    @Test func aDeepTreeNeedsABoundedNumberOfDescriptors() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        let component = "level"
        try harness.folder("A/Deep")
        try MetadataPreservationTests.deepTree(at: harness.url("A/Deep"), depth: 400, component: component)
        try harness.folder("B")
        _ = try await harness.copy(["A/Deep"], to: "B")
        #expect(MetadataPreservationTests.readDeepTree(at: harness.url("B/Deep"), depth: 400, component: component) == "deep")
        #expect(harness.hooks.peakDescriptors <= FileOperationEngine.descriptorsPerJob, "\(harness.hooks.peakDescriptors) descriptors")
        #expect(harness.hooks.openDescriptors == 0, "every descriptor is closed")
        let delete = try await harness.run(DeletePermanentlyJob(items: [harness.url("B/Deep")], services: harness.services))
        #expect(delete.failures.isEmpty && !harness.exists("B/Deep"))
    }

    @Test func aRenamedFolderUnderTheJobIsReportedAsNotFound() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.folder("A/T")
        try MetadataPreservationTests.deepTree(at: harness.url("A/T"), depth: 40, component: "d")
        try harness.folder("B")
        let outer = harness.url("A/T/d")
        let moved = harness.url("A/T/moved")
        harness.hooks.before(.readSource, matching: "bottom.txt") { _ in _ = rename(outer.path, moved.path) }
        _ = try await harness.copy(["A/T"], to: "B")
        let failure = try #require(harness.interaction.askedFailures.first)
        #expect(failure.error.kind == .notFound, "the identity check caught the change")
    }

    @Test func theCursorReopensTrimmedAncestors() throws {
        let directory = try TemporaryDirectory()
        try MetadataPreservationTests.deepTree(at: directory.url, depth: 30, component: "x")
        let hooks = IOHooks()
        let cursor = try DirectoryCursor(rootPath: directory.url.path, posix: EnginePOSIX(hooks: hooks), maximumOpen: 4)
        for _ in 0..<30 { try cursor.descend("x") }
        #expect(cursor.depth == 30)
        #expect(cursor.openCount <= 4)
        for _ in 0..<25 { cursor.ascend() }
        #expect(cursor.depth == 5)
        _ = try cursor.descriptor()
        #expect(cursor.currentPath.hasSuffix("/x/x/x/x/x"))
        #expect(cursor.openCount <= 4)
        cursor.releaseCached()
        #expect(cursor.openCount <= 2)
    }
}

/// The copy pool at the default limit of 256 descriptors (OPS-G019, OPS-G020, OPS-G022): its 64
/// slots are fewer than two full reservations of 35.
extension DescriptorUsageTests {
    @Suite(.timeLimit(.minutes(3)))
    struct ShortPool {
        /// Holds tokens of a budget until released.
        final class Holder {
            private var tokens: [HeldToken] = []

            var count: Int { tokens.count }

            func take(_ budget: DescriptorBudget, leaving free: Int) {
                while budget.inUse(.copyEngine) < budget.sizes.capacity(of: .copyEngine) - free, let token = budget.tryAcquire(.copyEngine) {
                    tokens.append(HeldToken(token))
                }
            }

            /// Returns the tokens one at a time, so that waiting jobs see them come free singly.
            func releaseOneByOne() async {
                while !tokens.isEmpty {
                    tokens.removeLast()
                    await Task.yield()
                }
            }
        }

        /// The order in which waiters got the gate.
        final class OrderLog: Sendable {
            private let entries = Mutex<[String]>([])

            var names: [String] { entries.withLock { $0 } }

            func append(_ name: String) { entries.withLock { $0.append(name) } }
        }

        @Test func theStacksFitTheReservation() {
            #expect(DirectoryCursor.maximumOpen(forAllowance: FileOperationEngine.descriptorsPerJob) == DirectoryCursor.defaultMaximumOpen)
            #expect(DirectoryCursor.maximumOpen(forAllowance: 64) == DirectoryCursor.defaultMaximumOpen)
            #expect(DirectoryCursor.maximumOpen(forAllowance: 29) == 12)
            #expect(DirectoryCursor.maximumOpen(forAllowance: FileOperationEngine.minimumDescriptorsPerJob) == 2)
            #expect(DirectoryCursor.maximumOpen(forAllowance: 0) == 2)
            #expect(FileOperationEngine.minimumDescriptorsPerJob == 9)
            // Two cursors at their cap plus one while opening, two in flight and the journal.
            let allowance = 29
            #expect(2 * (DirectoryCursor.maximumOpen(forAllowance: allowance) + 1) + 3 <= allowance)
        }

        @Test func jobsThatStartTogetherOnAnExhaustedPoolAllFinish() async throws {
            let budget = DescriptorBudget(limit: 256, timeout: .milliseconds(100))
            #expect(budget.sizes.capacity(of: .copyEngine) == 64)
            let harness = try EngineHarness(adjust: withoutClones, settings: settings { $0.files.parallelJobsPerVolume = 3 }, descriptorBudget: budget)
            for job in 0..<3 {
                for file in 0..<5 { try harness.file("Source \(job)/f\(file).txt", "\(job) \(file)") }
                try harness.folder("Target \(job)")
            }
            let recorder = UpdateRecorder(harness.engine.updates())
            // The whole pool is taken, so the three jobs start waiting at the same time.
            let holder = Holder()
            holder.take(budget, leaving: 0)
            #expect(holder.count == 64)
            var ids: [UUID] = []
            for job in 0..<3 { ids.append(await harness.submit(harness.copyJob(["Source \(job)"], to: "Target \(job)"))) }
            try await eventually(timeout: .seconds(30), "every job waits for descriptors") {
                ids.allSatisfy { id in recorder.details(of: id).contains { $0 == .waitingForDescriptors } }
            }
            // The slots come back one by one, as when other jobs end.
            await holder.releaseOneByOne()
            for id in ids {
                let outcome = try await harness.outcome(of: id)
                #expect(!outcome.wasCancelled && outcome.failures.isEmpty)
            }
            for job in 0..<3 {
                #expect(harness.names("Target \(job)/Source \(job)").count == 5, "job \(job) copied everything")
            }
            #expect(budget.inUse(.copyEngine) == 0, "every reservation is returned")
        }

        @Test func aShortReservationCollapsesTheDirectoryStacks() async throws {
            let budget = DescriptorBudget(limit: 256, timeout: .milliseconds(100))
            let harness = try EngineHarness(adjust: withoutClones, descriptorBudget: budget)
            try harness.folder("A/Deep")
            try MetadataPreservationTests.deepTree(at: harness.url("A/Deep"), depth: 120, component: "level")
            try harness.folder("B")
            // Only the minimum is free: the job starts with it instead of waiting for 35.
            let holder = Holder()
            holder.take(budget, leaving: FileOperationEngine.minimumDescriptorsPerJob)
            let id = await harness.submit(harness.copyJob(["A/Deep"], to: "B"))
            let outcome = try await harness.outcome(of: id)
            #expect(!outcome.wasCancelled && outcome.failures.isEmpty)
            #expect(MetadataPreservationTests.readDeepTree(at: harness.url("B/Deep"), depth: 120, component: "level") == "deep")
            #expect(harness.hooks.peakDescriptors <= FileOperationEngine.minimumDescriptorsPerJob, "\(harness.hooks.peakDescriptors) descriptors")
            #expect(budget.inUse(.copyEngine) == holder.count, "the job returned its reservation")
            await holder.releaseOneByOne()
        }

        /// OPS-G022 at the default limit: the copies to two images and the move from one of them
        /// run side by side (35, 20 and 9 descriptors) instead of one after the other.
        @Test func threeTransfersRunSideBySideAtTheDefaultLimit() async throws {
            let budget = DescriptorBudget(limit: 256, timeout: .milliseconds(100))
            let harness = try EngineHarness(adjust: withoutClones, settings: settings { $0.files.parallelJobsPerVolume = 3 }, descriptorBudget: budget)
            var gates: [BlockingGate] = []
            var ids: [UUID] = []
            var held: [Int] = []
            for job in 0..<3 {
                try harness.bigFile("A\(job)/file\(job).bin", size: 10_000)
                try harness.folder("B\(job)")
                let gate = BlockingGate()
                harness.hooks.before(.readSource, matching: "file\(job).bin") { _ in gate.arriveAndWait() }
                gates.append(gate)
                let before = budget.inUse(.copyEngine)
                ids.append(await harness.submit(harness.copyJob(["A\(job)/file\(job).bin"], to: "B\(job)")))
                try await eventually(timeout: .seconds(30), "job \(job) runs") { gate.hasArrived }
                held.append(budget.inUse(.copyEngine) - before)
            }
            #expect(held == [FileOperationEngine.descriptorsPerJob, 20, FileOperationEngine.minimumDescriptorsPerJob])
            #expect(budget.inUse(.copyEngine) == budget.sizes.capacity(of: .copyEngine))
            for gate in gates { gate.open() }
            for (job, id) in ids.enumerated() {
                let outcome = try await harness.outcome(of: id)
                #expect(outcome.failures.isEmpty && harness.exists("B\(job)/file\(job).bin"))
            }
            #expect(budget.inUse(.copyEngine) == 0)
        }

        @Test func theGateAdmitsInOrderAndLetsWaitersCancel() async throws {
            let gate = ReservationGate()
            #expect(gate.tryEnter())
            #expect(!gate.tryEnter())
            let order = OrderLog()
            let second = Task {
                try await gate.enter()
                order.append("second")
                gate.leave()
            }
            try await eventually(timeout: .seconds(30)) { gate.waitingCount == 1 }
            let cancelled = Task { try await gate.enter() }
            try await eventually(timeout: .seconds(30)) { gate.waitingCount == 2 }
            let third = Task {
                try await gate.enter()
                order.append("third")
                gate.leave()
            }
            try await eventually(timeout: .seconds(30)) { gate.waitingCount == 3 }
            cancelled.cancel()
            await #expect(throws: CancellationError.self) { try await cancelled.value }
            #expect(gate.waitingCount == 2)
            gate.leave()
            try await second.value
            try await third.value
            #expect(order.names == ["second", "third"])
            #expect(!gate.isHeld)
        }
    }
}
