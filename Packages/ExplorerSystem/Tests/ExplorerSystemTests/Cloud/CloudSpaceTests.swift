import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerSystem

/// The system as freeing space sees it, in memory: no test here touches a real cloud folder.
final class FakeCloudSpaceAccess: CloudSpaceAccessing, @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String: CloudSpaceFacts] = [:]
    private var children: [String: [CloudSpaceEntry]] = [:]
    private var open: Set<CloudFileID>? = []
    private var failure: (any Error)?
    private var evictionTakes = 0
    private var evictionWorks = true
    private var lag: [String: Int] = [:]
    private var changesAfterReads: [String: (Int, (inout CloudSpaceFacts) -> Void)] = [:]
    private var reads: [String: Int] = [:]
    private var evictedPaths: [String] = []
    private var listedPaths: [String] = []

    func set(_ facts: CloudSpaceFacts, at path: String) { lock.withLock { items[path] = facts } }
    func setEntries(_ entries: [CloudSpaceEntry], of path: String) { lock.withLock { children[path] = entries } }
    func setOpenFiles(_ files: Set<CloudFileID>?) { lock.withLock { open = files } }
    func failEviction(with error: any Error) { lock.withLock { failure = error } }
    /// The eviction shows up only after this many further looks; `works: false`: never.
    func setEviction(takes looks: Int = 0, works: Bool = true) { lock.withLock { (evictionTakes, evictionWorks) = (looks, works) } }
    /// Changes an item after it was read `count` times.
    func change(_ path: String, afterReads count: Int, _ body: @escaping (inout CloudSpaceFacts) -> Void) {
        lock.withLock { changesAfterReads[path] = (count, body) }
    }

    var evicted: [String] { lock.withLock { evictedPaths } }
    var listed: [String] { lock.withLock { listedPaths } }

    func facts(of url: URL, domainRoot: URL) throws -> CloudSpaceFacts {
        try lock.withLock {
            let path = url.path
            guard var facts = items[path] else { throw ExplorerError.posix(ENOENT, url: url) }
            reads[path, default: 0] += 1
            if let left = lag[path] {
                if left == 0 {
                    facts.isDataless = true
                    facts.allocatedBytes = 0
                    lag[path] = nil
                } else {
                    lag[path] = left - 1
                }
                items[path] = facts
            }
            if let (count, change) = changesAfterReads[path], reads[path] == count {
                var changed = facts
                change(&changed)
                items[path] = changed
            }
            return facts
        }
    }

    func entries(of folder: URL) throws -> [CloudSpaceEntry] {
        try lock.withLock {
            listedPaths.append(folder.path)
            guard let entries = children[folder.path] else { throw ExplorerError.posix(EACCES, url: folder) }
            return entries
        }
    }

    func openFiles() -> Set<CloudFileID>? { lock.withLock { open } }

    func evict(_ url: URL) throws {
        try lock.withLock {
            evictedPaths.append(url.path)
            if let failure { throw failure }
            if evictionWorks { lag[url.path] = evictionTakes }
        }
    }
}

/// A clock that never waits and remembers how long it would have.
final class InstantClock: MonitoringClock, @unchecked Sendable {
    private let lock = NSLock()
    private var time: Duration = .zero
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    var now: Duration { lock.withLock { time } }
    var wallNow: Date { start.addingTimeInterval(Double(now.components.seconds)) }
    func sleep(for duration: Duration) async throws { lock.withLock { time += duration } }
}

/// DEV-211: what has to be true before the local copy of a file is freed. Every condition alone
/// keeps the file, and so does every unknown answer.
struct CloudSpaceGuardTests {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func obstacle(open: Set<CloudFileID>? = [], _ change: (inout CloudSpaceFacts) -> Void = { _ in }) -> CloudSpaceObstacle? {
        var facts = CloudSpaceFacts(modified: Self.now.addingTimeInterval(-3_600), statusChanged: Self.now.addingTimeInterval(-3_600))
        change(&facts)
        return CloudSpaceGuard.obstacle(for: facts, openFiles: open, now: Self.now)
    }

