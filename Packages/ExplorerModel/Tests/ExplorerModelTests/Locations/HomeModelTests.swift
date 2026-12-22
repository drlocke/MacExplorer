import ExplorerCore
import ExplorerFileSystem
import ExplorerModelTestSupport
import ExplorerSearch
import ExplorerStores
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// PANE-040 … PANE-050, MAC-G025, D-28, D-33: the Home page model.
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency)
@MainActor
struct HomeModelTests {
    static let standardFolders = ["Desktop", "Documents", "Downloads", "Pictures", "Music", "Movies"]

    private func makeFixture(settings: [String: SettingValue] = [:]) async throws -> ModelFixture {
        try await ModelFixture.make(settings: settings) { _, root in
            for name in Self.standardFolders {
                try? FileManager.default.createDirectory(atPath: root + "/Users/alex/" + name, withIntermediateDirectories: true)
            }
        }
    }

    private func loaded(_ fixture: ModelFixture) async -> HomeModel {
        let home = fixture.app.home
        home.activate()
        await home.waitUntilLoaded()
        return home
    }

    private func reload(_ home: HomeModel) async {
        home.refresh()
        await home.waitUntilLoaded()
    }

    @Test func quickAccessListsThePinsThenFrequentFolders() async throws {
        let fixture = try await makeFixture()
        let projects = try fixture.realFolder("Projects")
        for _ in 0..<3 { _ = await fixture.app.stores.recentItems.recordFolderVisit(projects, origin: .user) }
        let home = await loaded(fixture)
        #expect(home.quickAccess.dropFirst().map(\.item.displayName) == ["Desktop", "Downloads", "Documents", "Pictures", "Music", "Movies", "Projects"])
        #expect(home.quickAccess.prefix(7).allSatisfy { $0.role == .pinned && $0.pinID != nil && $0.isAvailable })
        #expect(home.quickAccess.last?.role == .frequent)
        #expect(home.quickAccess.last?.subtitle == "~")
        #expect(Set(home.quickAccess.map(\.id)).count == 8, "every tile has its own identity")
    }

    /// PANE-165: on a German Mac the Quick access tiles (and This Mac's Folders) show the
    /// localized names of the standard folders, like the navigation pane and the breadcrumb.
    @Test func quickAccessTilesShowTheLocalizedNamesOfStandardFolders() async throws {
        let fixture = try await makeFixture()
        let german = ["Desktop": "Schreibtisch", "Documents": "Dokumente", "Pictures": "Bilder", "Music": "Musik", "Movies": "Filme"]
        for (name, localized) in german {
            var details = ItemDetails()
            details.localizedDisplayName = localized
            fixture.fileSystem.setDetails(details, for: fixture.home + "/" + name)
        }
        let home = await loaded(fixture)
        #expect(home.quickAccess.dropFirst().map(\.item.displayName) == ["Schreibtisch", "Downloads", "Dokumente", "Bilder", "Musik", "Filme"])
        #expect(home.quickAccess.dropFirst().map(\.item.name) == ["Desktop", "Downloads", "Documents", "Pictures", "Music", "Movies"], "the on-disk names stay")
        let folders = await ThisMacContents.folderItems(app: fixture.app)
        #expect(Set(folders.map(\.displayName)) == ["Schreibtisch", "Dokumente", "Downloads", "Bilder", "Musik", "Filme"])
    }

    /// The tile of a pinned folder shows the name Finder (and the navigation pane) shows for it,
    /// here a folder whose extension is hidden.
    @Test func pinnedFolderTilesShowFindersNameOfTheFolder() async throws {
        let fixture = try await makeFixture()
        var folder = try fixture.realFolder("Reports.backup")
        var values = URLResourceValues()
        values.hasHiddenExtension = true
        try folder.setResourceValues(values)
        let finderName = FileManager.default.displayName(atPath: folder.path)
        #expect(finderName == "Reports", "Finder hides the extension")
        #expect(await fixture.app.stores.quickAccess.pin(folder).pin != nil)
        let home = await loaded(fixture)
        let tile = try #require(home.quickAccess.first { $0.item.name == "Reports.backup" })
        #expect(tile.item.displayName == finderName)
        #expect(tile.role == .pinned && tile.isAvailable)
        #expect(home.quickAccess.first { $0.item.name == "Documents" }?.item.displayName == FileManager.default.displayName(atPath: fixture.home + "/Documents"))
    }

