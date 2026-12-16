import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// The status bar (PANE-100 … PANE-104, SRCH-029, DEV-126, D-66, §5 resolved note 2).
@MainActor
@Suite(.serialized, .limitedConcurrency, .timeLimit(.minutes(2))) struct StatusBarViewTests {
    private func statusBar(_ fixture: ChromeFixture, files: [String] = [], size: Int64 = 1_024) async throws -> (WindowModel, StatusBarView) {
        fixture.installPaneHandlers()
        fixture.folders(["Documents"])
        fixture.files(files, size: size)
        let window = try await fixture.openWindow(at: "Documents")
        let bar = StatusBarView(windowModel: window, dependencies: fixture.dependencies)
        fixture.host(bar, size: NSSize(width: 1_000, height: StatusBarView.height))
        bar.update()
        bar.layoutSubtreeIfNeeded()
        return (window, bar)
    }

    private func text(_ bar: StatusBarView, language: String) -> (items: String, selection: String) {
        LocalizationOverride.withLanguage(language) {
            bar.update()
            return (bar.itemCountLabel.stringValue, bar.selectionLabel.stringValue)
        }
    }

    // MARK: Item count (PANE-101)

    @Test func itemCountUsesPluralsAndLocaleGrouping() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, bar) = try await statusBar(fixture, files: ["one.txt"])
        #expect(text(bar, language: "en").items == "1 item")
        #expect(text(bar, language: "de").items == "1 Objekt")
        fixture.files(["b.txt", "c.txt", "d.txt", "e.txt"])
        window.activeTab?.refresh()
        try await fixture.waitUntilLoaded(window.activeTab)
        try await eventuallyOnMain { window.activeTab?.contents.counts.visible == 5 }
        #expect(text(bar, language: "en").items == "5 items")
        #expect(text(bar, language: "de").items == "5 Objekte")
        #expect(bar.clearFiltersButton.isHidden)
    }

    @Test func aFilterShowsTheFilteredCountAndAClearButton() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, bar) = try await statusBar(fixture, files: ["a.txt", "b.txt", "c.png"])
        let tab = try #require(window.activeTab)
        tab.contents.settings.kindFilter = [.picture]
        await tab.contents.waitForArrangement()
        try await eventuallyOnMain { tab.contents.counts.isFiltered }
        #expect(text(bar, language: "en").items == "1 item (filtered)")
        #expect(text(bar, language: "de").items == "1 Objekt (gefiltert)")
        #expect(!bar.clearFiltersButton.isHidden)
        LocalizationOverride.withLanguage("en") {
            bar.update()
            #expect(bar.clearFiltersButton.accessibilityLabel() == "Clear All Filters")
            #expect(bar.clearFiltersButton.toolTip == "Clear All Filters")
        }
        LocalizationOverride.withLanguage("de") {
            bar.update()
            #expect(bar.clearFiltersButton.accessibilityLabel() == "Alle Filter löschen")
        }
        bar.clearFiltersButton.performClick(nil)
        try await eventuallyOnMain { fixture.log.commands.contains(.viewClearFilters) }
        await tab.contents.waitForArrangement()
        try await eventuallyOnMain { !tab.contents.counts.isFiltered }
        bar.update()
        #expect(text(bar, language: "en").items == "3 items")
        #expect(bar.clearFiltersButton.isHidden)
    }

    // MARK: Selection (PANE-102)

    @Test func selectionShowsCountAndBinarySizeInBothLanguages() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.fileSystem.addFile(fixture.home + "/Documents/a.bin", size: 1_048_576)
        fixture.fileSystem.addFile(fixture.home + "/Documents/b.bin", size: 3_366_912)
        let (window, bar) = try await statusBar(fixture)
        try fixture.select(["a.bin", "b.bin"], in: window.activeTab)
        #expect(text(bar, language: "en").selection == "2 items selected  4.21 MB")
        #expect(text(bar, language: "de").selection == "2 Objekte ausgewählt  4,21 MB")
        try await fixture.set(SizeFormatter.Units.decimal, for: AppSettings.Keys.viewSizeUnits)
        let decimal = SizeFormatter(units: .decimal, locale: Locale(identifier: "en")).string(fromByteCount: 4_415_488)
        #expect(text(bar, language: "en").selection == "2 items selected  " + decimal)
        try fixture.select([], in: window.activeTab)
        #expect(text(bar, language: "en").selection.isEmpty)
    }

    @Test func foldersAreCountedButNotSummed() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.folders(["Documents/Sub"])
        let (window, bar) = try await statusBar(fixture, files: ["a.txt"], size: 2_048)
        try fixture.select(["Sub"], in: window.activeTab)
        #expect(text(bar, language: "en").selection == "1 item selected")
        try fixture.select(["Sub", "a.txt"], in: window.activeTab)
        #expect(text(bar, language: "en").selection == "2 items selected  2.00 KB")
    }

    @Test func packagesAreSummedInTheBackground() async throws {
        let fixture = try await ChromeFixture.make()
        let sizes = FakeFolderSizes()
        sizes.holds = true
        fixture.dependencies.folderSizes = sizes
        let app = fixture.fileSystem.addFile(fixture.home + "/Documents/Tool.app", size: 0, kind: .package)
        sizes.setResult(FolderSizeProgress(logicalSize: 5 * 1_048_576, fileCount: 10, folderCount: 2, isComplete: true), for: app.url)
        let (window, bar) = try await statusBar(fixture)
        try fixture.select(["Tool.app"], in: window.activeTab)
        #expect(text(bar, language: "en").selection == "1 item selected  Calculating…")
        #expect(bar.activities.isRunning(.folderSize))
        sizes.release()
        try await eventuallyOnMain { LocalizationOverride.withLanguage("en") { bar.update(); return bar.selectionLabel.stringValue } == "1 item selected  5.00 MB" }
        #expect(!bar.activities.isRunning(.folderSize))
    }

    // MARK: Free space (PANE-104, §5 note 2)

    @Test func freeSpaceOfTheVolumeFollowsItsSetting() async throws {
        let fixture = try await ChromeFixture.make()
        var volume = FakeVolumeEvents.volume(name: "Data", mountPoint: fixture.root, uuid: "DATA", kind: .externalDisk)
        volume.capacity = VolumeCapacity(total: 500 * 1_073_741_824, available: 12 * 1_073_741_824)
        fixture.fakes.volumes.send(.volumesChanged(.init(volumes: [volume])))
        try await eventuallyOnMain { fixture.app.volumes.volumes.count == 1 }
        let (_, bar) = try await statusBar(fixture)
        LocalizationOverride.withLanguage("en") {
            bar.update()
            #expect(bar.freeSpaceLabel.stringValue == "12.0 GB available")
            #expect(!bar.freeSpaceLabel.isHidden)
        }
        #expect(LocalizationOverride.withLanguage("de") { bar.update(); return bar.freeSpaceLabel.stringValue } == "12,0 GB verfügbar")
        try await fixture.set(false, for: AppSettings.Keys.viewStatusBarFreeSpace)
        bar.update()
        #expect(bar.freeSpaceLabel.isHidden)
    }

    // MARK: Layout buttons (PANE-103)

    @Test func layoutButtonsReflectAndChangeTheLayout() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, bar) = try await statusBar(fixture)
        let tab = try #require(window.activeTab)
        tab.updateView { $0.setLayout(.details) }
        bar.update()
        #expect(bar.viewButtons.isSelected(forSegment: StatusBarView.detailsSegment))
        #expect(!bar.viewButtons.isSelected(forSegment: StatusBarView.largeIconsSegment))
        tab.updateView { $0.setLayout(.list) }
        bar.update()
        #expect(!bar.viewButtons.isSelected(forSegment: StatusBarView.detailsSegment))
        #expect(!bar.viewButtons.isSelected(forSegment: StatusBarView.largeIconsSegment))
        bar.pressLayoutButton(StatusBarView.largeIconsSegment)
        try await eventuallyOnMain { tab.viewSettings.layout == .largeIcons }
        bar.update()
        #expect(bar.viewButtons.isSelected(forSegment: StatusBarView.largeIconsSegment))
        #expect(fixture.log.last(.viewLayoutLargeIcons)?.surface == .statusBar)
        LocalizationOverride.withLanguage("en") {
            bar.update()
            #expect(bar.viewButtons.toolTip(forSegment: StatusBarView.detailsSegment) == "Displays information about each item in the window. (⌃⇧6)")
            #expect(bar.viewButtons.toolTip(forSegment: StatusBarView.largeIconsSegment) == "Displays items by using large thumbnails. (⌃⇧2)")
            #expect(bar.viewButtons.accessibilityLabel() == "Layout")
        }
        LocalizationOverride.withLanguage("de") {
            bar.update()
            #expect(bar.viewButtons.toolTip(forSegment: StatusBarView.largeIconsSegment) == "Zeigt Objekte mit großen Miniaturansichten an. (⌃⇧2)")
        }
    }

    @Test func layoutButtonsAreDisabledOnHome() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.installPaneHandlers()
        let window = try await fixture.openWindow(at: .home)
        let bar = StatusBarView(windowModel: window, dependencies: fixture.dependencies)
        fixture.host(bar, size: NSSize(width: 900, height: StatusBarView.height))
        bar.update()
        #expect(!bar.viewButtons.isEnabled(forSegment: StatusBarView.detailsSegment))
        #expect(!bar.viewButtons.isEnabled(forSegment: StatusBarView.largeIconsSegment))
    }

    // MARK: Activity (PANE-104)

    @Test func runningOperationsShowAnActivityItemThatOpensFileOperations() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, bar) = try await statusBar(fixture)
        #expect(bar.activityButton.isHidden)
        _ = await fixture.app.operations.submit(.newFolder(in: fixture.url("Documents"), name: nil))
        try await eventuallyOnMain { !fixture.app.operations.activeJobs.isEmpty }
        LocalizationOverride.withLanguage("en") {
            bar.update()
            #expect(bar.activityText == "1 operation")
        }
        #expect(!bar.activityButton.isHidden)
        bar.activityButton.performClick(nil)
        try await eventuallyOnMain { fixture.log.commands.contains(.windowFileOperations) }
        try await fixture.set(false, for: AppSettings.Keys.viewStatusBarBackgroundActivity)
        bar.update()
        #expect(bar.activityButton.isHidden)
    }

    @Test func chromeActivitiesShowTreeExpansionAndSizes() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, bar) = try await statusBar(fixture)
        let token = bar.activities.begin(.treeExpansion, fraction: 0.5)
        LocalizationOverride.withLanguage("en") {
            bar.update()
            #expect(bar.activityText == "Expanding folders…")
        }
        #expect(bar.activityButton.ring.fraction == 0.5)
        bar.activities.end(token)
        bar.update()
        #expect(bar.activityText == nil)
    }

    // MARK: Icon size slider (PANE-104, D-49)

    @Test func iconSizeSliderChangesTheIconSizeInIconLayouts() async throws {
        let fixture = try await ChromeFixture.make(settings: [AppSettings.Keys.viewStatusBarIconSizeSlider.name: .bool(true)])
        let (window, bar) = try await statusBar(fixture)
        let tab = try #require(window.activeTab)
        tab.updateView { $0.setLayout(.details) }
        bar.update()
        #expect(bar.iconSizeSlider.isHidden)
        tab.updateView { $0.setLayout(.mediumIcons) }
        bar.update()
        #expect(!bar.iconSizeSlider.isHidden)
        #expect(bar.iconSizeSlider.doubleValue == 48)
        bar.applyIconSize(128)
        #expect(tab.viewSettings.iconSize == 128)
        #expect(tab.viewSettings.layout == .largeIcons)
    }

    @Test func iconSizeSliderDrivesTheTabsBrowserView() async throws {
        let fixture = try await ChromeFixture.make(settings: [AppSettings.Keys.viewStatusBarIconSizeSlider.name: .bool(true)])
        let (window, bar) = try await statusBar(fixture)
        let tab = try #require(window.activeTab)
        tab.updateView { $0.setLayout(.mediumIcons) }
        let view = SizingBrowserView()
        view.iconSize = 72
        tab.browserView = view
        bar.update()
        #expect(bar.iconSizeSlider.doubleValue == 72, "the slider shows the view's size")
        bar.applyIconSize(300)
        #expect(view.sizes == [256], "clamped to 256 pt and sent to the view, which keeps the focused item in place")
        #expect(tab.viewSettings.iconSize == 48, "the view changes the settings itself")
        withExtendedLifetime(view) {}
    }

    // MARK: Git (DEV-126)

    @Test func gitSummaryShowsBranchAndChanges() async throws {
        let fixture = try await ChromeFixture.make()
        let git = FakeGitSummaries()
        git.summary = GitSummary(branch: "main", ahead: 2, index: .init(added: 1, modified: 3), workingTree: .init(added: 2, modified: 5, deleted: 1),
                                 changedItems: [fixture.url("Documents/a.txt")])
        fixture.dependencies.gitSummaries = git
        let (window, bar) = try await statusBar(fixture, files: ["a.txt", "b.txt"])
        try await eventuallyOnMain { bar.gitSummary != nil }
        #expect(StatusBarView.gitText(try #require(bar.gitSummary)) == "main ↑2 | +1 ~3 −0 | +2 ~5 −1")
        #expect(!bar.gitButton.isHidden)
        bar.gitButton.performClick(nil)
        #expect(window.activeTab?.selection.selectedItems.map(\.name) == ["a.txt"])
        #expect(LocalizationOverride.withLanguage("de") { StatusBarView.gitText(.timedOut) } == "Git-Status nicht verfügbar (Zeitüberschreitung)")
    }

    @Test func selectingGitChangesFocusesTheFirstChangeInViewOrder() async throws {
        let fixture = try await ChromeFixture.make()
        let git = FakeGitSummaries()
        let files = (1...8).map { "file\($0).txt" }
        git.summary = GitSummary(branch: "main", ahead: 0, index: .init(), workingTree: .init(modified: 3),
                                 changedItems: ["file7.txt", "file3.txt", "file5.txt"].map { fixture.url("Documents/\($0)") })
        fixture.dependencies.gitSummaries = git
        let (window, bar) = try await statusBar(fixture, files: files)
        try await eventuallyOnMain { bar.gitSummary != nil }
        bar.gitButton.performClick(nil)
        let tab = try #require(window.activeTab)
        #expect(Set(tab.selection.selectedItems.map(\.name)) == ["file3.txt", "file5.txt", "file7.txt"])
        #expect(tab.selection.focusedItem?.name == "file3.txt", "focus and anchor follow the view order, not set order")
    }

    // MARK: Context menu and accessibility (PANE-100, A11Y-G011)

    @Test func contextMenuHasTheItemsOfAppendixA() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, bar) = try await statusBar(fixture)
        let menu = bar.showContextMenu(invocation: .keyboard(anchorRect: bar.bounds, modifierFlags: []))
        let ids = menu.items.compactMap { $0.identifier?.rawValue }.filter { !$0.hasPrefix("contextMenu.") }
        for command in [CommandID.viewLayoutDetails, .viewLayoutLargeIcons, .viewStatusBarFreeSpace, .viewStatusBarZoomSlider, .windowFileOperations, .viewStatusBar] {
            #expect(ids.contains(command.rawValue), "\(command)")
        }
    }

    @Test func statusBarIsAnAccessibilityGroup() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, bar) = try await statusBar(fixture)
        #expect(bar.accessibilityRole() == .group)
        #expect(LocalizationOverride.withLanguage("en") { loc("statusBar.accessibility.label") } == "Status bar")
        #expect(LocalizationOverride.withLanguage("de") { loc("statusBar.accessibility.label") } == "Statusleiste")
        #expect(bar.keyViews.contains { $0 === bar.viewButtons })
    }
}

/// A browser view that records the icon sizes the slider sends.
@MainActor
private final class SizingBrowserView: BrowserViewControlling {
    private(set) var sizes: [Double] = []
    var iconSize: Double = 48
    var visibleItemIDs: [ItemID] = []
    var scrollAnchor: NavigationHistory.ScrollAnchor?

    func setIconSize(_ size: Double) { sizes.append(size) }
    func beginRename(of item: ItemID) {}
    func endRename() {}
    func reveal(_ items: [ItemID], selects: Bool, position: ScrollPosition) {}
    func focusItemList() {}
    func sizeColumnsToFit() {}
    func restore(_ state: NavigationHistory.ViewState) {}
    func zoom(_ direction: ZoomDirection) {}
    func showContextMenuForFocusedItem() {}
    func invalidateAppearance(of items: Set<ItemID>) {}
}
