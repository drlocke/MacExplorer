import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// The parts of a disk space page that belong together (DEV-206 … DEV-209): the chart, the hues
/// that chart and list share, the highlight that follows the pointer in both, and the marks of the
/// duplicates. The list itself is the Details layout, like in every folder.
@MainActor
final class StoragePageController {
    private unowned let context: BrowserContext
    /// The chart, while the page shows it.
    private(set) var chart: StorageChartView?
    /// The hues of the folder shown.
    private(set) var colors = StorageColorAssignment()
    /// The largest item of the folder shown: its bar is full.
    private(set) var largestSize: Int64 = 0

    init(context: BrowserContext) {
        self.context = context
    }

    private var tab: TabModel { context.tab }
    /// The page shown, `nil` in every other location.
    private var view: StorageView? { tab.storageView }

    // MARK: Observation

    /// Reads what the state of the content area depends on.
    func observeState() {
        guard let view else { return }
        switch view.mode {
        case .folders, .largestFiles: _ = tab.app.storage.analysis(of: view.root).state
        case .duplicates:
            let search = tab.app.storage.duplicates(in: view.folder)
            _ = search.state
            _ = search.groups
        }
    }

    /// Reads what the header and the footers depend on.
    func observeBars() {
        guard let view else { return }
        switch view.mode {
        case .folders, .largestFiles:
            let analysis = tab.app.storage.analysis(of: view.root)
            _ = analysis.state
            _ = analysis.progress
            _ = analysis.isOutdated
            _ = analysis.report(of: view.folder)
        case .duplicates:
            let search = tab.app.storage.duplicates(in: view.folder)
            _ = search.state
            _ = search.phase
            _ = search.groups
            _ = search.marks
            _ = search.keepRule
        }
    }

    // MARK: Chart (DEV-206)

    /// Brings the chart up to date and returns it, or `nil` where the page has none.
    func updateChart() -> NSView? {
        guard let view, view.mode == .folders else {
            chart = nil
            return nil
        }
        let analysis = tab.app.storage.analysis(of: view.root)
        guard analysis.hasSizes, let report = analysis.report(of: view.folder) else {
            if !analysis.hasSizes { chart = nil }
            return chart
        }
        let items = report.chart.children.filter { $0.entry.kind != .rest }
        let before = (colors, largestSize)
        colors.update(items.map(\.entry.path), of: view.folderPath)
        largestSize = items.first?.entry.allocatedSize ?? 0
        let chart = self.chart ?? makeChart()
        self.chart = chart
        chart.typography = context.environment.typography
        chart.palette = Theme.Palette(context.environment.accessibility)
        chart.sizeText = { [weak self] in self?.sizeText($0) ?? "" }
        chart.apply(StorageChartContent(root: report.chart, slots: colors.slots, title: tab.app.displayName(ofFolder: view.folder), canGoUp: !view.isAtRoot))
        if before != (colors, largestSize), let layout = context.host?.activeLayout { layout.invalidateAppearance(of: Set(layout.visibleItemIDs)) }
        return chart
    }

    private func makeChart() -> StorageChartView {
        let chart = StorageChartView(frame: .zero)
        chart.onOpen = { [weak self] segment in self?.open(segment) }
        chart.onMenu = { [weak self] segment, event in self?.showMenu(of: segment, event: event) }
        chart.onGoUp = { [weak self] in
            guard let self, let view = self.view, !view.isAtRoot else { return }
            Task { await self.tab.showStorageFolder(view.folder.deletingLastPathComponent()) }
        }
        chart.onHighlight = { [weak self] path in self?.highlightRow(of: path) }
        return chart
    }

    /// A click on a segment: folders open inside the analysis; a file or package is selected in
    /// the list of its folder.
    private func open(_ segment: StorageChartSegment) {
        let entry = segment.node.entry
        let tab = self.tab
        if entry.kind == .folder {
            Task { await tab.showStorageFolder(URL(filePath: entry.path, directoryHint: .isDirectory)) }
            return
        }
        let id = ItemID(url: URL(filePath: entry.path))
        if tab.contents.item(withID: id) != nil {
            tab.selection.select(id)
            context.host?.activeLayout?.reveal([id], position: .minimal)
        } else {
            Task { await tab.showStorageFolder(URL(filePath: entry.path).deletingLastPathComponent()) }
        }
    }

