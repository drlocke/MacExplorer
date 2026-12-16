import ExplorerCore
import ExplorerFileSystem
import ExplorerModelTestSupport
import ExplorerOperations
import ExplorerPreview
import ExplorerSearch
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerFileSystem
@testable import ExplorerModel

/// Other apps' file progress in the visible folders (MAC-G050).
@MainActor
@Suite("Foreign progress acceptance", .timeLimit(.minutes(3)), .limitedConcurrency) struct ForeignProgressAcceptanceTests {
    private func makeFixture() async throws -> (ModelFixture, FakeForeignProgress) {
        let monitor = FakeForeignProgress()
        let fixture = try await ModelFixture.make { fakes, _ in fakes.foreignProgress = monitor }
        return (fixture, monitor)
    }

    private func snapshot(_ url: URL, fraction: Double, id: UUID = UUID(), isOld: Bool = false, isFinished: Bool = false) -> ForeignProgressMonitor.Snapshot {
        ForeignProgressMonitor.Snapshot(id: id, fileURL: url, fraction: fraction, isIndeterminate: false, additionalDescription: "12 MB of 80 MB",
                                        isCancellable: true, isPausable: false, kind: ProgressKind.file.rawValue,
                                        fileOperationKind: Progress.FileOperationKind.downloading.rawValue, isOld: isOld, isFinished: isFinished)
    }

    private func observed(_ fixture: ModelFixture, _ monitor: FakeForeignProgress) -> [String] {
        monitor.subscribedFolders.map { Location.canonicalPath($0.modelPath) }
    }

    @Test func theVisibleFoldersAreObservedAndProgressReachesTheModel() async throws {
        let (fixture, monitor) = try await makeFixture()
        fixture.files(["a.zip"], in: "Downloads")
        fixture.fileSystem.addFolder(fixture.home + "/Downloads/Sub")
        let window = try await fixture.openWindow(at: "Downloads")
        let tab = try #require(window.activeTab)
        fixture.app.keyWindowID = window.id
        fixture.scheduler.advance(by: ForeignProgressCenter.refreshDelay)
        let downloads = Location.canonicalPath(fixture.home + "/Downloads")
        #expect(observed(fixture, monitor) == [downloads])

        // A download another app published before the folder was shown is reported at once.
        let file = fixture.url("Downloads/a.zip")
        let progress = snapshot(file, fraction: 0.45, isOld: true)
        monitor.publish(progress)
        let item = try #require(tab.contents.snapshot.items.first { $0.name == "a.zip" })
        try await eventuallyOnMain(timeout: .seconds(1), "reported within 1 s") { fixture.app.foreignProgress.progress(of: item) == progress }

        // Cancelling from MacExplorer reaches the publisher.
        fixture.app.foreignProgress.cancel(item)
        #expect(monitor.actions == ["cancel \(progress.id)"])
        fixture.app.foreignProgress.pause(item)
        #expect(monitor.actions.count == 1, "the publisher's progress is not pausable")

        // Finished: the progress goes.
        monitor.publish(snapshot(file, fraction: 1, id: progress.id, isFinished: true))
        try await eventuallyOnMain { fixture.app.foreignProgress.progress(of: item) == nil }

        // Expanded Details folders are observed too; navigating away unsubscribes.
        tab.expandedFolders = [fixture.id("Downloads/Sub")]
        fixture.scheduler.advance(by: ForeignProgressCenter.refreshDelay)
        #expect(observed(fixture, monitor) == [downloads, Location.canonicalPath(fixture.home + "/Downloads/Sub")])
        _ = await tab.navigate(to: fixture.location("Documents"))
        try await fixture.waitUntilLoaded(tab)
        fixture.scheduler.advance(by: ForeignProgressCenter.refreshDelay)
        #expect(observed(fixture, monitor) == [Location.canonicalPath(fixture.home + "/Documents")])
    }

    @Test func theAppsOwnCopiesAreNotReported() async throws {
        let (fixture, monitor) = try await makeFixture()
        let sources = fixture.files(["movie.mov"], in: "Downloads")
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        let id = try #require(await fixture.app.operations.submit(.copy(sources: sources.map(\.url), destination: fixture.url("Documents"))))
        let destination = fixture.url("Documents/movie.mov")
        #expect(monitor.ownPublications.contains(Location.canonicalPath(destination.modelPath)))
        #expect(monitor.ownPublications.contains(Location.canonicalPath(sources[0].url.modelPath)))
        monitor.publish(snapshot(destination, fraction: 0.3))
        await fixture.settle()
        let row = try #require(tab.contents.snapshot.item(withID: ItemID(url: destination)))
        #expect(fixture.app.foreignProgress.progress(of: row) == nil, "the File Operations window shows it already")

        // Once the job ended, the file is no longer the app's own.
        fixture.fakes.runner.finish(id, outcome: OperationOutcome(createdItems: [destination]))
        _ = await fixture.app.operations.completion(of: id)
        #expect(monitor.ownPublications.isEmpty)
    }

    @Test func atMostSixtyFourFoldersAreObservedAndHiddenWindowsDropOut() async throws {
        let (fixture, monitor) = try await makeFixture()
        fixture.fileSystem.addFolder(fixture.home + "/Big")
        var expanded: [ItemID] = []
        for index in 0..<80 {
            fixture.fileSystem.addFolder(fixture.home + "/Big/F\(index)")
            expanded.append(fixture.id("Big/F\(index)"))
        }
        let window = try await fixture.openWindow(at: "Big")
        let other = try await fixture.openWindow(at: "Music")
        fixture.app.keyWindowID = other.id
        try #require(window.activeTab).expandedFolders = expanded
        fixture.scheduler.advance(by: ForeignProgressCenter.refreshDelay)
        let folders = observed(fixture, monitor)
        #expect(folders.count == ForeignProgressCenter.maximumFolders)
        #expect(folders.first == Location.canonicalPath(fixture.home + "/Music"), "the key window's folders come first")

        // A minimized window's folders are no longer visible.
        window.setVisibility(visible: false, miniaturized: true)
        fixture.scheduler.advance(by: TabActivityController.demotionDelay + ForeignProgressCenter.refreshDelay + 0.1)
        #expect(observed(fixture, monitor) == [Location.canonicalPath(fixture.home + "/Music")])
    }

    @Test func theParentsOfVisibleSearchResultsAreObserved() async throws {
        let (fixture, monitor) = try await makeFixture()
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        fixture.app.keyWindowID = window.id
        _ = await tab.navigate(to: .search(SearchRequest(query: "report", scope: fixture.location("Documents"))))
        let hits = ["Documents/A/report.pdf", "Documents/B/report.txt"].map { FileItem(url: fixture.url($0), kind: .file) }
        fixture.fakes.search.send(.added(hits.map { SearchHit(item: $0, sources: [.spotlight]) }))
        try await eventuallyOnMain { tab.contents.snapshot.count == 2 }
        tab.metadata.update(visible: hits.map(\.id))
        fixture.scheduler.advance(by: ForeignProgressCenter.refreshDelay)
        #expect(Set(observed(fixture, monitor)) == Set(["Documents/A", "Documents/B"].map { Location.canonicalPath(fixture.home + "/" + $0) }))
    }

    // MARK: MAC-G051

    /// The views read an item's foreign progress as a model value: kind, fraction, texts and the
    /// actions it allows; updates arrive at most ten times a second, a new and a finished progress
    /// at once, and a renamed file drops the progress of its old name.
    @Test func itemProgressIsAModelValueWithThrottledUpdates() async throws {
        let (fixture, monitor) = try await makeFixture()
        fixture.files(["a.zip", "b.mov"], in: "Downloads")
        let window = try await fixture.openWindow(at: "Downloads")
        let tab = try #require(window.activeTab)
        fixture.app.keyWindowID = window.id
        fixture.scheduler.advance(by: ForeignProgressCenter.refreshDelay)
        var changes: [Set<ItemID>] = []
        let token = fixture.app.foreignProgress.addObserver { changes.append($0) }
        defer { token.cancel() }

        let file = fixture.url("Downloads/a.zip")
        let id = ItemID(url: file)
        let first = snapshot(file, fraction: 0.45)
        monitor.publish(first)
        try await eventuallyOnMain("a new progress is shown at once") { tab.foreignProgress(of: id) != nil }
        let progress = try #require(tab.foreignProgress(of: id))
        #expect(progress.kind == .downloading && progress.percent == 45 && progress.isCancellable && !progress.isPausable)
        #expect(progress.additionalDescription == "12 MB of 80 MB")
        #expect(changes.last == [id])
        LocalizationOverride.withLanguage("en") {
            #expect(progress.statusText == "Being downloaded by another app (45%)")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(progress.statusText == "Wird von einer anderen App geladen (45\u{00A0}%)")
        }
        // The Preview pane's bar shows the same progress.
        let bar = progress.previewProgress
        #expect(bar.activity == .downloading && bar.percent == 45 && bar.isCancellable)
        LocalizationOverride.withLanguage("en") { #expect(bar.text == progress.statusText) }
        var writing = progress
        writing.kind = .writing
        writing.fraction = nil
        LocalizationOverride.withLanguage("en") { #expect(writing.statusText == "Being written by another app") }
        LocalizationOverride.withLanguage("de") { #expect(writing.statusText == "Wird von einer anderen App geschrieben") }

        // Updates of the shown progress wait for the next tenth of a second, and coalesce.
        let notified = changes.count
        monitor.publish(snapshot(file, fraction: 0.5, id: first.id))
        monitor.publish(snapshot(file, fraction: 0.6, id: first.id))
        await fixture.settle()
        #expect(tab.foreignProgress(of: id)?.percent == 45, "not yet applied")
        fixture.scheduler.advance(by: ForeignProgressCenter.updateInterval)
        try await eventuallyOnMain("one update ten times a second") { tab.foreignProgress(of: id)?.percent == 60 }
        #expect(changes.count == notified + 1)

        // The file is renamed (the download finished under its final name): the progress of the
        // old name goes.
        fixture.fileSystem.move(fixture.home + "/Downloads/a.zip", to: fixture.home + "/Downloads/a done.zip")
        fixture.fakes.watcher.sendChanges(DirectoryChangeSet(added: [fixture.url("Downloads/a done.zip")], removed: [file]), in: fixture.home + "/Downloads")
        try await eventuallyOnMain("the old name's progress is dropped") { fixture.app.foreignProgress.snapshots.isEmpty }
        #expect(tab.foreignProgress(of: ItemID(url: fixture.url("Downloads/a done.zip"))) == nil)
    }

    /// MAC-G052: a partial download without published progress says so in the Status column;
    /// while another app reports its progress, the progress bar is shown instead.
    @Test func partialDownloadsWithoutProgressSayTheyAreIncomplete() async throws {
        let (fixture, monitor) = try await makeFixture()
        fixture.files(["movie.mov.crdownload", "notes.txt.part", "a.zip"], in: "Downloads")
        fixture.fileSystem.addFile(fixture.home + "/Downloads/Installer.dmg.download", kind: .package)
        let window = try await fixture.openWindow(at: "Downloads")
        let tab = try #require(window.activeTab)
        fixture.app.keyWindowID = window.id
        fixture.scheduler.advance(by: ForeignProgressCenter.refreshDelay)
        let crdownload = fixture.id("Downloads/movie.mov.crdownload")
        LocalizationOverride.withLanguage("en") {
            #expect(tab.incompleteDownloadText(of: crdownload) == "Incomplete download")
            #expect(tab.incompleteDownloadText(of: fixture.id("Downloads/notes.txt.part")) == "Incomplete download")
            #expect(tab.incompleteDownloadText(of: fixture.id("Downloads/Installer.dmg.download")) == "Incomplete download", "a Safari bundle")
            #expect(tab.incompleteDownloadText(of: fixture.id("Downloads/a.zip")) == nil)
        }
        LocalizationOverride.withLanguage("de") {
            #expect(tab.incompleteDownloadText(of: crdownload) == "Download unvollständig")
        }
        let flagged = FileItem.file(fixture.home + "/Downloads/stream.bin", flags: [.partialDownload])
        #expect(TabModel.incompleteDownloadText(for: flagged, hasForeignProgress: false) != nil, "the listing's flag counts too")
        // The browser publishes its progress: the bar replaces the text.
        monitor.publish(ForeignProgressMonitor.Snapshot(fileURL: fixture.url("Downloads/movie.mov.crdownload"), fraction: 0.3, kind: ProgressKind.file.rawValue,
                                                        fileOperationKind: Progress.FileOperationKind.downloading.rawValue))
        try await eventuallyOnMain("the progress arrives") { tab.foreignProgress(of: crdownload) != nil }
        #expect(tab.incompleteDownloadText(of: crdownload) == nil)
    }

    /// MAC-G052: a Safari `.download` bundle whose `Info.plist` records the bytes so far and the
    /// total shows both in the Status text once the Status column loaded the bundle's details,
    /// formatted in `view.sizeUnits`; without a recorded total it says only "Incomplete download".
    @Test func aSafariBundleShowsTheBytesSoFarAndTheTotal() async throws {
        let (fixture, _) = try await makeFixture()
        let bundle = fixture.home + "/Downloads/Installer.dmg.download"
        let unknown = fixture.home + "/Downloads/Other.zip.download"
        fixture.fileSystem.addFile(bundle, kind: .package)
        fixture.fileSystem.addFile(unknown, kind: .package)
        var recorded = ItemDetails()
        recorded.loadedKeys = [.cloudStatus, .partialDownload]
        recorded.partialDownload = PartialDownloadDetector.BundleProgress(bytesSoFar: 12_000_000, totalBytes: 80_000_000,
                                                                          sourceURL: URL(string: "https://example.com/Installer.dmg"))
        fixture.fileSystem.setDetails(recorded, for: bundle)
        var withoutTotal = ItemDetails()
        withoutTotal.loadedKeys = [.cloudStatus, .partialDownload]
        withoutTotal.partialDownload = PartialDownloadDetector.BundleProgress(bytesSoFar: 5_000)
        fixture.fileSystem.setDetails(withoutTotal, for: unknown)
        try await fixture.set(.decimal, for: AppSettings.Keys.viewSizeUnits)
        let window = try await fixture.openWindow(at: "Downloads")
        let tab = try #require(window.activeTab)
        let id = fixture.id("Downloads/Installer.dmg.download")
        let other = fixture.id("Downloads/Other.zip.download")
        LocalizationOverride.withLanguage("en") {
            #expect(tab.incompleteDownloadText(of: id) == "Incomplete download", "before the Status column loaded the bundle's details")
        }

        // The Status column is shown: its details include the bundle's recorded progress.
        tab.metadata.setColumns([.name, .cloudStatus])
        tab.metadata.update(visible: [id, other])
        try await eventuallyOnMain(timeout: .seconds(30), "the bundle's progress is loaded") {
            PartialDownloadDetector.recordedProgress(of: tab.contents.item(withID: id) ?? .file("/x"))?.totalBytes == 80_000_000
        }
        let decimal = SizeFormatter(units: .decimal, locale: Locale(identifier: "en"))
        LocalizationOverride.withLanguage("en") {
            let text = tab.incompleteDownloadText(of: id)
            #expect(text == "Incomplete download (\(decimal.string(fromByteCount: 12_000_000)) of \(decimal.string(fromByteCount: 80_000_000)))")
            #expect(text?.hasPrefix("Incomplete download (12") == true && text?.contains("of 80") == true)
            #expect(tab.incompleteDownloadText(of: other) == "Incomplete download", "no total recorded")
        }
        LocalizationOverride.withLanguage("de") {
            let german = SizeFormatter(units: .decimal, locale: LocalizationOverride.formattingLocale)
            #expect(tab.incompleteDownloadText(of: id)
                == "Download unvollständig (\(german.string(fromByteCount: 12_000_000)) von \(german.string(fromByteCount: 80_000_000)))")
        }
        // The size units follow the setting.
        try await fixture.set(.binary, for: AppSettings.Keys.viewSizeUnits)
        let binary = SizeFormatter(units: .binary, locale: Locale(identifier: "en"))
        LocalizationOverride.withLanguage("en") {
            #expect(tab.incompleteDownloadText(of: id)
                == "Incomplete download (\(binary.string(fromByteCount: 12_000_000)) of \(binary.string(fromByteCount: 80_000_000)))")
        }
    }

    /// A pausable progress that the publisher paused shows Resume instead of Pause (MAC-G051):
    /// the paused state reaches the item progress and the Preview pane's bar.
    @Test func aPausedProgressIsReportedAsPaused() async throws {
        let (fixture, monitor) = try await makeFixture()
        fixture.files(["b.mov"], in: "Downloads")
        let window = try await fixture.openWindow(at: "Downloads")
        let tab = try #require(window.activeTab)
        fixture.app.keyWindowID = window.id
        fixture.scheduler.advance(by: ForeignProgressCenter.refreshDelay)
        let file = fixture.url("Downloads/b.mov")
        let id = ItemID(url: file)
        var running = ForeignProgressMonitor.Snapshot(fileURL: file, fraction: 0.2, isPausable: true, kind: ProgressKind.file.rawValue,
                                                      fileOperationKind: Progress.FileOperationKind.copying.rawValue)
        monitor.publish(running)
        try await eventuallyOnMain("the progress is shown") { tab.foreignProgress(of: id) != nil }
        #expect(tab.foreignProgress(of: id)?.isPausable == true && tab.foreignProgress(of: id)?.isPaused == false)
        running.isPaused = true
        monitor.publish(running)
        try await eventuallyOnMain("the paused state arrives") {
            fixture.scheduler.advance(by: ForeignProgressCenter.updateInterval)
            return tab.foreignProgress(of: id)?.isPaused == true
        }
        let bar = try #require(tab.foreignProgress(of: id)?.previewProgress)
        #expect(bar.isPaused && bar.isPausable && bar.activity == .writing)
    }
}
