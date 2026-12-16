import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
@testable import ExplorerOperations

extension CrashSafetyTests {
    /// OPS-G005, cloud destinations: a copy into iCloud Drive or a File Provider domain writes
    /// its temps in the item replacement directory (`FileManager.url(for: .itemReplacementDirectory,
    /// …, appropriateFor: destination)`, same volume, outside the synced tree) and publishes them
    /// as a coordinated write (`NSFileCoordinator`, `.forReplacing`), so the provider never syncs
    /// a half-written file. The domains are folders of a temporary home: its
    /// `Library/CloudStorage/TestProvider-alex@example.com` (a File Provider test domain, as the
    /// system lays them out) and `Library/Mobile Documents/com~apple~CloudDocs`; the cloud facts
    /// come from the production ``SystemUbiquityInfo`` and the replacement directory from the
    /// production ``OperationServices/systemReplacementDirectory``.
    @Suite(.timeLimit(.minutes(3)))
    struct CloudDestination {
        static let fileProviderDomain = "Home/Library/CloudStorage/TestProvider-alex@example.com"
        static let iCloudDrive = "Home/Library/Mobile Documents/com~apple~CloudDocs"

        /// Records the item replacement directories the engine asks the system for.
        final class ReplacementDirectories: Sendable {
            private let state = Mutex<(asked: [String], made: [String])>(([], []))
            private let make: @Sendable (URL) throws -> URL

            init(make: @escaping @Sendable (URL) throws -> URL = OperationServices.systemReplacementDirectory) {
                self.make = make
            }

            var asked: [String] { state.withLock { $0.asked } }
            var made: [String] { state.withLock { $0.made } }

            func directory(for folder: URL) throws -> URL {
                state.withLock { $0.asked.append(CloudDestination.canonical(folder.path)) }
                let url = try make(folder)
                state.withLock { $0.made.append(CloudDestination.canonical(url.path)) }
                return url
            }
        }

        /// What the destination and the staging folder held each time the engine was about to
        /// create or write something.
        final class Observations: Sendable {
            struct Sample: Sendable {
                var destinationTemps: [String]
                var stagingTemps: [String]
                /// `nil` before the staging folder exists.
                var stagingIsOnTheDestinationVolume: Bool?
            }

            private let samples = Mutex<[Sample]>([])

            var all: [Sample] { samples.withLock { $0 } }

            func record(destination: URL, staging: String?) {
                let destinationTemps = Self.temps(in: destination.path)
                let stagingTemps = staging.map { Self.temps(in: $0) } ?? []
                var destinationInfo = stat()
                var stagingInfo = stat()
                let sameVolume = staging.map { stat(destination.path, &destinationInfo) == 0 && stat($0, &stagingInfo) == 0
                    && destinationInfo.st_dev == stagingInfo.st_dev }
                samples.withLock { $0.append(Sample(destinationTemps: destinationTemps, stagingTemps: stagingTemps, stagingIsOnTheDestinationVolume: sameVolume)) }
            }

            static func temps(in folder: String) -> [String] {
                ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).filter { TemporaryNames.isTemporaryName($0) }
            }
        }

        /// A file presenter of the destination folder, as the File Provider of a domain is one:
        /// it learns about coordinated writes of new items.
        final class FolderPresenter: NSObject, NSFilePresenter, @unchecked Sendable {
            let presentedItemURL: URL?
            let presentedItemOperationQueue: OperationQueue
            private let reported = Mutex<[String]>([])

            init(folder: URL) {
                presentedItemURL = folder
                let queue = OperationQueue()
                queue.maxConcurrentOperationCount = 1
                presentedItemOperationQueue = queue
            }

            var reportedItems: [String] { reported.withLock { $0 } }

            func presentedSubitemDidChange(at url: URL) { reported.withLock { $0.append(url.lastPathComponent) } }
            func presentedSubitemDidAppear(at url: URL) { reported.withLock { $0.append(url.lastPathComponent) } }
        }

        static func canonical(_ path: String) -> String {
            guard let resolved = realpath(path, nil) else { return path }
            defer { free(resolved) }
            return String(cString: resolved)
        }

