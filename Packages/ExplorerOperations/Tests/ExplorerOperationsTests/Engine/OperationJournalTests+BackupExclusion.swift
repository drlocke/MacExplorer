import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
@testable import ExplorerOperations

extension OperationJournalTests {
    /// OPS-G011: a temp that lives longer than 60 s carries Time Machine's exclusion attribute
    /// (`com.apple.metadata:com_apple_backup_excludeItem`), so a backup taken during a long copy
    /// does not save a half-written file; the published copy does not keep it. The engine's
    /// clock is injected (``OperationServices/clock``), so the test needs no minute of waiting.
    @Suite(.timeLimit(.minutes(3)))
    struct BackupExclusion {
        /// A monotonic clock the test moves forward.
        final class TestClock: Sendable {
            private let instant = Mutex(ContinuousClock.now)

            func now() -> ContinuousClock.Instant { instant.withLock { $0 } }
            func advance(by duration: Duration) { instant.withLock { $0 = $0.advanced(by: duration) } }
        }

        /// The engine's clock for a copy: the first reading starts the temp's life, every later
        /// one is 61 s on.
        final class JumpingClock: Sendable {
            let start = ContinuousClock.now
            private let calls = Mutex(0)

            var count: Int { calls.withLock { $0 } }

            func now() -> ContinuousClock.Instant {
                let call = calls.withLock { count -> Int in
                    count += 1
                    return count
                }
                return call > 1 ? start.advanced(by: .seconds(61)) : start
            }
        }

        /// A job context whose progress reports (one per copied chunk) look at the temps in a
        /// folder: which of them carry the exclusion while they are written.
        final class ObservingContext: OperationContext, Sendable {
            let jobID = UUID()
            let folder: String
            private let excluded = Mutex<Set<String>>([])
            private let reports = Mutex(0)

            init(observing folder: URL) {
                self.folder = folder.path
            }

            var excludedTemps: Set<String> { excluded.withLock { $0 } }
            var reportCount: Int { reports.withLock { $0 } }

            func report(_ progress: OperationProgress) {
                reports.withLock { $0 += 1 }
                let names = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
                let found = names.filter { name in
                    TemporaryNames.isTemporaryName(name) && BackupExclusion.exclusion(atPath: folder + "/" + name) != nil // posix-name: readdir name
                }
                excluded.withLock { $0.formUnion(found) }
            }

            func checkpoint() async throws {}
            func resolve(_ conflict: FileConflict) async throws -> ConflictResolution { .skip }
            func recover(from failure: OperationFailure) async throws -> ErrorRecovery { .skip }
            func performAsAdministrator(_ description: String, _ body: @Sendable () async throws -> Void) async throws {
                throw ExplorerError(.cancelled)
            }
        }

        static func exclusion(of descriptor: Int32) -> Data? {
            let size = fgetxattr(descriptor, FileCopier.backupExclusionAttribute, nil, 0, 0, 0)
            guard size >= 0 else { return nil }
            var data = Data(count: size)
            let read = data.withUnsafeMutableBytes { fgetxattr(descriptor, FileCopier.backupExclusionAttribute, $0.baseAddress, size, 0, 0) }
            return read == size ? data : nil
        }

        static func exclusion(atPath path: String) -> Data? {
            let descriptor = open(path, O_RDONLY | O_CLOEXEC)
            guard descriptor >= 0 else { return nil }
            defer { close(descriptor) }
            return exclusion(of: descriptor)
        }

