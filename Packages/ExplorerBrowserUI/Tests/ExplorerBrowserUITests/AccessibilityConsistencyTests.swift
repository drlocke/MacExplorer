import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// A11Y-G001 (one label on every surface), A11Y-G003 (verbosity changes relabel open folders),
/// A11Y-G023 (the result container value), A11Y-G024 (selection notifications of the
/// collection layouts), A11Y-G029 (focus notifications, frames and hit testing), A11Y-G061
/// (activation points and input labels after a rename).
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct AccessibilityConsistencyTests {
    /// A fixture whose standard folders also exist on disk (Home resolves its bookmarks).
    private func makeFixture() async throws -> BrowserFixture {
        try await BrowserFixture.make { _, root in
            for folder in ["Desktop", "Documents", "Downloads", "Pictures", "Music", "Movies"] {
                try? FileManager.default.createDirectory(atPath: root + "/Users/alex/" + folder, withIntermediateDirectories: true)
            }
        }
    }

    /// Records the accessibility notifications the browser views post.
    @MainActor
    final class NotificationRecorder {
        var posted: [(element: AnyObject, notification: NSAccessibility.Notification)] = []
        func count(_ notification: NSAccessibility.Notification) -> Int { posted.filter { $0.notification == notification }.count }
        func last(_ notification: NSAccessibility.Notification) -> AnyObject? { posted.last { $0.notification == notification }?.element }
    }

    private func record(_ fixture: BrowserFixture) -> NotificationRecorder {
        let recorder = NotificationRecorder()
        fixture.environment.accessibilityNotificationObserver = { [recorder] element, notification in
            recorder.posted.append((element, notification))
        }
        return recorder
    }

    private func label(of element: Any?) -> String? {
        (element as? NSAccessibilityElement)?.accessibilityLabel() ?? (element as? NSView)?.accessibilityLabel()
    }

    // MARK: A11Y-G001

    @Test func oneFileHasTheSameLabelOnEverySurface() async throws {
        let fixture = try await makeFixture()
        let path = fixture.home + "/Documents/report.pdf"
        FileManager.default.createFile(atPath: path, contents: Data("x".utf8))
        let report = fixture.fileSystem.addFile(path, typeDescription: "PDF document")
        fixture.files(["other.txt"], in: "Documents")
        let controller = try await fixture.open("Documents")
        // Details speaks the kind in the Name cell only while the Type column is hidden (A11Y-G003).
        fixture.tab.updateView { settings in settings.columns.removeAll { $0.key == .type } }
        await fixture.settle()
        let detailsLabel = try #require(label(of: controller.accessibilityElement(for: report.id)))
        #expect(detailsLabel.hasPrefix("report.pdf"))
        var labels: [String: String] = ["details": detailsLabel]
        for layout in [ViewLayout.largeIcons, .list, .tiles, .content] {
            try await fixture.switchLayout(layout)
            labels["\(layout)"] = label(of: controller.accessibilityElement(for: report.id))
        }
        // Search results.
        try await fixture.switchLayout(.details)
        await fixture.tab.search.search("report", commit: true)
        try await eventuallyOnMain { fixture.fakes.search.openStreamCount > 0 }
        fixture.fakes.search.send(.added([.init(item: report, sources: [.spotlight])]))
        fixture.fakes.search.send(.finished(.init(sourcesUsed: [.spotlight], hitCount: 1)))
        fixture.fakes.search.finishStream()
        try await eventuallyOnMain { fixture.tab.contents.snapshot.count == 1 }
        try await fixture.switchLayout(.largeIcons)
        labels["search"] = label(of: controller.accessibilityElement(for: report.id))
        // Home ▸ Recent.
        fixture.fakes.recentFiles.set([.init(url: URL(filePath: path), lastUsed: fixture.fakes.scheduler.date)])
        let window = await fixture.app.openWindow(at: .home)
        let home = try #require(window.activeTab)
        try await fixture.waitUntilLoaded(home)
        let homeController = fixture.environment.viewCache.controller(for: home, environment: fixture.environment)
        homeController.view.frame = NSRect(x: 0, y: 0, width: 900, height: 700)
        try await eventuallyOnMain("Home lists the recent file") {
            fixture.fakes.scheduler.advance(by: 0.2)
            homeController.view.layoutSubtreeIfNeeded()
            return (homeController.activeLayout as? HomeViewController)?.sections.first { $0.id == .recent }?.entries.isEmpty == false
        }
        let page = try #require(homeController.activeLayout as? HomeViewController)
        let entry = try #require(page.sections.first { $0.id == .recent }?.entries.first)
        labels["home"] = label(of: page.accessibilityElement(for: entry.id))
        for (surface, value) in labels { #expect(value == detailsLabel, "\(surface)") }
    }

    @Test func homeDescriptionsCarryTheSameBadgeWordsAsTheFolderViews() async throws {
        let fixture = try await makeFixture()
        let path = fixture.home + "/Documents/setup.dmg"
        FileManager.default.createFile(atPath: path, contents: Data("x".utf8))
        let item = fixture.fileSystem.addFile(path, flags: [.quarantined])
        try await fixture.openGrid("Documents", layout: .largeIcons)
        let gridDescriptor = try #require(fixture.grid?.accessibilityDescriptor(for: item.id))
        fixture.fakes.recentFiles.set([.init(url: URL(filePath: path), lastUsed: fixture.fakes.scheduler.date)])
        try await fixture.open(location: .home, size: NSSize(width: 900, height: 700))
        try await eventuallyOnMain("Home lists the recent file") {
            fixture.fakes.scheduler.advance(by: 0.2)
            return fixture.homePage?.sections.first { $0.id == .recent }?.entries.isEmpty == false
        }
        let page = try #require(fixture.homePage)
        let entry = try #require(page.sections.first { $0.id == .recent }?.entries.first)
        let homeDescriptor = try #require(page.accessibilityDescriptor(for: entry))
        #expect(homeDescriptor.label == gridDescriptor.label)
    }

    // MARK: A11Y-G003

    @Test func changingTheVerbosityRelabelsTheVisibleItemsOfAnOpenFolder() async throws {
        let fixture = try await makeFixture()
        fixture.fileSystem.addFile(fixture.home + "/Documents/report.pdf", size: 2_048, typeDescription: "PDF document")
        let controller = try await fixture.open("Documents")
        let id = fixture.id("Documents/report.pdf")
        // Details: every visible column is a cell of its own, so the Name cell keeps name and
        // states (and the kind only while the Type column is hidden) whatever the setting.
        let detailsStandard = try #require(label(of: controller.accessibilityElement(for: id)))
        try await fixture.set(AppSettings.ItemDescriptions.full, for: AppSettings.Keys.accessibilityItemDescriptions)
        #expect(label(of: controller.accessibilityElement(for: id)) == detailsStandard)
        try await fixture.set(AppSettings.ItemDescriptions.standard, for: AppSettings.Keys.accessibilityItemDescriptions)
        // The icon layouts speak the verbosity's parts: the open folder is relabelled at once.
        try await fixture.switchLayout(.largeIcons)
        let standardGrid = try #require(label(of: controller.accessibilityElement(for: id)))
        try await fixture.set(AppSettings.ItemDescriptions.full, for: AppSettings.Keys.accessibilityItemDescriptions)
        let fullGrid = try #require(label(of: controller.accessibilityElement(for: id)))
        #expect(fullGrid != standardGrid)
        #expect(fullGrid.count > standardGrid.count)
        #expect(fullGrid.hasPrefix(standardGrid))
        try await fixture.set(AppSettings.ItemDescriptions.brief, for: AppSettings.Keys.accessibilityItemDescriptions)
        let briefGrid = try #require(label(of: controller.accessibilityElement(for: id)))
        #expect(briefGrid.count < standardGrid.count)
        #expect(briefGrid == "report.pdf")
        #expect(fixture.tab.location == fixture.location("Documents"))
    }

    // MARK: A11Y-G023

    @Test func theResultContainerSaysHowManyResultsThereAre() async throws {
        let fixture = try await makeFixture()
        let items = fixture.files(["a invoice.txt", "b invoice.txt"], in: "Documents")
        let controller = try await fixture.open("Documents")
        #expect(fixture.outline.accessibilityValue() as? String == nil || (fixture.outline.accessibilityValue() as? String)?.contains("2") == false)
        await fixture.tab.search.search("invoice", commit: true)
        try await eventuallyOnMain { fixture.fakes.search.openStreamCount > 0 }
        fixture.fakes.search.send(.added(items.map { .init(item: $0, sources: [.spotlight]) }))
        fixture.fakes.search.send(.finished(.init(sourcesUsed: [.spotlight], hitCount: 2)))
        fixture.fakes.search.finishStream()
        try await eventuallyOnMain { fixture.tab.contents.snapshot.count == 2 }
        await fixture.settle()
        _ = controller
        let english = LocalizationOverride.$language.withValue("en") { fixture.outline.accessibilityValue() as? String }
        #expect(english == "2 results")
        let german = LocalizationOverride.$language.withValue("de") { fixture.outline.accessibilityValue() as? String }
        #expect(german == "2 Ergebnisse")
        try await fixture.switchLayout(.largeIcons)
        let grid = LocalizationOverride.$language.withValue("en") { fixture.collection.accessibilityValue() as? String }
        #expect(grid == "2 results")
    }

    /// Whether an announcement is one of the search's own texts.
    private func isSearchAnnouncement(_ text: String) -> Bool {
        (0...10).contains { text == SearchAnnouncements.resultsText(count: $0) || text == SearchAnnouncements.moreResultsText(count: $0) }
            || text == SearchAnnouncements.searchingText(scopeName: "Documents")
    }

    @Test func typingAQueryAnnouncesNothingPerKeystrokeAndTheSettingSilencesResults() async throws {
        for announces in [true, false] {
            let fixture = try await BrowserFixture.make(settings: [AppSettings.Keys.accessibilityAnnounceSearchResults.name: .bool(announces)])
            let items = fixture.files(["invoice.txt"], in: "Documents")
            try await fixture.open("Documents")
            fixture.app.keyWindowID = fixture.window?.id
            let before = fixture.fakes.announcements.texts.count
            for prefix in ["i", "in", "inv", "invo"] {
                await fixture.tab.search.search(prefix, commit: false)
            }
            fixture.fakes.scheduler.advance(by: 0.6)
            await fixture.settle()
            let typing = fixture.fakes.announcements.texts.dropFirst(before).filter(isSearchAnnouncement)
            #expect(typing.isEmpty, "announces: \(announces)")
            await fixture.tab.search.search("invoice", commit: true)
            try await eventuallyOnMain { fixture.fakes.search.openStreamCount > 0 }
            fixture.fakes.search.send(.added(items.map { .init(item: $0, sources: [.spotlight]) }))
            fixture.fakes.search.send(.finished(.init(sourcesUsed: [.spotlight], hitCount: 1)))
            fixture.fakes.search.finishStream()
            try await eventuallyOnMain { fixture.tab.contents.snapshot.count == 1 && fixture.tab.search.run?.isSettled == true }
            for _ in 0..<10 {
                fixture.fakes.scheduler.advance(by: 0.2)
                await fixture.settle()
            }
            let results = fixture.fakes.announcements.texts.dropFirst(before).filter(isSearchAnnouncement)
            if announces {
                #expect(results.contains(SearchAnnouncements.resultsText(count: 1)))
            } else {
                #expect(results.isEmpty)
            }
        }
    }

    // MARK: A11Y-G024

    @Test func theCollectionLayoutsReportSelectionChanges() async throws {
        let fixture = try await makeFixture()
        fixture.files((1...6).map { "item-\($0).txt" }, in: "Documents")
        try await fixture.openGrid("Documents", layout: .largeIcons)
        let recorder = record(fixture)
        fixture.focusGrid()
        fixture.tab.selection.select(fixture.rowID("item-1.txt"))
        await fixture.settleGrid()
        #expect(recorder.count(.selectedChildrenChanged) == 1)
        #expect(recorder.last(.selectedChildrenChanged) === fixture.collection)
        // ⇧→ extends (an anchor-logic change), ⌥→ moves only the focus (no selection change).
        fixture.pressGrid(GridKey.right, .shift)
        await fixture.settleGrid()
        #expect(recorder.count(.selectedChildrenChanged) == 2)
        fixture.pressGrid(GridKey.right, .option)
        await fixture.settleGrid()
        #expect(recorder.count(.selectedChildrenChanged) == 2)
        fixture.tab.selection.selectAll()
        await fixture.settleGrid()
        #expect(recorder.count(.selectedChildrenChanged) == 3)
    }

    @Test func homeAndTheGalleryReportSelectionChanges() async throws {
        let fixture = try await makeFixture()
        try await fixture.open(location: .home, size: NSSize(width: 900, height: 700))
        try await eventuallyOnMain { (fixture.homePage?.sections.count ?? 0) >= 2 }
        await fixture.settle()
        let recorder = record(fixture)
        let page = try #require(fixture.homePage)
        let entry = try #require(page.sections.first { $0.id == .quickAccess }?.entries.first)
        fixture.tab.selection.select(entry.id)
        await fixture.settle()
        #expect(recorder.count(.selectedChildrenChanged) == 1)
        #expect(recorder.last(.selectedChildrenChanged) === page.documentView)
    }

    // MARK: A11Y-G029

    @Test func arrowFocusMovesInAnIconLayoutPostFocusChangesAndTheContainerReturnsTheElement() async throws {
        let fixture = try await makeFixture()
        fixture.files((1...12).map { String(format: "item-%02d.txt", $0) }, in: "Documents")
        try await fixture.openGrid("Documents", layout: .largeIcons)
        let recorder = record(fixture)
        fixture.focusGrid()
        fixture.tab.selection.select(fixture.rowID("item-01.txt"))
        await fixture.settleGrid()
        fixture.pressGrid(GridKey.right)
        await fixture.settleGrid()
        let moved = try #require(recorder.last(.focusedUIElementChanged) as? GridItemElement)
        #expect(moved.itemID == fixture.rowID("item-02.txt"))
        #expect((fixture.collection.accessibilityFocusedUIElement as? GridItemElement) === moved)
        // ⌥→ moves only the focus ring, and VoiceOver follows it.
        fixture.pressGrid(GridKey.right, .option)
        await fixture.settleGrid()
        let focusOnly = try #require(recorder.last(.focusedUIElementChanged) as? GridItemElement)
        #expect(focusOnly.itemID == fixture.rowID("item-03.txt"))
        #expect(fixture.selectedNames == ["item-02.txt"])
        #expect((fixture.collection.accessibilityFocusedUIElement as? GridItemElement) === focusOnly)
    }

    @Test func itemFramesMatchTheDrawnFramesAfterScrollingAndZoomAndHitTestingFindsTheItem() async throws {
        let fixture = try await makeFixture()
        fixture.files((1...200).map { String(format: "item-%03d.txt", $0) }, in: "Documents")
        try await fixture.openGrid("Documents", layout: .mediumIcons, size: NSSize(width: 700, height: 400))
        func check(_ name: String) throws {
            let element = try #require(fixture.controller?.accessibilityElement(for: fixture.rowID(name)) as? GridItemElement)
            let view = try #require(fixture.gridView(name))
            let drawn = NSAccessibility.screenRect(fromView: view, rect: view.bounds)
            let frame = element.accessibilityFrame()
            #expect(abs(frame.minX - drawn.minX) <= 1 && abs(frame.minY - drawn.minY) <= 1, "\(name)")
            #expect(abs(frame.width - drawn.width) <= 1 && abs(frame.height - drawn.height) <= 1, "\(name)")
            let hit = fixture.collection.accessibilityHitTest(NSPoint(x: frame.midX, y: frame.midY)) as? GridItemElement
            #expect(hit === element, "\(name)")
            // Voice Control clicks the icon (A11Y-G061).
            let icon = NSAccessibility.screenRect(fromView: view, rect: view.iconFrame)
            let activation = element.accessibilityActivationPoint()
            #expect(abs(activation.x - icon.midX) <= 1 && abs(activation.y - icon.midY) <= 1, "\(name)")
        }
        try check("item-001.txt")
        // Scrolled.
        fixture.controller?.reveal([fixture.rowID("item-150.txt")], selects: false, position: .centered)
        await fixture.settleGrid()
        try check("item-150.txt")
        // Zoomed (icon size changes the geometry).
        try await fixture.switchLayout(.largeIcons)
        fixture.controller?.reveal([fixture.rowID("item-150.txt")], selects: false, position: .centered)
        await fixture.settleGrid()
        try check("item-150.txt")
    }

    // MARK: A11Y-G061

    @Test func detailsRowsActivateAtTheIconAndARenameUpdatesTheInputLabels() async throws {
        let fixture = try await makeFixture()
        fixture.files(["IMG_4211.HEIC"], in: "Documents")
        let controller = try await fixture.open("Documents")
        let id = fixture.id("Documents/IMG_4211.HEIC")
        let cell = try #require(controller.accessibilityElement(for: id) as? NameCellView)
        let icon = NSAccessibility.screenRect(fromView: cell, rect: cell.iconFrame)
        let activation = cell.accessibilityActivationPoint()
        #expect(abs(activation.x - icon.midX) <= 1 && abs(activation.y - icon.midY) <= 1)
        #expect(cell.accessibilityUserInputLabels()?.contains("IMG 4211") == true)
        // A rename reaches the shown element without reloading the folder.
        let reloads = fixture.details?.reloadCount ?? 0
        try await eventuallyOnMain { fixture.fakes.watcher.contentSubscriptionCount(for: fixture.home + "/Documents") > 0 }
        fixture.fileSystem.move(fixture.home + "/Documents/IMG_4211.HEIC", to: fixture.home + "/Documents/Quarterly Report.pdf")
        fixture.fakes.watcher.sendChanges(DirectoryChangeSet(added: [URL(filePath: fixture.home + "/Documents/Quarterly Report.pdf")],
                                                             removed: [URL(filePath: fixture.home + "/Documents/IMG_4211.HEIC")]),
                                          in: fixture.home + "/Documents")
        let renamed = fixture.id("Documents/Quarterly Report.pdf")
        try await eventuallyOnMain { fixture.details?.tree.firstRow(of: renamed) != nil }
        await fixture.settle()
        let element = try #require(controller.accessibilityElement(for: renamed) as? NSView)
        let labels = element.accessibilityUserInputLabels() ?? []
        #expect(labels.contains("Quarterly Report"))
        #expect(!labels.contains { $0.contains("4211") })
        #expect(fixture.details?.reloadCount == reloads)
    }
}
