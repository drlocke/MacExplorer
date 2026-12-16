import ExplorerCore
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerCommands

/// A browser view that records the column commands of the `BrowserViewControlling` contract.
final class ColumnRecordingBrowserView: BrowserViewControlling {
    private(set) var calls: [String] = []
    var visibleItemIDs: [ItemID] = []
    var scrollAnchor: NavigationHistory.ScrollAnchor?

    func beginRename(of item: ItemID) { calls.append("beginRename") }
    func endRename() { calls.append("endRename") }
    func reveal(_ items: [ItemID], selects: Bool, position: ScrollPosition) { calls.append("reveal") }
    func focusItemList() { calls.append("focusItemList") }
    func sizeColumnsToFit() { calls.append("sizeColumnsToFit") }
    func restore(_ state: NavigationHistory.ViewState) { calls.append("restore") }
    func zoom(_ direction: ZoomDirection) { calls.append("zoom") }
    func showContextMenuForFocusedItem() { calls.append("showContextMenu") }
    func invalidateAppearance(of items: Set<ItemID>) { calls.append("invalidateAppearance") }
    func sizeColumnToFit(_ key: PropertyKey?) { calls.append("sizeColumnToFit:\(key?.rawValue ?? "focused")") }
    func showFilter(for key: PropertyKey) { calls.append("showFilter:\(key.rawValue)") }
}

