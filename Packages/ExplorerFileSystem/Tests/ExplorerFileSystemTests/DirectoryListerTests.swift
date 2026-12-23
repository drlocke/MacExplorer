import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerFileSystem

/// DirectoryLister: batches, hidden items, list-only folders, network policy, cancellation,
/// recursive enumeration (VIEW-205, VIEWS-G271, DEV-060, NAV-G026).
@Suite(.timeLimit(.minutes(3)))
struct DirectoryListerTests {
    @Test func listsEveryItemWithT0Attributes() async throws {
        let directory = try TemporaryDirectory()
        try directory.createTree(["a.txt": "aaa", "b.md": "b", "Sub/": "", "Sub/inner.txt": "x", ".hidden": ""])
        try directory.createSymlink("link", to: "Sub")
        let items = try await DirectoryLister().items(in: directory.url)
        #expect(items.map(\.name).sorted() == [".hidden", "Sub", "a.txt", "b.md", "link"])
        let a = try #require(items.first { $0.name == "a.txt" })
        #expect(a.size == 3)
        #expect(a.dateModified != nil)
        #expect(a.url.path == directory.url("a.txt").path)
        #expect(a.id == ItemID(url: directory.url("a.txt")))
        #expect(items.first { $0.name == "Sub" }?.kind == .folder)
        #expect(items.first { $0.name == "Sub" }?.size == nil)
        #expect(items.first { $0.name == "link" }?.flags.contains(.linkTargetIsDirectory) == true)
        #expect(items.first { $0.name == ".hidden" }?.flags.contains(.hidden) == true)
    }

    @Test func hiddenItemsAreFilteredOnRequest() async throws {
        let directory = try TemporaryDirectory()
        try directory.createTree(["visible.txt": "", ".dot": "", "flagged.txt": "", ".DS_Store": "", "Icon\r": ""])
        try directory.setHidden("flagged.txt")
        let items = try await DirectoryLister().items(in: directory.url, options: ListingOptions(includesHiddenItems: false))
        #expect(items.map(\.name) == ["visible.txt"])
    }

    @Test func batchesAreAtMost500ThenAtMost2000() async throws {
        let directory = try TemporaryDirectory()
        TestFiles.createFiles(count: 5_000, in: directory.url)
        var sizes: [Int] = []
        var firstFlags: [Bool] = []
        var finals: [Bool] = []
        for try await batch in DirectoryLister().list(directory.url) {
            sizes.append(batch.items.count)
            firstFlags.append(batch.isFirstBatch)
            finals.append(batch.isFinal)
        }
        #expect(sizes.reduce(0, +) == 5_000)
        #expect(sizes.first == 500)
        #expect(sizes.dropFirst().allSatisfy { $0 <= 2_000 })
        #expect(firstFlags == [true] + Array(repeating: false, count: sizes.count - 1))
        #expect(finals.last == true)
        #expect(finals.dropLast().allSatisfy { !$0 })
    }

    @Test func customBatchSizes() async throws {
        let directory = try TemporaryDirectory()
        TestFiles.createFiles(count: 25, in: directory.url)
        var sizes: [Int] = []
        for try await batch in DirectoryLister().list(directory.url, options: ListingOptions(firstBatchSize: 5, batchSize: 10)) {
            sizes.append(batch.items.count)
        }
        #expect(sizes == [5, 10, 10, 0])
    }

    @Test func emptyFolderDeliversOneFinalBatch() async throws {
        let directory = try TemporaryDirectory()
        var batches: [ListingBatch] = []
        for try await batch in DirectoryLister().list(directory.url) { batches.append(batch) }
        #expect(batches.count == 1)
        #expect(batches.first?.isFinal == true)
        #expect(batches.first?.items.isEmpty == true)
        #expect(batches.first?.accessClass == .normal)
    }

    @Test func missingFolderAndFileThrow() async throws {
        let directory = try TemporaryDirectory()
        await #expect(throws: ExplorerError.self) { _ = try await DirectoryLister().items(in: directory.url("missing")) }
        let file = try directory.createFile("file.txt")
        do {
            _ = try await DirectoryLister().items(in: file)
            Issue.record("Listing a file must fail")
        } catch let error as ExplorerError {
            #expect(error.kind == .notFound)
        }
    }

