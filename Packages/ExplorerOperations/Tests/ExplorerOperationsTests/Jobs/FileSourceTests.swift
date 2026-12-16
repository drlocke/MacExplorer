import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
import UniformTypeIdentifiers
@testable import ExplorerOperations

/// A camera or phone whose items come from a table (OPS-121, DEV-031).
final class FakeCamera: VirtualFileSource {
    struct Entry: Sendable {
        var item: VirtualSourceItem
        var data: Data
        /// Delivers only this many bytes (an interrupted transfer).
        var delivered: Int?
        /// The stream fails after the first chunk.
        var fails = false
        /// The stream waits here after the first chunk.
        var gate: AsyncGate?
    }

    let name = "iPhone"
    private let entries: [Entry]
    private let deletions = Mutex<[String]>([])

    init(_ entries: [Entry]) {
        self.entries = entries
    }

    var deleted: [String] { deletions.withLock { $0 } }

    func items() async throws -> [VirtualSourceItem] { entries.map(\.item) }

    func contents(of item: VirtualSourceItem) -> AsyncThrowingStream<Data, any Error> {
        let entry = entries.first { $0.item.id == item.id }
        return AsyncThrowingStream { continuation in
            guard let entry else {
                continuation.finish(throwing: ExplorerError(.notFound))
                return
            }
            let task = Task {
                let data = entry.data.prefix(entry.delivered ?? entry.data.count)
                let chunkSize = max(1, data.count / 4)
                var offset = data.startIndex
                var first = true
                while offset < data.endIndex {
                    let end = min(offset + chunkSize, data.endIndex)
                    continuation.yield(Data(data[offset..<end]))
                    offset = end
                    if first {
                        first = false
                        if entry.fails {
                            continuation.finish(throwing: ExplorerError(.readFailed, underlyingDescription: "the device went away"))
                            return
                        }
                        await entry.gate?.wait()
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    func delete(_ item: VirtualSourceItem) async throws {
        deletions.withLock { $0.append(item.id) }
    }
}

/// Stream-based sources (cameras, phones) written into real files with conflicts, progress and
/// cancellation (OPS-121, DEV-031).
@Suite(.timeLimit(.minutes(3)))
struct FileSourceTests {
    static func item(_ id: String, _ name: String, bytes: Int, taken: Date? = nil, created: Date? = nil) -> FakeCamera.Entry {
        let data = Data((0..<bytes).map { UInt8(truncatingIfNeeded: $0 &* 7 &+ 3) })
        return FakeCamera.Entry(item: VirtualSourceItem(id: id, name: name, size: Int64(bytes), dateCreated: created, dateTaken: taken), data: data)
    }

    // MARK: Devices

    @Test func aDeviceImportStreamsIntoFiles() async throws {
        let harness = try EngineHarness()
        try harness.folder("Pictures")
        let photo = Self.item("1", "IMG_1.jpg", bytes: 10_000, taken: ImportJobTests.date(2024, 5, 17))
        let video = Self.item("2", "IMG_2.mov", bytes: 3, created: ImportJobTests.date(2024, 6, 1))
        let camera = FakeCamera([photo, video])
        let job = ImportJob(source: .device(camera), destination: harness.url("Pictures"), services: harness.services)
        #expect(job.initialProgress.sourceName == "iPhone")
        let outcome = try await harness.run(job)
        #expect(harness.listing("Pictures") == ["2024-05/", "2024-05/IMG_1.jpg", "2024-06/", "2024-06/IMG_2.mov"], "no temps are left")
        #expect(try Data(contentsOf: harness.url("Pictures/2024-05/IMG_1.jpg")) == photo.data)
        #expect(try Data(contentsOf: harness.url("Pictures/2024-06/IMG_2.mov")) == video.data)
        let modified = try harness.url("Pictures/2024-05/IMG_1.jpg").resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        #expect(modified == ImportJobTests.date(2024, 5, 17), "the file carries the date taken")
        #expect(harness.flags("Pictures/2024-05/IMG_1.jpg") & UInt32(UF_HIDDEN) == 0)
        #expect(outcome.createdItems.map(\.lastPathComponent) == ["IMG_1.jpg", "IMG_2.mov"])
        #expect(outcome.undo?.items.count == 2)
        #expect(camera.deleted.isEmpty)
        #expect(harness.journalFiles.isEmpty, "a completed import leaves no journal")
    }

    @Test func aDeviceImportSkipsItemsImportedBefore() async throws {
        let harness = try EngineHarness()
        try harness.folder("Pictures")
        let camera = FakeCamera([Self.item("1", "IMG_1.jpg", bytes: 100, taken: ImportJobTests.date(2024, 5, 17))])
        let job = ImportJob(source: .device(camera), destination: harness.url("Pictures"), subfolders: .dateTaken, services: harness.services)
        _ = try await harness.run(job)
        #expect(harness.listing("Pictures") == ["2024-05-17/", "2024-05-17/IMG_1.jpg"])
        let again = try await harness.run(job)
        #expect(again.createdItems.isEmpty)
        #expect(again.skippedItems == [harness.url("Pictures/2024-05-17/IMG_1.jpg")])
        #expect(harness.names("Pictures/2024-05-17") == ["IMG_1.jpg"])
    }

    @Test func aDifferentItemOfTheSameNameIsKeptBoth() async throws {
        let harness = try EngineHarness()
        try harness.file("Pictures/IMG_1.jpg", "another picture")
        let camera = FakeCamera([Self.item("1", "IMG_1.jpg", bytes: 100, taken: ImportJobTests.date(2024, 5, 17))])
        let outcome = try await harness.run(ImportJob(source: .device(camera), destination: harness.url("Pictures"), subfolders: .none, services: harness.services))
        #expect(harness.names("Pictures") == ["IMG_1 (2).jpg", "IMG_1.jpg"])
        #expect(harness.contents("Pictures/IMG_1.jpg") == "another picture")
        #expect(outcome.createdItems == [harness.url("Pictures/IMG_1 (2).jpg")])
    }

    @Test func deleteFromDeviceAfterImportOnlyDeletesWhatArrived() async throws {
        let harness = try EngineHarness()
        try harness.folder("Pictures")
        var broken = Self.item("2", "IMG_2.jpg", bytes: 100, taken: ImportJobTests.date(2024, 5, 17))
        broken.fails = true
        let camera = FakeCamera([Self.item("1", "IMG_1.jpg", bytes: 100, taken: ImportJobTests.date(2024, 5, 17)), broken])
        let outcome = try await harness.run(ImportJob(source: .device(camera), destination: harness.url("Pictures"), subfolders: .none,
                                                      deletesAfterImport: true, services: harness.services))
        #expect(camera.deleted == ["1"])
        #expect(harness.names("Pictures") == ["IMG_1.jpg"])
        #expect(outcome.failures.count == 1)
        #expect(harness.interaction.askedFailures.first?.error.kind == .readFailed)
        #expect(outcome.skippedItems == [harness.url("Pictures/IMG_2.jpg")])
    }

    @Test func anIncompleteItemIsNeverPublished() async throws {
        let harness = try EngineHarness()
        try harness.folder("Pictures")
        var short = Self.item("1", "IMG_1.jpg", bytes: 1_000, taken: ImportJobTests.date(2024, 5, 17))
        short.delivered = 400
        let camera = FakeCamera([short, Self.item("2", "IMG_2.jpg", bytes: 10, taken: ImportJobTests.date(2024, 5, 17))])
        let outcome = try await harness.run(ImportJob(source: .device(camera), destination: harness.url("Pictures"), subfolders: .none, services: harness.services))
        #expect(harness.listing("Pictures") == ["IMG_2.jpg"], "the partial item and its temp are gone")
        let failure = try #require(harness.interaction.askedFailures.first)
        #expect(failure.error.kind == .readFailed)
        #expect(failure.item?.lastPathComponent == "IMG_1.jpg")
        #expect(outcome.createdItems.map(\.lastPathComponent) == ["IMG_2.jpg"])
    }

    @Test func cancellingADeviceImportLeavesNoTemp() async throws {
        let harness = try EngineHarness()
        try harness.folder("Pictures")
        let gate = AsyncGate()
        var slow = Self.item("2", "IMG_2.jpg", bytes: 1_000, taken: ImportJobTests.date(2024, 5, 17))
        slow.gate = gate
        let camera = FakeCamera([Self.item("1", "IMG_1.jpg", bytes: 10, taken: ImportJobTests.date(2024, 5, 17)), slow])
        let id = await harness.submit(ImportJob(source: .device(camera), destination: harness.url("Pictures"), subfolders: .none,
                                                deletesAfterImport: true, services: harness.services))
        try await eventually(timeout: .seconds(30)) { gate.hasArrived }
        await harness.engine.cancel(id)
        let outcome = try await harness.outcome(of: id)
        gate.open()
        #expect(outcome.wasCancelled)
        #expect(harness.listing("Pictures") == ["IMG_1.jpg"], "the finished item stays, the one in flight is discarded")
        #expect(outcome.createdItems.map(\.lastPathComponent) == ["IMG_1.jpg"])
        #expect(camera.deleted.isEmpty, "a cancelled import deletes nothing from the device")
        #expect(outcome.undo?.items.count == 1)
    }
}