        /// A harness whose cloud facts come from the file system and whose home folder lies in
        /// the temporary directory.
        static func harness(adjust: @escaping @Sendable (inout VolumeCapability) -> Void = withoutClones,
                            directories: ReplacementDirectories = ReplacementDirectories()) throws -> EngineHarness {
            let harness = try EngineHarness(adjust: adjust)
            let home = harness.services.homeDirectory
            harness.rebuild { services in
                services.ubiquity = SystemUbiquityInfo(homeDirectory: home, isSyncedHomeFolder: { _ in false })
                services.replacementDirectory = { try directories.directory(for: $0) }
            }
            return harness
        }

        /// Samples the destination and the staging folder before every create and write call.
        static func observe(_ harness: EngineHarness, destination: URL, directories: ReplacementDirectories) -> Observations {
            let observations = Observations()
            for call in [IOCall.create, .write] {
                harness.hooks.before(call, once: false) { _ in
                    observations.record(destination: destination, staging: directories.made.first)
                }
            }
            return observations
        }

        // MARK: Where the temp lives

        @Test(arguments: [CloudDestination.fileProviderDomain, CloudDestination.iCloudDrive])
        func aCopyIntoACloudDomainWritesItsTempOutsideTheSyncedFolder(domain: String) async throws {
            let directories = ReplacementDirectories()
            let harness = try Self.harness(directories: directories)
            try harness.bigFile("A/report.bin", size: 2_000_000)
            let destination = try harness.folder(domain + "/Docs")
            let observations = Self.observe(harness, destination: destination, directories: directories)
            let outcome = try await harness.copy(["A/report.bin"], to: domain + "/Docs")
            #expect(outcome.failures.isEmpty)
            #expect(try Data(contentsOf: harness.url(domain + "/Docs/report.bin")) == Data(contentsOf: harness.url("A/report.bin")))
            // The system's item replacement directory for the destination, outside the domain.
            #expect(directories.asked == [Self.canonical(destination.path)])
            let staging = try #require(directories.made.first)
            #expect(!staging.hasPrefix(Self.canonical(harness.url("Home/Library").path)), "outside the synced tree")
            // While the data was written, the temp was there and never in the synced folder.
            let writes = observations.all
            #expect(!writes.isEmpty)
            #expect(writes.allSatisfy { $0.destinationTemps.isEmpty }, "no temp in the synced folder at any time")
            #expect(writes.contains { $0.stagingTemps.count == 1 })
            let volumes = writes.compactMap(\.stagingIsOnTheDestinationVolume)
            #expect(!volumes.isEmpty && volumes.allSatisfy { $0 }, "same volume: publishing is a rename")
            // Published, and nothing left behind on either side.
            #expect(CrashSafetyTests.leftovers(harness, domain + "/Docs").isEmpty)
            #expect(harness.names(domain + "/Docs") == ["report.bin"])
            #expect(!FileManager.default.fileExists(atPath: staging), "the job removes its staging folder")
            #expect(harness.journalFiles.isEmpty)
        }

        @Test func aLocalDestinationKeepsItsTempBesideTheFinalName() async throws {
            let directories = ReplacementDirectories()
            let harness = try Self.harness(directories: directories)
            try harness.bigFile("A/report.bin", size: 500_000)
            let destination = try harness.folder("B")
            let observations = Self.observe(harness, destination: destination, directories: directories)
            _ = try await harness.copy(["A/report.bin"], to: "B")
            #expect(directories.asked.isEmpty, "no replacement directory outside cloud domains")
            #expect(observations.all.contains { $0.destinationTemps.count == 1 })
            #expect(harness.names("B") == ["report.bin"])
        }

        @Test func aMoveWithinTheVolumeIntoACloudDomainIsARename() async throws {
            let directories = ReplacementDirectories()
            let harness = try Self.harness(directories: directories)
            try harness.file("A/notes.txt", "notes")
            let inode = harness.inode("A/notes.txt")
            try harness.folder(Self.fileProviderDomain)
            _ = try await harness.move(["A/notes.txt"], to: Self.fileProviderDomain)
            #expect(harness.contents(Self.fileProviderDomain + "/notes.txt") == "notes")
            #expect(harness.inode(Self.fileProviderDomain + "/notes.txt") == inode)
            #expect(directories.asked.isEmpty, "a rename writes no temp")
        }

