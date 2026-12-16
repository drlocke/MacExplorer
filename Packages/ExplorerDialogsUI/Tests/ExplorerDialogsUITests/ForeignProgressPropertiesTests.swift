import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI
@testable import ExplorerFileSystem

/// Another app's progress in Properties ▸ General (MAC-G051): "Being downloaded by another app
/// (45%)", the publisher's description, [Cancel] only when cancellable and [Pause]/[Resume] only
/// when pausable. (This file imports ExplorerFileSystem for the snapshot's initializer, so it
/// compares texts instead of calling `loc`.)
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct ForeignProgressPropertiesTests {
    private func snapshot(_ url: URL, id: UUID, fraction: Double = 0.45, indeterminate: Bool = false, cancellable: Bool = true,
                          pausable: Bool = false, kind: Progress.FileOperationKind = .downloading, finished: Bool = false) -> ForeignProgressMonitor.Snapshot {
        ForeignProgressMonitor.Snapshot(id: id, fileURL: url, fraction: fraction, isIndeterminate: indeterminate, additionalDescription: "12 MB of 80 MB",
                                        isCancellable: cancellable, isPausable: pausable, kind: ProgressKind.file.rawValue,
                                        fileOperationKind: kind.rawValue, isOld: false, isFinished: finished)
    }

    private func open(_ name: String) async throws -> (PropertiesFixture, FakeForeignProgress, URL, GeneralTab) {
        let monitor = FakeForeignProgress()
        let fixture = try await PropertiesFixture.make { _, fakes in fakes.foreignProgress = monitor }
        let url = fixture.file("Downloads/\(name)")
        let controller = try await fixture.open([url])
        let tab = try #require(controller.tab(.general) as? GeneralTab)
        return (fixture, monitor, url, tab)
    }

    @Test func aDownloadShowsItsPercentageAndDescriptionAndCancels() async throws {
        let (fixture, monitor, url, tab) = try await open("movie.mov.crdownload")
        defer { withExtendedLifetime(fixture) {} }
        let row = tab.foreignProgressRow
        #expect(!tab.form.isShown("foreignProgress"))
        let id = UUID()
        monitor.publish(snapshot(url, id: id))
        try await eventuallyOnMain("the progress appears") { tab.form.isShown("foreignProgress") }
        inLanguageSync("en") { row.update() }
        #expect(row.textLabel.stringValue == "Being downloaded by another app (45%)")
        #expect(row.detailLabel.stringValue == "12 MB of 80 MB")
        #expect(!row.cancelButton.isHidden)
        #expect(row.pauseButton.isHidden, "Chrome's downloads cannot pause")
        #expect(["Cancel", "Abbrechen"].contains(row.cancelButton.title), "the dialogs' Cancel")
        inLanguageSync("de") { row.update() }
        #expect(row.textLabel.stringValue == "Wird von einer anderen App geladen (45\u{00A0}%)")
        #expect(row.textLabel.accessibilityTitleUIElement() != nil, "VoiceOver reads it with its row label")
        row.cancelButton.performClick(nil)
        #expect(monitor.actions == ["cancel \(id)"])
        monitor.publish(snapshot(url, id: id, finished: true))
        try await eventuallyOnMain("the progress disappears") { !tab.form.isShown("foreignProgress") }
    }

    @Test func aPausableCopyPausesAndResumesAndAnIndeterminateOneHasNoPercentage() async throws {
        let (fixture, monitor, url, tab) = try await open("archive.zip")
        defer { withExtendedLifetime(fixture) {} }
        let row = tab.foreignProgressRow
        let id = UUID()
        monitor.publish(snapshot(url, id: id, indeterminate: true, cancellable: false, pausable: true, kind: .copying))
        try await eventuallyOnMain("the progress appears") { tab.form.isShown("foreignProgress") }
        inLanguageSync("en") { row.update() }
        #expect(row.textLabel.stringValue == "Being written by another app")
        #expect(row.cancelButton.isHidden)
        #expect(!row.pauseButton.isHidden)
        #expect(row.pauseButton.title == "Pause")
        inLanguageSync("en") { row.pauseButton.performClick(nil) }
        #expect(row.pauseButton.title == "Resume")
        inLanguageSync("en") { row.pauseButton.performClick(nil) }
        #expect(row.pauseButton.title == "Pause")
        #expect(monitor.actions == ["pause \(id)", "resume \(id)"])
    }

    @Test func anotherItemOrSeveralItemsShowNoProgress() async throws {
        let (fixture, monitor, url, tab) = try await open("movie.mov.crdownload")
        monitor.publish(snapshot(url, id: UUID()))
        try await eventuallyOnMain("the progress appears") { tab.form.isShown("foreignProgress") }
        // A renamed item is another item: its old progress is not shown.
        let renamed = FileItem(url: url.deletingLastPathComponent().appending(component: "movie.mov"), kind: .file)
        tab.foreignProgressRow.follow(renamed, in: fixture.app.foreignProgress)
        #expect(tab.foreignProgressRow.progress == nil)
        let other = fixture.file("Downloads/notes.txt")
        let several = try await fixture.open([url, other])
        let severalTab = try #require(several.tab(.general) as? GeneralTab)
        #expect(!severalTab.form.isShown("foreignProgress"))
    }
}
