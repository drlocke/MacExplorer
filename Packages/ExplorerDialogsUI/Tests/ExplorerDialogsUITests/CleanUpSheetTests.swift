import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerOperations
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
@testable import ExplorerDialogsUI

/// A scripted Clean Up file system that records every removal (every access goes through `lock`).
nonisolated final class FakeCleanUpFileSystem: CleanUpFileSystem, @unchecked Sendable {
    private let lock = NSLock()
    private var childrenByPath: [String: [CleanUpEntry]] = [:]
    private var large: [CleanUpEntry] = []
    private var links: [String: String] = [:]
    private var removed: [URL] = []
    private var largeFileRequests: [(root: URL, minimum: Int64, excluded: [URL])] = []
    private var policies: Set<DatalessIOPolicy> = []

    func setChildren(_ entries: [CleanUpEntry], of folder: URL) { lock.withLock { childrenByPath[CleanUpSafety.canonicalPath(folder)] = entries } }
    func setLargeFiles(_ entries: [CleanUpEntry]) { lock.withLock { large = entries } }
    /// Makes the folder at `path` a symbolic link to `target`.
    func setLink(_ path: String, to target: String) { lock.withLock { links[path] = target } }
    var removedItems: [URL] { lock.withLock { removed } }
    /// The dataless-file policies of the threads that listed and searched folders.
    var scanPolicies: Set<DatalessIOPolicy> { lock.withLock { policies } }
    var largeFileSearches: [(root: URL, minimum: Int64, excluded: [URL])] { lock.withLock { largeFileRequests } }

    func children(of folder: URL, isCancelled: @Sendable () -> Bool) -> [CleanUpEntry]? {
        lock.withLock {
            policies.insert(.currentThread)
            return childrenByPath[CleanUpSafety.canonicalPath(folder)]
        }
    }

    func largeFiles(below root: URL, minimumSize: Int64, excluding: [URL], isCancelled: @Sendable () -> Bool) -> [CleanUpEntry] {
        lock.withLock {
            policies.insert(.currentThread)
            largeFileRequests.append((root, minimumSize, excluding))
            return large
        }
    }

    func resolvingSymbolicLinks(_ url: URL) -> URL {
        let path = CleanUpSafety.canonicalPath(url)
        return lock.withLock {
            for (link, target) in links where path == link || path.hasPrefix(link + "/") {
                return URL(filePath: target + path.dropFirst(link.count))
            }
            return url
        }
    }

    func removeItem(at url: URL) throws(ExplorerError) {
        lock.withLock { removed.append(url) }
    }
}