    /// The menu of a segment is the menu of its row; items of deeper folders have no row here.
    private func showMenu(of segment: StorageChartSegment, event: NSEvent) {
        let id = ItemID(url: URL(filePath: segment.node.entry.path))
        guard tab.contents.item(withID: id) != nil else { return }
        context.menus.presentMenu(for: event, hit: .item(id, .icon))
    }

    // MARK: Highlight

    /// The pointer is over a segment: the row of the item, or of the folder that holds it.
    private func highlightRow(of path: String?) {
        guard let details = context.host?.activeLayout as? DetailsViewController else { return }
        let id = path.flatMap { path in
            tab.contents.snapshot.items.first { $0.url.path(percentEncoded: false) == path || Location.path(path, isInside: Location.normalizedPath($0.url.path(percentEncoded: false))) }?.id
        }
        details.setHoveredRow(id.flatMap { details.tree.firstRow(of: $0) })
    }

    /// The pointer is over a row.
    func rowHovered(_ item: FileItem?) {
        chart?.highlight(item.map { Location.normalizedPath($0.url.path(percentEncoded: false)) })
    }

    // MARK: List

    /// The hue of an item of the list, `nil` where the page has no chart.
    func color(of item: FileItem) -> NSColor? {
        guard chart != nil else { return nil }
        return StorageChartPalette.color(slot: colors.slots[Location.normalizedPath(item.url.path(percentEncoded: false))])
    }

    /// The bar of the Share column: the largest item of the folder has a full one.
    func shareBar(of item: FileItem) -> ValueCellView.Bar? {
        guard chart != nil, largestSize > 0, case .size(let size)? = item.extra[.storageSize] else { return nil }
        return ValueCellView.Bar(fraction: min(1, Double(size) / Double(largestSize)), color: color(of: item), width: 90)
    }

    // MARK: Marks (DEV-209)

    /// The duplicates listed by the tab.
    var duplicates: DuplicateSearch? {
        guard let view, view.mode == .duplicates else { return nil }
        return tab.app.storage.duplicates(in: view.folder)
    }

    /// What the check box of a listed file shows: whether it goes to the Trash.
    func mark(of id: ItemID) -> NameCellView.CheckMark? {
        guard let duplicates else { return nil }
        let canToggle = duplicates.canToggle(id)
        return NameCellView.CheckMark(check: duplicates.isMarked(id) ? .on : .off, canToggle: canToggle, label: loc("storage.mark.accessibility"),
                                      toolTip: canToggle ? nil : loc("storage.mark.lastFile"))
    }

    /// Changes the mark of a file; inside a selection of several files, the marks of all of them.
    /// The last file of a group always stays.
    func toggleMark(_ id: ItemID) {
        guard let duplicates else { return }
        let ids = tab.selection.isSelected(id) && tab.selection.count > 1 ? tab.selection.selectedItems.map(\.id) : [id]
        if !duplicates.setMarked(ids, !duplicates.isMarked(id)) {
            tab.app.feedback.report(loc("storage.mark.lastFile"), category: .feedback, kind: .error, windowID: tab.window?.id, beep: true, priority: .high)
        }
        context.host?.activeLayout?.invalidateAppearance(of: Set(tab.contents.snapshot.items.map(\.id)))
    }

    // MARK: Texts

    /// A size with the user's units.
    func sizeText(_ size: Int64) -> String {
        SizeFormatter(units: context.setting(AppSettings.Keys.viewSizeUnits), locale: LocalizationOverride.formattingLocale).string(fromByteCount: size)
    }
}

extension BrowserContext {
    /// The check box of an item was clicked, or ⌥Space pressed: the mark of a duplicate, otherwise
    /// the selection (VIEW-191).
    func toggleCheckBox(_ id: ItemID) {
        if storagePage.duplicates != nil { storagePage.toggleMark(id) } else { tab.selection.toggleCheckBox(id) }
    }
}