    @Test func frequentFoldersFollowTheirPrivacySwitch() async throws {
        let fixture = try await makeFixture(settings: [AppSettings.Keys.privacyShowFrequentFolders.name: .bool(false)])
        let projects = try fixture.realFolder("Projects")
        for _ in 0..<3 { _ = await fixture.app.stores.recentItems.recordFolderVisit(projects, origin: .user) }
        let home = await loaded(fixture)
        #expect(home.quickAccess.allSatisfy { $0.role == .pinned })
    }

    @Test func favoritesAndRecentUseTheD28Columns() async throws {
        let fixture = try await makeFixture()
        let budget = try fixture.realFile("Documents/Budget.xlsx")
        let notes = try fixture.realFile("Desktop/notes.md")
        _ = await fixture.app.stores.favorites.add(budget)
        _ = await fixture.app.stores.recentItems.recordFileOpened(notes)
        let home = await loaded(fixture)
        #expect(home.favorites.map(\.item.name) == ["Budget.xlsx"])
        #expect(home.favorites.first?.item.extra[.location] == .string(fixture.home + "/Documents"))
        #expect(home.favorites.first?.subtitle == "~/Documents")
        #expect(home.recent.map(\.item.name) == ["notes.md"])
        guard case .date? = home.recent.first?.item.extra[.dateAccessed] else {
            Issue.record("Date accessed is the recent-use date")
            return
        }
        let sections = Dictionary(uniqueKeysWithValues: home.locationSections.map { ($0.id, $0) })
        #expect(sections["favorites"]?.columns == [.name, .dateAccessed, .location])
        #expect(sections["recent"]?.columns == [.name, .dateAccessed, .location])
        #expect(sections["recent"]?.presentation == .list)
        #expect(sections["quickAccess"]?.presentation == .tiles)
        #expect(home.recent.first?.id != home.favorites.first?.id)
    }

    @Test func recentsOfOtherAppsAreMergedWhileAllowed() async throws {
        let fixture = try await makeFixture()
        let letter = try fixture.realFile("Documents/Letter.pages")
        fixture.fakes.recentFiles.set([RecentItemsStore.ExternalRecent(url: letter, lastUsed: fixture.scheduler.date.addingTimeInterval(-3_600))])
        let home = await loaded(fixture)
        #expect(home.recent.map(\.item.name) == ["Letter.pages"])
        try await fixture.set(false, for: AppSettings.Keys.privacyIncludeOtherAppsRecents)
        await reload(home)
        #expect(home.recent.isEmpty)
    }

    @Test func privacySwitchesHideTheRecentSection() async throws {
        let fixture = try await makeFixture()
        let notes = try fixture.realFile("Desktop/notes.md")
        _ = await fixture.app.stores.recentItems.recordFileOpened(notes)
        let home = await loaded(fixture)
        #expect(home.visibleSections.contains(.recent) && home.isRecentAvailable)
        try await fixture.set(false, for: AppSettings.Keys.privacyShowRecentFiles)
        await reload(home)
        #expect(!home.visibleSections.contains(.recent))
        #expect(!home.isRecentAvailable)
        #expect(home.recent.isEmpty)
    }

    @Test func sectionsFollowTheCustomizedOrder() async throws {
        let fixture = try await makeFixture()
        let order = [AppSettings.HomeSection(id: .favorites), AppSettings.HomeSection(id: .quickAccess, visible: false),
                     AppSettings.HomeSection(id: .recent), AppSettings.HomeSection(id: .tags), AppSettings.HomeSection(id: .recommended),
                     AppSettings.HomeSection(id: .shared)]
        try await fixture.set(order, for: AppSettings.Keys.navigationHomeSections)
        let home = await loaded(fixture)
        #expect(home.visibleSections == [.favorites, .recent], "hidden, empty Tags, off Recommended and empty Shared sections are left out")
        #expect(home.locationSections.map(\.id) == ["favorites", "recent"])
    }