/// The view commands beyond round 1 (VIEWS-G231, VIEWS-G232, VIEW-025, VIEW-060, PANE-040,
/// PANE-058, PANE-059, CMD-001).
@MainActor
@Suite(.timeLimit(.minutes(10)), .limitedConcurrency) struct ViewExtrasCommandsTests {
    private func setup() async throws -> (CommandFixture, WindowModel, TabModel) {
        let fixture = try await CommandFixture.make()
        fixture.files(["a.txt", "b.txt", "report.pdf"], in: "Documents")
        fixture.folder("Documents/Projects")
        fixture.folder("Documents/Projects/2025")
        fixture.folder("Documents/Projects/2025/Q1")
        fixture.files(["plan.txt"], in: "Documents/Projects/2025/Q1")
        fixture.folder("Documents/Empty")
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        // The folder's view is resolved asynchronously; a layout chosen before would be replaced.
        try await eventuallyOnMain("the view resolves") { tab.resolvedView.resolution != nil }
        await fixture.perform(.viewLayoutDetails)
        try await eventuallyOnMain("the Details layout applies") { tab.viewSettings.layout == .details }
        return (fixture, window, tab)
    }

    // MARK: VIEWS-G231, VIEWS-G232

    @Test func expandAllSubfoldersExpandsTheSelectedFoldersRecursively() async throws {
        let (fixture, _, tab) = try await setup()
        #expect(!fixture.state(.viewExpandAllSubfolders).isEnabled, "no folder selected")
        try await fixture.select(["Documents/a.txt"], in: tab)
        #expect(!fixture.state(.viewExpandAllSubfolders).isEnabled, "files do not expand")
        try await fixture.select(["Documents/Projects", "Documents/a.txt"], in: tab)
        #expect(fixture.state(.viewExpandAllSubfolders).isEnabled)
        #expect(await fixture.perform(.viewExpandAllSubfolders) == .performed)
        let expanded = Set(tab.expandedFolders)
        #expect(expanded.isSuperset(of: [fixture.id("Documents/Projects"), fixture.id("Documents/Projects/2025"), fixture.id("Documents/Projects/2025/Q1")]))
        #expect(!expanded.contains(fixture.id("Documents/a.txt")))
    }

    @Test func expandAllSubfoldersNeedsTheDetailsTriangles() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/Projects"], in: tab)
        try await fixture.set(false, for: AppSettings.Keys.viewDetailsDisclosureTriangles)
        #expect(!fixture.state(.viewExpandAllSubfolders).isEnabled)
        try await fixture.set(true, for: AppSettings.Keys.viewDetailsDisclosureTriangles)
        await fixture.perform(.viewLayoutList)
        try await eventuallyOnMain("the List layout applies") { tab.viewSettings.layout == .list }
        #expect(!fixture.state(.viewExpandAllSubfolders).isEnabled, "only the Details layout has rows to expand")
    }

    // MARK: VIEW-025

    @Test func sizeColumnToFitForwardsTheColumnToTheView() async throws {
        let (fixture, _, tab) = try await setup()
        tab.browserView = nil
        #expect(!fixture.state(.columnSizeToFit).isEnabled, "a released tab has no view to size")
        let view = ColumnRecordingBrowserView()
        tab.browserView = view
        #expect(fixture.state(.columnSizeToFit).isEnabled)
        await fixture.perform(.columnSizeToFit, payload: .property(.dateModified))
        await fixture.perform(.columnSizeToFit)
        #expect(view.calls == ["sizeColumnToFit:\(PropertyKey.dateModified.rawValue)", "sizeColumnToFit:focused"])
        await fixture.perform(.viewLayoutLargeIcons)
        try await eventuallyOnMain("the icons layout applies") { tab.viewSettings.layout == .largeIcons }
        #expect(!fixture.state(.columnSizeToFit).isEnabled, "icons have no columns")
    }

    // MARK: VIEW-060

    @Test func filterBucketsListTheValuesWithCountsAndToggle() async throws {
        let (fixture, _, tab) = try await setup()
        let column = CommandPayload.property(.type)
        #expect(fixture.state(.columnFilter).isEnabled == false, "no column")
        #expect(fixture.state(.columnFilter, payload: column).title == .selection(.name(PropertyCatalog.descriptor(for: .type)?.title ?? "")))
        let entries = await fixture.handlers.menus.entries(for: .columnFilterBuckets, parent: .columnFilter, in: fixture.context(payload: column))
        #expect(!entries.isEmpty)
        #expect(entries.allSatisfy { $0.command == .columnFilter && $0.check == .off })
        let first = try #require(entries.first)
        let payload = try #require(first.payload)
        await fixture.perform(.columnFilter, payload: payload)
        let filter = try #require(tab.columnFilters.first { $0.key == .type })
        #expect(filter.selectedBuckets.count == 1)
        #expect(fixture.state(.columnFilter, payload: payload).isChecked)
        let refreshed = await fixture.handlers.menus.entries(for: .columnFilterBuckets, parent: .columnFilter, in: fixture.context(payload: column))
        #expect(refreshed.first?.check == .on)
        await fixture.perform(.columnFilter, payload: payload)
        #expect(tab.columnFilters.first { $0.key == .type }?.selectedBuckets.isEmpty ?? true, "a second choice removes the bucket")
    }

    @Test func filterBucketTitlesCarryTheCount() {
        LocalizationOverride.withLanguage("en") { #expect(CommandTexts.filterBucket("Text Document", count: 12) == "Text Document (12)") }
        LocalizationOverride.withLanguage("de") { #expect(CommandTexts.filterBucket("Textdokument", count: 12) == "Textdokument (12)") }
    }

    @Test func filterWithoutABucketOpensTheHeaderDropDown() async throws {
        let (fixture, _, tab) = try await setup()
        let view = ColumnRecordingBrowserView()
        tab.browserView = view
        await fixture.perform(.columnFilter, payload: .property(.size))
        #expect(view.calls == ["showFilter:\(PropertyKey.size.rawValue)"])
        #expect(tab.columnFilters.allSatisfy { !$0.isActive })
    }

    // MARK: PANE-040

    @Test func customizeHomeIsOfferedOnHome() async throws {
        let (fixture, _, _) = try await setup()
        #expect(!fixture.state(.viewCustomizeHome).isEnabled)
        try await fixture.openWindow(at: .home)
        #expect(fixture.state(.viewCustomizeHome).isEnabled)
        await fixture.perform(.viewCustomizeHome)
        #expect(fixture.panels.calls == ["customizeHome"])
    }

    // MARK: PANE-058, PANE-059

    @Test func galleryCollectionFiltersTheTabAndManageOpensTheSheet() async throws {
        let fixture = try await CommandFixture.make()
        let window = await fixture.app.openWindow(at: .gallery)
        fixture.attach(window)
        fixture.app.keyWindowID = window.id
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain("the collection loads") { !fixture.app.gallery.collection.isEmpty }
        let entries = await fixture.handlers.menus.entries(for: .galleryCollections, parent: .viewGalleryCollection, in: fixture.context())
        LocalizationOverride.withLanguage("de") { #expect(GalleryModel.allCollectionsTitle == "Alle Sammlungen") }
        #expect(entries.first?.payload == .string(ViewExtrasCommands.allCollectionsPayload))
        #expect(entries.first?.check == .on, "All Collections is the default")
        #expect(entries.count == fixture.app.gallery.collection.count + 1)
        let folder = try #require(fixture.app.gallery.collection.first)
        await fixture.perform(.viewGalleryCollection, payload: .string(folder.id))
        #expect(tab.galleryCollectionFilter == folder.id)
        #expect(fixture.state(.viewGalleryCollection, payload: .string(folder.id)).isChecked)
        #expect(!fixture.state(.viewGalleryCollection, payload: .string(ViewExtrasCommands.allCollectionsPayload)).isChecked)
        await fixture.perform(.viewGalleryCollection, payload: .string(ViewExtrasCommands.allCollectionsPayload))
        #expect(tab.galleryCollectionFilter == nil)
        #expect(fixture.state(.viewManageCollection).isEnabled)
        await fixture.perform(.viewManageCollection)
        #expect(fixture.panels.calls == ["manageCollection"])
    }

    @Test func collectionCommandsAreDisabledOutsideTheGallery() async throws {
        let (fixture, _, _) = try await setup()
        #expect(!fixture.state(.viewGalleryCollection).isEnabled)
        #expect(!fixture.state(.viewManageCollection).isEnabled)
    }

    // MARK: CMD-001

    @Test func commandBarLabelsAreRadioItemsThatPersist() async throws {
        let (fixture, _, _) = try await setup()
        #expect(ExplorerCommandHandlers.commandBarLabelMode(in: fixture.app) == .automatic)
        let entries = await fixture.handlers.menus.entries(for: .commandBarLabelModes, parent: .viewCommandBarLabels, in: fixture.context())
        #expect(entries.map(\.payload) == CommandBarLayout.LabelMode.allCases.map { .string($0.rawValue) })
        #expect(entries.map(\.check) == CommandBarLayout.LabelMode.allCases.map { $0 == .automatic ? .on : .off })
        let iconsOnly = try #require(CommandBarLayout.LabelMode.allCases.first { $0 != .automatic })
        await fixture.perform(.viewCommandBarLabels, payload: .string(iconsOnly.rawValue))
        try await eventuallyOnMain("the mode persists") { ExplorerCommandHandlers.commandBarLabelMode(in: fixture.app) == iconsOnly }
        #expect(fixture.state(.viewCommandBarLabels, payload: .string(iconsOnly.rawValue)).isChecked)
        #expect(!fixture.state(.viewCommandBarLabels, payload: .string("unknown")).isEnabled)
        await fixture.perform(.viewCommandBarLabels, payload: .string(CommandBarLayout.LabelMode.automatic.rawValue))
        try await eventuallyOnMain("back to Automatic") { fixture.app.settings[AppSettings.Keys.viewCommandBarLabels] == .automatic }
        #expect(ExplorerCommandHandlers.commandBarLabelMode(in: fixture.app) == .automatic)
    }
}