    @Test func anUploadedFileNobodyUsesMayGo() {
        #expect(obstacle() == nil)
        // NSURL.h: an excluded item is no longer ubiquitous, so "unknown" is no reason here.
        #expect(obstacle { $0.isExcluded = nil } == nil)
    }

    @Test func everyConditionKeepsTheFile() {
        #expect(obstacle { $0.isUploaded = false } == .notUploaded)
        #expect(obstacle { $0.isUploading = true } == .notUploaded)
        #expect(obstacle { $0.hasTransferError = true } == .transferError)
        #expect(obstacle { $0.hasConflicts = true } == .conflict)
        #expect(obstacle { $0.isPinned = true } == .keptOnDevice)
        #expect(obstacle { $0.isExcluded = true } == .excluded)
        #expect(obstacle { $0.isUbiquitous = false } == .notInCloud)
        #expect(obstacle { $0.isSyncPaused = true } == .syncPaused)
        #expect(obstacle { $0.isDownloading = true } == .downloading)
        #expect(obstacle { $0.downloadingStatus = .downloaded } == .downloading)
        #expect(obstacle { $0.modified = Self.now.addingTimeInterval(-5) } == .justChanged)
        #expect(obstacle { $0.statusChanged = Self.now.addingTimeInterval(-5) } == .justChanged)
        #expect(obstacle { $0.linkCount = 2 } == .notAPlainFile)
        for kind in [CloudSpaceFacts.Kind.folder, .package, .other] { #expect(obstacle { $0.kind = kind } == .notAPlainFile) }
        #expect(obstacle(open: [CloudFileID(device: 1, inode: 1)]) == .open)
        #expect(obstacle(open: [CloudFileID(device: 2, inode: 1)]) == nil)
    }

    @Test func unknownNeverMeansYes() {
        #expect(obstacle { $0.isUbiquitous = nil } == .unknownStatus)
        #expect(obstacle { $0.isUploaded = nil } == .unknownStatus)
        #expect(obstacle { $0.isUploading = nil } == .unknownStatus)
        #expect(obstacle { $0.hasConflicts = nil } == .unknownStatus)
        #expect(obstacle { $0.isDownloading = nil } == .unknownStatus)
        #expect(obstacle { $0.downloadingStatus = nil } == .unknownStatus)
        #expect(obstacle(open: nil) == .unknownStatus)
    }

    @Test func reasonsHaveWords() {
        for language in ["en", "de"] {
            let texts = LocalizationOverride.withLanguage(language) { CloudSpaceObstacle.allCases.map(\.text) }
            #expect(Set(texts).count == texts.count && texts.allSatisfy { !$0.contains("cloudSpace.") })
        }
    }
}

/// DEV-210 … DEV-212: freeing files and looking at a whole cloud.
struct CloudSpaceReclaimerTests {
    static let root = "/Users/alex/Library/CloudStorage/OneDrive-Personal"
    static let file = URL(fileURLWithPath: root + "/Plan.docx")
    let access = FakeCloudSpaceAccess()
    let clock = InstantClock()
    let reclaimer: CloudSpaceReclaimer

    init() {
        let detector = CloudProviderDetector(homeDirectory: URL(fileURLWithPath: "/Users/alex", isDirectory: true))
        let status = CloudStatusService(detector: detector, access: DeviceFakeCloudAccess(), reportsUbiquitousItem: { _ in false })
        reclaimer = CloudSpaceReclaimer(status: status, access: access, clock: clock)
        access.set(CloudSpaceFacts(), at: Self.file.path)
    }

    @Test func aSafeFileIsFreedAndChecked() async {
        #expect(await reclaimer.obstacle(for: Self.file) == nil)
        #expect(await reclaimer.free(Self.file) == .freed(4_096))
        #expect(access.evicted == [Self.file.path])
        #expect(await reclaimer.free(Self.file) == .alreadyCloudOnly)
        #expect(access.evicted.count == 1, "a file that is only in the cloud is left alone")
    }

    @Test func aSlowProviderGetsTime() async {
        access.setEviction(takes: 3)
        #expect(await reclaimer.free(Self.file) == .freed(4_096))
    }

