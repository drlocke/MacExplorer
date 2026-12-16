import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerFileSystem

extension DirectoryWatcherTests {
    /// OPS-G019: FSEvents streams with `WatchRoot` cost a descriptor per path component, so no
    /// per-location stream is created with it; the watched folder's own rename and remove events
    /// still require a rescan.
    @Suite(.timeLimit(.minutes(3))) struct NoWatchRootPerLocation {
        @Test func aWatchedLocationOpensNoDescriptorsOnItsPath() async throws {
            let directory = try TemporaryDirectory()
            let folder = try directory.createFolder("A/B/C/D")
            let recorder = ChangeRecorder(DirectoryWatcher.watch(folder, options: DirectoryWatcherOptions(mechanism: .fileSystemEvents)))
            defer { recorder.stop() }
            try await Task.sleep(for: .milliseconds(300))
            // With WatchRoot, the FSEvents client library would hold A, A/B, A/B/C and A/B/C/D open.
            #expect(DirectoryWatchHubTests.descriptorCount(inside: directory.url) == 0)
            try directory.createFile("A/B/C/D/new.txt")
            try await eventually(timeout: .seconds(3)) { recorder.added.contains("new.txt") }
            #expect(DirectoryWatchHubTests.descriptorCount(inside: directory.url) == 0)
        }

        @Test func renamingTheWatchedFolderRequiresARescan() async throws {
            let directory = try TemporaryDirectory()
            let folder = try directory.createFolder("Watched")
            let recorder = ChangeRecorder(DirectoryWatcher.watch(folder, options: DirectoryWatcherOptions(mechanism: .fileSystemEvents)))
            defer { recorder.stop() }
            try await Task.sleep(for: .milliseconds(300))
            #expect(!recorder.requiredRescan)
            #expect(rename(folder.path, directory.url("Renamed").path) == 0)
            try await eventually(timeout: .seconds(3)) { recorder.requiredRescan }
        }

        @Test func theCostModelMatchesTheFSEventsClientLibrary() {
            // 11 components + 3 = 14 descriptors per path were measured on macOS 27.
            #expect(FileSystemEventStream.watchRootDescriptorCost(of: "/private/var/folders/y7/abc/T/probe/a0/b/c/d") == 14)
            #expect(FileSystemEventStream.watchRootDescriptorCost(of: "/Volumes/IMG") == 5)
            #expect(FileSystemEventStream.watchRootDescriptorCost(of: "/") == 3)
        }
    }
}

