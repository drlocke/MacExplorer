import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
@testable import ExplorerOperations

extension FileOperationEngineTests {
    /// Progress visible to other apps (OPS-051): the real ``SystemFileProgressPublisher`` publishes
    /// a `Progress` of kind `.file` per arriving top-level item, which a subscriber for the
    /// destination folder receives (as Finder does); it is unpublished at the end, and cancelling
    /// the subscriber's proxy cancels the MacExplorer job.
    @Suite(.timeLimit(.minutes(5)))
    struct PublishedProgress {
        /// The bound for deliveries between publisher and subscriber. They arrive within 0.2 s when
        /// the suite runs alone but took 4–8 s while the whole package ran in parallel.
        static let delivery: Duration = .seconds(60)

        /// A `Progress.addSubscriber(forFileURL:)` subscription that records what it receives.
        final class Subscription: @unchecked Sendable {
            struct Seen: Sendable, Equatable {
                var fileURL: URL?
                var kind: String?
                var fileOperationKind: String?
                var totalUnitCount: Int64
                var isCancellable: Bool
            }

            // Guarded by `lock`; the publishing handler runs on a system thread.
            private let lock = NSLock()
            private var seenValues: [Seen] = []
            private var proxies: [Progress] = []
            private var unpublishedCount = 0
            private var token: Any?

            init(folder: URL) {
                token = Self.subscribe(folder, recorder: self)
            }

            deinit {
                if let token { Progress.removeSubscriber(token) }
            }

            var seen: [Seen] { lock.withLock { seenValues } }
            var unpublished: Int { lock.withLock { unpublishedCount } }

            /// Cancels the first received progress like Finder's cancel button.
            func cancelFirst() {
                let proxy = lock.withLock { proxies.first }
                proxy?.cancel()
            }

            fileprivate func received(_ progress: Progress) {
                let url = progress.fileURL ?? progress.userInfo[.fileURLKey] as? URL
                let operation = progress.fileOperationKind ?? progress.userInfo[.fileOperationKindKey] as? Progress.FileOperationKind
                let seen = Seen(fileURL: url, kind: progress.kind?.rawValue, fileOperationKind: operation?.rawValue,
                                totalUnitCount: progress.totalUnitCount, isCancellable: progress.isCancellable)
                lock.withLock {
                    seenValues.append(seen)
                    proxies.append(progress)
                }
            }

            fileprivate func ended() {
                lock.withLock { unpublishedCount += 1 }
            }

            /// The handler is built in a nonisolated context with explicit `@Sendable` (it is called
            /// on a system thread).
            private nonisolated static func subscribe(_ folder: URL, recorder: Subscription) -> Any {
                Progress.addSubscriber(forFileURL: folder) { @Sendable progress in
                    recorder.received(progress)
                    return { @Sendable in recorder.ended() }
                }
            }
        }

        /// The real publisher; it only observes when a publication's cancellation handler ran.
        final class ObservedPublisher: FileProgressPublishing {
            let base = SystemFileProgressPublisher()
            private let cancels = Mutex(0)

            var cancelCount: Int { cancels.withLock { $0 } }

            func publish(fileURL: URL, totalBytes: Int64, isMove: Bool, cancel: @escaping @Sendable () -> Void) -> any PublishedFileProgress {
                base.publish(fileURL: fileURL, totalBytes: totalBytes, isMove: isMove) { [weak self] in
                    self?.cancels.withLock { $0 += 1 }
                    cancel()
                }
            }
        }

        static func harness(publisher: ObservedPublisher = ObservedPublisher()) throws -> EngineHarness {
            let harness = try EngineHarness(adjust: withoutClones)
            harness.rebuild { $0.progressPublisher = publisher }
            return harness
        }

        static func sameFile(_ lhs: URL?, _ rhs: URL) -> Bool {
            guard let lhs else { return false }
            return TrashLedger.canonicalPath(lhs.path) == TrashLedger.canonicalPath(rhs.path)
        }

