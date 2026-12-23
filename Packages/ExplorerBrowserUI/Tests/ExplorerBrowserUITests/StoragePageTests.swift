import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerFileSystem
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// The page of a disk space analysis: header, chart, list and the marks of duplicates
/// (DEV-206 … DEV-209).
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct StoragePageTests {
    // MARK: Chart geometry

    private func node(_ path: String, _ size: Int64, _ kind: StorageEntryKind = .folder, _ children: [StorageChartNode] = []) -> StorageChartNode {
        StorageChartNode(entry: StorageEntry(path: path, name: (path as NSString).lastPathComponent, kind: kind, allocatedSize: size, fileCount: 1), children: children)
    }

    @Test func segmentsAreAsWideAsTheirShare() throws {
        let root = node("/a", 100, .folder, [
            node("/a/b", 50, .folder, [node("/a/b/c", 25, .file)]), node("/a/d", 40), node("/a", 10, .rest),
        ])
        let segments = StorageChartLayout.segments(of: root, slots: ["/a/b": 0, "/a/d": 3])
        #expect(segments.map(\.ring) == [0, 1, 0, 0])
        #expect(segments.map(\.start) == [0, 0, 0.5, 0.9])
        #expect(segments.map(\.end) == [0.5, 0.25, 0.9, 1])
        #expect(segments.map(\.slot) == [0, 0, 3, nil])
        // Clockwise from the top: right of the centre is the first segment, left of it the second.
        #expect(StorageChartLayout.hit(CGPoint(x: 50, y: 0), radius: 100, in: segments) == .segment(0))
        #expect(StorageChartLayout.hit(CGPoint(x: 50, y: 50), radius: 100, in: segments) == .segment(1))
        #expect(StorageChartLayout.hit(CGPoint(x: -50, y: 0), radius: 100, in: segments) == .segment(2))
        #expect(StorageChartLayout.hit(CGPoint(x: 10, y: -10), radius: 100, in: segments) == .center)
        #expect(StorageChartLayout.hit(CGPoint(x: 0, y: 120), radius: 100, in: segments) == .nothing)
        #expect(StorageChartLayout.segments(of: node("/a", 0), slots: [:]).isEmpty)
    }

    @Test func itemsKeepTheirHueWhileTheSizesGrow() {
        var colors = StorageColorAssignment()
        colors.update(["a", "b"], of: "/x")
        #expect(colors.slots == ["a": 0, "b": 1])
        colors.update(["c", "b", "a"], of: "/x")
        #expect(colors.slots == ["a": 0, "b": 1, "c": 2])
        colors.update(["c", "d"], of: "/x")
        #expect(colors.slots == ["c": 2, "d": 0])
        colors.update((0..<12).map { "i\($0)" }, of: "/y")
        #expect(colors.slots.count == StorageChartPalette.slotCount)
        #expect(colors.slots["i0"] == 0 && colors.slots["i7"] == nil)
    }

    @Test func theChartSitsBesideTheListOrAboveIt() {
        let wide = BrowserContainerView.accessoryFrames(in: NSRect(x: 0, y: 50, width: 1000, height: 600))
        #expect(wide.accessory == NSRect(x: 0, y: 50, width: 420, height: 600))
        #expect(wide.items == NSRect(x: 420, y: 50, width: 580, height: 600))
        let narrow = BrowserContainerView.accessoryFrames(in: NSRect(x: 0, y: 0, width: 420, height: 600))
        #expect(narrow.accessory == NSRect(x: 0, y: 0, width: 420, height: 270))
        #expect(narrow.items == NSRect(x: 0, y: 270, width: 420, height: 330))
        let small = BrowserContainerView.accessoryFrames(in: NSRect(x: 0, y: 0, width: 420, height: 250))
        #expect(small.accessory == .zero && small.items.height == 250)
    }

    @Test func percentagesNameSmallShares() {
        LocalizationOverride.$language.withValue("en") {
            #expect(StorageChartView.percent(45, of: 100) == "45%")
            #expect(StorageChartView.percent(1, of: 1000) == "< 1%")
            #expect(StorageChartView.percent(0, of: 0) == "0%")
        }
    }

    // MARK: Page

    /// Files on the disk (the analysis reads them) and in the fake file system (the list does).
    private func fixture(_ files: [(folder: String, name: String, kilobytes: Int, seed: UInt8)]) async throws -> BrowserFixture {
        let fixture = try await BrowserFixture.make()
        for file in files {
            let folder = URL(filePath: fixture.home + "/" + file.folder, directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data(repeating: file.seed, count: file.kilobytes << 10).write(to: folder.appending(component: file.name))
            fixture.files([file.name], in: file.folder, size: Int64(file.kilobytes << 10))
        }
        return fixture
    }

    private func home(_ fixture: BrowserFixture) -> URL { URL(filePath: fixture.home, directoryHint: .isDirectory) }

    private func header(_ fixture: BrowserFixture) throws -> PageHeaderView {
        try #require(fixture.controller?.pageBars.views["storage.header"] as? PageHeaderView)
    }

    private func finished(_ state: @escaping () -> StorageWorkState) async throws {
        try await eventuallyOnMain(timeout: BrowserFixture.loadTimeout) { if case .finished = state() { true } else { false } }
    }

    @Test func nothingRunsUntilTheUserStartsIt() async throws {
        let fixture = try await fixture([("Movies", "clip.mov", 600, 1), ("Pictures", "photo.jpg", 200, 2)])
        let controller = try await fixture.open(location: .storage(StorageView(root: home(fixture))))
        let analysis = fixture.app.storage.analysis(of: home(fixture))
        #expect(analysis.state == .idle)
        #expect(controller.contentState.state.actions == [.startStorageWork])
        let container = try #require(controller.view as? BrowserContainerView)
        #expect(container.accessoryView == nil)
        try header(fixture).buttons[0].performClick(nil)
        try await finished { analysis.state }
        try await eventuallyOnMain { container.accessoryView is StorageChartView && controller.contentState == .items }
    }

    @Test func chartAndListShowTheSameFolders() async throws {
        let fixture = try await fixture([("Movies/Raw", "clip.mov", 600, 1), ("Movies", "short.mov", 100, 1), ("Pictures", "photo.jpg", 200, 2)])
        let home = home(fixture)
        // The colours follow the order of the sizes when the analysis is complete before the page shows.
        fixture.app.storage.analysis(of: home).start()
        try await finished { fixture.app.storage.analysis(of: home).state }
        let controller = try await fixture.open(location: .storage(StorageView(root: home)), size: NSSize(width: 1000, height: 600))
        let page = controller.context.storagePage
        try await eventuallyOnMain(timeout: BrowserFixture.loadTimeout, "rows \(fixture.rowNames), segments \((page.chart?.segments ?? []).map(\.node.entry.path))") {
            page.chart?.segments.count == 6 && Array(fixture.rowNames.prefix(2)) == ["Movies", "Pictures"]
        }
        let chart = try #require(page.chart)
        #expect(chart.segments.filter { $0.ring == 0 }.map(\.node.entry.name) == ["Movies", "Pictures"])
        #expect(try header(fixture).picker?.selectedSegment == 0)
        #expect(chart.accessibilityChildren()?.count == 3)
        // The list is beside the chart.
        let container = try #require(controller.view as? BrowserContainerView)
        #expect(chart.frame.maxX == container.itemArea.minX)
        // Row and segment have the same hue, the largest item a full bar.
        let movies = try #require(fixture.tab.contents.snapshot.items.first)
        #expect(page.color(of: movies) == StorageChartPalette.color(slot: 0))
        #expect(page.shareBar(of: movies)?.fraction == 1)
        // The pointer over a deeper segment highlights the row that holds it.
        let deeper = try #require(chart.segments.first { $0.node.entry.name == "Raw" })
        chart.onHighlight?(deeper.node.entry.path)
        #expect(fixture.details?.hoveredRow == 0)
        // A click goes into the folder, the centre back up.
        chart.perform(.segment(0))
        try await eventuallyOnMain(timeout: BrowserFixture.loadTimeout) { fixture.tab.storageView?.folder.lastPathComponent == "Movies" && page.chart?.content?.canGoUp == true }
        chart.perform(.center)
        try await eventuallyOnMain(timeout: BrowserFixture.loadTimeout) { fixture.tab.storageView?.isAtRoot == true }
    }

    @Test func checkBoxesMarkDuplicatesNotTheSelection() async throws {
        let fixture = try await fixture([("Documents", "report.pdf", 300, 1), ("Downloads", "report.pdf", 300, 1), ("Music", "song.mp3", 200, 2)])
        let home = home(fixture)
        let search = fixture.app.storage.duplicates(in: home)
        search.start()
        let controller = try await fixture.open(location: .storage(StorageView(root: home, mode: .duplicates)))
        try await finished { search.state }
        try await eventuallyOnMain(timeout: BrowserFixture.loadTimeout) { fixture.tab.contents.snapshot.count == 2 && controller.contentState == .items }
        await fixture.settle()
        let copy = fixture.id("Downloads/report.pdf"), original = fixture.id("Documents/report.pdf")
        #expect(search.isMarked(copy))
        func box(_ id: ItemID) -> CheckboxOverlay? {
            guard let details = fixture.details, let row = details.tree.firstRow(of: id) else { return nil }
            return (details.outlineView.view(atColumn: 0, row: row, makeIfNecessary: true) as? NameCellView)?.checkBox
        }
        #expect(box(copy)?.check == .on && box(copy)?.isEnabled == true && box(copy)?.isHidden == false)
        #expect(box(original)?.check == .off && box(original)?.isEnabled == false)
        // Selecting changes no mark, the check box no selection.
        fixture.tab.selection.select(original)
        #expect(search.marks == [copy])
        controller.context.toggleCheckBox(copy)
        #expect(search.marks.isEmpty)
        #expect(fixture.tab.selection.selectedIDs == [original])
        try await eventuallyOnMain { box(original)?.isEnabled == true && box(copy)?.check == .off }
        let footer = try #require(controller.pageBars.views["storage.duplicates.footer"] as? InfoBarView)
        try await eventuallyOnMain { footer.buttons.map(\.isEnabled) == [true, false, false] }
        // The rules mark again; "Oldest" keeps one file.
        let menu = controller.pageBars.keepMenu(search)
        #expect(menu.items.map(\.title) == DuplicateKeepRule.allCases.map(\.title))
        (menu.items.last?.representedObject as? StorageKeepChoice)?.choose(nil)
        #expect(search.marks.count == 1 && search.keepRule == .oldest)
    }
}
