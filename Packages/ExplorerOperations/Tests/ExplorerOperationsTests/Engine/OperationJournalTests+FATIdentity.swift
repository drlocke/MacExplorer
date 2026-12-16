import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerOperations

extension OperationJournalTests {
    /// How the operation journal identifies items (OPS-G009): volumes by `volumeUUIDString`, items
    /// by inode on volumes with persistent file IDs, and on FAT and exFAT (synthesized inode
    /// numbers) by relative path, size and modification time.
    @Suite(.timeLimit(.minutes(3)))
    struct FATIdentity {
        /// No batch closes before the crash, so no source is deleted (the default 2 s interval
        /// closes one under load).
        static let oneBatch = DurabilityPolicy(maximumFiles: 100, maximumBytes: 1 << 40, maximumInterval: .seconds(600))

        static func crash(_ harness: EngineHarness, _ job: any OperationJob) async {
            do {
                _ = try await harness.run(job)
                Issue.record("the job was expected to crash")
            } catch {}
        }

        /// Rewrites a journal with every recorded inode replaced, as if the volume had handed out
        /// new synthesized inode numbers after a remount.
        static func scrambleInodes(in url: URL) throws {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            var output = Data()
            for line in try Data(contentsOf: url).split(separator: 0x0A, omittingEmptySubsequences: true) {
                var entry = try decoder.decode(JournalEntry.self, from: Data(line))
                if let identity = entry.devIno { entry.devIno = FileIdentity(device: identity.device, inode: identity.inode &+ 900_000) }
                output.append(try encoder.encode(entry))
                output.append(0x0A)
            }
            try output.write(to: url)
        }

        static func status(_ path: String) -> stat? {
            var info = stat()
            return lstat(path, &info) == 0 ? info : nil
        }

        @Test func commitRecordsMatchByInodeOrByPathSizeAndTime() throws {
            let directory = try TemporaryDirectory()
            let file = try directory.createFile("a.txt", contents: "12345")
            let info = try #require(Self.status(file.path))
            var entry = JournalEntry(.committed)
            entry.size = 5
            entry.mtimeNs = info.modificationNanoseconds
            entry.devIno = FileIdentity(device: Int64(info.st_dev), inode: UInt64(info.st_ino))
            #expect(OperationRecovery.matchesCommitted(info, entry, persistentIDs: true))
            #expect(OperationRecovery.matchesCommitted(info, entry, persistentIDs: false))
            var otherInode = entry
            otherInode.devIno = FileIdentity(device: Int64(info.st_dev), inode: UInt64(info.st_ino) + 1)
            #expect(!OperationRecovery.matchesCommitted(info, otherInode, persistentIDs: true), "persistent IDs: the inode decides")
            #expect(OperationRecovery.matchesCommitted(info, otherInode, persistentIDs: false), "FAT: inodes are not compared")
            var otherTime = otherInode
            otherTime.mtimeNs = info.modificationNanoseconds + 2_000_000_000
            #expect(!OperationRecovery.matchesCommitted(info, otherTime, persistentIDs: false), "FAT: the modification time decides")
            var otherSize = entry
            otherSize.size = 6
            #expect(!OperationRecovery.matchesCommitted(info, otherSize, persistentIDs: true))
            #expect(!OperationRecovery.matchesCommitted(info, otherSize, persistentIDs: false))
        }

        @Test func recordedPathsAreRebasedInEverySpelling() {
            // Volume roots are recorded canonically, items as the job got them (`/var/…`).
            #expect(OperationRecovery.spellings(of: "/private/var/folders/T/IMG") == ["/private/var/folders/T/IMG", "/var/folders/T/IMG"])
            #expect(OperationRecovery.spellings(of: "/tmp/IMG") == ["/tmp/IMG", "/private/tmp/IMG"])
            #expect(OperationRecovery.spellings(of: "/Volumes/USB") == ["/Volumes/USB"])
            #expect(OperationRecovery.spellings(of: "/variable/USB") == ["/variable/USB"])
        }