    @Test func nothingHappenedIsSaid() async {
        access.setEviction(works: false)
        #expect(await reclaimer.free(Self.file) == .noEffect)
        #expect(clock.now < .seconds(5), "no endless waiting")
        #expect(access.evicted.count == 1, "no second try")
    }

    @Test func anUnsafeFileIsNeverEvicted() async {
        access.set(CloudSpaceFacts(isUploaded: false), at: Self.file.path)
        #expect(await reclaimer.free(Self.file) == .skipped(.notUploaded))
        access.set(CloudSpaceFacts(isUploaded: nil), at: Self.file.path)
        #expect(await reclaimer.free(Self.file) == .skipped(.unknownStatus))
        access.set(CloudSpaceFacts(isPinned: true), at: Self.file.path)
        #expect(await reclaimer.free(Self.file) == .skipped(.keptOnDevice))
        #expect(await reclaimer.free(URL(fileURLWithPath: Self.root + "/gone")) == .skipped(.missing))
        #expect(await reclaimer.free(URL(fileURLWithPath: "/Users/alex/Documents/a.txt")) == .skipped(.notInCloud))
        #expect(access.evicted.isEmpty)
    }

    /// ``CloudSpaceReclaimer/free(_:)`` reads the kind, then looks twice and compares: a change
    /// after this many reads falls between the two looks.
    private static let firstLook = 2

    @Test func aFileThatChangesDuringTheCheckStays() async {
        access.change(Self.file.path, afterReads: Self.firstLook) { $0.size += 1 }
        #expect(await reclaimer.free(Self.file) == .skipped(.justChanged))
        #expect(access.evicted.isEmpty)
    }

    @Test func aDateThatChangesDuringTheCheckCounts() async {
        access.change(Self.file.path, afterReads: Self.firstLook) { $0.modified = Date(timeIntervalSince1970: 1_000) }
        #expect(await reclaimer.free(Self.file) == .skipped(.justChanged))
        #expect(access.evicted.isEmpty)
    }

    @Test func aPinSetDuringTheCheckCounts() async {
        access.change(Self.file.path, afterReads: Self.firstLook) { $0.isPinned = true }
        #expect(await reclaimer.free(Self.file) == .skipped(.keptOnDevice))
        #expect(access.evicted.isEmpty)
    }

    @Test func theErrorsOfTheSystem() {
        func outcome(_ domain: String, _ code: Int) -> CloudSpaceOutcome { CloudSpaceReclaimer.outcome(of: NSError(domain: domain, code: code)) }
        #expect(outcome("NSFileProviderErrorDomain", -2_007) == .skipped(.notUploaded))
        #expect(outcome(NSPOSIXErrorDomain, Int(EBUSY)) == .skipped(.open))
        #expect(outcome(NSPOSIXErrorDomain, Int(EMLINK)) == .skipped(.notAPlainFile))
        #expect(outcome(NSPOSIXErrorDomain, Int(ENOENT)) == .skipped(.missing))
        #expect(outcome("NSFileProviderErrorDomain", -2_008).isRefusal, "the provider does not allow it")
        #expect(outcome(NSCocoaErrorDomain, NSFileWriteUnknownError).isRefusal)
    }

    // MARK: A whole cloud

    private func entry(_ path: String, _ kind: CloudSpaceFacts.Kind = .file, isDataless: Bool = false) -> CloudSpaceEntry {
        CloudSpaceEntry(url: URL(fileURLWithPath: Self.root + path), kind: kind, isDataless: isDataless)
    }

    private func add(_ path: String, _ bytes: Int64, _ change: (inout CloudSpaceFacts) -> Void = { _ in }) {
        var facts = CloudSpaceFacts(allocatedBytes: bytes)
        change(&facts)
        access.set(facts, at: Self.root + path)
    }

