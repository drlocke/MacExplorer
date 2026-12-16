import ExplorerCore
import ExplorerModel
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerCommands

/// Sort By, Group By and the Details columns (VIEW-020 … VIEW-057, A11Y-G043).
@MainActor
@Suite(.timeLimit(.minutes(10)), .limitedConcurrency) struct SortGroupColumnCommandsTests {
    private func setup() async throws -> (CommandFixture, WindowModel, TabModel) {
        let fixture = try await CommandFixture.make()
        fixture.files(["a.txt", "b.txt"], in: "Documents")
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain("the view resolves") { tab.resolvedView.resolution != nil }
        return (fixture, window, tab)
    }

    // MARK: PANE-062

    /// The Gallery's Sort menu offers its four orders as radio items; the choice persists in
    /// `ui.gallery.sort`; the folder sort items do not apply there.
    @Test func theGallerySortMenuOffersItsFourOrders() async throws {
        let fixture = try await CommandFixture.make()
        let window = await fixture.app.openWindow(at: .gallery)
        fixture.attach(window)
        fixture.app.keyWindowID = window.id
        let entries = await fixture.handlers.menus.entries(for: .sortColumns, parent: .sortByColumn, in: fixture.context())
        #expect(entries.map(\.payload) == ArrangementCommands.galleryOrders.map { .string($0.rawValue) })
        #expect(entries.map(\.check) == [.on, .off, .off, .off], "Date Taken (Newest First) is the default")
        LocalizationOverride.withLanguage("en") {
            #expect(ArrangementCommands.galleryOrders.map(ArrangementCommands.title(of:))
                == ["Date Taken (Newest First)", "Date Taken (Oldest First)", "Date Modified", "Name"])
        }
        LocalizationOverride.withLanguage("de") {
            #expect(ArrangementCommands.title(of: .dateTakenOldest) == "Aufnahmedatum (älteste zuerst)")
        }
        for command in [CommandID.sortByName, .sortByDateModified, .sortAscending, .sortDescending, .sortMore] {
            #expect(fixture.state(command).isHidden, "\(command)")
        }
        let oldest = CommandPayload.string(AppSettings.GallerySort.dateTakenOldest.rawValue)
        #expect(fixture.state(.sortByColumn, payload: oldest).isEnabled)
        #expect(await fixture.perform(.sortByColumn, payload: oldest) == .performed)
        try await fixture.waitForSetting(AppSettings.Keys.uiGallerySort, .dateTakenOldest)
        #expect(fixture.state(.sortByColumn, payload: oldest).isChecked)
        #expect(!fixture.state(.sortByColumn, payload: .string(AppSettings.GallerySort.dateTakenNewest.rawValue)).isChecked)
    }

    @Test func folderSortItemsStayInFolders() async throws {
        let (fixture, _, _) = try await setup()
        let entries = await fixture.handlers.menus.entries(for: .sortColumns, parent: .sortByColumn, in: fixture.context())
        #expect(!entries.contains { if case .string? = $0.payload { true } else { false } }, "no Gallery orders in a folder")
        #expect(!fixture.state(.sortByName).isHidden)
    }

    // MARK: VIEW-041

    @Test func sortByUsesTheKeysFirstClickDirection() async throws {
        let (fixture, _, tab) = try await setup()
        #expect(fixture.state(.sortByName).isChecked)
        #expect(fixture.state(.sortAscending).isChecked)
        await fixture.perform(.sortBySize)
        #expect(tab.viewSettings.sort.first?.key == .size)
        #expect(tab.viewSettings.sort.first?.ascending == false, "after choosing Size the direction is Descending")
        #expect(fixture.state(.sortBySize).isChecked)
        #expect(!fixture.state(.sortByName).isChecked)
        #expect(fixture.state(.sortDescending).isChecked)
        await fixture.perform(.sortAscending)
        #expect(tab.viewSettings.sort.first == ExplorerCore.SortDescriptor(key: .size, ascending: true))
        await fixture.perform(.sortBySize)
        #expect(tab.viewSettings.sort.first?.ascending == true, "choosing the current key keeps the direction")
    }

    @Test func sortByColumnListsTheOtherVisibleColumns() async throws {
        let (fixture, _, tab) = try await setup()
        tab.updateView { $0.addColumn(.title, width: 120) }
        let entries = await fixture.handlers.menus.entries(for: .sortColumns, parent: .sortByColumn, in: fixture.context())
        #expect(entries.contains { $0.payload == .property(.title) }, "adding the Title column adds Title to the menu")
        #expect(!entries.contains { $0.payload == .property(.name) }, "fixed keys are not repeated")
        await fixture.perform(.sortByColumn, payload: .property(.title))
        #expect(tab.viewSettings.sort.first?.key == .title)
        #expect(fixture.state(.sortByColumn, payload: .property(.title)).isChecked)
        let checked = await fixture.handlers.menus.entries(for: .sortColumns, parent: .sortByColumn, in: fixture.context())
        #expect(checked.first { $0.payload == .property(.title) }?.check == .on)
    }

    // MARK: VIEW-050 … VIEW-052

    @Test func groupByAndItsOrderAreIndependentOfTheSort() async throws {
        let (fixture, _, tab) = try await setup()
        #expect(fixture.state(.groupNone).isChecked)
        #expect(!fixture.state(.groupAscending).isEnabled)
        await fixture.perform(.groupByDateModified)
        #expect(tab.viewSettings.groupBy == .dateModified)
        #expect(tab.viewSettings.groupAscending == false, "dates group newest first")
        #expect(fixture.state(.groupDescending).isChecked)
        await fixture.perform(.groupAscending)
        #expect(tab.viewSettings.groupAscending)
        #expect(tab.viewSettings.sort.first?.key == .name, "the item sort is unchanged")
        await fixture.perform(.groupNone)
        #expect(tab.viewSettings.groupBy == nil)
    }

    @Test func collapsingGroupsIsRecordedPerFolder() async throws {
        let (fixture, _, tab) = try await setup()
        await fixture.perform(.groupByType)
        try await eventuallyOnMain("groups appear") { !tab.contents.snapshot.groups.isEmpty }
        let group = try #require(tab.contents.snapshot.groups.first?.id)
        #expect(fixture.state(.groupCollapse, payload: .string(group)).isEnabled)
        await fixture.perform(.groupCollapse, payload: .string(group))
        #expect(tab.contents.collapsedGroups.contains(group))
        LocalizationOverride.withLanguage("en") {
            #expect(fixture.title(.groupCollapse, in: fixture.context(payload: .string(group))) == "Expand Group")
        }
        await fixture.perform(.groupExpandAll)
        #expect(tab.contents.collapsedGroups.isEmpty)
        await fixture.perform(.groupCollapseAll)
        #expect(tab.contents.collapsedGroups == Set(tab.contents.snapshot.groups.map(\.id)))
        await fixture.perform(.groupSelectAll, payload: .string(group))
        #expect(!tab.selection.isEmpty)
    }

    // MARK: VIEW-020 … VIEW-024

    @Test func columnsToggleResetAndChooseDetails() async throws {
        let (fixture, _, tab) = try await setup()
        await fixture.perform(.viewLayoutDetails)
        #expect(fixture.state(.columnMenu).isEnabled)
        #expect(!fixture.state(.columnToggle, payload: .property(.name)).isEnabled, "Name cannot be removed")
        #expect(!fixture.state(.columnToggle, payload: .property(.title)).isChecked)
        await fixture.perform(.columnToggle, payload: .property(.title))
        #expect(tab.viewSettings.columns.contains { $0.key == .title })
        #expect(fixture.state(.columnResetToDefault).isEnabled)
        await fixture.perform(.columnResetToDefault)
        #expect(!tab.viewSettings.columns.contains { $0.key == .title })
        fixture.dialogs.chooseDetailsResult = [ColumnSetting(.name, width: 300), ColumnSetting(.size, width: 90)]
        #expect(await fixture.perform(.columnChooseDetails) == .performed)
        #expect(tab.viewSettings.columns.map(\.key) == [.name, .size])
        #expect(await fixture.perform(.sortMore) == .performed, "More… opens Choose Details")
        fixture.dialogs.chooseDetailsResult = nil
        #expect(await fixture.perform(.columnChooseDetails) == .cancelled)
        let entries = await fixture.handlers.menus.entries(for: .columns, parent: .columnToggle, in: fixture.context())
        #expect(entries.first?.payload == .property(.name))
        #expect(entries.first?.isEnabled == false)
    }

    /// DEV-125: Choose Details… offers the columns of the location like the column header menu:
    /// inside a Git repository its request carries the Git context (the Git columns are
    /// offered), outside one it does not.
    @Test func chooseDetailsOffersTheGitColumnsInsideARepository() async throws {
        let fixture = try await CommandFixture.make()
        fixture.files(["a.txt"], in: "Documents/Repo")
        fixture.fakes.git.setRepository(at: fixture.home + "/Documents/Repo", entries: [GitStatusEntry(kind: .untracked, path: "a.txt")])
        let window = try await fixture.openWindow(at: "Documents/Repo")
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain("the repository is found") { tab.git.isInsideRepository }
        await fixture.perform(.viewLayoutDetails)
        fixture.dialogs.chooseDetailsResult = nil
        #expect(await fixture.perform(.columnChooseDetails) == .cancelled)
        let inside = try #require(chooseDetailsRequests(fixture).last)
        #expect(inside.locationContext == tab.propertyLocationContext)
        #expect(inside.locationContext.isInsideGitRepository)
        #expect(!inside.locationContext.isCloudFolder)
        let offered = PropertyCatalog.headerMenuColumns(for: .generalItems, currentColumns: [.name], context: inside.locationContext)
        #expect(offered.contains(.gitStatus) && offered.contains(.gitLastCommitMessage))

        await tab.navigate(to: fixture.location("Documents"))
        try await fixture.waitUntilLoaded(tab)
        try await eventuallyOnMain("the tab left the repository") { !tab.git.isInsideRepository }
        #expect(await fixture.perform(.columnChooseDetails) == .cancelled)
        let outside = try #require(chooseDetailsRequests(fixture).last)
        #expect(!outside.locationContext.isInsideGitRepository, "no Git columns outside a repository")
    }

    /// The Choose Details requests the dialog presenter received, in order.
    private func chooseDetailsRequests(_ fixture: CommandFixture) -> [ChooseDetailsRequest] {
        fixture.dialogs.calls.compactMap { call in
            if case .chooseDetails(let request) = call { return request }
            return nil
        }
    }

    @Test func sizeAllColumnsToFitAsksTheView() async throws {
        let (fixture, _, tab) = try await setup()
        await fixture.perform(.viewLayoutDetails)
        await fixture.perform(.columnSizeAllToFit)
        #expect(fixture.browser(tab)?.calls.contains("sizeColumnsToFit") == true)
    }
}