        @Test(.enabled(if: DiskImage.isSupported)) func onAFATImageTheJournalIdentifiesItemsByPathSizeAndModificationTime() async throws {
            let image = try await DiskImage.make(.fat32)
            let harness = try EngineHarness(durability: Self.oneBatch)
            for index in 1...3 { try harness.file("S/Photos/f\(index).txt", String(repeating: "x", count: index * 10)) }
            harness.hooks.crash(at: .readSource, matching: "f3.txt")
            await Self.crash(harness, TransferJob(mode: .move, sources: [harness.url("S/Photos")], destination: image.mountPoint, services: harness.services))
            let volume = try harness.services.volumes.capability(for: image.mountPoint)
            #expect(volume.fileSystemType == "msdos")
            #expect(!volume.supportsPersistentIDs, "FAT synthesizes inode numbers")
            #expect(volume.hasCoarseTimestamps)
            let journalURL = try #require(harness.journalFiles.first)
            let journal = try #require(harness.journals.read(journalURL))
            // The volume is identified by its UUID (it may mount elsewhere).
            let uuid = try #require(volume.uuid)
            #expect(journal.header.destination?.volumeUUID == uuid)
            #expect(journal.header.destination?.volumeRoot == volume.rootPath)
            let committed = journal.entries(.committed)
            #expect(committed.count == 2)
            for entry in committed {
                let name = try #require(entry.name)
                let folder = try #require(entry.folder)
                let path = (folder as NSString).appendingPathComponent(name) // posix-name: journal record
                let info = try #require(Self.status(path))
                // Relative path, size and modification time are recorded for every committed item.
                let relative = try #require(entry.relPath)
                #expect(relative.hasSuffix(name))
                #expect(canonicalPath(path).hasPrefix(volume.rootPath + "/"))
                #expect(entry.size == Int64(info.st_size))
                #expect(entry.mtimeNs == info.modificationNanoseconds, "the time as FAT stores it (2 s resolution)")
                #expect(entry.sourceSize != nil && entry.sourceMtimeNs != nil)
            }
            // The drive comes back at another mount point, and with new inode numbers: only the
            // volume UUID and the relative paths still lead to the copies.
            let oldRoot = volume.rootPath
            try await image.detach()
            try await image.attach(atMountPointNamed: "FATIMG 1")
            harness.services.volumes.invalidate()
            let remounted = try harness.services.volumes.capability(for: image.mountPoint)
            #expect(remounted.uuid == uuid)
            #expect(remounted.rootPath != oldRoot)
            #expect(Self.status((oldRoot as NSString).appendingPathComponent("Photos")) == nil, "the journaled paths are gone")
            try Self.scrambleInodes(in: journalURL)
            // A copy whose time changed is not the journaled one any more.
            let changed = image.url("Photos/f2.txt").path
            var times = [timespec(tv_sec: 1_600_000_000, tv_nsec: 0), timespec(tv_sec: 1_600_000_000, tv_nsec: 0)]
            #expect(utimensat(AT_FDCWD, changed, &times, 0) == 0)
            let recovery = OperationRecovery(services: harness.services)
            #expect(harness.services.volumes.rootPath(forUUID: uuid) == remounted.rootPath, "the volume is found by its UUID")
            // The journal's paths are re-based onto the new mount point.
            let rebased = recovery.remapped(try #require(harness.journals.read(journalURL)))
            #expect(rebased.header.destination.map { canonicalPath($0.path) } == remounted.rootPath)
            for entry in rebased.entries(.committed) {
                let folder = try #require(entry.folder)
                #expect(canonicalPath(folder).hasPrefix(remounted.rootPath + "/"), "\(folder)")
            }
            let operation = try #require(await recovery.scan().interrupted.first)
            #expect(operation.committedCount == 2)
            _ = try await recovery.perform(.undoMove, on: operation.id)
            #expect(Self.status(image.url("Photos/f1.txt").path) == nil,
                    "matched by relative path, size and time although its mount point and inode differ")
            #expect(Self.status(changed) != nil, "a copy whose time differs is kept")
            #expect(harness.names("S/Photos") == ["f1.txt", "f2.txt", "f3.txt"], "every source stays")
            #expect(harness.journals.journal(for: operation.id) == nil)
        }

        @Test(.enabled(if: DiskImage.isSupported)) func onAFATImageFinishMoveDeletesSourcesOfMatchingCopiesOnly() async throws {
            let image = try await DiskImage.make(.fat32)
            let harness = try EngineHarness(durability: Self.oneBatch)
            for index in 1...3 { try harness.file("S/f\(index).txt", "content \(index)") }
            harness.hooks.crash(at: .readSource, matching: "f3.txt")
            let sources = (1...3).map { harness.url("S/f\($0).txt") }
            await Self.crash(harness, TransferJob(mode: .move, sources: sources, destination: image.mountPoint, services: harness.services))
            let journalURL = try #require(harness.journalFiles.first)
            try Self.scrambleInodes(in: journalURL)
            // The copy of f2 was replaced by another file of the same size.
            let replaced = image.url("f2.txt").path
            #expect(unlink(replaced) == 0)
            try Data("content 9".utf8).write(to: URL(fileURLWithPath: replaced))
            var times = [timespec(tv_sec: 1_600_000_000, tv_nsec: 0), timespec(tv_sec: 1_600_000_000, tv_nsec: 0)]
            #expect(utimensat(AT_FDCWD, replaced, &times, 0) == 0)
            let recovery = OperationRecovery(services: harness.services)
            let operation = try #require(await recovery.scan().interrupted.first)
            _ = try await recovery.perform(.finishMove, on: operation.id)
            #expect(harness.names("S") == ["f2.txt", "f3.txt"], "only the source of the matching copy is deleted")
            #expect(Self.status(image.url("f1.txt").path) != nil)
        }
    }
}