    @Test func aCloudIsCountedWithoutOpeningWhatIsOnlyInTheCloud() async throws {
        let day: TimeInterval = 86_400
        access.set(CloudSpaceFacts(kind: .folder), at: Self.root)
        access.setEntries([
            entry("/a.pdf"), entry("/b.pdf"), entry("/cloud.mov", isDataless: true), entry("/Far", .folder, isDataless: true), entry("/Near", .folder),
            entry("/.DS_Store"), entry("/alias", .other), entry("/Locked", .folder),
        ], of: Self.root)
        access.setEntries([entry("/Near/pinned.jpg"), entry("/Near/new.txt")], of: Self.root + "/Near")
        add("/a.pdf", 10) { $0.lastOpened = clock.start.addingTimeInterval(-40 * day) }
        add("/b.pdf", 20) { $0.lastOpened = clock.start.addingTimeInterval(-2 * day) }
        add("/.DS_Store", 5) { $0.isUploaded = false }
        add("/Near/pinned.jpg", 30) { $0.isPinned = true }
        add("/Near/new.txt", 40) { $0.isUploaded = false }
        let survey = try await reclaimer.survey([URL(fileURLWithPath: Self.root)])
        #expect(survey.stored == .init(count: 4, bytes: 100))
        #expect(survey.freeableTally(unopenedSince: nil) == .init(count: 2, bytes: 30))
        #expect(survey.freeableTally(unopenedSince: clock.start.addingTimeInterval(-30 * day)) == .init(count: 1, bytes: 10))
        #expect(survey.kept == [.keptOnDevice: .init(count: 1, bytes: 30), .notUploaded: .init(count: 1, bytes: 40)])
        #expect(survey.cloudOnlyCount == 2)
        #expect(survey.unreadableFolderCount == 1)
        #expect(!access.listed.contains(Self.root + "/Far"), "listing it would download the list")
        #expect(access.evicted.isEmpty)
    }

    @Test func aPackageIsFreedAsAWholeOrNotAtAll() async throws {
        access.set(CloudSpaceFacts(kind: .package), at: Self.root + "/Book.pages")
        access.setEntries([entry("/Book.pages/a"), entry("/Book.pages/b")], of: Self.root + "/Book.pages")
        add("/Book.pages/a", 10)
        add("/Book.pages/b", 20)
        let package = URL(fileURLWithPath: Self.root + "/Book.pages")
        #expect(try await reclaimer.survey([package]).freeableTally(unopenedSince: nil).count == 2)
        add("/Book.pages/b", 20) { $0.isUploaded = nil }
        let survey = try await reclaimer.survey([package])
        #expect(survey.freeable.isEmpty)
        #expect(survey.kept[.partOfPackage]?.count == 1 && survey.kept[.unknownStatus]?.count == 1)
    }

    @Test func countingCanBeCancelled() async {
        access.set(CloudSpaceFacts(kind: .folder), at: Self.root)
        access.setEntries([entry("/Near", .folder)], of: Self.root)
        access.setEntries([], of: Self.root + "/Near")
        let reclaimer = reclaimer
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await reclaimer.survey([URL(fileURLWithPath: Self.root)])
        }
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    // MARK: The real system, on a temporary file

    @Test func theSystemAccessReadsPlainFilesAndSeesOpenOnes() throws {
        let folder = try TemporaryDirectory()
        let url = folder.url.appendingPathComponent("a.txt")
        try Data("hello".utf8).write(to: url)
        let access = SystemCloudSpaceAccess()
        let facts = try access.facts(of: url, domainRoot: folder.url)
        #expect(facts.kind == .file && facts.size == 5 && facts.linkCount == 1 && !facts.isDataless)
        #expect(CloudSpaceGuard.obstacle(for: facts, openFiles: [], now: Date().addingTimeInterval(3_600)) != nil, "not in a cloud")
        #expect(access.openFiles()?.contains(facts.fileID) == false)
        let handle = try FileHandle(forReadingFrom: url)
        #expect(access.openFiles()?.contains(facts.fileID) == true)
        try handle.close()
        try FileManager.default.createSymbolicLink(at: folder.url.appendingPathComponent("link"), withDestinationURL: url)
        let entries = try access.entries(of: folder.url)
        #expect(Dictionary(uniqueKeysWithValues: entries.map { ($0.url.lastPathComponent, $0.kind) }) == ["a.txt": .file, "link": .other])
    }
}