/// Clean Up… of a volume (DEV-021, PANE-145): the checklist with sizes and a total, the
/// review lists, the path rule and the operations of [Clean Up].
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct CleanUpSheetTests {
    static let day: TimeInterval = 24 * 60 * 60
    static let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    static func startupVolume() -> VolumeRecord {
        var volume = FakeVolumeEvents.volume(name: "Macintosh HD", mountPoint: "/", uuid: "BOOT-1", kind: .startup)
        volume.capacity = VolumeCapacity(total: 500_000_000_000, available: 100_000_000_000, availableForImportantUsage: 112_000_000_000)
        return volume
    }

    /// A coordinator fixture whose Clean Up works on its own folders only.
    private func makeFixture() async throws -> (CoordinatorFixture, URL) {
        let fixture = try await CoordinatorFixture.make()
        let archives = try fixture.base.temp.createFolder("archives")
        fixture.coordinator.cleanUpDialogs.archiveTemporaryRoot = archives
        fixture.coordinator.cleanUpDialogs.now = { Date() }
        return (fixture, archives)
    }

    /// Writes a file of `size` bytes.
    @discardableResult
    private func write(_ fixture: CoordinatorFixture, _ path: String, size: Int = 4_096) throws -> URL {
        let url = fixture.base.url(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 7, count: size).write(to: url)
        return url
    }

    /// Starts Clean Up of the startup volume and waits until every category is computed.
    private func start(_ fixture: CoordinatorFixture, volume: VolumeRecord = startupVolume()) async throws -> (Task<CleanUpPlan?, Never>, CleanUpSheet) {
        let dialogs = fixture.coordinator.cleanUpDialogs
        let task = Task { await dialogs.cleanUp(volume: volume, placement: .sheet(parent: fixture.browser)) }
        _ = try await fixture.base.waitForPresentation()
        let sheet = try #require(dialogs.currentSheet)
        try await eventuallyOnMain("the scan finishes") { !sheet.model.isScanning }
        return (task, sheet)
    }

    private func canonical(_ url: URL) -> String { CleanUpSafety.canonicalPath(url) }

    // MARK: Checklist

    @Test func theChecklistShowsEveryCategoryWithSizesAndARunningTotal() async throws {
        let (fixture, archives) = try await makeFixture()
        try write(fixture, ".Trash/old report.pdf", size: 20_000)
        try write(fixture, "Library/Caches/com.example.editor/cache.db", size: 30_000)
        try write(fixture, "Library/Caches/de.macexplorer.MacExplorer/RDP/server.rdp", size: 1_000)
        try FileManager.default.createDirectory(at: archives.appending(path: "a1b2c3"), withIntermediateDirectories: true)
        try Data(repeating: 1, count: 8_000).write(to: archives.appending(path: "a1b2c3/entry.txt"))
        let download = try write(fixture, "Downloads/installer.dmg", size: 50_000)
        let movie = try write(fixture, "Movies/holiday.mov", size: 200_000)
        try write(fixture, "Library/Application Support/big.store", size: 300_000)
        fixture.settingsSystem.thumbnailCacheUsage = 12_000_000
        let dialogs = fixture.coordinator.cleanUpDialogs
        dialogs.largeFileMinimum = 100_000
        dialogs.now = { Date().addingTimeInterval(100 * Self.day) }
        let (task, sheet) = try await start(fixture)
        #expect(sheet.model.categoryIDs == [.volumeTrash, .appCaches, .userCaches, .largeFiles, .oldDownloads])
        #expect(sheet.window.title == loc("cleanUp.title \("Macintosh HD")"))
        let trash = try #require(sheet.model.categories[.volumeTrash])
        #expect(trash.itemCount == 1)
        #expect(trash.size >= 20_000)
        let caches = try #require(sheet.model.categories[.appCaches])
        #expect(caches.extraBytes == 12_000_000, "the thumbnail memory cache counts")
        #expect(Set(caches.items.map(\.name)) == ["a1b2c3", "RDP"])
        let userCaches = try #require(sheet.model.categories[.userCaches])
        #expect(userCaches.items.map(\.name) == ["com.example.editor"], "MacExplorer's own cache folder is not a user cache")
        #expect(sheet.model.categories[.largeFiles]?.items.map { canonical($0.url) } == [canonical(movie)], "~/Library is never searched")
        #expect(sheet.model.categories[.oldDownloads]?.items.map { canonical($0.url) } == [canonical(download)])
        #expect(sheet.checkBoxes[.appCaches]?.state == .on, "MacExplorer's caches are checked")
        for id: CleanUpCategoryID in [.volumeTrash, .userCaches, .largeFiles, .oldDownloads] {
            #expect(sheet.checkBoxes[id]?.state == .off, "\(id) starts unchecked")
            #expect(sheet.checkBoxes[id]?.isEnabled == true)
        }
        let formatter = DialogFormatter(settings: fixture.base.app.settings)
        #expect(sheet.sizeLabels[.appCaches]?.stringValue == formatter.size(caches.size))
        #expect(sheet.totalLabel.stringValue == loc("cleanUp.total \(formatter.size(caches.size))"))
        sheet.setChecked(.userCaches, true)
        #expect(sheet.model.total == caches.size + userCaches.size)
        #expect(sheet.totalLabel.stringValue == loc("cleanUp.total \(formatter.size(caches.size + userCaches.size))"))
        #expect(sheet.summaryLabel.stringValue == loc("cleanUp.summary \(formatter.size(sheet.model.maximum)) \("Macintosh HD")"))
        #expect(sheet.purgeableLabel.stringValue == loc("cleanUp.purgeable \(formatter.size(12_000_000_000))"))
        sheet.cancelButton.performClick(nil)
        #expect(await task.value == nil)
    }

    @Test func theReviewListsShowTheFilesAndUncheckedFilesStay() async throws {
        let (fixture, _) = try await makeFixture()
        try write(fixture, "Downloads/first.zip", size: 10_000)
        let second = try write(fixture, "Downloads/second.zip", size: 20_000)
        let dialogs = fixture.coordinator.cleanUpDialogs
        dialogs.now = { Date().addingTimeInterval(100 * Self.day) }
        let (task, sheet) = try await start(fixture)
        let list = try #require(sheet.lists[.oldDownloads])
        #expect(list.numberOfRows == 2)
        #expect(list.accessibilityLabel() == loc("cleanUp.category.oldDownloads"))
        #expect(list.enclosingScrollView?.isHidden == false)
        #expect(sheet.lists[.largeFiles]?.enclosingScrollView?.isHidden == true, "no large files, no list")
        let items = try #require(sheet.model.categories[.oldDownloads]?.items)
        let firstItem = try #require(items.first { $0.name == "first.zip" })
        let secondItem = try #require(items.first { $0.name == "second.zip" })
        sheet.setChecked(.oldDownloads, true)
        sheet.setIncluded(firstItem.url, false)
        #expect(sheet.model.bytes(of: .oldDownloads) == secondItem.size)
        let plan = sheet.model.plan(safety: CleanUpSafety(scope: sheet.model.scope, resolve: { $0 }))
        #expect(plan.trashedItems.map(canonical) == [canonical(second)])
        sheet.cancelButton.performClick(nil)
        _ = await task.value
    }

    // MARK: Clean Up

    @Test func onlyOldDownloadsMovesThemToTheTrashAndIsUndoable() async throws {
        let (fixture, archives) = try await makeFixture()
        let old = try write(fixture, "Downloads/old setup.pkg", size: 40_000)
        try write(fixture, "Library/Caches/com.example.editor/cache.db")
        try FileManager.default.createDirectory(at: archives.appending(path: "f00d"), withIntermediateDirectories: true)
        try write(fixture, ".Trash/deleted.txt")
        let dialogs = fixture.coordinator.cleanUpDialogs
        dialogs.now = { Date().addingTimeInterval(100 * Self.day) }
        let (task, sheet) = try await start(fixture)
        sheet.setChecked(.appCaches, false)
        sheet.setChecked(.oldDownloads, true)
        #expect(sheet.cleanUpButton.isEnabled)
        sheet.cleanUpButton.performClick(nil)
        let app = fixture.base.app
        try await eventuallyOnMain("the move is submitted") { app.operations.jobs.contains { $0.progress.kind == .moveToTrash } }
        let plan = try #require(await task.value)
        #expect(plan.trashedItems.map(canonical) == [canonical(old)])
        #expect(plan.emptiedTrashVolume == nil && plan.userCacheItems.isEmpty && plan.appCacheItems.isEmpty && !plan.clearsThumbnails)
        let requests = fixture.base.fakes.jobs.deleteRequests
        #expect(requests.count == 1)
        #expect(requests.first?.permanently == false, "moved to the Trash, never deleted")
        #expect(requests.first?.items.map(canonical) == [canonical(old)])
        #expect(!fixture.base.fakes.jobs.intents.contains { if case .emptyTrash = $0 { true } else { false } })
        #expect(fixture.settingsSystem.calls.isEmpty, "the thumbnail cache stays")
        // The engine's outcome carries the undo record; the center registers it.
        let job = try #require(app.operations.jobs.first { $0.progress.kind == .moveToTrash })
        let record = UndoRecord(kind: .moveToTrash, items: [UndoRecord.Item(before: .path(.init(path: old.dialogPath)),
                                                                            after: .trash(.init(path: fixture.base.url(".Trash/old setup.pkg").dialogPath)))],
                                date: Date())
        try await fixture.base.finish(job.id, outcome: OperationOutcome(affectedItems: [old], undo: record))
        try await eventuallyOnMain("Undo Move to Trash") { app.undo.canUndo }
        #expect(app.undo.undoActionName == UndoRecord.Action.moveToTrash.name)
    }

    @Test func everyCheckedCategoryRunsAsItsOperation() async throws {
        let (fixture, archives) = try await makeFixture()
        let cache = archives.appending(path: "c0ffee")
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        let userCache = try write(fixture, "Library/Caches/com.example.editor/cache.db").deletingLastPathComponent()
        try write(fixture, ".Trash/deleted.txt")
        fixture.settingsSystem.thumbnailCacheUsage = 5_000_000
        let fileSystem = FakeCleanUpFileSystem()
        let home = fixture.base.app.homeDirectory
        let old = Date().addingTimeInterval(-10 * Self.day)
        fileSystem.setChildren([CleanUpEntry(url: home.appending(path: ".Trash/deleted.txt"), size: 4_096)], of: home.appending(path: ".Trash"))
        fileSystem.setChildren([CleanUpEntry(url: cache, size: 9_000, dateModified: old)], of: archives)
        fileSystem.setChildren([CleanUpEntry(url: userCache, size: 4_096, dateModified: old)], of: home.appending(path: "Library/Caches"))
        let dialogs = fixture.coordinator.cleanUpDialogs
        dialogs.fileSystem = fileSystem
        fixture.base.app.dialogs = fixture.coordinator
        let (task, sheet) = try await start(fixture)
        sheet.setChecked(.volumeTrash, true)
        sheet.setChecked(.userCaches, true)
        // Empty Trash and Delete Permanently ask first; both are confirmed.
        var confirmations = 0
        fixture.base.host.onPresent = { presentation in
            confirmations += 1
            presentation.window.button(identifier: "dialog.button.confirm")?.performClick(nil)
        }
        sheet.cleanUpButton.performClick(nil)
        let app = fixture.base.app
        try await eventuallyOnMain("the Trash is emptied") { app.operations.jobs.contains { $0.progress.kind == .emptyTrash } }
        let emptying = try #require(app.operations.jobs.first { $0.progress.kind == .emptyTrash })
        if case .emptyTrash(let volume)? = fixture.base.fakes.jobs.intents.last { #expect(volume?.dialogPath == "/") }
        try await fixture.base.finish(emptying.id)
        try await eventuallyOnMain("the user caches are deleted") { !fixture.base.fakes.jobs.deleteRequests.isEmpty }
        let plan = try #require(await task.value)
        #expect(plan.clearsThumbnails)
        #expect(fixture.settingsSystem.calls.contains(.clearThumbnailCache))
        #expect(fileSystem.removedItems.map(canonical) == [canonical(cache)], "MacExplorer's caches are removed at once")
        #expect(fixture.base.fakes.jobs.deleteRequests.map(\.permanently) == [true])
        #expect(fixture.base.fakes.jobs.deleteRequests.first?.items.map(canonical) == [canonical(userCache)])
        #expect(confirmations == 2, "Empty Trash and Delete Permanently were confirmed")
    }

    @Test func cancelRemovesNothing() async throws {
        let (fixture, archives) = try await makeFixture()
        try FileManager.default.createDirectory(at: archives.appending(path: "beef"), withIntermediateDirectories: true)
        let fileSystem = FakeCleanUpFileSystem()
        fileSystem.setChildren([CleanUpEntry(url: archives.appending(path: "beef"), size: 1_000, dateModified: .distantPast)], of: archives)
        fixture.coordinator.cleanUpDialogs.fileSystem = fileSystem
        let (task, sheet) = try await start(fixture)
        #expect(sheet.checkBoxes[.appCaches]?.state == .on)
        deliver(Keys.escape, to: sheet.window)
        #expect(await task.value == nil)
        await fixture.base.settle()
        #expect(fileSystem.removedItems.isEmpty)
        #expect(fixture.base.fakes.jobs.deleteRequests.isEmpty)
        #expect(fixture.base.fakes.jobs.intents.isEmpty)
        #expect(fixture.settingsSystem.calls.isEmpty)
    }

    /// DEV-067: folders that are only in the cloud are not loaded to measure them.
    @Test func theScanNeverDownloads() async {
        let fileSystem = FakeCleanUpFileSystem()
        let home = URL(filePath: "/Users/alex", directoryHint: .isDirectory)
        let scope = CleanUpScope(volumeRoot: URL(filePath: "/"), volumeName: "Macintosh HD", homeDirectory: home, holdsHome: true,
                                 trashFolders: [home.appending(path: ".Trash")], appCacheFolders: [])
        var count = 0
        for await _ in CleanUpScanner(fileSystem: fileSystem).scan(scope) { count += 1 }
        #expect(count == scope.categories.count)
        #expect(!fileSystem.largeFileSearches.isEmpty)
        #expect(fileSystem.scanPolicies == [.doNotMaterialize])
    }

    // MARK: Path rule

    @Test func nothingOutsideTheHomeFolderTheTrashAndMacExplorersCachesIsEverTouched() async throws {
        let (fixture, archives) = try await makeFixture()
        let home = fixture.base.app.homeDirectory
        let old = Date().addingTimeInterval(-200 * Self.day)
        let fileSystem = FakeCleanUpFileSystem()
        let downloads = home.appending(path: "Downloads")
        let hostile = [URL(filePath: "/etc/hosts"), URL(filePath: "/System/Library/CoreServices/Finder.app"), URL(filePath: "/Library/Caches/com.apple.x"),
                       URL(filePath: "/Applications/Xcode.app/Contents/big.bin"), downloads.appending(path: "../../../etc/passwd"),
                       downloads.appending(path: "linked/system.plist"), URL(filePath: "/private/var/db/receipts"),
                       home.appending(path: "Library/Preferences/com.example.plist")]
        func entries(_ urls: [URL]) -> [CleanUpEntry] { urls.map { CleanUpEntry(url: $0, size: 5_000, dateModified: old, dateAdded: old) } }
        let safeDownload = downloads.appending(path: "old.zip")
        let safeCache = home.appending(path: "Library/Caches/com.example.app")
        let safeAppCache = archives.appending(path: "deadbeef")
        let safeLarge = home.appending(path: "Movies/huge.mov")
        fileSystem.setChildren(entries([safeDownload] + hostile), of: downloads)
        fileSystem.setChildren(entries([safeCache] + hostile), of: home.appending(path: "Library/Caches"))
        fileSystem.setChildren(entries([safeAppCache] + hostile), of: archives)
        fileSystem.setChildren(entries([home.appending(path: ".Trash/a.txt")]), of: home.appending(path: ".Trash"))
        fileSystem.setLargeFiles(entries([safeLarge] + hostile))
        fileSystem.setLink(downloads.appending(path: "linked").dialogPath, to: "/System/Library")
        let dialogs = fixture.coordinator.cleanUpDialogs
        dialogs.fileSystem = fileSystem
        let (task, sheet) = try await start(fixture)
        for id in sheet.model.categoryIDs { sheet.setChecked(id, true) }
        sheet.cleanUpButton.performClick(nil)
        // Without a dialog presenter the Trash is emptied without asking: finish that job.
        let app = fixture.base.app
        try await eventuallyOnMain { app.operations.jobs.contains { $0.progress.kind == .emptyTrash } }
        if let emptying = app.operations.jobs.first(where: { $0.progress.kind == .emptyTrash }) { try await fixture.base.finish(emptying.id) }
        let plan = try #require(await task.value)
        let allowedRoots = [home, archives, home.appending(path: "Library/Caches/de.macexplorer.MacExplorer")].map(CleanUpSafety.canonicalPath)
        let touched = fileSystem.removedItems + fixture.base.fakes.jobs.deleteRequests.flatMap(\.items)
        #expect(!touched.isEmpty)
        for url in touched {
            let path = CleanUpSafety.canonicalPath(url)
            #expect(allowedRoots.contains { path.hasPrefix($0 + "/") }, "\(path) is outside the allowed folders")
            #expect(!path.hasPrefix(home.appending(path: "Library/Preferences").dialogPath))
        }
        let touchedPaths = Set(touched.map(CleanUpSafety.canonicalPath))
        for url in hostile { #expect(!touchedPaths.contains(CleanUpSafety.canonicalPath(url)), "\(url.path) was touched") }
        #expect(touchedPaths == Set([safeDownload, safeCache, safeAppCache, safeLarge].map(CleanUpSafety.canonicalPath)))
        #expect(plan.refusedItems.isEmpty, "the scan already left the hostile entries out")
    }

    @Test func theSafetyRuleKeepsEveryCategoryInItsFolder() throws {
        let home = URL(filePath: "/Users/alex", directoryHint: .isDirectory)
        let caches = URL(filePath: "/private/var/folders/xy/T/MacExplorer/archives", directoryHint: .isDirectory)
        let scope = CleanUpScope(volumeRoot: URL(filePath: "/"), volumeName: "Macintosh HD", homeDirectory: home, holdsHome: true,
                                 trashFolders: [home.appending(path: ".Trash")], appCacheFolders: [caches], now: Self.now)
        let safety = CleanUpSafety(scope: scope) { url in
            url.path(percentEncoded: false).hasPrefix("/Users/alex/Downloads/link") ? URL(filePath: "/System/Library") : url
        }
        #expect(safety.allows(URL(filePath: "/Users/alex/Downloads/old.zip"), for: .oldDownloads))
        #expect(!safety.allows(URL(filePath: "/Users/alex/Downloads"), for: .oldDownloads), "never the folder itself")
        #expect(!safety.allows(URL(filePath: "/Users/alex/Documents/a.txt"), for: .oldDownloads))
        #expect(!safety.allows(URL(filePath: "/Users/alex/Downloads/../Documents/a.txt"), for: .oldDownloads))
        #expect(!safety.allows(URL(filePath: "/Users/alex/Downloads/../../../etc/passwd"), for: .largeFiles))
        #expect(!safety.allows(URL(filePath: "/Users/alex/Downloads/link/x.plist"), for: .oldDownloads), "a link out of Downloads")
        #expect(safety.allows(URL(filePath: "/var/folders/xy/T/MacExplorer/archives/ab12"), for: .appCaches), "/private is canonical")
        #expect(!safety.allows(URL(filePath: "/var/folders/xy/T/other"), for: .appCaches))
        #expect(safety.allows(URL(filePath: "/Users/alex/Library/Caches/com.example"), for: .userCaches))
        #expect(!safety.allows(URL(filePath: "/Library/Caches/com.example"), for: .userCaches))
        #expect(safety.allows(URL(filePath: "/Users/alex/Movies/big.mov"), for: .largeFiles))
        #expect(!safety.allows(URL(filePath: "/Users/alex/Library/Mail/big.mbox"), for: .largeFiles), "app data is never offered")
        #expect(!safety.allows(URL(filePath: "/Applications/Xcode.app"), for: .largeFiles))
        #expect(!safety.allows(URL(filePath: "/Users/alex/.Trash/x"), for: .largeFiles))
        #expect(!safety.allows(URL(filePath: "/Users/alex/.config/big.db"), for: .largeFiles))
        #expect(safety.allowsEmptyingTrash)
    }

    // MARK: Scan

    @Test func theScanUsesTheThresholdsOfTheSpecification() async throws {
        let home = URL(filePath: "/Users/alex", directoryHint: .isDirectory)
        let scope = CleanUpScope(volumeRoot: URL(filePath: "/"), volumeName: "Macintosh HD", homeDirectory: home, holdsHome: true,
                                 trashFolders: [home.appending(path: ".Trash")], appCacheFolders: [], now: Self.now)
        #expect(scope.largeFileMinimum == 1_073_741_824, "large files: 1 GB or more")
        #expect(scope.downloadsAge == 90 * Self.day, "old Downloads: older than 90 days")
        let fileSystem = FakeCleanUpFileSystem()
        let downloads = home.appending(path: "Downloads")
        fileSystem.setChildren([CleanUpEntry(url: downloads.appending(path: "exactly90.zip"), size: 1, dateAdded: Self.now.addingTimeInterval(-90 * Self.day)),
                                CleanUpEntry(url: downloads.appending(path: "older.zip"), size: 1, dateAdded: Self.now.addingTimeInterval(-91 * Self.day)),
                                CleanUpEntry(url: downloads.appending(path: "modified.zip"), size: 1,
                                             dateModified: Self.now.addingTimeInterval(-200 * Self.day), dateAdded: Self.now.addingTimeInterval(-Self.day))],
                               of: downloads)
        let downloadsResult = CleanUpScanner.category(.oldDownloads, in: scope, fileSystem: fileSystem, thumbnailBytes: { 0 }, isCancelled: { false })
        #expect(downloadsResult.items.map(\.name) == ["older.zip"], "the date added counts, 90 days exactly is not old")
        _ = CleanUpScanner.category(.largeFiles, in: scope, fileSystem: fileSystem, thumbnailBytes: { 0 }, isCancelled: { false })
        let search = try #require(fileSystem.largeFileSearches.first)
        #expect(search.root.dialogPath == home.dialogPath)
        #expect(search.minimum == 1_073_741_824)
        #expect(Set(search.excluded.map(\.dialogPath)) == Set([home.appending(path: ".Trash"), home.appending(path: "Library")].map(\.dialogPath)))
    }

    @Test func otherVolumesOfferTheirTrashAndLargeFilesOnly() async throws {
        let (fixture, _) = try await makeFixture()
        let volume = FakeVolumeEvents.volume(name: "Backup", mountPoint: "/Volumes/CleanUpTest", uuid: "EXT-9", kind: .usbDrive)
        let scope = fixture.coordinator.cleanUpDialogs.scope(for: volume)
        #expect(!scope.holdsHome)
        #expect(scope.categories == [.volumeTrash, .largeFiles])
        #expect(scope.largeFilesRoot.dialogPath == "/Volumes/CleanUpTest")
        #expect(scope.trashFolders.map(\.dialogPath) == ["/Volumes/CleanUpTest/.Trashes/\(getuid())"])
        let safety = CleanUpSafety(scope: scope) { $0 }
        #expect(safety.allows(URL(filePath: "/Volumes/CleanUpTest/Videos/raw.mov"), for: .largeFiles))
        #expect(!safety.allows(URL(filePath: "/Volumes/CleanUpTest/.Trashes/\(getuid())/x"), for: .largeFiles))
        #expect(!safety.allows(URL(filePath: "/Volumes/CleanUpTest/.Trashes/9999/x"), for: .largeFiles), "other users' trash is hidden")
        #expect(!safety.allows(URL(filePath: "/Volumes/CleanUpTest/.Spotlight-V100/Store-V2/x"), for: .largeFiles))
        #expect(!safety.allows(URL(filePath: "/Volumes/Other/raw.mov"), for: .largeFiles))
        let startup = fixture.coordinator.cleanUpDialogs.scope(for: Self.startupVolume())
        #expect(startup.holdsHome)
        #expect(startup.trashFolders.map(\.dialogPath) == [fixture.base.app.homeDirectory.appending(path: ".Trash").dialogPath])
    }

    // MARK: Entry points, texts and accessibility

    @Test func propertiesOpensTheSheetOnItsWindow() async throws {
        let fixture = try await PropertiesFixture.make()
        let recorder = PlacementRecorder()
        fixture.windows.cleanUp = { volume, placement in recorder.calls.append((volume.name, placement)) }
        var volume = FakeVolumeEvents.volume(name: "Photos", mountPoint: "/Volumes/CleanUpPhotos", uuid: "IMG-7", kind: .diskImage)
        volume.capacity = VolumeCapacity(total: 1_000_000_000, available: 400_000_000)
        fixture.dataSource.setDisks([], for: volume)
        try await fixture.setVolumes([volume])
        fixture.fileSystem.addFolder(volume.mountPoint.path(percentEncoded: false))
        let controller = try await fixture.open([volume.mountPoint])
        let tab = try #require(controller.tab(.general) as? VolumeGeneralTab)
        #expect(tab.cleanUpButton.isEnabled, "no command handler is needed for the sheet")
        tab.cleanUpButton.performClick(nil)
        try await eventuallyOnMain { !recorder.calls.isEmpty }
        #expect(recorder.calls.first?.0 == "Photos")
        let window = try #require(controller.window)
        #expect(recorder.calls.first?.1 == .sheet(parent: window))
    }

    @Test func theCoordinatorFindsTheVolumeOfACommand() async throws {
        let (fixture, _) = try await makeFixture()
        #expect(await fixture.coordinator.cleanUpVolume(mountedAt: URL(filePath: "/Volumes/NotMounted"), anchor: fixture.anchor) == false)
        #expect(fixture.base.host.visible.isEmpty)
    }

    @Test func textsAndAccessibility() async throws {
        let (fixture, _) = try await makeFixture()
        fixture.coordinator.cleanUpDialogs.fileSystem = FakeCleanUpFileSystem()
        let (task, sheet) = try await start(fixture)
        #expect(sheet.checkBoxes[.userCaches]?.accessibilityHelp() == loc("cleanUp.category.userCaches.help"))
        #expect(sheet.checkBoxes[.appCaches]?.accessibilityLabel()?.hasPrefix(loc("cleanUp.category.appCaches")) == true)
        #expect(sheet.window.cancelButton === sheet.cancelButton, "⎋ and ⌘. cancel")
        #expect(sheet.cleanUpButton.keyEquivalent == "\r")
        #expect(fixture.base.announcements.contains { $0.0 == sheet.window.title })
        sheet.storageSettingsButton.performClick(nil)
        #expect(fixture.base.systemActions.actions.contains(.storageSettings))
        sheet.cancelButton.performClick(nil)
        _ = await task.value
        withLanguage("en") {
            #expect(loc("cleanUp.category.userCaches.help") == "Apps may need to rebuild these files.")
            #expect(loc("cleanUp.title \("Macintosh HD")") == "Clean Up “Macintosh HD”")
            #expect(loc("cleanUp.cleanUp") == "Clean Up")
        }
        withLanguage("de") {
            #expect(loc("cleanUp.category.userCaches.help") == "Apps müssen diese Dateien eventuell neu erstellen.")
            #expect(loc("cleanUp.title \("Macintosh HD")") == "„Macintosh HD“ bereinigen")
            #expect(loc("cleanUp.category.volumeTrash") == "Papierkorb auf diesem Volume")
            #expect(loc("cleanUp.cleanUp") == "Bereinigen")
        }
    }
}

/// Records the Clean Up calls of a Properties window.
@MainActor
final class PlacementRecorder {
    var calls: [(String, DialogPlacement)] = []
}
