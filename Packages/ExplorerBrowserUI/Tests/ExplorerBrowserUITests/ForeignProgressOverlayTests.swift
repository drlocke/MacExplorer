import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// MAC-G051: other apps' progress on the items of the shown folder (a browser download, another
/// app's copy) — the bar and (x) on icons, the Status column's bar, percentage and description in
/// Details, the dimmed name, VoiceOver's "<name>, downloading, 45 percent", and no overlay once
/// the file is renamed or the progress ends. MAC-G052: a download container without a progress
/// shows the "Partial download" badge. OPS-G005: rows MacExplorer's own transfer still writes are
/// dimmed with a ring and cannot be renamed.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct ForeignProgressOverlayTests {
    private static let download = "movie.mp4.crdownload"
    private static let description = "12 MB of 80 MB — 2 minutes remaining"

    /// Downloads with a file another app downloads and a plain file; the fake monitor observes them.
    private func makeFixture() async throws -> (BrowserFixture, FakeForeignProgress) {
        let monitor = FakeForeignProgress()
        let fixture = try await BrowserFixture.make { fakes, _ in fakes.foreignProgress = monitor }
        fixture.files([Self.download, "notes.txt"], in: "Downloads")
        return (fixture, monitor)
    }

    private func url(_ fixture: BrowserFixture, _ name: String) -> URL {
        URL(filePath: fixture.home + "/Downloads/" + name)
    }

    // MARK: Icons

    @Test func iconsShowABarAndAnXThatCancelsTheOtherApp() async throws {
        let (fixture, monitor) = try await makeFixture()
        try await fixture.openGrid("Downloads", layout: .largeIcons)
        let id = UUID()
        monitor.publish(ForeignProgressSnapshots.snapshot(id: id, file: url(fixture, Self.download), fraction: 0.45, description: Self.description))
        try await eventuallyOnMain("the bar appears") { fixture.gridView(Self.download)?.iconView.progressOverlay?.fraction == 0.45 }
        let view = try #require(fixture.gridView(Self.download))
        #expect(view.iconView.progressOverlay?.style == .bar)
        let bar = try #require(view.iconView.progressBarView)
        #expect(bar.fraction == 0.45)
        view.layoutSubtreeIfNeeded()
        bar.layoutSubtreeIfNeeded()
        #expect(bar.fillWidth > 0 && bar.fillWidth < bar.bounds.width, "\(bar.fillWidth) of \(bar.bounds.width)")
        #expect(bar.frame.maxY < view.iconView.iconRect.midY, "over the lower part of the icon (non-flipped)")
        #expect(fixture.gridView("notes.txt")?.iconView.progressOverlay == nil)
        // The name stays as it is in the icon layouts; the bar shows the state.
        #expect(view.configuration?.state.isDimmed == false)

        // The (x) takes its own click (the collection view gets every other click) and cancels.
        let cancel = try #require(view.iconView.progressCancelButtonView)
        let center = cancel.convert(NSPoint(x: cancel.bounds.midX, y: cancel.bounds.midY), to: view.superview)
        #expect(view.hitTest(center) != nil)
        cancel.performClick(nil)
        #expect(monitor.actions == ["cancel \(id)"])
        LocalizationOverride.$language.withValue("en") { #expect(ItemProgressOverlay.cancelTitle == "Cancel") }
        LocalizationOverride.$language.withValue("de") { #expect(ItemProgressOverlay.cancelTitle == "Abbrechen") }

        // A progress that cannot be cancelled has no (x); an indeterminate one slides.
        monitor.publish(ForeignProgressSnapshots.snapshot(id: id, file: url(fixture, Self.download), fraction: 0, isIndeterminate: true,
                                                          isCancellable: false))
        // Updates of a progress that is already shown are applied together, ten times a second
        // at most (ForeignProgressCenter.updateInterval on the fixture's manual clock).
        try await eventuallyOnMain("indeterminate") {
            fixture.fakes.scheduler.advance(by: ForeignProgressCenter.updateInterval)
            return fixture.gridView(Self.download)?.iconView.progressOverlay?.fraction == nil
        }
        #expect(fixture.gridView(Self.download)?.iconView.progressCancelButtonView == nil)

        // The other app finishes: the overlay goes.
        monitor.publish(ForeignProgressSnapshots.snapshot(id: id, file: url(fixture, Self.download), fraction: 1, isFinished: true))
        try await eventuallyOnMain("the overlay is removed") { fixture.gridView(Self.download)?.iconView.progressOverlay == nil }
        #expect(fixture.gridView(Self.download)?.iconView.progressBarView == nil)
    }

    @Test func voiceOverReadsTheNameThenTheDownloadPercentage() async throws {
        let (fixture, monitor) = try await makeFixture()
        let grid = try await fixture.openGrid("Downloads", layout: .largeIcons)
        monitor.publish(ForeignProgressSnapshots.snapshot(file: url(fixture, Self.download), fraction: 0.45))
        try await eventuallyOnMain("the bar appears") { fixture.gridView(Self.download)?.iconView.progressOverlay != nil }
        let id = fixture.rowID(Self.download)
        let item = try #require(fixture.tab.contents.item(withID: id))
        let name = fixture.context.nameFormatter.displayName(for: item)
        let english = LocalizationOverride.$language.withValue("en") { grid.accessibilityDescriptor(for: id)?.label }
        #expect(english?.hasPrefix("\(name), downloading, 45 percent") == true, "\(english ?? "")")
        let german = LocalizationOverride.$language.withValue("de") { grid.accessibilityDescriptor(for: id)?.label }
        #expect(german?.hasPrefix("\(name), wird geladen, 45 Prozent") == true, "\(german ?? "")")
        // Another app writing a file (not a download).
        monitor.publish(ForeignProgressSnapshots.snapshot(file: url(fixture, "notes.txt"), fraction: 0.5, downloading: false))
        try await eventuallyOnMain("the writer's bar appears") { fixture.gridView("notes.txt")?.iconView.progressOverlay != nil }
        let writer = LocalizationOverride.$language.withValue("en") { grid.accessibilityDescriptor(for: fixture.rowID("notes.txt"))?.label }
        #expect(writer?.contains("being written by another app, 50 percent") == true, "\(writer ?? "")")
        LocalizationOverride.$language.withValue("de") {
            #expect(loc("progress.spoken.writing \("50")") == "wird von einer anderen App geschrieben, 50 Prozent")
        }
    }

    // MARK: Details

    /// The Status cell of a row.
    private func statusCell(_ fixture: BrowserFixture, _ name: String) -> ValueCellView? {
        guard let details = fixture.details, let row = details.tree.firstRow(of: fixture.rowID(name)),
              let column = fixture.outline.tableColumns.firstIndex(where: { $0.identifier.rawValue == PropertyKey.cloudStatus.rawValue }) else { return nil }
        return fixture.outline.view(atColumn: column, row: row, makeIfNecessary: true) as? ValueCellView
    }

    private func nameCell(_ fixture: BrowserFixture, _ name: String) -> NameCellView? {
        guard let details = fixture.details, let row = details.tree.firstRow(of: fixture.rowID(name)) else { return nil }
        return fixture.outline.view(atColumn: 0, row: row, makeIfNecessary: true) as? NameCellView
    }

    @Test func detailsShowsTheBarPercentageAndDescriptionInTheStatusColumnAndDimsTheName() async throws {
        let (fixture, monitor) = try await makeFixture()
        try await fixture.open("Downloads", size: NSSize(width: 1_200, height: 500))
        fixture.tab.updateView { settings in
            settings.columns.removeAll { $0.key == .cloudStatus }
            settings.columns.append(ColumnSetting(.cloudStatus, width: 320))
        }
        try await eventuallyOnMain("the Status column is shown") { self.statusCell(fixture, Self.download) != nil }
        let plainColor = try #require(nameCell(fixture, "notes.txt")?.nameLabel.textColor)

        LocalizationOverride.$language.withValue("en") {
            monitor.publish(ForeignProgressSnapshots.snapshot(file: url(fixture, Self.download), fraction: 0.45, description: Self.description))
        }
        try await eventuallyOnMain("the Status cell shows the progress") { self.statusCell(fixture, Self.download)?.progressBar != nil }
        let cell = try #require(statusCell(fixture, Self.download))
        #expect(cell.progressBar?.fraction == 0.45)
        let progress = try #require(fixture.tab.contents.item(withID: fixture.rowID(Self.download)).flatMap { fixture.context.progress(of: $0) })
        #expect(cell.label.stringValue == progress.statusText)
        #expect(cell.label.stringValue.contains(Self.description))
        #expect(cell.label.frame.minX > cell.progressBar?.frame.maxX ?? 0)
        LocalizationOverride.$language.withValue("en") {
            #expect(progress.statusText == "45% — " + Self.description)
            #expect(progress.spokenStatus == "downloading, 45 percent, " + Self.description)
        }
        LocalizationOverride.$language.withValue("de") {
            #expect(progress.statusText == "45\u{00A0}% – " + Self.description)
        }
        #expect(cell.accessibilityLabel() == progress.spokenStatus)
        #expect(statusCell(fixture, "notes.txt")?.progressBar == nil)

        // The name is dimmed; VoiceOver hears the progress after the name.
        let name = try #require(nameCell(fixture, Self.download))
        #expect(name.nameLabel.textColor != plainColor)
        #expect(name.iconView.progressOverlay == nil, "Details shows the bar in the Status column")
        let label = try #require(name.accessibilityLabel())
        #expect(label.contains(progress.spokenState))

        // Indeterminate: a sliding bar and the description only.
        monitor.publish(ForeignProgressSnapshots.snapshot(file: url(fixture, Self.download), fraction: 0, isIndeterminate: true, description: nil))
        try await eventuallyOnMain("indeterminate") { self.statusCell(fixture, Self.download)?.progressBar?.fraction == nil }
        let indeterminate = try #require(statusCell(fixture, Self.download))
        indeterminate.layoutSubtreeIfNeeded()
        indeterminate.progressBar?.layoutSubtreeIfNeeded()
        #expect(indeterminate.progressBar?.isSliding == true)
        #expect(indeterminate.label.stringValue == ItemProgressPresentation(fraction: nil, source: .foreign(isDownloading: true, description: nil,
                                                                                                             isCancellable: true, isPausable: false)).statusText)
        LocalizationOverride.$language.withValue("en") { #expect(loc("progress.status.downloading") == "Downloading…") }
        LocalizationOverride.$language.withValue("de") { #expect(loc("progress.status.downloading") == "Wird geladen\u{00A0}…") }
    }

    @Test func renamingTheFileRemovesTheOverlay() async throws {
        let (fixture, monitor) = try await makeFixture()
        try await fixture.openGrid("Downloads", layout: .largeIcons)
        monitor.publish(ForeignProgressSnapshots.snapshot(file: url(fixture, Self.download), fraction: 0.6))
        try await eventuallyOnMain("the bar appears") { fixture.gridView(Self.download)?.iconView.progressOverlay != nil }
        try await eventuallyOnMain { fixture.fakes.watcher.contentSubscriptionCount(for: fixture.home + "/Downloads") > 0 }

        // The file gets its final name (the browser renames it, or the user does): the stale
        // progress of the old name is not carried over.
        let old = url(fixture, Self.download)
        fixture.fileSystem.remove(old.path)
        let renamed = fixture.fileSystem.addFile(fixture.home + "/Downloads/movie.mp4")
        fixture.fakes.watcher.sendChanges(DirectoryChangeSet(added: [renamed.url], removed: [old]), in: fixture.home + "/Downloads")
        try await eventuallyOnMain("the renamed file is shown") { fixture.gridView("movie.mp4") != nil }
        await fixture.settleGrid()
        #expect(fixture.gridView("movie.mp4")?.iconView.progressOverlay == nil)
        #expect(fixture.gridView(Self.download) == nil)
    }

    // MARK: MAC-G052

    @Test func aPartialDownloadWithoutProgressShowsItsBadgeUntilTheBrowserReportsOne() async throws {
        let monitor = FakeForeignProgress()
        let fixture = try await BrowserFixture.make { fakes, _ in fakes.foreignProgress = monitor }
        // The file system marks download containers (FileItemFactory, PartialDownloadDetector).
        fixture.fileSystem.addFile(fixture.home + "/Downloads/" + Self.download, flags: [.partialDownload])
        fixture.files(["notes.txt"], in: "Downloads")
        let grid = try await fixture.openGrid("Downloads", layout: .largeIcons)
        func hasBadge(_ name: String) -> Bool { fixture.gridView(name)?.iconView.badgePlan.badges.contains { $0.kind == .partialDownload } ?? false }
        try await eventuallyOnMain("the badge is shown") { hasBadge(Self.download) }
        #expect(!hasBadge("notes.txt"))
        let view = try #require(fixture.gridView(Self.download))
        let badge = try #require(view.iconView.badgePlan.badges.first { $0.kind == .partialDownload })
        #expect(badge.frame.midX > view.iconView.iconRect.midX && badge.frame.midY < view.iconView.iconRect.midY, "bottom-right")
        let label = try #require(grid.accessibilityDescriptor(for: fixture.rowID(Self.download))?.label)
        #expect(label.contains(ItemBadgeKind.partialDownloadDescription))

        // The browser publishes its progress: the bar replaces the badge, VoiceOver says the percentage.
        let id = UUID()
        monitor.publish(ForeignProgressSnapshots.snapshot(id: id, file: url(fixture, Self.download), fraction: 0.4))
        try await eventuallyOnMain("the bar replaces the badge") { fixture.gridView(Self.download)?.iconView.progressOverlay != nil && !hasBadge(Self.download) }
        let downloading = try #require(grid.accessibilityDescriptor(for: fixture.rowID(Self.download))?.label)
        #expect(!downloading.contains(ItemBadgeKind.partialDownloadDescription))
        // The browser stops (the download is paused or the app quit): the badge is back.
        monitor.publish(ForeignProgressSnapshots.snapshot(id: id, file: url(fixture, Self.download), fraction: 0.4, isFinished: true))
        try await eventuallyOnMain("the badge returns") { fixture.gridView(Self.download)?.iconView.progressOverlay == nil && hasBadge(Self.download) }
    }

    /// MAC-G052: in Details the Status column (and its VoiceOver value) of a download container
    /// says "Incomplete download" / „Download unvollständig“ while no app publishes a progress
    /// for it (Safari's `.download` bundle, `.crdownload`, `.part`); the other app's bar replaces
    /// the text while it reports one, and the text comes back when it stops. Other items keep an
    /// empty cell.
    @Test func detailsSaysIncompleteDownloadInTheStatusColumnWhileNoProgressIsPublished() async throws {
        let monitor = FakeForeignProgress()
        let fixture = try await BrowserFixture.make { fakes, _ in fakes.foreignProgress = monitor }
        let containers = [Self.download, "setup.zip.part", "Installer.dmg.download"]
        fixture.fileSystem.addFile(fixture.home + "/Downloads/" + Self.download, flags: [.partialDownload])
        fixture.fileSystem.addFile(fixture.home + "/Downloads/setup.zip.part", flags: [.partialDownload])
        fixture.fileSystem.addFile(fixture.home + "/Downloads/Installer.dmg.download", kind: .package, flags: [.partialDownload])
        fixture.files(["notes.txt"], in: "Downloads")
        try await fixture.open("Downloads", size: NSSize(width: 1_200, height: 500))
        fixture.tab.updateView { settings in
            settings.columns.removeAll { $0.key == .cloudStatus }
            settings.columns.append(ColumnSetting(.cloudStatus, width: 320))
        }
        try await eventuallyOnMain("the Status column is shown") { self.statusCell(fixture, "notes.txt") != nil }
        let details = try #require(fixture.details)
        for (language, expected) in [("en", "Incomplete download"), ("de", "Download unvollständig")] {
            LocalizationOverride.$language.withValue(language) {
                #expect(fixture.tab.incompleteDownloadText(of: fixture.rowID(Self.download)) == expected)
                details.refreshVisibleRows()
            }
            for name in containers {
                let cell = try #require(statusCell(fixture, name))
                #expect(cell.label.stringValue == expected, "\(name) in \(language)")
                #expect(cell.accessibilityLabel() == expected, "\(name) in \(language)")
                #expect(cell.label.toolTip == expected)
                #expect(cell.progressBar == nil)
            }
            #expect(statusCell(fixture, "notes.txt")?.label.stringValue.isEmpty == true)
            #expect(fixture.tab.incompleteDownloadText(of: fixture.rowID("notes.txt")) == nil)
        }

        // The browser reports its progress: the bar replaces the text; when it stops, the text is back.
        let id = UUID()
        monitor.publish(ForeignProgressSnapshots.snapshot(id: id, file: url(fixture, Self.download), fraction: 0.4))
        try await eventuallyOnMain("the bar replaces the text") { self.statusCell(fixture, Self.download)?.progressBar != nil }
        let expected = LocalizationOverride.$language.withValue(nil) { fixture.tab.incompleteDownloadText(of: fixture.rowID(Self.download)) }
        #expect(expected == nil, "no incomplete-download text while a progress is published")
        #expect(statusCell(fixture, Self.download)?.label.stringValue != LocalizationOverride.$language.withValue(nil) {
            fixture.tab.incompleteDownloadText(of: fixture.rowID("setup.zip.part"))
        })
        monitor.publish(ForeignProgressSnapshots.snapshot(id: id, file: url(fixture, Self.download), fraction: 0.4, isFinished: true))
        try await eventuallyOnMain("the text returns") {
            guard let cell = self.statusCell(fixture, Self.download), cell.progressBar == nil else { return false }
            return cell.label.stringValue == LocalizationOverride.$language.withValue(nil) { fixture.tab.incompleteDownloadText(of: fixture.rowID(Self.download)) }
        }
    }

    /// MAC-G052: a Safari `.download` bundle is a package: a double-click opens it with the
    /// File ▸ Open command (which hands it to Safari) instead of browsing into it.
    @Test func doubleClickingASafariDownloadBundleOpensItWithTheOpenCommand() async throws {
        let fixture = try await BrowserFixture.make()
        let bundle = fixture.fileSystem.addFile(fixture.home + "/Downloads/Installer.dmg.download", kind: .package, flags: [.partialDownload])
        fixture.fileSystem.addFile(fixture.home + "/Downloads/Installer.dmg.download/Installer.dmg", size: 12_000_000)
        try await fixture.open("Downloads")
        let recorder = fixture.record([.fileOpen])
        let point = try #require(fixture.namePoint(of: "Installer.dmg.download"))
        fixture.click(at: point)
        fixture.click(at: point, clickCount: 2)
        try await eventuallyOnMain("the bundle is opened") { recorder.commands == [.fileOpen] }
        let opened = try #require(recorder.performed.first?.1)
        #expect(opened.items.map(\.id) == [bundle.id])
        #expect(opened.items.first?.kind == .package)
        #expect(fixture.tab.location == fixture.location("Downloads"), "the tab stays in Downloads")
    }

    // MARK: OPS-G005

    @Test func aRowStillBeingCopiedIsDimmedWithARingAndCannotBeRenamed() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["notes.txt"], in: "Documents")
        try await fixture.open("Documents")
        let copying = FileItem(url: URL(filePath: fixture.home + "/Documents/disk.iso"), kind: .file, size: 4_000_000_000)
        let contents = fixture.tab.contents
        contents.inFlightItems = { folder in folder.browserPath == fixture.home + "/Documents" ? [copying] : [] }
        contents.inFlightFraction = { id in id == copying.id ? 0.3 : nil }
        contents.inFlightItemsChanged()
        try await eventuallyOnMain("the in-flight row is shown") { fixture.rowNames.contains("disk.iso") }
        #expect(contents.inFlightProgress(of: copying.id) == 0.3)
        let name = try #require(nameCell(fixture, "disk.iso"))
        #expect(name.iconView.progressOverlay == ItemProgressOverlay(style: .ring, fraction: 0.3))
        #expect(name.iconView.progressRingView != nil)
        #expect(name.nameLabel.textColor != nameCell(fixture, "notes.txt")?.nameLabel.textColor)
        let spoken = LocalizationOverride.$language.withValue("en") { ItemProgressPresentation(fraction: 0.3, source: .inFlight).spokenState }
        #expect(spoken == "being copied, 30 percent")
        LocalizationOverride.$language.withValue("de") {
            #expect(ItemProgressPresentation(fraction: 0.3, source: .inFlight).spokenState == "wird kopiert, 30 Prozent")
        }

        // F2 opens no editor and says why.
        fixture.tab.selection.select(copying.id)
        #expect(fixture.tab.rename.begin(item: copying.id))
        #expect(fixture.tab.rename.session == nil)
        #expect(!fixture.context.rename.isEditing)
        #expect(fixture.fakes.sounds.sounds.contains("beep"))
        let message = try #require(fixture.app.feedback.message(for: fixture.window?.id)?.text)
        #expect(message == loc("rename.inFlight \(fixture.context.nameFormatter.displayName(for: copying))"))
        LocalizationOverride.$language.withValue("en") {
            #expect(loc("rename.inFlight \("disk.iso")") == "“disk.iso” is still being copied. You can rename it when the copy has finished.")
        }
        LocalizationOverride.$language.withValue("de") {
            #expect(loc("rename.inFlight \("disk.iso")") == "„disk.iso“ wird noch kopiert. Du kannst es umbenennen, wenn das Kopieren abgeschlossen ist.")
        }

        // In the icon layouts the ring sits in the icon's centre.
        try await fixture.switchLayout(.largeIcons)
        try await eventuallyOnMain("the grid shows the ring") { fixture.gridView("disk.iso")?.iconView.progressRingView != nil }
        let view = try #require(fixture.gridView("disk.iso"))
        let ring = try #require(view.iconView.progressRingView)
        #expect(abs(ring.frame.midX - view.iconView.iconRect.midX) < 1 && abs(ring.frame.midY - view.iconView.iconRect.midY) < 1)
        #expect(view.configuration?.state.isDimmed == true)
    }
}