extension DirectoryWatchHubTests {
    /// OPS-G019 and OPS-G022: the hub never spends descriptors on FSEvents `WatchRoot` beyond the
    /// watcher pool of the ``DescriptorBudget``. Root tracking beyond the identity budget uses no
    /// `WatchRoot` at all; content streams use it only for folders whose cost fits half the pool,
    /// and identity watchers always come first.
    @Suite(.timeLimit(.minutes(3))) struct WatchRootBudget {
        /// Folders `F0` … `F<count-1>`, three levels deep inside the temporary directory.
        static func folders(_ count: Int, in directory: TemporaryDirectory) throws -> [URL] {
            try (0..<count).map { try directory.createFolder("Deep/Er/F\($0)") }
        }

        @Test func rootTrackingBeyondTheBudgetOpensNoDescriptorsAndStillSeesRenames() async throws {
            let directory = try TemporaryDirectory()
            let hub = DirectoryWatchHub(configuration: .init(identityWatcherLimit: 1, streamRecreationDelay: .milliseconds(20)))
            let folders = try Self.folders(10, in: directory)
            var watches: [DirectoryWatchHub.IdentityWatch] = []
            for folder in folders { watches.append(await hub.watchIdentity(of: folder)) }
            await hub.settle()
            try await Task.sleep(for: .milliseconds(300))
            let diagnostics = await hub.diagnostics()
            #expect(diagnostics.identityWatcherCount == 1)
            #expect(diagnostics.rootTrackedFolderCount == 9)
            // Only the one kqueue watcher: WatchRoot would open Deep, Deep/Er and each folder.
            try await eventually(timeout: .seconds(10)) { DirectoryWatchHubTests.descriptorCount(inside: directory.url) == 1 }
            // A root-tracked folder is renamed twice: the tracker follows it to its new path.
            let recorder = IdentityRecorder(watches[0])
            #expect(rename(folders[0].path, directory.url("Deep/Er/Moved").path) == 0)
            try await eventually(timeout: .seconds(5)) { recorder.all.count == 1 }
            #expect(recorder.all.first == .renamed(URL(filePath: directory.url("Deep/Er/Moved").path, directoryHint: .isDirectory)))
            await hub.settle()
            try await Task.sleep(for: .milliseconds(300))
            #expect(rename(directory.url("Deep/Er/Moved").path, directory.url("Deep/Er/Again").path) == 0)
            try await eventually(timeout: .seconds(5)) { recorder.all.count == 2 }
            #expect(recorder.all.last == .renamed(URL(filePath: directory.url("Deep/Er/Again").path, directoryHint: .isDirectory)))
            // Deleting a root-tracked folder is reported too.
            let deleted = IdentityRecorder(watches[1])
            try FileManager.default.removeItem(at: folders[1])
            try await eventually(timeout: .seconds(5)) { deleted.all.contains(.deleted) }
            for watch in watches { await hub.release(watch) }
        }

        @Test func atTheDefaultLimitContentStreamsUseNoWatchRoot() async throws {
            // L = 256: the watcher pool has 16 slots, the content share 8; a folder in the
            // temporary directory costs far more, so no content folder gets WatchRoot.
            let directory = try TemporaryDirectory()
            let budget = DescriptorBudget(limit: 256)
            #expect(budget.sizes.capacity(of: .watchers) == 16)
            let hub = DirectoryWatchHub(budget: budget, configuration: .init(streamRecreationDelay: .milliseconds(20)))
            let folders = try Self.folders(20, in: directory)
            var watches: [DirectoryWatchHub.ContentWatch] = []
            for folder in folders { watches.append(await hub.watchContents(of: folder, tier: .warm)) }
            await hub.settle()
            try await Task.sleep(for: .milliseconds(300))
            let diagnostics = await hub.diagnostics()
            #expect(diagnostics.contentStreams.values.first?.count == 20)
            #expect(diagnostics.rootWatchedContentPaths.isEmpty)
            #expect(diagnostics.contentRootWatchDescriptorCost == 0)
            #expect(budget.inUse(.watchers) == 0)
            #expect(DirectoryWatchHubTests.descriptorCount(inside: directory.url) == 0)
            // Changes still arrive, and renaming a watched folder requires a rescan.
            let recorders = watches.map { ChangeRecorder($0.changes) }
            try directory.createFile("Deep/Er/F7/new.txt")
            try await eventually(timeout: .seconds(5)) { recorders[7].added.contains("new.txt") }
            #expect(rename(folders[3].path, directory.url("Deep/Er/Renamed").path) == 0)
            try await eventually(timeout: .seconds(5)) { recorders[3].requiredRescan }
            #expect(!recorders[7].requiredRescan)
            for watch in watches { await hub.release(watch) }
        }

        @Test func contentWatchRootIsPaidFromThePoolAndIdentityComesFirst() async throws {
            let directory = try TemporaryDirectory()
            // L = 2 048: 128 watcher slots, 64 of them for content WatchRoot.
            let budget = DescriptorBudget(limit: 2_048)
            let pool = budget.sizes.capacity(of: .watchers)
            #expect(pool == 128)
            let hub = DirectoryWatchHub(budget: budget, configuration: .init(streamRecreationDelay: .milliseconds(20)))
            let contentFolders = try Self.folders(3, in: directory)
            var contents: [DirectoryWatchHub.ContentWatch] = []
            for folder in contentFolders { contents.append(await hub.watchContents(of: folder, tier: .foreground)) }
            await hub.settle()
            var diagnostics = await hub.diagnostics()
            let rooted = diagnostics.rootWatchedContentPaths.values.reduce(0) { $0 + $1.count }
            let cost = diagnostics.contentRootWatchDescriptorCost
            #expect(rooted >= 1)
            #expect(cost > 0 && cost <= pool / 2)
            #expect(budget.inUse(.watchers) == cost, "every WatchRoot descriptor is a slot of the watcher pool")
            // Identity watchers need more slots than the content streams leave free: the content
            // streams give up WatchRoot and every folder still gets its kqueue watcher.
            let identityFolders = try (0..<(pool - cost + 10)).map { try directory.createFolder("Tabs/T\($0)") }
            var identities: [DirectoryWatchHub.IdentityWatch] = []
            for folder in identityFolders { identities.append(await hub.watchIdentity(of: folder)) }
            await hub.settle()
            diagnostics = await hub.diagnostics()
            #expect(diagnostics.identityWatcherCount == identityFolders.count)
            #expect(diagnostics.rootTrackedFolderCount == 0)
            #expect(diagnostics.rootWatchedContentPaths.isEmpty)
            #expect(diagnostics.contentRootWatchDescriptorCost == 0)
            #expect(budget.inUse(.watchers) == identityFolders.count)
            // Content changes keep arriving without WatchRoot.
            let recorder = ChangeRecorder(contents[0].changes)
            try directory.createFile("Deep/Er/F0/after.txt")
            try await eventually(timeout: .seconds(5)) { recorder.added.contains("after.txt") }
            // Once the tabs close, the content streams get WatchRoot back.
            for watch in identities { await hub.release(watch) }
            await hub.settle()
            diagnostics = await hub.diagnostics()
            #expect(diagnostics.contentRootWatchDescriptorCost == cost)
            #expect(budget.inUse(.watchers) == cost)
            for watch in contents { await hub.release(watch) }
            await hub.settle()
            #expect(budget.inUse(.watchers) == 0)
            #expect(await hub.diagnostics().contentStreams.isEmpty)
        }

        /// The descriptors this process holds on `folder`'s ancestors ("/", "/private",
        /// "/private/var" …), which `WatchRoot` streams open on every path component.
        static func ancestorDescriptorCount(of folder: URL) -> Int {
            let real = (try? POSIX.realPath(folder.path)) ?? folder.path
            var ancestors: Set<String> = ["/"]
            var path = real
            while path != "/" && !path.isEmpty {
                ancestors.insert(path)
                path = POSIX.parent(path)
            }
            return DescriptorLimit.openDescriptors().filter { POSIX.path(ofDescriptor: $0).map(ancestors.contains) == true }.count
        }

        @Test func fiftyTabsAtTheDefaultLimitStayWithinTheWatcherPool() async throws {
            // OPS-G022's scenario for the watchers: launchd's 256 descriptors, 50 tabs on 50
            // folders, each with its identity and its content watched (one in the foreground).
            let directory = try TemporaryDirectory()
            let budget = DescriptorBudget(limit: 256)
            let pool = budget.sizes.capacity(of: .watchers)
            let hub = DirectoryWatchHub(budget: budget, configuration: .init(streamRecreationDelay: .milliseconds(20)))
            let ancestorsBefore = Self.ancestorDescriptorCount(of: directory.url)
            let folders = try (0..<50).map { try directory.createFolder("Users/alex/Projects/Tab \($0)") }
            var identities: [DirectoryWatchHub.IdentityWatch] = []
            var contents: [DirectoryWatchHub.ContentWatch] = []
            for (index, folder) in folders.enumerated() {
                identities.append(await hub.watchIdentity(of: folder))
                contents.append(await hub.watchContents(of: folder, tier: index == 49 ? .foreground : .warm))
            }
            await hub.settle()
            try await Task.sleep(for: .milliseconds(300))
            let diagnostics = await hub.diagnostics()
            #expect(diagnostics.identityWatcherCount == pool)
            #expect(diagnostics.rootTrackedFolderCount == 50 - pool)
            #expect(diagnostics.contentRootWatchDescriptorCost == 0, "no WatchRoot while identity watchers wait for slots")
            #expect(budget.inUse(.watchers) <= pool)
            try await eventually(timeout: .seconds(10)) { DirectoryWatchHubTests.descriptorCount(inside: directory.url) <= pool }
            // WatchRoot would hold every ancestor of 50 folders (about 600 descriptors); other
            // tests running in parallel open a few of their own on the same ancestors.
            #expect(Self.ancestorDescriptorCount(of: directory.url) - ancestorsBefore < 50)
            // Every tab still learns about changes and about its folder being renamed.
            let recorders = contents.map { ChangeRecorder($0.changes) }
            let renamed = IdentityRecorder(identities[0])
            try directory.createFile("Users/alex/Projects/Tab 0/new.txt")
            try directory.createFile("Users/alex/Projects/Tab 49/new.txt")
            try await eventually(timeout: .seconds(10)) { recorders[0].added.contains("new.txt") && recorders[49].added.contains("new.txt") }
            #expect(rename(folders[0].path, directory.url("Users/alex/Projects/Tab 0 Renamed").path) == 0)
            try await eventually(timeout: .seconds(10)) { renamed.all.contains { if case .renamed = $0 { true } else { false } } }
            try await eventually(timeout: .seconds(10)) { recorders[0].requiredRescan }
            for watch in contents { await hub.release(watch) }
            for watch in identities { await hub.release(watch) }
            await hub.settle()
            #expect(budget.inUse(.watchers) == 0)
        }

        @Test func withoutABudgetTheConfiguredLimitCapsContentWatchRoot() async throws {
            let directory = try TemporaryDirectory()
            let folders = try Self.folders(4, in: directory)
            let cost = FileSystemEventStream.watchRootDescriptorCost(of: try POSIX.realPath(folders[0].path))
            // Room for exactly two folders (plus the stream's own descriptor).
            let hub = DirectoryWatchHub(configuration: .init(streamRecreationDelay: .milliseconds(20),
                                                             contentRootWatchDescriptorLimit: 2 * cost + FileSystemEventStream.watchRootStreamOverhead))
            var watches: [DirectoryWatchHub.ContentWatch] = []
            for folder in folders { watches.append(await hub.watchContents(of: folder, tier: .foreground)) }
            await hub.settle()
            let diagnostics = await hub.diagnostics()
            #expect(diagnostics.rootWatchedContentPaths.values.reduce(0) { $0 + $1.count } == 2)
            #expect(diagnostics.contentRootWatchDescriptorCost == 2 * cost + FileSystemEventStream.watchRootStreamOverhead)
            // Each WatchRoot folder holds one descriptor on itself and its two ancestors inside
            // the temporary directory (Deep, Deep/Er are shared paths but opened per folder).
            try await eventually(timeout: .seconds(5)) { DirectoryWatchHubTests.descriptorCount(inside: directory.url) == 2 * 3 }
            for watch in watches { await hub.release(watch) }
            await hub.settle()
            try await eventually(timeout: .seconds(5)) { DirectoryWatchHubTests.descriptorCount(inside: directory.url) == 0 }
        }
    }
}