        @Test func aCopyPublishesACopyingFileProgressAndUnpublishesItAtTheEnd() async throws {
            let harness = try Self.harness()
            try harness.bigFile("A/a.bin", size: 200_000)
            let destination = try harness.folder("B")
            let subscription = Subscription(folder: destination.standardizedFileURL)
            let gate = BlockingGate()
            harness.hooks.before(.readSource, matching: "a.bin") { _ in gate.arriveAndWait() }
            let id = await harness.submit(harness.copyJob(["A/a.bin"], to: "B"))
            try await eventually(timeout: .seconds(30)) { gate.hasArrived }
            try await eventually(timeout: Self.delivery) { !subscription.seen.isEmpty }
            let seen = try #require(subscription.seen.first)
            #expect(Self.sameFile(seen.fileURL, harness.url("B/a.bin")), "the arriving item is the progress's file URL")
            #expect(seen.kind == ProgressKind.file.rawValue)
            #expect(seen.fileOperationKind == Progress.FileOperationKind.copying.rawValue)
            #expect(seen.totalUnitCount == 200_000)
            #expect(seen.isCancellable, "Finder shows a cancel button")
            #expect(subscription.unpublished == 0, "still published while the copy runs")
            gate.open()
            let outcome = try await harness.outcome(of: id)
            #expect(!outcome.wasCancelled)
            #expect(harness.exists("B/a.bin"))
            try await eventually(timeout: Self.delivery) { subscription.unpublished == 1 }
        }

        @Test func aMovePublishesAMovingFileProgress() async throws {
            let harness = try Self.harness()
            try harness.bigFile("A/m.bin", size: 50_000)
            let destination = try harness.folder("B")
            let subscription = Subscription(folder: destination.standardizedFileURL)
            let gate = BlockingGate()
            for call in [IOCall.renameExclusive, .rename, .clone] {
                harness.hooks.before(call, matching: "m.bin") { _ in gate.arriveAndWait() }
            }
            let id = await harness.submit(harness.moveJob(["A/m.bin"], to: "B"))
            try await eventually(timeout: Self.delivery) { !subscription.seen.isEmpty }
            let seen = try #require(subscription.seen.first)
            #expect(seen.kind == ProgressKind.file.rawValue)
            #expect(seen.fileOperationKind == SystemFileProgressPublisher.movingKind.rawValue)
            #expect(Self.sameFile(seen.fileURL, harness.url("B/m.bin")))
            gate.open()
            _ = try await harness.outcome(of: id)
            #expect(harness.exists("B/m.bin") && !harness.exists("A/m.bin"))
            try await eventually(timeout: Self.delivery) { subscription.unpublished == 1 }
        }

        @Test func cancellingThePublishedProgressCancelsTheJob() async throws {
            let publisher = ObservedPublisher()
            let harness = try Self.harness(publisher: publisher)
            try harness.bigFile("A/a.bin", size: 100_000)
            try harness.bigFile("A/b.bin", size: 100_000)
            let destination = try harness.folder("B")
            let subscription = Subscription(folder: destination.standardizedFileURL)
            let gate = BlockingGate()
            harness.hooks.before(.readSource, matching: "a.bin") { _ in gate.arriveAndWait() }
            let id = await harness.submit(harness.copyJob(["A/a.bin", "A/b.bin"], to: "B"))
            try await eventually(timeout: .seconds(30)) { gate.hasArrived }
            try await eventually(timeout: Self.delivery) { !subscription.seen.isEmpty }
            // Finder's cancel button on the arriving item reaches the publisher's cancellationHandler.
            subscription.cancelFirst()
            try await eventually(timeout: Self.delivery) { publisher.cancelCount == 1 }
            gate.open()
            let outcome = try await harness.outcome(of: id)
            #expect(outcome.wasCancelled)
            #expect(!harness.exists("B/b.bin"), "the job stopped before the second item")
            try await eventually(timeout: Self.delivery) { subscription.unpublished == subscription.seen.count }
        }
    }
}