        @Test func aTempIsExcludedOnlyAfterSixtySeconds() throws {
            let directory = try TemporaryDirectory()
            let temp = try directory.createFile(".mx-TEST2345-ABCDEF.tmp", contents: "partial")
            let descriptor = open(temp.path, O_RDWR | O_CLOEXEC)
            #expect(descriptor >= 0)
            defer { close(descriptor) }
            let clock = TestClock()
            let box = CopyfileCallbackBox(context: WriterTestContext(), destination: descriptor, clock: { clock.now() }) { _ in }
            box.excludeFromBackupIfOld()
            #expect(Self.exclusion(of: descriptor) == nil, "a new temp is not excluded")
            clock.advance(by: .seconds(59))
            box.excludeFromBackupIfOld()
            #expect(Self.exclusion(of: descriptor) == nil, "59 s are not enough")
            #expect(!box.isExcludedFromBackup)
            clock.advance(by: .seconds(2))
            box.excludeFromBackupIfOld()
            #expect(box.isExcludedFromBackup)
            #expect(Self.exclusion(of: descriptor) == FileCopier.backupExclusionValue)
            // The value is the binary property list string Time Machine writes.
            let value = try PropertyListSerialization.propertyList(from: FileCopier.backupExclusionValue, format: nil) as? String
            #expect(value == "com.apple.backupd")
        }

        @Test func aLongCopysTempIsExcludedWhileItIsWritten() throws {
            let harness = try EngineHarness(adjust: withoutClones)
            try harness.bigFile("A/large.bin", size: 32 << 20)
            let destination = try harness.folder("B")
            let clock = JumpingClock()
            var services = harness.services
            services.clock = { clock.now() }
            let context = ObservingContext(observing: destination)
            let runtime = JobRuntime(context: context, services: services, kind: .copy, initial: OperationProgress(kind: .copy, startedAt: Date()))
            let copier = FileCopier(runtime: runtime)
            let source = open(harness.url("A").path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
            let target = open(destination.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
            defer {
                close(source)
                close(target)
            }
            let temp = try copier.copyToTemp(sourceDirectory: source, name: "large.bin", destinationDirectory: target,
                                             destinationFolder: destination.path, options: CopyOptions(), progressBase: 0)
            #expect(context.reportCount > 2, "copyfile reported every chunk")
            #expect(context.excludedTemps == [temp.tempName], "the temp carried the exclusion while it was written")
            // The finished temp does not keep it: the source was not excluded.
            #expect(Self.exclusion(of: temp.descriptor.fd) == nil)
            #expect(temp.size == 32 << 20)
            copier.discard(temp, in: target, folder: destination.path)
        }

        @Test func aQuickCopyIsNeverExcluded() async throws {
            let harness = try EngineHarness(adjust: withoutClones)
            try harness.bigFile("A/large.bin", size: 32 << 20)
            let destination = try harness.folder("B")
            let context = ObservingContext(observing: destination)
            let runtime = JobRuntime(context: context, services: harness.services, kind: .copy, initial: OperationProgress(kind: .copy, startedAt: Date()))
            let copier = FileCopier(runtime: runtime)
            let source = open(harness.url("A").path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
            let target = open(destination.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
            defer {
                close(source)
                close(target)
            }
            let temp = try copier.copyToTemp(sourceDirectory: source, name: "large.bin", destinationDirectory: target,
                                             destinationFolder: destination.path, options: CopyOptions(), progressBase: 0)
            #expect(context.reportCount > 2)
            #expect(context.excludedTemps.isEmpty, "the real clock: far less than a minute")
            copier.discard(temp, in: target, folder: destination.path)
            // Through the engine the published copy carries nothing either.
            let outcome = try await harness.copy(["A/large.bin"], to: "B")
            #expect(outcome.failures.isEmpty)
            #expect(Self.exclusion(atPath: harness.url("B/large.bin").path) == nil)
        }

        @Test func aSourceThatIsExcludedKeepsItsExclusion() async throws {
            let harness = try EngineHarness(adjust: withoutClones)
            let source = try harness.bigFile("A/excluded.bin", size: 8 << 20)
            let value = FileCopier.backupExclusionValue
            #expect(value.withUnsafeBytes { setxattr(source.path, FileCopier.backupExclusionAttribute, $0.baseAddress, value.count, 0, 0) } == 0)
            try harness.folder("B")
            let clock = JumpingClock()
            harness.rebuild { $0.clock = { clock.now() } }
            _ = try await harness.copy(["A/excluded.bin"], to: "B")
            #expect(clock.count >= 2, "the temp lived for more than a minute")
            #expect(Self.exclusion(atPath: harness.url("B/excluded.bin").path) == value)
        }
    }
}