        @Test func foldersPackagesAndLinksAreStagedToo() async throws {
            let directories = ReplacementDirectories()
            let harness = try Self.harness(directories: directories)
            try harness.file("A/Project/readme.txt", "readme")
            try harness.file("A/Project/Sub/data.txt", "data")
            try harness.file("A/Project/Doc.rtfd/TXT.rtf", "rich")
            try harness.file("A/Project/Doc.rtfd/image.png", "png")
            #expect(symlink("readme.txt", harness.url("A/Project/link").path) == 0)
            let destination = try harness.folder(Self.fileProviderDomain)
            let observations = Observations()
            // Every create and write inside the copied tree, wherever it happens.
            for call in [IOCall.create, .write] {
                harness.hooks.before(call, once: false) { _ in
                    for folder in ["", "/Project", "/Project/Sub"] {
                        observations.record(destination: destination.appending(path: folder), staging: directories.made.first)
                    }
                }
            }
            let outcome = try await harness.copy(["A/Project"], to: Self.fileProviderDomain)
            #expect(outcome.failures.isEmpty)
            let copied = Self.fileProviderDomain + "/Project"
            #expect(harness.contents(copied + "/readme.txt") == "readme")
            #expect(harness.contents(copied + "/Sub/data.txt") == "data")
            #expect(harness.contents(copied + "/Doc.rtfd/TXT.rtf") == "rich")
            #expect(harness.contents(copied + "/Doc.rtfd/image.png") == "png")
            var info = stat()
            #expect(lstat(harness.url(copied + "/link").path, &info) == 0 && (info.st_mode & S_IFMT) == S_IFLNK)
            #expect(observations.all.allSatisfy { $0.destinationTemps.isEmpty }, "no temp in the synced folders at any time")
            #expect(observations.all.contains { !$0.stagingTemps.isEmpty }, "the files, the package and the link were staged")
            #expect(directories.asked.count == 1, "one staging folder per volume and job")
            #expect(harness.listing(copied).allSatisfy { !TemporaryNames.isTemporaryName(($0 as NSString).lastPathComponent) })
        }

        // MARK: Coordinated publishing

        @Test func theProvidersFilePresenterLearnsAboutTheNewItem() async throws {
            let harness = try Self.harness()
            try harness.file("A/report.txt", "report")
            let destination = try harness.folder(Self.fileProviderDomain + "/Docs")
            let presenter = FolderPresenter(folder: destination)
            NSFileCoordinator.addFilePresenter(presenter)
            defer { NSFileCoordinator.removeFilePresenter(presenter) }
            _ = try await harness.copy(["A/report.txt"], to: Self.fileProviderDomain + "/Docs")
            #expect(harness.contents(Self.fileProviderDomain + "/Docs/report.txt") == "report")
            try await eventually(timeout: .seconds(30)) { presenter.reportedItems.contains("report.txt") }
            #expect(!presenter.reportedItems.contains { TemporaryNames.isTemporaryName($0) }, "the presenter never hears of the temp")
        }

        // MARK: Replace, kill and cancel

        @Test func replacingSwapsTheStagedTempIntoPlaceAndTrashesTheOriginal() async throws {
            let directories = ReplacementDirectories()
            let harness = try Self.harness(directories: directories)
            try harness.file("A/x.txt", "new content")
            try harness.file(Self.fileProviderDomain + "/x.txt", "old")
            harness.interaction.resolveAll(.replace)
            harness.hooks.clearEvents()
            let outcome = try await harness.copy(["A/x.txt"], to: Self.fileProviderDomain)
            #expect(harness.contents(Self.fileProviderDomain + "/x.txt") == "new content")
            #expect(harness.names("Trash") == ["x.txt"])
            #expect(harness.contents("Trash/x.txt") == "old", "the original is never lost")
            #expect(!harness.hooks.events(of: .renameSwap).isEmpty, "APFS swaps across the two folders")
            #expect(harness.names(Self.fileProviderDomain) == ["x.txt"])
            #expect(outcome.undo?.items.first?.replacedOriginal?.path == harness.url(Self.fileProviderDomain + "/x.txt").path)
            #expect(directories.made.allSatisfy { !FileManager.default.fileExists(atPath: $0) })
        }

        @Test func replacingWithoutSwapUsesTheBackupMethodInTheDestination() async throws {
            let harness = try Self.harness(adjust: { $0.supportsCloning = false; withoutAtomicRenames(&$0) })
            try harness.file("A/x.txt", "new content")
            try harness.file(Self.fileProviderDomain + "/x.txt", "old")
            harness.interaction.resolveAll(.replace)
            harness.hooks.clearEvents()
            _ = try await harness.copy(["A/x.txt"], to: Self.fileProviderDomain)
            #expect(harness.contents(Self.fileProviderDomain + "/x.txt") == "new content")
            #expect(harness.contents("Trash/x.txt") == "old")
            #expect(harness.names(Self.fileProviderDomain) == ["x.txt"])
            #expect(harness.hooks.events(of: .renameSwap).isEmpty, "never RENAME_SWAP without the capability")
        }

