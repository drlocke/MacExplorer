import ExplorerCore
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
@testable import ExplorerStores

/// `RecentItemsStore` (NAV-141, NAV-142, PANE-042, PANE-044, PANE-046, PANE-047, NAV-064, D-36).
@Suite(.timeLimit(.minutes(3)))
struct RecentItemsStoreTests {
    private func open(_ fixture: StoreFixture, onFolderRecorded: (@Sendable (URL) -> Void)? = nil) -> RecentItemsStore {
        RecentItemsStore.openSynchronously(fixture.environment, options: fixture.recentItemsOptions(onFolderRecorded: onFolderRecorded))
    }

    // MARK: Frequent folders (PANE-042, NAV-142)

    @Test func scoringRanksRecentVisitsAboveOldBursts() {
        let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let old = Array(repeating: now.addingTimeInterval(-20 * FrecencyScoring.day), count: 5)
        let today = Array(repeating: now, count: 3)
        for scoring in [FrecencyScoring.standard, FrecencyScoring.visitCountDecay] {
            #expect(scoring.score(visits: old, now: now) < scoring.score(visits: today, now: now))
        }
        #expect(abs(FrecencyScoring.standard.score(visits: [now.addingTimeInterval(-7 * FrecencyScoring.day)], now: now) - exp(-1)) < 1e-9)
        #expect(abs(FrecencyScoring.visitCountDecay.score(visits: old, now: now) - 5 * exp(-20.0 / 14)) < 1e-9)
        #expect(FrecencyScoring.standard.score(visits: [], now: now) == 0)
        // Visits in the future (clock changes) count as age 0.
        #expect(FrecencyScoring.standard.score(visits: [now.addingTimeInterval(3600)], now: now) == 1)
    }