    @Test func emptyFavoritesKeepTheirSectionAndHint() async throws {
        let fixture = try await makeFixture()
        let home = await loaded(fixture)
        #expect(home.favorites.isEmpty && home.visibleSections.contains(.favorites))
        #expect(LocalizationOverride.withLanguage("en") { HomeModel.favoritesEmptyHint } == "After you’ve favorited some files, we’ll show them here.")
        #expect(LocalizationOverride.withLanguage("de") { HomeModel.favoritesEmptyHint }
            == "Nachdem du Dateien zu den Favoriten hinzugefügt hast, werden sie hier angezeigt.")
    }

    @Test func theTagsSectionShowsFavoriteTagsWhenTaggedItemsExist() async throws {
        let fixture = try await makeFixture()
        _ = fixture.app.stores.tags.add("Rot", color: .red)
        _ = fixture.app.stores.tags.addToFavorites("Rot")
        let home = await loaded(fixture)
        #expect(home.tags.isEmpty && !home.visibleSections.contains(.tags))
        fixture.fakes.tagUsage.set([TagRegistryStore.TagUsage(name: "rot", itemCount: 3)])
        await reload(home)
        let chip = try #require(home.tags.first)
        #expect(chip.item.displayName == "Rot" && chip.itemCount == 3)
        #expect(VirtualItems.navigationLocation(of: chip.item) == .tag(TagRef(name: "Rot")))
        #expect(home.visibleSections == [.quickAccess, .tags, .favorites, .recent])
    }

    @Test func recommendedCardsExplainWhyTheyAreShown() async throws {
        let fixture = try await makeFixture(settings: [AppSettings.Keys.privacyShowRecommended.name: .bool(true)])
        let often = try fixture.realFile("Documents/Often.docx")
        for _ in 0..<3 { _ = await fixture.app.stores.recentItems.recordFileOpened(often) }
        let downloaded = URL(filePath: fixture.home + "/Downloads/Setup.dmg")
        fixture.fileSystem.add(FileItem(url: downloaded, kind: .file, dateAdded: fixture.scheduler.date.addingTimeInterval(-2 * 86_400)))
        fixture.fileSystem.add(FileItem(url: URL(filePath: fixture.home + "/Downloads/Old.zip"), kind: .file,
                                        dateAdded: fixture.scheduler.date.addingTimeInterval(-30 * 86_400)))
        let home = await loaded(fixture)
        #expect(home.recommended.map(\.item.name) == ["Often.docx", "Setup.dmg"])
        #expect(home.recommended.map(\.reason) == [.openedOften, .recentlyDownloaded])
        #expect(home.visibleSections.first == .recommended, "Recommended sits above Quick access")
        #expect(LocalizationOverride.withLanguage("en") { HomeRecommendationReason.openedOften.text } == "You opened this often")
        #expect(LocalizationOverride.withLanguage("de") { HomeRecommendationReason.openedOften.text } == "Du hast diese Datei oft geöffnet")
        #expect(LocalizationOverride.withLanguage("de") { HomeRecommendationReason.recentlyDownloaded.text } == "Kürzlich geladen")
        for index in 0..<10 {
            fixture.fileSystem.add(FileItem(url: URL(filePath: fixture.home + "/Downloads/New\(index).pdf"), kind: .file,
                                            dateAdded: fixture.scheduler.date.addingTimeInterval(-Double(index) * 60)))
        }
        await reload(home)
        #expect(home.recommended.count == HomeModel.recommendationLimit)
    }

    @Test func recommendedUsesSpotlightsUseCountsDownloadsAndSharedItems() async throws {
        // PANE-048: Spotlight's use counts, download dates and "Shared with You".
        let fixture = try await makeFixture(settings: [AppSettings.Keys.privacyShowRecommended.name: .bool(true)])
        let now = fixture.scheduler.date
        let report = try fixture.realFile("Documents/Report.key")
        let rarely = try fixture.realFile("Documents/Rarely.txt")
        let stale = try fixture.realFile("Documents/Stale.numbers")
        let invoice = try fixture.realFile("Downloads/Invoice.pdf")
        let photo = try fixture.realFile("Pictures/From Anna.heic")
        fixture.fakes.homeActivity.set(
            frequentlyOpened: [
                HomeActivityItem(url: report, date: now.addingTimeInterval(-3_600), useCount: 7),
                HomeActivityItem(url: rarely, date: now.addingTimeInterval(-3_600), useCount: 2),
                HomeActivityItem(url: stale, date: now.addingTimeInterval(-20 * 86_400), useCount: 9),
            ],
            recentDownloads: [HomeActivityItem(url: invoice, date: now.addingTimeInterval(-86_400), sources: ["https://shop.example.com"])],
            sharedWithYou: [HomeActivityItem(url: photo, date: now.addingTimeInterval(-2 * 86_400), sharedBy: "Anna")]
        )
        let home = await loaded(fixture)
        #expect(home.recommended.map(\.item.name) == ["Report.key", "Invoice.pdf", "From Anna.heic"])
        #expect(home.recommended.map(\.reason) == [.openedOften, .recentlyDownloaded, .sharedWithYou])
        #expect(Set(home.recommended.map(\.id)).count == 3)
        #expect(LocalizationOverride.withLanguage("en") { HomeRecommendationReason.sharedWithYou.text } == "Shared with you")
        #expect(LocalizationOverride.withLanguage("de") { HomeRecommendationReason.sharedWithYou.text } == "Mit dir geteilt")
        #expect(fixture.fakes.homeActivity.queries.contains("downloads:" + fixture.home + "/Downloads"))
        try await fixture.set(false, for: AppSettings.Keys.privacyIncludeICloudFiles)
        await reload(home)
        #expect(home.recommended.map(\.reason) == [.openedOften, .recentlyDownloaded], "shared items need privacy.includeICloudFiles")
    }

    @Test func theSharedSectionListsSharedICloudItems() async throws {
        // PANE-049: iCloud items shared with or by the user, with Shared by, Date modified, Location.
        let fixture = try await makeFixture()
        let cloudRoot = try fixture.realFolder("Library/Mobile Documents/com~apple~CloudDocs")
        fixture.fakes.cloudRoots.set(roots: [], iCloudDrive: cloudRoot)
        let plan = try fixture.realFile("Library/Mobile Documents/com~apple~CloudDocs/Trip/Plan.pages", modified: fixture.scheduler.date.addingTimeInterval(-600))
        let budget = try fixture.realFile("Library/Mobile Documents/com~apple~CloudDocs/Budget.numbers", modified: fixture.scheduler.date.addingTimeInterval(-60))
        let privateNotes = try fixture.realFile("Library/Mobile Documents/com~apple~CloudDocs/Notes.txt")
        fixture.fakes.homeActivity.set(cloudDocuments: [HomeActivityItem(url: budget), HomeActivityItem(url: plan), HomeActivityItem(url: privateNotes)])
        var anna = PersonNameComponents()
        anna.givenName = "Anna"
        anna.familyName = "Berg"
        let participant = CloudSharingInfo(role: .participant, permissions: .readWrite, owner: anna)
        let owner = CloudSharingInfo(role: .owner, permissions: .readWrite)
        fixture.fakes.cloud.setSharing(participant, for: plan.modelPath)
        fixture.fakes.cloud.setSharing(owner, for: budget.modelPath)
        let home = await loaded(fixture)
        #expect(home.shared.map(\.item.name) == ["Budget.numbers", "Plan.pages"], "shared items only, newest first")
        // The texts follow the process language (the model applies them outside a language scope).
        #expect(home.shared.map { $0.item.extra[.sharedBy] } == [.string(HomeModel.sharedByText(owner)), .string(HomeModel.sharedByText(participant))])
        #expect(LocalizationOverride.withLanguage("en") { HomeModel.sharedByText(participant) } == "Shared by Anna Berg")
        #expect(LocalizationOverride.withLanguage("en") { HomeModel.sharedByText(owner) } == "You")
        #expect(home.shared.allSatisfy { $0.id.rawValue.hasPrefix("home.shared:") })
        #expect(home.shared.last?.item.extra[.location] == .string(cloudRoot.modelPath + "/Trip"))
        #expect(home.visibleSections.last == .shared)
        let section = try #require(home.locationSections.first { $0.id == "shared" })
        #expect(section.columns == [.name, .sharedBy, .dateModified, .location])
        #expect(section.presentation == .list)
        #expect(LocalizationOverride.withLanguage("de") { HomeModel.sharedByText(CloudSharingInfo(role: .participant, permissions: .readOnly, owner: anna)) }
            == "Geteilt von Anna Berg")
        #expect(LocalizationOverride.withLanguage("de") { HomeModel.sharedByText(CloudSharingInfo(role: .owner, permissions: .readOnly)) } == "Du")
        try await fixture.set(false, for: AppSettings.Keys.privacyIncludeICloudFiles)
        await reload(home)
        #expect(home.shared.isEmpty && !home.visibleSections.contains(.shared))
    }

    @Test func recentShowsTheSpotlightFootnoteWhenTheHomeVolumeIsNotIndexed() async throws {
        // PANE-046: "Recent files from other apps need Spotlight indexing."
        let fixture = try await makeFixture()
        let boot = FakeVolumeEvents.volume(name: "Macintosh HD", mountPoint: "/", kind: .startup)
        fixture.fakes.volumes.send(.volumesChanged(VolumeList(volumes: [boot])))
        try await eventuallyOnMain("the volumes arrive") { !fixture.app.volumes.volumes.isEmpty }
        let home = await loaded(fixture)
        #expect(!home.isSpotlightIndexingOff && !home.showsSpotlightRecentsFootnote)
        fixture.fakes.indexState.setIndexed(false, volumeAt: "/")
        await reload(home)
        #expect(home.isSpotlightIndexingOff && home.showsSpotlightRecentsFootnote)
        try await fixture.set(false, for: AppSettings.Keys.privacyIncludeOtherAppsRecents)
        #expect(!home.showsSpotlightRecentsFootnote, "only while recents of other apps are wanted")
    }

    @Test func recommendedIsOffByDefault() async throws {
        let fixture = try await makeFixture()
        let home = await loaded(fixture)
        #expect(home.recommended.isEmpty && !home.visibleSections.contains(.recommended))
    }

    @Test func collapsedSectionsAreRememberedGlobally() async throws {
        let fixture = try await makeFixture()
        let home = await loaded(fixture)
        #expect(home.isExpanded(.recent))
        home.setExpanded(false, section: .recent)
        try await eventuallyOnMain("the setting propagates") { !fixture.app.home.isExpanded(.recent) }
        #expect(fixture.app.settings[AppSettings.Keys.uiHomeExpandedSections]["recent"] == false)
    }

    @Test func goRecentsShowsHomeWithTheRecentSectionFocused() async throws {
        let fixture = try await makeFixture()
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        let home = fixture.app.home
        home.setExpanded(false, section: .recent)
        try await eventuallyOnMain("collapsed") { !home.isExpanded(.recent) }
        #expect(await home.focusRecent(in: tab))
        #expect(tab.location == .home)
        #expect(tab.history.back.count == 1)
        try await eventuallyOnMain("expanded again") { home.isExpanded(.recent) }
        #expect(tab.consumeRequestedHomeSection() == .recent)
        #expect(tab.consumeRequestedHomeSection() == nil)
        #expect(await home.focusRecent(in: tab))
        #expect(tab.history.back.count == 1, "Home already shown: no new history entry")
        try await fixture.set(false, for: AppSettings.Keys.privacyShowRecentFiles)
        #expect(await home.focusRecent(in: tab) == false)
    }

    @Test func theHomeLocationDeliversSectionsAndItems() async throws {
        let fixture = try await makeFixture()
        let notes = try fixture.realFile("Desktop/notes.md")
        _ = await fixture.app.stores.recentItems.recordFileOpened(notes)
        let tab = try await fixture.open(.home)
        try await eventuallyOnMain("sections") { tab.directory?.sections.isEmpty == false }
        let sections = try #require(tab.directory?.sections)
        #expect(sections.map(\.id) == ["quickAccess", "favorites", "recent"])
        #expect(fixture.items(of: tab).count == sections.reduce(0) { $0 + $1.itemIDs.count })
        #expect(tab.capabilities.hasSections && !tab.capabilities.canCreateItems && !tab.capabilities.canPaste)
        #expect(tab.capabilities.supportsFilters && tab.capabilities.supportsSearch)
    }

    @Test func homeFollowsPinChangesLive() async throws {
        let fixture = try await makeFixture()
        let tab = try await fixture.open(.home)
        let projects = try fixture.realFolder("Projects")
        _ = await fixture.app.stores.quickAccess.pin(projects)
        try await fixture.advance(until: "the new pin appears") { fixture.items(of: tab).contains { $0.displayName == "Projects" } }
        #expect(fixture.app.home.quickAccess.last?.item.displayName == "Projects")
    }

    @Test func sectionTitlesAreLocalized() {
        #expect(LocalizationOverride.withLanguage("en") { HomeModel.title(of: .quickAccess) } == "Quick access")
        #expect(LocalizationOverride.withLanguage("de") { HomeModel.title(of: .quickAccess) } == "Schnellzugriff")
        #expect(LocalizationOverride.withLanguage("de") { HomeModel.title(of: .favorites) } == "Favoriten")
        #expect(LocalizationOverride.withLanguage("de") { HomeModel.title(of: .recent) } == "Zuletzt verwendet")
        #expect(LocalizationOverride.withLanguage("de") { HomeModel.title(of: .shared) } == "Geteilt")
        #expect(LocalizationOverride.withLanguage("en") { HomeModel.title(of: .recommended) } == "Recommended")
    }
}