        @Test func aKillDuringACloudCopyLeavesTheTempInTheStagingFolderOnly() async throws {
            let directories = ReplacementDirectories()
            let harness = try Self.harness(directories: directories)
            try harness.bigFile("A/big.bin", size: 1_000_000)
            try harness.folder(Self.fileProviderDomain)
            harness.hooks.crash(at: .write)
            let report = try await CrashSafetyTests.crashAndRecover(harness, harness.copyJob(["A/big.bin"], to: Self.fileProviderDomain))
            #expect(harness.names(Self.fileProviderDomain).isEmpty, "neither a final name nor a temp in the synced folder")
            let staging = try #require(directories.made.first)
            #expect(report.removedLeftovers == 1, "the recovery found the journaled temp in the staging folder")
            #expect(Observations.temps(in: staging).isEmpty)
            #expect(rmdir(staging) == 0, "only the empty staging folder remained")
            #expect(harness.journalFiles.isEmpty)
            #expect(report.interrupted.isEmpty)
        }

        @Test func cancelRemovesTheStagedTemp() async throws {
            let directories = ReplacementDirectories()
            let harness = try Self.harness(directories: directories)
            try harness.bigFile("A/big.bin", size: 1_000_000)
            try harness.folder(Self.fileProviderDomain)
            let gate = BlockingGate()
            harness.hooks.before(.write) { _ in gate.arriveAndWait() }
            let id = await harness.submit(harness.copyJob(["A/big.bin"], to: Self.fileProviderDomain))
            try await eventually(timeout: .seconds(30)) { gate.hasArrived }
            let staging = try #require(directories.made.first)
            #expect(Observations.temps(in: staging).count == 1)
            await harness.engine.cancel(id)
            gate.open()
            #expect(try await harness.outcome(of: id).wasCancelled)
            #expect(harness.names(Self.fileProviderDomain).isEmpty)
            #expect(!FileManager.default.fileExists(atPath: staging), "the temp and its staging folder are gone")
        }

        // MARK: Fallbacks

        @Test func withoutAReplacementDirectoryTheTempGoesToTheDestination() async throws {
            let directories = ReplacementDirectories { _ in throw CocoaError(.fileWriteNoPermission) }
            let harness = try Self.harness(directories: directories)
            try harness.bigFile("A/report.bin", size: 500_000)
            let destination = try harness.folder(Self.fileProviderDomain)
            let observations = Self.observe(harness, destination: destination, directories: directories)
            let outcome = try await harness.copy(["A/report.bin"], to: Self.fileProviderDomain)
            #expect(outcome.failures.isEmpty)
            #expect(directories.asked.count == 1)
            #expect(observations.all.contains { $0.destinationTemps.count == 1 }, "the in-directory temp")
            #expect(harness.names(Self.fileProviderDomain) == ["report.bin"])
        }

        @Test(.enabled(if: DiskImage.isSupported))
        func aReplacementDirectoryOnAnotherVolumeIsNotUsed() async throws {
            let image = try await DiskImage.make(.apfs)
            let elsewhere = image.url("Staging")
            let directories = ReplacementDirectories { _ in
                try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
                return elsewhere
            }
            let harness = try Self.harness(directories: directories)
            try harness.bigFile("A/report.bin", size: 500_000)
            let destination = try harness.folder(Self.fileProviderDomain)
            let observations = Self.observe(harness, destination: destination, directories: directories)
            let outcome = try await harness.copy(["A/report.bin"], to: Self.fileProviderDomain)
            #expect(outcome.failures.isEmpty)
            #expect(observations.all.contains { $0.destinationTemps.count == 1 }, "publishing must stay a rename on one volume")
            #expect(observations.all.allSatisfy { $0.stagingTemps.isEmpty })
            #expect(harness.names(Self.fileProviderDomain) == ["report.bin"])
            #expect(!FileManager.default.fileExists(atPath: elsewhere.path), "the unusable folder is removed again")
        }
    }
}