    @Test func aFolderVisitedFiveTimesTwentyDaysAgoRanksBelowOneVisitedThreeTimesToday() async throws {
        let fixture = try StoreFixture()
        let store = open(fixture)
        let old = try fixture.folder("Old"), fresh = try fixture.folder("Fresh")
        for _ in 0..<5 { #expect(await store.recordFolderVisit(old, origin: .user)) }
        fixture.clock.advance(by: 20 * FrecencyScoring.day)
        for _ in 0..<3 { #expect(await store.recordFolderVisit(fresh, origin: .user)) }
        let ranked = store.rankedFrequentFolders(limit: 10)
        #expect(ranked.map(\.url.lastPathComponent) == ["Fresh", "Old"])
        #expect(ranked[0].visitCount == 3)
        #expect(ranked[1].visitCount == 5)
    }

    @Test func dwellTimeDecidesWhetherAFolderCountsAsAVisit() {
        let start = Date()
        #expect(RecentItemsStore.qualifiesAsVisit(shownFrom: start, until: start.addingTimeInterval(2)))
        #expect(!RecentItemsStore.qualifiesAsVisit(shownFrom: start, until: start.addingTimeInterval(1)))
    }

    @Test func onlyUserNavigationsCount() async throws {
        let fixture = try StoreFixture()
        let store = open(fixture)
        let folder = try fixture.folder("Visited")
        for origin in [RecentItemsStore.VisitOrigin.restoration, .external, .springHop, .programmatic] {
            #expect(await store.recordFolderVisit(folder, origin: origin) == false)
            #expect(await store.recordNavigation(to: folder, origin: origin) == false)
        }
        #expect(store.rankedFrequentFolders(limit: 10).isEmpty)
        #expect(await store.recentFolders().isEmpty)
    }

    @Test func excludedFoldersAreNeverRecorded() async throws {
        let fixture = try StoreFixture()
        let store = open(fixture)
        let start = try fixture.folder("Start")
        #expect(await store.recordFolderVisit(start, origin: .user, isStartLocation: true) == false)
        #expect(await store.recordFolderVisit(URL(fileURLWithPath: "/", isDirectory: true), origin: .user) == false)
        let package = try fixture.folder("Tool.app/Contents/Resources")
        #expect(await store.recordFolderVisit(package, origin: .user) == false)
        let file = try fixture.file("plain.txt")
        #expect(await store.recordFolderVisit(file, origin: .user) == false)
        #expect(store.rankedFrequentFolders(limit: 10).isEmpty)
    }

    @Test func temporaryDirectoriesAreExcludedByDefault() async throws {
        let fixture = try StoreFixture()
        let store = RecentItemsStore.openSynchronously(fixture.environment)
        let temporary = try fixture.folder("InTemp")
        #expect(temporary.path.hasPrefix("/private/var/folders") || temporary.path.hasPrefix("/private/tmp") || temporary.path.hasPrefix(URL(fileURLWithPath: NSTemporaryDirectory()).resolvingSymlinksInPath().path))
        #expect(await store.recordFolderVisit(temporary, origin: .user) == false)
        #expect(RecentItemsStore.Options.temporaryRoots.contains("/private/tmp"))
        #expect(RecentItemsStore.Options.temporaryRoots.contains("/private/var/folders"))
    }

    @Test func frequentFoldersSkipPinnedRemovedAndDeletedFoldersAndHonourTheLimit() async throws {
        let fixture = try StoreFixture()
        let store = open(fixture)
        var folders: [URL] = []
        for index in 0..<6 {
            let folder = try fixture.folder("F\(index)")
            folders.append(folder)
            for _ in 0...index { _ = await store.recordFolderVisit(folder, origin: .user) }
        }
        store.hideFrequent(folders[5])
        try FileManager.default.removeItem(at: folders[4])
        let result = await store.frequentFolders(limit: 2, excluding: [folders[3].path])
        #expect(result.map(\.url.lastPathComponent) == ["F2", "F1"])
        #expect(await store.frequentFolders(limit: 0).isEmpty)
        // The deleted folder was dropped from the store.
        #expect(!store.rankedFrequentFolders(limit: 10).contains { $0.url.lastPathComponent == "F4" })
    }

    @Test func removeFromQuickAccessIsPermanentUntilHistoryIsClearedAndUndoable() async throws {
        let fixture = try StoreFixture()
        let store = open(fixture)
        let folder = try fixture.folder("Hidden")
        _ = await store.recordFolderVisit(folder, origin: .user)
        let token = store.hideFrequent(folder)
        #expect(store.isFrequentHidden(folder))
        #expect(await store.recordFolderVisit(folder, origin: .user) == false)
        #expect(store.rankedFrequentFolders(limit: 10).isEmpty)
        store.undoHideFrequent(token)
        #expect(store.rankedFrequentFolders(limit: 10).count == 1)
        store.hideFrequent(folder)
        store.clearHistory()
        #expect(!store.isFrequentHidden(folder))
        #expect(await store.recordFolderVisit(folder, origin: .user))
    }

    @Test func switchingFrequentFoldersOffAndOnRestoresRemovedFolders() async throws {
        let fixture = try StoreFixture()
        let store = open(fixture)
        let folder = try fixture.folder("Again")
        _ = await store.recordFolderVisit(folder, origin: .user)
        store.hideFrequent(folder)
        store.setPrivacy(.init(showRecentFiles: true, showFrequentFolders: false))
        store.setPrivacy(.init(showRecentFiles: true, showFrequentFolders: true))
        #expect(!store.isFrequentHidden(folder))
    }

    @Test func applyingTheStoredSwitchesAtLaunchKeepsTheExclusions() async throws {
        let fixture = try StoreFixture()
        let store = open(fixture)
        let folder = try fixture.folder("Excluded")
        _ = await store.recordFolderVisit(folder, origin: .user)
        store.hideFrequent(folder)
        store.setPrivacy(.init(showRecentFiles: true, showFrequentFolders: false), isUserChange: false)
        store.setPrivacy(.init(), isUserChange: false)
        #expect(store.isFrequentHidden(folder))
    }

    @Test func privacySwitchStopsRecordingAndShowsNothing() async throws {
        let fixture = try StoreFixture()
        let store = open(fixture)
        let folder = try fixture.folder("Private")
        _ = await store.recordFolderVisit(folder, origin: .user)
        store.setPrivacy(.init(showRecentFiles: true, showFrequentFolders: false))
        #expect(await store.recordFolderVisit(folder, origin: .user) == false)
        #expect(await store.recordNavigation(to: folder, origin: .user) == false)
        #expect(store.rankedFrequentFolders(limit: 10).isEmpty)
        #expect(await store.frequentFolders(limit: 10).isEmpty)
        #expect(await store.recentFolders().isEmpty)
        #expect(store.frecencyScore(for: folder) == 0)
        store.setPrivacy(.init())
        #expect(store.rankedFrequentFolders(limit: 10).first?.visitCount == 1)
    }

    @Test func frecencyAndDistinctVisitDays() async throws {
        let fixture = try StoreFixture()
        let store = open(fixture)
        let folder = try fixture.folder("Daily")
        for _ in 0..<3 {
            _ = await store.recordFolderVisit(folder, origin: .user)
            fixture.clock.advance(by: FrecencyScoring.day)
        }
        #expect(store.frecencyScore(for: folder) > 0)
        #expect(store.distinctVisitDays(for: folder) == 3)
        #expect(store.distinctVisitDays(for: try fixture.folder("Never")) == 0)
    }

    @Test func seedingFromFinderHappensOnce() async throws {
        let fixture = try StoreFixture()
        let store = open(fixture)
        let a = try fixture.folder("FinderA"), b = try fixture.folder("FinderB")
        let entries = [a, b].map { url in
            FinderPreferencesReader.RecentFolder(name: url.lastPathComponent, bookmark: try? url.bookmarkData())
        } + [FinderPreferencesReader.RecentFolder(name: "Gone", bookmark: nil)]
        #expect(await store.seedFromFinder(entries) == 2)
        #expect(store.rankedFrequentFolders(limit: 10).map(\.url.lastPathComponent) == ["FinderA", "FinderB"])
        #expect(await store.seedFromFinder(entries) == 0)
    }

    // MARK: Privacy-protected locations (NAV-151)

    /// A store whose bookmark resolution is recorded, on a fixture home with protected folders.
    private func protectedFixture() throws -> (StoreFixture, RecordingBookmarkResolver, RecentItemsStore) {
        let fixture = try StoreFixture(standardFolders: StoreFixture.standardFolders + ["Library/Mobile Documents/com~apple~CloudDocs"])
        let recorder = RecordingBookmarkResolver()
        var environment = fixture.environment
        environment.bookmarks = recorder
        return (fixture, recorder, RecentItemsStore.openSynchronously(environment, options: fixture.recentItemsOptions()))
    }

    /// NAV-151: the frequent-folder refresh (Home, Go menu, Dock menu, navigation pane,
    /// AutoSuggest), Go ▸ Recent Folders and Home ▸ Recent never touch a path inside Desktop,
    /// Documents, Downloads or iCloud Drive without Full Disk Access: no resolution is recorded
    /// for them, while unprotected folders are still checked.
    @Test func refreshesNeverTouchPrivacyProtectedFolders() async throws {
        let (fixture, recorder, store) = try protectedFixture()
        let home = fixture.environment.homeDirectory.path
        let protected = try [
            fixture.folder("home/Desktop/Shots"), fixture.folder("home/Documents/Project"), fixture.folder("home/Downloads/Inbox"),
            fixture.folder("home/Library/Mobile Documents/com~apple~CloudDocs/Plans"),
        ]
        let open = try fixture.folder("Work")
        for folder in protected + [open] {
            #expect(await store.recordFolderVisit(folder, origin: .user))
            #expect(await store.recordNavigation(to: folder, origin: .user))
        }
        #expect(await store.recordFileOpened(try fixture.file("home/Documents/Project/report.txt")))
        #expect(await store.recordFileOpened(try fixture.file("Work/notes.txt")))
        #expect(store.backgroundAccess == .unprotectedOnly)
        recorder.reset()

        let frequent = await store.frequentFolders(limit: 10)
        let recent = await store.recentFolders()
        let files = await store.recentFiles(limit: 10)
        let touched = recorder.paths
        #expect(touched.contains { $0.hasSuffix("/Work") }, "unprotected folders are still resolved")
        #expect(touched.allSatisfy { !PrivacyProtectedLocations.isProtected($0, homeDirectory: home) }, "\(touched)")
        // The protected entries stay listed with their last known paths.
        #expect(Set(frequent.map(\.url.lastPathComponent)) == ["Shots", "Project", "Inbox", "Plans", "Work"])
        #expect(Set(recent.map(\.url.lastPathComponent)) == ["Shots", "Project", "Inbox", "Plans", "Work"])
        #expect(files.count == 2 && files.allSatisfy { $0.isAvailable })

        // Nothing is checked, so a deleted protected folder stays until access exists.
        try FileManager.default.removeItem(at: protected[0])
        recorder.reset()
        #expect(await store.frequentFolders(limit: 10).count == 5)
        #expect(recorder.paths.allSatisfy { !PrivacyProtectedLocations.isProtected($0, homeDirectory: home) })
    }

    /// NAV-151: a protected root the user opened may be refreshed; Full Disk Access allows every
    /// root (and deleted folders are dropped again).
    @Test func openedRootsAndFullDiskAccessAllowTheRefresh() async throws {
        let (fixture, recorder, store) = try protectedFixture()
        let home = fixture.environment.homeDirectory.path
        let desktop = try fixture.folder("home/Desktop/Shots")
        let documents = try fixture.folder("home/Documents/Project")
        for folder in [desktop, documents] {
            _ = await store.recordFolderVisit(folder, origin: .user)
            _ = await store.recordNavigation(to: folder, origin: .user)
        }
        store.setBackgroundAccess(PrivacyProtectedLocations.BackgroundAccess(openedRoots: [documents.path]))
        recorder.reset()
        _ = await store.recentFolders()
        #expect(recorder.paths.contains { $0.hasSuffix("/Documents/Project") })
        #expect(!recorder.paths.contains { $0.contains("/Desktop/") })

        try FileManager.default.removeItem(at: desktop)
        store.setBackgroundAccess(.fullDiskAccess)
        recorder.reset()
        let refreshed = await store.frequentFolders(limit: 10)
        #expect(recorder.paths.contains { PrivacyProtectedLocations.isProtected($0, homeDirectory: home) })
        #expect(refreshed.map(\.url.lastPathComponent) == ["Project"])
        #expect(await store.recentFolders().map(\.url.lastPathComponent) == ["Project"])
    }

    /// NAV-151: the ranked lists (and the path identity of every entry) come from the stored
    /// paths alone: no directory check reaches the disk. A recorded file that is a folder by now
    /// still has a file URL, which shows that its path was not looked up.
    @Test func theRankedListsDoNotLookUpTheStoredPaths() async throws {
        let (fixture, recorder, store) = try protectedFixture()
        let file = try fixture.file("home/Documents/Project/report.txt")
        let folder = try fixture.folder("home/Desktop/Shots")
        #expect(await store.recordFileOpened(file))
        #expect(await store.recordFolderVisit(folder, origin: .user))
        try FileManager.default.removeItem(at: file)
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        recorder.reset()
        let files = store.visibleRecentFiles(limit: 10)
        #expect(files.map(\.url.lastPathComponent) == ["report.txt"])
        #expect(files.first?.url.hasDirectoryPath == false, "the stored path was not checked on disk")
        let ranked = store.rankedFrequentFolders(limit: 10, excluding: [fixture.url("home/Desktop").path])
        #expect(ranked.map(\.url.lastPathComponent) == ["Shots"])
        #expect(recorder.paths.isEmpty, "\(recorder.paths)")
    }

    /// NAV-151: Finder's recent folders in protected locations are seeded from the path stored in
    /// the bookmark, without resolving them.
    @Test func finderSeedsInProtectedFoldersAreKeptWithoutTouchingThem() async throws {
        let (fixture, recorder, store) = try protectedFixture()
        let home = fixture.environment.homeDirectory.path
        let protectedFolder = try fixture.folder("home/Downloads/Finder")
        let openFolder = try fixture.folder("FinderOpen")
        let entries = [protectedFolder, openFolder].map { url in
            FinderPreferencesReader.RecentFolder(name: url.lastPathComponent, bookmark: try? url.bookmarkData())
        }
        #expect(await store.seedFromFinder(entries) == 2)
        #expect(recorder.paths.contains { $0.hasSuffix("/FinderOpen") })
        #expect(recorder.paths.allSatisfy { !PrivacyProtectedLocations.isProtected($0, homeDirectory: home) }, "\(recorder.paths)")
        #expect(Set(store.rankedFrequentFolders(limit: 10).map(\.url.lastPathComponent)) == ["Finder", "FinderOpen"])
    }

    // MARK: Recent folders (NAV-141)

    @Test func recentFoldersListTheLastTenDistinctFoldersNewestFirst() async throws {
        let fixture = try StoreFixture()
        let recorded = Mutex<[URL]>([])
        let store = open(fixture) { url in recorded.withLock { $0.append(url) } }
        var folders: [URL] = []
        for index in 0..<12 {
            let folder = try fixture.folder("R\(index)")
            folders.append(folder)
            #expect(await store.recordNavigation(to: folder, origin: .user))
            fixture.clock.advance(by: 1)
        }
        _ = await store.recordNavigation(to: folders[3], origin: .user)
        let recent = await store.recentFolders()
        #expect(recent.count == 10)
        #expect(recent.first?.url.lastPathComponent == "R3")
        #expect(recent.map(\.url.lastPathComponent) == ["R3", "R11", "R10", "R9", "R8", "R7", "R6", "R5", "R4", "R2"])
        // Every recorded folder went to the system recents (NSDocumentController spy).
        #expect(recorded.withLock { $0.count } == 13)
    }

    @Test func deletedRecentFoldersDisappearWhenTheMenuOpens() async throws {
        let fixture = try StoreFixture()
        let store = open(fixture)
        let keep = try fixture.folder("Keep"), gone = try fixture.folder("Gone")
        _ = await store.recordNavigation(to: keep, origin: .user)
        _ = await store.recordNavigation(to: gone, origin: .user)
        try FileManager.default.removeItem(at: gone)
        #expect(await store.recentFolders().map(\.url.lastPathComponent) == ["Keep"])
    }

    @Test func clearMenuEmptiesRecentFolders() async throws {
        let fixture = try StoreFixture()
        let store = open(fixture)
        _ = await store.recordNavigation(to: try fixture.folder("Any"), origin: .user)
        store.clearRecentFolders()
        #expect(await store.recentFolders().isEmpty)
    }

    // MARK: Recent files (PANE-046, PANE-047)

    @Test func openedFilesAppearNewestFirstUpToTheLimit() async throws {
        let fixture = try StoreFixture()
        let store = open(fixture)
        for index in 0..<25 {
            #expect(await store.recordFileOpened(try fixture.file("doc\(index).txt")))
            fixture.clock.advance(by: 1)
        }
        let recent = await store.recentFiles(limit: 20)
        #expect(recent.count == 20)
        #expect(recent.first?.url.lastPathComponent == "doc24.txt")
        #expect(recent.allSatisfy { $0.isAvailable })
    }

    @Test func foldersApplicationsAndExecutablesAreNeverRecent() async throws {
        let fixture = try StoreFixture()
        let store = open(fixture)
        #expect(await store.recordFileOpened(try fixture.folder("Folder")) == false)
        #expect(await store.recordFileOpened(try fixture.folder("Tool.app")) == false)
        let external = [
            RecentItemsStore.ExternalRecent(url: URL(fileURLWithPath: "/Applications/Other.app"), lastUsed: fixture.clock.now, isApplication: true),
            RecentItemsStore.ExternalRecent(url: URL(fileURLWithPath: "/Users/alex/Folder"), lastUsed: fixture.clock.now, isFolder: true),
        ]
        #expect(store.visibleRecentFiles(merging: external, limit: 20).isEmpty)
    }

    @Test func ownRecordsAreMergedWithSpotlightUsingTheNewerDate() async throws {
        let fixture = try StoreFixture()
        let store = open(fixture)
        let file = try fixture.file("shared.txt")
        _ = await store.recordFileOpened(file)
        _ = await store.recordFileOpened(file)
        let later = fixture.clock.now.addingTimeInterval(100)
        let other = URL(fileURLWithPath: "/Users/alex/Other.pdf")
        let merged = store.visibleRecentFiles(merging: [
            .init(url: file, lastUsed: later),
            .init(url: other, lastUsed: fixture.clock.now.addingTimeInterval(50)),
        ], limit: 10)
        #expect(merged.map(\.url.lastPathComponent) == ["shared.txt", "Other.pdf"])
        #expect(merged[0].dateAccessed == later)
        #expect(merged[0].timesOpened == 2)
        #expect(merged[1].timesOpened == 0)
    }

    @Test func removeFromRecentHidesUntilTheFileIsOpenedAgainAndIsUndoable() async throws {
        let fixture = try StoreFixture()
        let store = open(fixture)
        let a = try fixture.file("a.txt"), b = try fixture.file("b.txt")
        _ = await store.recordFileOpened(a)
        _ = await store.recordFileOpened(b)
        fixture.clock.advance(by: 1)
        let token = store.hideRecent([a, b])
        #expect(store.visibleRecentFiles(limit: 10).isEmpty)
        #expect(FileManager.default.fileExists(atPath: a.path))
        store.undoHideRecent(token)
        #expect(store.visibleRecentFiles(limit: 10).count == 2)
        store.hideRecent([a])
        fixture.clock.advance(by: 1)
        _ = await store.recordFileOpened(a)
        #expect(store.visibleRecentFiles(limit: 10).first?.url.lastPathComponent == "a.txt")
        // A Spotlight date older than the removal stays hidden; a newer one brings it back.
        let other = URL(fileURLWithPath: "/Users/alex/Spot.txt")
        store.hideRecent([other])
        #expect(!store.visibleRecentFiles(merging: [.init(url: other, lastUsed: fixture.clock.now.addingTimeInterval(-5))], limit: 10).contains { $0.url == other })
        #expect(store.visibleRecentFiles(merging: [.init(url: other, lastUsed: fixture.clock.now.addingTimeInterval(5))], limit: 10).contains { $0.url == other })
    }

    @Test func missingFilesAreDimmedAndRenamedFilesFollow() async throws {
        let fixture = try StoreFixture()
        let store = open(fixture)
        let renamed = try fixture.file("before.txt"), deleted = try fixture.file("deleted.txt")
        _ = await store.recordFileOpened(renamed)
        _ = await store.recordFileOpened(deleted)
        let target = fixture.url("after.txt")
        try FileManager.default.moveItem(at: renamed, to: target)
        try FileManager.default.removeItem(at: deleted)
        let recent = await store.recentFiles(limit: 10)
        #expect(recent.first { $0.url.lastPathComponent == "deleted.txt" }?.isAvailable == false)
        #expect(recent.contains { $0.url.lastPathComponent == "after.txt" && $0.isAvailable })
    }

    @Test func privacyOffHidesTheSectionAndRecordsNothing() async throws {
        let fixture = try StoreFixture()
        let store = open(fixture)
        let file = try fixture.file("x.txt")
        _ = await store.recordFileOpened(file)
        store.setPrivacy(.init(showRecentFiles: false, showFrequentFolders: true))
        #expect(await store.recordFileOpened(try fixture.file("y.txt")) == false)
        #expect(await store.recentFiles(limit: 20).isEmpty)
        store.setPrivacy(.init())
        #expect(store.visibleRecentFiles(limit: 20).map(\.url.lastPathComponent) == ["x.txt"])
    }

    @Test func clearHistorySetsTheBaselineAndClearsEverything() async throws {
        let fixture = try StoreFixture()
        let store = open(fixture)
        let file = try fixture.file("old.txt")
        _ = await store.recordFileOpened(file)
        _ = await store.recordFolderVisit(try fixture.folder("Freq"), origin: .user)
        _ = await store.recordNavigation(to: try fixture.folder("Nav"), origin: .user)
        fixture.clock.advance(by: 1)
        store.clearHistory()
        #expect(store.recentsBaseline == fixture.clock.now)
        #expect(store.visibleRecentFiles(limit: 10).isEmpty)
        #expect(store.rankedFrequentFolders(limit: 10).isEmpty)
        #expect(await store.recentFolders().isEmpty)
        // Spotlight recents used before the baseline stay hidden; newer ones show.
        let spot = URL(fileURLWithPath: "/Users/alex/Before.txt")
        #expect(store.visibleRecentFiles(merging: [.init(url: spot, lastUsed: fixture.clock.now.addingTimeInterval(-60))], limit: 10).isEmpty)
        #expect(store.visibleRecentFiles(merging: [.init(url: spot, lastUsed: fixture.clock.now.addingTimeInterval(60))], limit: 10).count == 1)
    }

    @Test func historySurvivesARelaunchAndToleratesACorruptFile() async throws {
        let fixture = try StoreFixture()
        do {
            let store = open(fixture)
            _ = await store.recordFolderVisit(try fixture.folder("Persisted"), origin: .user)
            store.flushSynchronously()
        }
        #expect(open(fixture).rankedFrequentFolders(limit: 10).map(\.url.lastPathComponent) == ["Persisted"])
        try fixture.writeStoreFile(StoreFileName.recentItems, "{{{")
        let recovered = open(fixture)
        #expect(recovered.loadStatus.recoveredFromCorruption)
        #expect(recovered.rankedFrequentFolders(limit: 10).isEmpty)
    }

    @Test func changesAreBroadcast() async throws {
        let fixture = try StoreFixture()
        let store = open(fixture)
        let recorder = StreamRecorder(store.changes())
        _ = await store.recordFileOpened(try fixture.file("z.txt"))
        try await eventually { (recorder.elements.last?.generation ?? 0) > 0 }
    }
}

/// A bookmark resolver that records every path it bookmarks or resolves (NAV-151: "no calls
/// recorded" for privacy-protected paths), backed by the system resolver.
final class RecordingBookmarkResolver: BookmarkResolving {
    private let system = SystemBookmarkResolver()
    private let recorded = Mutex<[String]>([])

    func bookmark(for url: URL) -> StoredBookmark {
        recorded.withLock { $0.append(url.path) }
        return system.bookmark(for: url)
    }

    func resolve(_ bookmark: StoredBookmark, homeDirectory: URL) -> BookmarkResolution {
        recorded.withLock { $0.append(bookmark.expandedPath(homeDirectory: homeDirectory)) }
        return system.resolve(bookmark, homeDirectory: homeDirectory)
    }

    /// The paths asked for since the last ``reset()``.
    var paths: [String] { recorded.withLock { $0 } }

    func reset() {
        recorded.withLock { $0.removeAll() }
    }
}
