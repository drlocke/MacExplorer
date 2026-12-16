import ExplorerCore
import ExplorerSearch
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct TabTitleProviderTests {
    @Test func foldersVirtualLocationsAndSearchesHaveTheirTitles() async throws {
        let fixture = try await ModelFixture.make()
        let titles = fixture.app.titles
        #expect(titles.info(for: fixture.location("Documents"), cachedTitle: nil).baseTitle == "Documents")
        LocalizationOverride.withLanguage("de") {
            #expect(titles.info(for: .trash, cachedTitle: nil).baseTitle == "Papierkorb")
            #expect(titles.info(for: .thisMac, cachedTitle: nil).baseTitle == "Dieser Mac")
            #expect(titles.info(for: .home, cachedTitle: nil).baseTitle == "Start")
        }
        LocalizationOverride.withLanguage("en") {
            #expect(titles.info(for: .gallery, cachedTitle: nil).baseTitle == "Gallery")
            let search = SearchScope(location: fixture.location("Documents"), includesSubfolders: true).request(query: "report", options: SearchOptions())
            #expect(titles.info(for: .search(search), cachedTitle: nil).baseTitle == "report – Search Results in Documents")
        }
        #expect(titles.info(for: .home, cachedTitle: nil).representedURL == nil)
        #expect(titles.info(for: fixture.location("Documents"), cachedTitle: nil).representedURL?.lastPathComponent == "Documents")
    }

    @Test func fullPathModeShowsThePathAndTruncatesAtTheHead() async throws {
        let fixture = try await ModelFixture.make()
        try await fixture.set(true, for: AppSettings.Keys.viewFullPathInTitle)
        let info = fixture.app.titles.info(for: fixture.location("Documents"), cachedTitle: nil)
        #expect(info.baseTitle.hasSuffix("/Users/alex/Documents"))
        #expect(info.truncatesHead)
        #expect(fixture.app.titles.info(for: .home, cachedTitle: nil).truncatesHead == false)
    }

    @Test func sameNamedFoldersGetSuffixes() async throws {
        let fixture = try await ModelFixture.make()
        fixture.fileSystem.addFolder(fixture.home + "/A/src")
        fixture.fileSystem.addFolder(fixture.home + "/B/src")
        let window = try await fixture.openWindow(at: "A/src")
        let second = window.openTab(at: fixture.location("B/src"))
        try await fixture.waitUntilLoaded(second)
        let first = window.tabs[0]
        #expect(window.displayedTitle(of: first).suffix == "A")
        #expect(window.displayedTitle(of: second).suffix == "B")
        try await fixture.set(false, for: AppSettings.Keys.generalTabsShowParentFolderForSameNames)
        #expect(window.displayedTitle(of: first).suffix == nil)
    }
}

@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct WindowTitleProviderTests {
    @Test func windowTitleIsTheActiveTabsTitleWithoutAppName() async throws {
        let fixture = try await ModelFixture.make()
        let window = try await fixture.openWindow(at: "Downloads")
        #expect(window.title == "Downloads")
        #expect(window.representedURL?.lastPathComponent == "Downloads")
        let home = window.openTab(at: .home)
        #expect(window.activeTab === home)
        LocalizationOverride.withLanguage("en") { fixture.app.windowTitles.update() }
        #expect(window.representedURL == nil)
    }

    @Test func collidingWindowTitlesAreDisambiguated() async throws {
        let fixture = try await ModelFixture.make()
        fixture.fileSystem.addFolder(fixture.home + "/A/src")
        fixture.fileSystem.addFolder(fixture.home + "/B/src")
        let first = try await fixture.openWindow(at: "A/src")
        let second = try await fixture.openWindow(at: "B/src")
        #expect(first.title == TabTitleDisambiguator.title("src", suffix: "A"))
        #expect(second.title == TabTitleDisambiguator.title("src", suffix: "B"))
        let other = second.openTab(at: fixture.location("Documents"))
        #expect(second.activeTab === other)
        #expect(first.title == "src")
        #expect(second.title == "Documents")
    }
}

