import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// PANE-040, PANE-041, PANE-053, PANE-054, MAC-G025, A11Y-G010, D-28: the Home page.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct HomeViewControllerTests {
    /// A fixture whose standard folders exist on disk too (the Quick access bookmarks resolve).
    private func makeFixture(settings: [String: SettingValue] = [:]) async throws -> BrowserFixture {
        try await BrowserFixture.make(settings: settings) { _, root in
            for folder in ["Desktop", "Documents", "Downloads", "Pictures", "Music", "Movies", "Documents/Projects"] {
                try? FileManager.default.createDirectory(atPath: root + "/Users/alex/" + folder, withIntermediateDirectories: true)
            }
        }
    }

    /// A file that exists on disk and in the fake file system.
    @discardableResult
    private func file(_ fixture: BrowserFixture, _ relativePath: String, modified: Date = Date()) -> URL {
        let path = fixture.home + "/" + relativePath
        FileManager.default.createFile(atPath: path, contents: Data("x".utf8))
        fixture.fileSystem.addFile(path, modified: modified)
        return URL(filePath: path)
    }

    private func openHome(_ fixture: BrowserFixture) async throws -> HomeViewController {
        try await fixture.open(location: .home, size: NSSize(width: 900, height: 700))
        try await eventuallyOnMain("Home renders its sections") { (fixture.homePage?.sections.count ?? 0) >= 2 }
        await fixture.settle()
        return try #require(fixture.homePage)
    }

    /// Lets the Home model recompute after a store change (its debounce runs on the fake clock).
    private func refresh(_ fixture: BrowserFixture, until condition: @escaping @MainActor () -> Bool) async throws {
        try await eventuallyOnMain("Home refreshes") {
            fixture.fakes.scheduler.advance(by: 0.2)
            return condition()
        }
        await fixture.settle()
    }

    private func section(_ home: HomeViewController, _ id: AppSettings.HomeSectionID) -> HomePageSection? {
        home.sections.first { $0.id == id }
    }

    // MARK: Layout (PANE-040)

    @Test func theDefaultSectionsAreQuickAccessFavoritesAndRecent() async throws {
        let fixture = try await makeFixture()
        let home = try await openHome(fixture)
        #expect(fixture.controller?.layoutFamily == .home)
        #expect(home.sections.map(\.id) == [.quickAccess, .favorites, .recent])
        #expect(home.sectionViews.count == 3)
        #expect(LocalizationOverride.$language.withValue("en") { HomeModel.title(of: .recent) } == "Recent")
        // Home draws its own hints: the content state stays on the items.
        #expect(fixture.controller?.contentState.showsItems == true)
    }

    /// PANE-139: a folder picture stored through the view settings store (as Properties ▸
    /// Customize ▸ OK writes it) shows on the folder's Quick access tile at once; other tiles keep
    /// the plain folder, and Restore Default takes it away again.
    @Test func aFolderPictureShowsOnItsQuickAccessTile() async throws {
        // Without folder content previews only folders with a picture are composed.
        let fixture = try await makeFixture(settings: [AppSettings.Keys.viewIconsFolderContentPreviews.name: .bool(false)])
        let previews = FakeFolderPreviews()
        fixture.environment.imageProvider = SolidImageProvider()
        fixture.environment.folderPreviews = previews
        let documents = URL(filePath: fixture.home + "/Documents", directoryHint: .isDirectory)
        let picture = URL(filePath: fixture.home + "/Pictures/beach.jpg")
        let home = try await openHome(fixture)
        let quick = try #require(section(home, .quickAccess))
        let entry = try #require(quick.entries.first { $0.role == .pinned && $0.item.name == "Documents" })
        let tile = try #require(home.accessibilityElement(for: entry.id) as? HomeTileView)
        // 1 pixel: the plain folder icon of the base provider; 7 pixels: a composed folder.
        try await eventuallyOnMain("the plain folder icon is shown") { tile.itemView.iconView.displayedImage?.width == 1 }
        #expect(previews.requests == 0)

        // OK in Properties stores the picture: the tile shows it without reopening Home.
        await GridContentsTests.storeFolderPicture(picture, of: documents, app: fixture.app)
        #expect(await BrowserContext.folderPicture(of: documents, app: fixture.app)?.path(percentEncoded: false) == picture.path(percentEncoded: false))
        try await eventuallyOnMain("the Documents tile is composed with its picture") {
            previews.pictures["Documents"] == .some(picture.path(percentEncoded: false)) && tile.itemView.iconView.displayedImage?.width == 7
        }
        #expect(previews.pictures["Downloads"] == nil, "tiles without a picture stay plain")

        // Restore Default: the tile shows the plain folder again.
        await GridContentsTests.storeFolderPicture(nil, of: documents, app: fixture.app)
        #expect(await BrowserContext.folderPicture(of: documents, app: fixture.app) == nil)
        try await eventuallyOnMain("the picture is removed from the tile") { tile.itemView.iconView.displayedImage?.width == 1 }
    }

    /// PANE-139: a picture set with the view settings store's own entry point (as Properties ▸
    /// Customize ▸ OK does) reaches the Quick access tile's image request
    /// (`BrowserContext.folderPictureLookup` through the tile image provider), and Restore Default
    /// takes it out of the next request.
    @Test func aPictureSetInTheStoreReachesTheQuickAccessTilesImageRequest() async throws {
        let fixture = try await makeFixture(settings: [AppSettings.Keys.viewIconsFolderContentPreviews.name: .bool(false),
                                                       AppSettings.Keys.viewRememberFolderViews.name: .bool(false)])
        let previews = FakeFolderPreviews()
        fixture.environment.imageProvider = SolidImageProvider()
        fixture.environment.folderPreviews = previews
        let documents = URL(filePath: fixture.home + "/Documents", directoryHint: .isDirectory)
        let picture = URL(filePath: fixture.home + "/Pictures/beach.jpg")
        let home = try await openHome(fixture)
        let quick = try #require(section(home, .quickAccess))
        let entry = try #require(quick.entries.first { $0.role == .pinned && $0.item.name == "Documents" })
        let tile = try #require(home.accessibilityElement(for: entry.id) as? HomeTileView)
        try await eventuallyOnMain("the plain folder icon is shown") { tile.itemView.iconView.displayedImage?.width == 1 }

        await GridContentsTests.setFolderPictureInTheStore(picture, of: documents, app: fixture.app)
        try await eventuallyOnMain("the tile's image request carries the picture") {
            previews.pictures["Documents"] == .some(picture.path(percentEncoded: false)) && tile.itemView.iconView.displayedImage?.width == 7
        }
        #expect(previews.pictures["Downloads"] == nil, "the other tiles are not composed")

        await GridContentsTests.setFolderPictureInTheStore(nil, of: documents, app: fixture.app)
        try await eventuallyOnMain("Restore Default shows the plain folder again") { tile.itemView.iconView.displayedImage?.width == 1 }
        #expect(await BrowserContext.folderPicture(of: documents, app: fixture.app) == nil)
    }

    @Test func quickAccessListsThePinsInOrderWithThePinGlyph() async throws {
        let fixture = try await makeFixture()
        let projects = URL(filePath: fixture.home + "/Documents/Projects", directoryHint: .isDirectory)
        fixture.fileSystem.addFolder(projects.path(percentEncoded: false))
        _ = await fixture.app.stores.recentItems.recordFolderVisit(projects, origin: .user)
        let home = try await openHome(fixture)
        let quick = try #require(section(home, .quickAccess))
        let pinned = quick.entries.filter { $0.role == .pinned }
        #expect(pinned.dropFirst().map(\.item.name) == ["Desktop", "Downloads", "Documents", "Pictures", "Music", "Movies"])
        #expect(quick.entries.first { $0.role == .frequent }?.item.name == "Projects")
        let desktop = try #require(pinned.first)
        #expect(home.accessibilityElement(for: desktop.id) is HomeTileView)
        #expect((home.accessibilityElement(for: desktop.id) as? HomeTileView)?.glyphSymbol == SymbolCatalog.Glyph.pin.name)
        let frequent = try #require(quick.entries.first { $0.role == .frequent })
        #expect((home.accessibilityElement(for: frequent.id) as? HomeTileView)?.glyphSymbol == "clock")
        // The subtitle is the `~`-abbreviated parent folder.
        #expect(frequent.subtitle == "~/Documents")
    }

    @Test func anEmptyFavoritesSectionShowsItsHint() async throws {
        let fixture = try await makeFixture()
        let home = try await openHome(fixture)
        let favorites = try #require(section(home, .favorites))
        #expect(favorites.entries.isEmpty)
        // The page renders on observation turns: in the process language.
        let hint = LocalizationOverride.$language.withValue(nil) { HomeModel.favoritesEmptyHint }
        #expect(favorites.hint == hint)
        let view = try #require(home.sectionViews["favorites"])
        #expect(!view.hintLabel.isHidden)
        #expect(view.hintLabel.stringValue == hint)
        #expect(view.accessibilityChildren()?.contains { ($0 as? NSTextField) === view.hintLabel } == true)
        #expect(LocalizationOverride.$language.withValue("de") { HomeModel.favoritesEmptyHint }
            == "Nachdem du Dateien zu den Favoriten hinzugefügt hast, werden sie hier angezeigt.")
    }

    @Test func favoritesAndRecentAreListsWithNameDateAccessedAndLocation() async throws {
        let fixture = try await makeFixture()
        let report = file(fixture, "Documents/report.pdf")
        fixture.fakes.recentFiles.set([.init(url: report, lastUsed: fixture.fakes.scheduler.date)])
        _ = await fixture.app.stores.favorites.add(report)
        let home = try await openHome(fixture)
        try await refresh(fixture) { (self.section(home, .recent)?.entries.count ?? 0) == 1 && (self.section(home, .favorites)?.entries.count ?? 0) == 1 }
        let recent = try #require(section(home, .recent))
        #expect(recent.columns == [.name, .dateAccessed, .location])
        #expect(recent.style == .list)
        let header = try #require(home.sectionViews["recent"]?.listHeader)
        #expect(header.columns.map(\.key) == [.name, .dateAccessed, .location])
        let entry = try #require(recent.entries.first)
        let row = try #require(home.accessibilityElement(for: entry.id) as? HomeListRowView)
        #expect(row.accessibilityRole() == .row)
        #expect(row.valueCells.count == 2)
        #expect(home.value(of: .location, for: entry, alignment: .left).text == "~/Documents")
        #expect(home.value(of: .location, for: entry, alignment: .left).toolTip?.hasSuffix("/Users/alex/Documents") == true)
        let items = try #require(home.sectionViews["recent"]?.itemsView)
        #expect(items.accessibilityRole() == .table)
        #expect(items.accessibilityRowCount() == 1)
        #expect(items.accessibilityColumnCount() == 3)
    }

    @Test func theDateAccessedColumnIsWideEnoughForItsDates() async throws {
        let fixture = try await makeFixture()
        let home = try await openHome(fixture)
        let recent = try #require(section(home, .recent))
        let columns = home.listColumns(for: recent, width: 860)
        let date = try #require(columns.first { $0.key == .dateAccessed })
        let needed = ColumnWidths.readableDateWidth(formatter: fixture.context.valueFormatter, context: fixture.context.valueContext, key: .dateAccessed,
                                                    fontSize: home.listFontSize)
        #expect(date.width >= needed)
        #expect(columns.reduce(0) { $0 + $1.width } <= 860 + 0.5)
    }

    // MARK: Collapsing (PANE-040, A11Y-G010)

    @Test func collapsingASectionIsRememberedGlobally() async throws {
        let fixture = try await makeFixture()
        let home = try await openHome(fixture)
        home.setCollapsed(true, section: "recent")
        try await eventuallyOnMain { fixture.app.settings[AppSettings.Keys.uiHomeExpandedSections]["recent"] == false }
        await fixture.settle()
        #expect(section(home, .recent)?.isCollapsed == true)
        let header = try #require(home.sectionViews["recent"]?.header)
        #expect(!header.isAccessibilityExpanded())
        #expect(header.accessibilityRole() == GroupHeaderView.headingRole)
        #expect(header.accessibilityHeadingLevel == 1)
        #expect(header.accessibilityLabel() == section(home, .recent)?.title)
        home.activate("recent")
        try await eventuallyOnMain { fixture.app.settings[AppSettings.Keys.uiHomeExpandedSections]["recent"] == true }
    }

    @Test func arrowsOnAFocusedHeaderCollapseAndExpand() async throws {
        let fixture = try await makeFixture()
        let home = try await openHome(fixture)
        fixture.hostWindow?.makeFirstResponder(home.documentView)
        home.focusedGroupID = "quickAccess"
        fixture.press(GridKey.left, in: home.documentView)
        try await eventuallyOnMain { home.isCollapsed("quickAccess") }
        fixture.press(GridKey.right, in: home.documentView)
        try await eventuallyOnMain { !home.isCollapsed("quickAccess") }
        // ↩ toggles.
        home.documentView.keyDown(with: fixture.key(0x24, "\r"))
        try await eventuallyOnMain { home.isCollapsed("quickAccess") }
    }

    @Test func aFocusedHeaderGetsTheContrastOutlineWithIncreaseContrast() async throws {
        let fixture = try await makeFixture()
        let home = try await openHome(fixture)
        fixture.hostWindow?.makeFirstResponder(home.documentView)
        home.focusedGroupID = "quickAccess"
        fixture.press(GridKey.down, in: home.documentView)
        fixture.press(GridKey.up, in: home.documentView)
        home.focusedGroupID = "quickAccess"
        home.view.layoutSubtreeIfNeeded()
        let header = try #require(home.sectionViews["quickAccess"]?.header)
        #expect(header.drawsFocusRing)
        #expect(!header.increasesContrast)
        fixture.accessibilitySource.change { $0.increaseContrast = true }
        await fixture.settle()
        home.view.needsLayout = true
        home.view.layoutSubtreeIfNeeded()
        home.layoutPage()
        #expect(header.increasesContrast)
    }

    @Test func collapseAllCollapsesEverySection() async throws {
        let fixture = try await makeFixture()
        let home = try await openHome(fixture)
        fixture.controller?.setAllGroupsCollapsed(true)
        try await eventuallyOnMain { home.sections.allSatisfy { $0.isCollapsed } }
        fixture.controller?.setAllGroupsCollapsed(false)
        try await eventuallyOnMain { home.sections.allSatisfy { !$0.isCollapsed } }
    }

    // MARK: Keyboard and selection

    @Test func tabMovesBetweenSectionsAndArrowsInsideThem() async throws {
        let fixture = try await makeFixture()
        let home = try await openHome(fixture)
        fixture.hostWindow?.makeFirstResponder(home.documentView)
        #expect(home.moveToSection(forward: true))
        let quick = try #require(section(home, .quickAccess))
        #expect(fixture.tab.selection.focusedID == quick.entries.first?.id)
        fixture.press(GridKey.right, in: home.documentView)
        #expect(fixture.tab.selection.focusedID == quick.entries[1].id)
        #expect(home.moveToSection(forward: true))
        // Favorites is empty: its header takes the focus.
        #expect(home.focusedGroupID == "favorites")
    }

    @Test func shiftRangesFollowThePage() async throws {
        let fixture = try await makeFixture()
        let home = try await openHome(fixture)
        let quick = try #require(section(home, .quickAccess))
        let first = try #require(home.frame(of: .item(quick.entries[0].id)))
        let third = try #require(home.frame(of: .item(quick.entries[2].id)))
        fixture.click(at: NSPoint(x: first.midX, y: first.midY), in: home.documentView)
        fixture.click(at: NSPoint(x: third.midX, y: third.midY), in: home.documentView, modifiers: .shift)
        #expect(Set(fixture.tab.selection.selectedIDs) == Set(quick.entries.prefix(3).map(\.id)))
    }

    @Test func doubleClickingATileOpensIt() async throws {
        let fixture = try await makeFixture()
        let home = try await openHome(fixture)
        let quick = try #require(section(home, .quickAccess))
        let frame = try #require(home.frame(of: .item(quick.entries[0].id)))
        let opened = fixture.context.selection.openCount
        fixture.click(at: NSPoint(x: frame.midX, y: frame.midY), in: home.documentView, clickCount: 2)
        #expect(fixture.context.selection.openCount == opened + 1)
    }

    @Test func goRecentsFocusesTheRecentSection() async throws {
        let fixture = try await makeFixture()
        let report = file(fixture, "Documents/report.pdf")
        fixture.fakes.recentFiles.set([.init(url: report, lastUsed: fixture.fakes.scheduler.date)])
        let home = try await openHome(fixture)
        try await refresh(fixture) { (self.section(home, .recent)?.entries.count ?? 0) == 1 }
        home.setCollapsed(true, section: "recent")
        #expect(await fixture.app.home.focusRecent(in: fixture.tab))
        try await eventuallyOnMain("the recent row is selected") {
            home.render()
            return fixture.tab.selection.focusedID == self.section(home, .recent)?.entries.first?.id
        }
        #expect(fixture.tab.requestedHomeSection == nil)
        #expect(section(home, .recent)?.isCollapsed == false)
    }

    // MARK: Sorting and filtering (PANE-054)

    @Test func aHeaderClickSortsAListUntilTheDefaultOrderReturns() async throws {
        let fixture = try await makeFixture()
        let now = fixture.fakes.scheduler.date
        let b = file(fixture, "Documents/b.txt"), a = file(fixture, "Documents/a.txt")
        fixture.fakes.recentFiles.set([.init(url: b, lastUsed: now), .init(url: a, lastUsed: now.addingTimeInterval(-60))])
        let home = try await openHome(fixture)
        try await refresh(fixture) { (self.section(home, .recent)?.entries.count ?? 0) == 2 }
        #expect(section(home, .recent)?.entries.map(\.item.name) == ["b.txt", "a.txt"])
        home.headerClicked(.name, section: .recent)
        #expect(section(home, .recent)?.entries.map(\.item.name) == ["a.txt", "b.txt"])
        #expect(section(home, .recent)?.sort?.key == .name)
        home.headerClicked(.name, section: .recent)
        #expect(section(home, .recent)?.entries.map(\.item.name) == ["b.txt", "a.txt"])
        home.presentColumnMenu(for: fixture.mouse(.rightMouseDown, at: .zero, in: home.documentView), in: home.documentView)
        let menu = try #require(home.lastColumnMenu)
        let reset = try #require(menu.items.last)
        #expect(reset.isEnabled)
        _ = reset.target?.perform(reset.action, with: reset)
        #expect(section(home, .recent)?.sort == nil)
        // The header menu adds the optional columns.
        home.toggleExtraColumn(.size)
        #expect(section(home, .recent)?.columns == [.name, .dateAccessed, .location, .size])
    }

    @Test func theKindFilterAppliesToEveryList() async throws {
        let fixture = try await makeFixture()
        let now = fixture.fakes.scheduler.date
        let text = file(fixture, "Documents/notes.txt")
        fixture.fakes.recentFiles.set([.init(url: text, lastUsed: now)])
        let home = try await openHome(fixture)
        try await refresh(fixture) { (self.section(home, .recent)?.entries.count ?? 0) == 1 }
        fixture.tab.contents.settings.kindFilter = [.picture]
        try await eventuallyOnMain {
            home.render()
            return self.section(home, .recent)?.entries.isEmpty == true
        }
        let hint = LocalizationOverride.$language.withValue(nil) { loc("home.section.noMatches") }
        #expect(section(home, .recent)?.hint == hint)
    }

    // MARK: Drops (PANE-041)

    @Test func droppingAFolderOnQuickAccessPinsIt() async throws {
        let fixture = try await makeFixture()
        let projects = URL(filePath: fixture.home + "/Documents/Projects", directoryHint: .isDirectory)
        fixture.fileSystem.addFolder(projects.path(percentEncoded: false))
        let home = try await openHome(fixture)
        let quickIndex = try #require(home.sections.firstIndex { $0.id == .quickAccess })
        let content = home.pageLayout.sections[quickIndex].contentFrame
        let point = NSPoint(x: content.maxX - 4, y: content.maxY - 2)
        let info = FakeDraggingInfo(urls: [projects], location: home.documentView.convert(point, to: nil))
        defer { info.release() }
        let operation = home.dragUpdated(info)
        #expect(operation == .link)
        #expect(home.pinInsertion != nil)
        #expect(home.performDrop(info))
        try await refresh(fixture) { self.section(home, .quickAccess)?.entries.contains { $0.role == .pinned && $0.item.name == "Projects" } == true }
        #expect(fixture.app.stores.quickAccess.isPinned(projects))
    }

    @Test func draggingAPinnedTileReordersThePins() async throws {
        let fixture = try await makeFixture()
        let home = try await openHome(fixture)
        let quick = try #require(section(home, .quickAccess))
        let desktop = quick.entries[1]
        let target = try #require(home.frame(of: .item(quick.entries[4].id)))
        let info = FakeDraggingInfo(urls: [desktop.item.url], location: home.documentView.convert(NSPoint(x: target.midX + 4, y: target.midY), to: nil))
        defer { info.release() }
        OwnDragRegistry.register(OwnDrag(items: [desktop.item], isSecondaryButton: false, sourceTabID: fixture.tab.id), sequenceNumber: info.sequence)
        defer { OwnDragRegistry.remove(sequenceNumber: info.sequence) }
        #expect(home.dragUpdated(info) == .move)
        #expect(home.documentView.insertionMarkFrame != nil)
        #expect(home.performDrop(info))
        try await refresh(fixture) { self.section(home, .quickAccess)?.entries.firstIndex { $0.item.name == "Desktop" } == 4 }
        #expect(home.documentView.insertionMarkFrame == nil)
    }

    // MARK: Tags (MAC-G025)

    @Test func tagChipsAppearBetweenQuickAccessAndFavorites() async throws {
        let fixture = try await makeFixture()
        _ = fixture.app.stores.tags.add("Red", color: .red)
        _ = fixture.app.stores.tags.addToFavorites("Red")
        let red = try #require(fixture.app.stores.tags.favorites.first)
        fixture.fakes.tagUsage.set([.init(name: red.name, itemCount: 3)])
        let home = try await openHome(fixture)
        try await eventuallyOnMain { home.sections.map(\.id) == [.quickAccess, .tags, .favorites, .recent] }
        let chips = try #require(section(home, .tags))
        #expect(chips.style == .chips)
        let chip = try #require(chips.entries.first { $0.item.displayName == red.name })
        #expect(chip.itemCount == 3)
        let view = try #require(home.accessibilityElement(for: chip.id) as? HomeChipView)
        #expect(view.accessibilityRole() == .button)
        #expect(view.accessibilityLabel()?.contains(red.name) == true)
        // A chip opens the tag's view.
        #expect(view.accessibilityPerformPress())
        try await eventuallyOnMain {
            if case .tag(let tag) = fixture.tab.location { return tag.name == red.name }
            return false
        }
    }

    // MARK: Accessibility (A11Y-G010)

    @Test func sectionsAreGroupsWithHeadingsAndTheRotorListsThem() async throws {
        let fixture = try await makeFixture()
        let home = try await openHome(fixture)
        let children = try #require(home.documentView.accessibilityChildren() as? [HomeSectionView])
        #expect(children.map(\.sectionID) == ["quickAccess", "favorites", "recent"])
        #expect(children[0].accessibilityRole() == .group)
        #expect(children[0].accessibilityChildren()?.first is HomeSectionHeaderView)
        let tiles = children[0].itemsView
        #expect(tiles.accessibilityRole() == .list)
        #expect(tiles.accessibilitySubrole() == GridAccessibilityNames.collectionList)
        let headings = home.accessibilityHeadings
        #expect(headings.map(\.id) == ["home.quickAccess", "home.favorites", "home.recent"])
        #expect(headings.first?.resolve() is HomeSectionHeaderView)
        let header = children[0].header
        let count = section(home, .quickAccess)?.entries.count ?? 0
        let expected = LocalizationOverride.$language.withValue(nil) { loc("home.section.accessibility.expanded \(count)") }
        #expect(header.accessibilityValue() as? String == expected)
        #expect(LocalizationOverride.$language.withValue("de") { loc("home.section.accessibility.expanded \(20)") } == "20 Objekte, erweitert")
    }

    @Test func tilesOfferTheirHoverActionsAsCustomActions() async throws {
        let fixture = try await makeFixture()
        let projects = URL(filePath: fixture.home + "/Documents/Projects", directoryHint: .isDirectory)
        fixture.fileSystem.addFolder(projects.path(percentEncoded: false))
        _ = await fixture.app.stores.recentItems.recordFolderVisit(projects, origin: .user)
        fixture.app.commands.register(BlockCommandHandler([.filePinToQuickAccess, .fileRemoveFromQuickAccess, .fileOpenFileLocation]) { _, _ in .performed })
        let home = try await openHome(fixture)
        let frequent = try #require(section(home, .quickAccess)?.entries.first { $0.role == .frequent })
        let names = home.customActions(for: frequent).map(\.name)
        let showMenu = LocalizationOverride.$language.withValue(nil) { loc("home.accessibility.showMenu") }
        #expect(names.last == showMenu)
        #expect(names.count >= 2)
    }
}