    @Test func accessDeniedFoldersFailWithAccessDenied() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("locked")
        try directory.createFile("locked/secret.txt")
        TestFiles.chmod(folder, 0o000)
        defer { TestFiles.chmod(folder, 0o755) }
        do {
            _ = try await DirectoryLister().items(in: folder)
            Issue.record("Listing must fail")
        } catch let error as ExplorerError {
            #expect(error.kind == .accessDenied)
            #expect(error.posixCode == EACCES)
        }
    }

    // MARK: NAV-G026

    @Test func listOnlyFolderListsNamesWithoutAttributes() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("listonly")
        try directory.createTree(["listonly/a.txt": "a", "listonly/Sub/": "", "listonly/.hidden": ""])
        TestFiles.chmod(folder, 0o400)
        defer { TestFiles.chmod(folder, 0o755) }
        var batches: [ListingBatch] = []
        for try await batch in DirectoryLister().list(folder) { batches.append(batch) }
        let items = batches.flatMap(\.items)
        #expect(items.map(\.name).sorted() == [".hidden", "Sub", "a.txt"])
        #expect(batches.allSatisfy { $0.isLimitedAccess })
        #expect(batches.first?.accessClass == .listOnly)
        #expect(items.allSatisfy { $0.flags.contains(.unreadable) })
        #expect(items.allSatisfy { $0.size == nil && $0.dateModified == nil && $0.typeDescription.isEmpty })
        #expect(items.first { $0.name == "Sub" }?.kind == .folder)
        #expect(items.first { $0.name == ".hidden" }?.flags.contains(.hidden) == true)
    }

    // MARK: VIEWS-G271

    @Test func listingMakesNoPerItemT2Reads() async throws {
        let directory = try TemporaryDirectory()
        TestFiles.createFiles(count: 300, in: directory.url)
        try directory.createFolder("Folder")
        try directory.createAlias("Alias", to: directory.url("Folder"))
        try directory.createFolder("Localized.localized/.localized")
        let counters = ListingCounters()
        let lister = DirectoryLister(counters: counters)
        let items = try await lister.items(in: directory.url, options: ListingOptions(resolvesLinkTargetKinds: false))
        #expect(items.count == 303)
        // One statfs, one getattrlist of the folder, one open and a few bulk reads; no per-item calls.
        #expect(counters.count(.stat) == 0)
        #expect(counters.count(.stubRead) == 0)
        #expect(counters.count(.open) == 1)
        #expect(counters.count(.getattrlistbulk) <= 4)
        #expect(items.first { $0.name == "Localized.localized" }?.displayName == "Localized.localized")
        #expect(items.first { $0.name == "Alias" }?.linkTarget == nil)
    }

    @Test func networkPolicySkipsSymlinkTargetProbes() async throws {
        let directory = try TemporaryDirectory()
        try directory.createFolder("Target")
        for index in 0..<20 { try directory.createSymlink("link\(index)", to: "Target") }
        try directory.createFile(".Doc.txt.icloud", data: try TestFiles.plist(["NSURLNameKey": "Doc.txt", "NSURLFileSizeKey": 9]))
        let counters = ListingCounters()
        var batches: [ListingBatch] = []
        for try await batch in DirectoryLister(counters: counters).list(directory.url, options: ListingOptions(volumePolicy: .network)) {
            batches.append(batch)
        }
        let items = batches.flatMap(\.items)
        #expect(batches.allSatisfy { $0.usesNetworkPolicy })
        #expect(counters.count(.stat) == 0)
        #expect(counters.count(.stubRead) == 0)
        #expect(items.filter { $0.kind == .symlink }.allSatisfy { !$0.flags.contains(.linkTargetIsDirectory) })
        // The stub is still presented, without reading it.
        #expect(items.first { $0.name == "Doc.txt" }?.cloudStatus == .cloudOnly)
        // Local policy probes each link once.
        let local = ListingCounters()
        _ = try await DirectoryLister(counters: local).items(in: directory.url, options: ListingOptions(volumePolicy: .local))
        #expect(local.count(.stat) == 20)
    }

    @Test func extraPropertiesOnlyWhenRequested() async throws {
        let directory = try TemporaryDirectory()
        try directory.createFile("a.txt")
        let plain = try await DirectoryLister().items(in: directory.url)
        #expect(plain.first?.extra.isEmpty == true)
        let rich = try await DirectoryLister().items(in: directory.url, options: ListingOptions(extraProperties: [.owner, .permissions]))
        #expect(rich.first?.extra[.owner] != nil)
        #expect(rich.first?.extra[.permissions] != nil)
        #expect(rich.first?.extra[.group] == nil)
    }

    @Test func cancellingTheConsumerStopsTheProducer() async throws {
        let directory = try TemporaryDirectory()
        TestFiles.createFiles(count: 20_000, in: directory.url)
        let stream = DirectoryLister().list(directory.url, options: ListingOptions(firstBatchSize: 10, batchSize: 10, bufferSize: 16 * 1024))
        var received = 0
        for try await batch in stream {
            received += batch.items.count
            if received >= 30 { break }
        }
        #expect(received >= 30)
        #expect(received < 20_000)
    }

    @Test func producerRunsOffTheCooperativePoolWithTheDatalessPolicyOff() async throws {
        let scheduler = IOScheduler(labelPrefix: "test.lister")
        let policy = try await scheduler.run(.listing) { DatalessIOPolicy.currentThread }
        #expect(policy == .doNotMaterialize)
        let label = try await scheduler.run(.listing) { String(cString: __dispatch_queue_get_label(nil)) }
        #expect(label.hasPrefix("test.lister.listing"))
    }

    // MARK: Folders that are only in the cloud (DEV-067)

    /// `SF_DATALESS` cannot be set on a fixture, so the loading step is tested on a normal folder.
    @Test func loadingTheEntriesReadsTheFolderWithThePolicyOnAndRestoresIt() async throws {
        #expect(!ListingOptions().loadsCloudOnlyFolder)
        let directory = try TemporaryDirectory()
        try directory.createFile("a.txt")
        let path = directory.url.path(percentEncoded: false)
        let policy = try await IOScheduler(labelPrefix: "test.cloud").run(.cloudListing) {
            try DirectoryLister.loadCloudOnlyEntries(path: path)
            return DatalessIOPolicy.currentThread
        }
        #expect(policy == .doNotMaterialize)
        await #expect(throws: ExplorerError.self) {
            try await IOScheduler(labelPrefix: "test.cloud").run(.cloudListing) { try DirectoryLister.loadCloudOnlyEntries(path: path + "/missing") }
        }
    }

    @Test func mountPointsAreVolumes() async throws {
        let items = try await DirectoryLister().items(in: URL(filePath: "/System/Volumes"))
        let data = items.first { $0.name == "Data" }
        #expect(data?.kind == .volume)
        #expect(data?.flags.contains(.mountPoint) == true)
    }

    // MARK: DirectoryEnumerating

    @Test func recursiveEnumerationReportsEachItemOnce() async throws {
        let directory = try TemporaryDirectory()
        try directory.createTree(["a.txt": "", "Sub/": "", "Sub/b.txt": "", "Sub/Deep/": "", "Sub/Deep/c.txt": "", "Pkg.app/Contents/x": ""])
        #expect(link(directory.url("a.txt").path, directory.url("Sub/hard.txt").path) == 0)
        try directory.createSymlink("Sub/loop", to: "..")
        var items: [FileItem] = []
        for try await batch in DirectoryLister().enumerate(directory.url, options: DirectoryEnumerationOptions(isRecursive: true)) {
            items += batch
        }
        let paths = Set(items.map { String($0.url.path.dropFirst(directory.url.path.count + 1)) })
        #expect(paths.contains("Sub/Deep/c.txt"))
        #expect(paths.contains("Pkg.app"))
        #expect(!paths.contains("Pkg.app/Contents"))
        #expect(paths.contains("Sub/loop"))
        #expect(!paths.contains(where: { $0.hasPrefix("Sub/loop/") }))
        // The hard link has the same file ID as a.txt and is reported once.
        #expect(paths.contains("a.txt") != paths.contains("Sub/hard.txt"))
        #expect(items.count == Set(items.map(\.id)).count)
    }

    @Test func recursiveEnumerationHonoursPackagesAndExclusions() async throws {
        let directory = try TemporaryDirectory()
        try directory.createTree(["Pkg.app/Contents/x": "", "Skip/": "", "Skip/y": "", "Keep/z": ""])
        var items: [FileItem] = []
        let options = DirectoryEnumerationOptions(isRecursive: true, descendsIntoPackages: true, excludedPaths: [directory.url("Skip").path])
        for try await batch in DirectoryLister().enumerate(directory.url, options: options) { items += batch }
        let names = Set(items.map(\.name))
        #expect(names.contains("x"))
        #expect(names.contains("Skip"))
        #expect(!names.contains("y"))
        #expect(names.contains("z"))
    }

    @Test func recursiveEnumerationSkipsUnreadableSubfolders() async throws {
        let directory = try TemporaryDirectory()
        try directory.createTree(["ok/a": "", "closed/b": ""])
        TestFiles.chmod(directory.url("closed"), 0o000)
        defer { TestFiles.chmod(directory.url("closed"), 0o755) }
        var names: [String] = []
        for try await batch in DirectoryLister().enumerate(directory.url, options: DirectoryEnumerationOptions(isRecursive: true)) {
            names += batch.map(\.name)
        }
        #expect(Set(names) == ["ok", "a", "closed"])
    }

    @Test func tagScansReadTagsWithColoursAndLegacyLabels() async throws {
        // SEARCH-G013: the crawler's tag scans need the tags with their colours from
        // `_kMDItemUserTags` and the label number of label-only files.
        let directory = try TemporaryDirectory()
        try directory.createTree(["tagged.txt": "", "labelled.txt": "", "plain.txt": "", "Folder/": ""])
        try TestFiles.setXattr(TagReader.attributeName, TagReader.encode([FinderTag(name: "Work", color: .red), FinderTag(name: "Home")]),
                               at: directory.url("tagged.txt"))
        try TestFiles.setXattr(TagReader.attributeName, TagReader.encode([FinderTag(name: "Projekt", color: .green)]), at: directory.url("Folder"))
        // Finder flags with label 4 (blue): bits 1–3 of the flags at offset 8.
        var finderInfo = [UInt8](repeating: 0, count: 32)
        finderInfo[9] = UInt8(4 << 1)
        try TestFiles.setFinderInfo(finderInfo, at: directory.url("labelled.txt"))
        let counters = ListingCounters()
        var items: [FileItem] = []
        for try await batch in DirectoryLister(counters: counters).enumerate(directory.url, options: DirectoryEnumerationOptions(includesTags: true)) {
            items += batch
        }
        let byName = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0) })
        #expect(byName["tagged.txt"]?.tags == [FinderTag(name: "Work", color: .red), FinderTag(name: "Home")])
        #expect(byName["tagged.txt"]?.extra[.legacyFinderLabel] == nil)
        #expect(byName["Folder"]?.tags == [FinderTag(name: "Projekt", color: .green)])
        #expect(byName["labelled.txt"]?.tags.isEmpty == true)
        #expect(byName["labelled.txt"]?.extra[.legacyFinderLabel] == .integer(4))
        #expect(byName["plain.txt"]?.tags.isEmpty == true && byName["plain.txt"]?.extra[.legacyFinderLabel] == nil)
        #expect(counters.count(.getxattr) == 4)
    }

    @Test func enumerationsWithoutTagsStayT0() async throws {
        let directory = try TemporaryDirectory()
        try directory.createTree(["tagged.txt": ""])
        try TestFiles.setXattr(TagReader.attributeName, TagReader.encode([FinderTag(name: "Work", color: .red)]), at: directory.url("tagged.txt"))
        let counters = ListingCounters()
        var items: [FileItem] = []
        for try await batch in DirectoryLister(counters: counters).enumerate(directory.url, options: DirectoryEnumerationOptions()) { items += batch }
        #expect(items.first?.tags.isEmpty == true)
        #expect(counters.count(.getxattr) == 0)
    }
}