@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct StartLocationResolverTests {
    @Test func everyChoiceResolves() async throws {
        let fixture = try await ModelFixture.make()
        let resolver = fixture.app.startLocations
        #expect(await resolver.resolve() == .init(location: .home, didFallBack: false))
        let cases: [(AppSettings.StartLocation, Location)] = [
            (.thisMac, .thisMac), (.homeFolder, fixture.location("")), (.desktop, fixture.location("Desktop")),
            (.documents, fixture.location("Documents")), (.downloads, fixture.location("Downloads")),
        ]
        for (choice, expected) in cases {
            try await fixture.set(choice, for: AppSettings.Keys.generalStartLocation)
            let resolution = await resolver.resolve()
            #expect(resolution.location.isSameLocation(as: expected), "\(choice)")
            #expect(!resolution.didFallBack)
        }
    }

    @Test func missingFoldersFallBackToHome() async throws {
        let fixture = try await ModelFixture.make()
        try await fixture.set(.iCloudDrive, for: AppSettings.Keys.generalStartLocation)
        #expect(await fixture.app.startLocations.resolve() == .init(location: .home, didFallBack: true))
        fixture.fileSystem.remove(fixture.home + "/Downloads")
        try await fixture.set(.downloads, for: AppSettings.Keys.generalStartLocation)
        #expect(await fixture.app.startLocations.resolve().didFallBack)
        try await fixture.set(.custom, for: AppSettings.Keys.generalStartLocation)
        #expect(await fixture.app.startLocations.resolve() == .init(location: .home, didFallBack: true))
    }

    @Test func iCloudDriveResolvesWhenSetUp() async throws {
        let fixture = try await ModelFixture.make()
        let drive = fixture.home + "/Library/Mobile Documents/com~apple~CloudDocs"
        fixture.fileSystem.addFolder(drive)
        fixture.fakes.cloudRoots.set(roots: [], iCloudDrive: URL(filePath: drive, directoryHint: .isDirectory))
        try await fixture.set(.iCloudDrive, for: AppSettings.Keys.generalStartLocation)
        let resolution = await fixture.app.startLocations.resolve()
        #expect(!resolution.didFallBack)
        #expect(resolution.location.folderURL?.lastPathComponent == "com~apple~CloudDocs")
    }
}

@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct ClosedItemStackTests {
    @Test func stackIsLIFOAndTitlesFollowTheNewestEntry() async throws {
        let fixture = try await ModelFixture.make()
        let stack = fixture.app.closedItems
        #expect(stack.isEmpty)
        let window = try await fixture.openWindow(at: "Documents")
        window.openTab(at: fixture.location("Downloads"))
        window.closeTab(window.tabs[1])
        LocalizationOverride.withLanguage("en") {
            #expect(stack.menuTitle == "Reopen Closed Tab")
        }
        fixture.app.closeWindow(window)
        #expect(stack.nextIsWindow)
        LocalizationOverride.withLanguage("en") {
            #expect(stack.menuTitle == "Reopen Closed Window")
        }
        #expect(fixture.app.reopenClosedItem())
        #expect(!stack.nextIsWindow)
        #expect(fixture.app.reopenClosedItem())
        #expect(stack.isEmpty)
        #expect(!fixture.app.reopenClosedItem())
    }

    @Test func atMostTwentyFiveEntriesAndClearHistoryEmptiesIt() async throws {
        let fixture = try await ModelFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        for _ in 0..<30 {
            let tab = window.openTab(at: fixture.location("Downloads"))
            window.closeTab(tab)
        }
        var count = 0
        while fixture.app.closedItems.pop() != nil { count += 1 }
        #expect(count == 25)
        window.closeTab(window.openTab(at: fixture.location("Downloads")))
        fixture.app.clearHistory()
        #expect(fixture.app.closedItems.isEmpty)
    }
}