/// Move Left/Right for tabs and columns (A11Y-G043, TAB-016).
@MainActor
@Suite(.timeLimit(.minutes(10)), .limitedConcurrency) struct ReorderCommandsTests {
    @Test func columnsMoveAndAnnounceTheirPosition() async throws {
        let fixture = try await CommandFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain("the view resolves") { tab.resolvedView.resolution != nil }
        await fixture.perform(.viewLayoutDetails)
        tab.updateView { $0.columns = [ColumnSetting(.name, width: 200), ColumnSetting(.dateModified, width: 150), ColumnSetting(.size, width: 90)] }
        #expect(!fixture.state(.columnMoveLeft, payload: .property(.name)).isEnabled, "Name stays first")
        #expect(!fixture.state(.columnMoveLeft, payload: .property(.dateModified)).isEnabled)
        #expect(!fixture.state(.columnMoveRight, payload: .property(.size)).isEnabled)
        #expect(await fixture.perform(.columnMoveRight, payload: .property(.dateModified)) == .performed)
        #expect(tab.viewSettings.columns.map(\.key) == [.name, .size, .dateModified])
        let expected = CommandTexts.columnMoved(PropertyCatalog.descriptor(for: .dateModified)?.title ?? "", position: 3)
        #expect(fixture.postedAnnouncements().contains(expected))
        await fixture.perform(.columnMoveLeft, payload: .property(.dateModified))
        #expect(tab.viewSettings.columns.map(\.key) == [.name, .dateModified, .size])
    }

    @Test func tabsMoveLeftAndRightAndAreDisabledAtTheEnds() async throws {
        let fixture = try await CommandFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        window.openTab(at: fixture.location("Downloads"))
        window.openTab(at: fixture.location("Desktop"))
        let active = try #require(window.activeTab)
        #expect(!fixture.state(.tabMoveRight).isEnabled)
        #expect(fixture.state(.tabMoveLeft).isEnabled)
        await fixture.perform(.tabMoveLeft)
        #expect(window.tabs.firstIndex { $0 === active } == 1)
        await fixture.perform(.tabMoveLeft)
        #expect(window.tabs.first === active)
        #expect(!fixture.state(.tabMoveLeft).isEnabled)
        #expect(fixture.postedAnnouncements().contains(NavigationAnnouncements.tabMovedText(position: 1, count: 3)))
    }
}
