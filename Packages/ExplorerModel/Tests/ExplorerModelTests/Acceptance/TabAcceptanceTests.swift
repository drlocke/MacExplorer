import AppKit
import ExplorerCore
import ExplorerFileSystem
import ExplorerModelTestSupport
import ExplorerSearch
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// Acceptance criteria of tabs and windows (CHECK §2) that the model owns.
@MainActor
@Suite("Tab acceptance", .timeLimit(.minutes(3)), .limitedConcurrency) struct TabAcceptanceTests {
    // MARK: TAB-004

    @Test func closingATabDuringARenameCommitsTheTypedName() async throws {
        let fixture = try await ModelFixture.make()
        let file = fixture.files(["draft.txt"], in: "Documents")[0]
        let window = try await fixture.openWindow(at: "Music")
        let tab = window.openTab(at: fixture.location("Documents"))
        try await fixture.waitUntilLoaded(tab)
        let browser = RecordingBrowserViewController()
        tab.browserView = browser
        tab.selection.select(file.id)
        #expect(tab.rename.begin(item: file.id))
        browser.pendingRenameText = "final.txt"

        window.closeTab(tab)
        #expect(window.tabs.count == 1)
        try await eventuallyOnMain("the rename is submitted") {
            fixture.fakes.jobs.intents.contains { intent in
                if case .rename(let item, let newName) = intent { return item == file.url && newName == "final.txt" }
                return false
            }
        }
        #expect(!tab.rename.isEditing)
    }

    @Test func closingATabWithoutTypedTextCancelsTheRename() async throws {
        let fixture = try await ModelFixture.make()
        let file = fixture.files(["draft.txt"], in: "Documents")[0]
        let window = try await fixture.openWindow(at: "Music")
        let tab = window.openTab(at: fixture.location("Documents"))
        try await fixture.waitUntilLoaded(tab)
        tab.browserView = RecordingBrowserViewController()
        #expect(tab.rename.begin(item: file.id))
        window.closeTab(tab)
        await fixture.settle()
        #expect(!tab.rename.isEditing)
        #expect(fixture.fakes.jobs.intents.isEmpty)
    }

    // MARK: TAB-009

    @Test func aDuplicatedTabKeepsTheSelectionAndScrollPosition() async throws {
        let fixture = try await ModelFixture.make()
        let files = fixture.files(["a.txt", "b.txt", "c.txt"], in: "Documents")
        let window = try await fixture.openWindow(at: "Documents")
        let source = try #require(window.activeTab)
        let browser = RecordingBrowserViewController()
        source.browserView = browser
        let anchor = NavigationHistory.ScrollAnchor(itemID: files[2].id, offset: 40)
        browser.scrollAnchor = anchor
        source.selection.setSelection([files[1].id], focus: files[1].id)

        let copy = window.duplicateTab(source)
        #expect(copy.history.current.viewState.selection == [files[1].id])
        #expect(copy.history.current.viewState.scrollAnchor == anchor)
        try await fixture.waitUntilLoaded(copy)
        try await eventuallyOnMain { copy.selection.selectedIDs == [files[1].id] }
        #expect(copy.selection.focusedID == files[1].id)
        #expect(copy.scrollAnchor == anchor, "the copy scrolls to the source's position")
    }

    // MARK: TAB-022

    @Test func aBackgroundTabOfTheVisibleWindowFollowsAnExternalRename() async throws {
        let fixture = try await ModelFixture.make()
        fixture.fileSystem.addFolder(fixture.home + "/Old")
        let window = try await fixture.openWindow(at: "Documents")
        // A restored background tab: it has not loaded yet.
        var state = TabState(location: fixture.location("Old"))
        state.cachedTitle = "Old"
        let background = window.insert(state: state, policy: .end, activate: false)
        #expect(!background.hasStarted)
        try await eventuallyOnMain("the tab follows its folder") { fixture.fakes.watcher.identitySubscriptionCount(for: fixture.home + "/Old") == 1 }
        #expect(background.isWatchingDormantIdentity)

        fixture.fileSystem.move(fixture.home + "/Old", to: fixture.home + "/New")
        fixture.fakes.watcher.sendIdentity(.renamed(fixture.url("New")), for: fixture.home + "/Old")
        try await eventuallyOnMain { background.location.isSameLocation(as: fixture.location("New")) }
        #expect(background.titleInfo.baseTitle == "New")
        #expect(window.displayedTitle(of: background).name == "New")
        #expect(background.history.back.isEmpty, "no history entry")
        #expect(!background.hasStarted, "nothing is listed before the tab is shown")

        // Shown, it loads the new folder; the dormant watch ends.
        window.select(background)
        try await fixture.waitUntilLoaded(background)
        #expect(background.hasStarted)
        #expect(!background.isWatchingDormantIdentity)
        #expect(background.location.isSameLocation(as: fixture.location("New")))
    }

    @Test func aBackgroundTabFollowsADeletionAndStopsWatchingWhenItsWindowHides() async throws {
        let fixture = try await ModelFixture.make()
        fixture.fileSystem.addFolder(fixture.home + "/Documents/Deep/Inner")
        let window = try await fixture.openWindow(at: "Music")
        let background = window.insert(state: TabState(location: fixture.location("Documents/Deep/Inner")), policy: .end, activate: false)
        try await eventuallyOnMain { fixture.fakes.watcher.identitySubscriptionCount(for: fixture.home + "/Documents/Deep/Inner") == 1 }
        fixture.fileSystem.remove(fixture.home + "/Documents/Deep")
        fixture.fakes.watcher.sendIdentity(.deleted, for: fixture.home + "/Documents/Deep/Inner")
        try await eventuallyOnMain { background.location.isSameLocation(as: fixture.location("Documents")) }
        #expect(background.banner?.text.contains("Inner") == true)
        #expect(window.tabs.count == 2)

        // An invisible window's unloaded tabs do not watch.
        try await eventuallyOnMain { fixture.fakes.watcher.identitySubscriptionCount(for: fixture.home + "/Documents") == 1 }
        window.setVisibility(visible: false, miniaturized: true)
        fixture.scheduler.advance(by: TabActivityController.demotionDelay + 0.1)
        try await eventuallyOnMain { fixture.fakes.watcher.identitySubscriptionCount(for: fixture.home + "/Documents") == 0 }
        #expect(!background.isWatchingDormantIdentity)
    }

    // MARK: TAB-023

    @Test func scrollPositionsAndSearchQueriesStayPerTab() async throws {
        let fixture = try await ModelFixture.make()
        let first = fixture.files(["1.txt", "2.txt"], in: "A")
        let second = fixture.files(["3.txt", "4.txt"], in: "B")
        let window = try await fixture.openWindow(at: "A")
        let tabA = try #require(window.activeTab)
        let tabB = window.openTab(at: fixture.location("B"))
        try await fixture.waitUntilLoaded(tabB)
        let anchorA = NavigationHistory.ScrollAnchor(itemID: first[1].id, offset: 7)
        let anchorB = NavigationHistory.ScrollAnchor(itemID: second[1].id, offset: 21)
        tabA.scrollAnchor = anchorA
        tabB.scrollAnchor = anchorB
        await tabA.search.search("one", commit: true)
        await tabB.search.search("three", commit: true)
        for _ in 0..<10 {
            window.select(tabA)
            window.select(tabB)
        }
        #expect(tabA.search.queryText == "one")
        #expect(tabB.search.queryText == "three")
        #expect(tabA.history.back.first?.viewState.scrollAnchor == anchorA)
        #expect(tabB.history.back.first?.viewState.scrollAnchor == anchorB)
        await tabA.search.close()
        await tabB.search.close()
        #expect(tabA.scrollAnchor == anchorA)
        #expect(tabB.scrollAnchor == anchorB)
    }

    // MARK: TAB-046

    @Test func windowsAreOrderedFrontToBackAndCloseAllReopensTheFrontmostFirst() async throws {
        let fixture = try await ModelFixture.make()
        let documents = try await fixture.openWindow(at: "Documents")
        let downloads = try await fixture.openWindow(at: "Downloads")
        let desktop = try await fixture.openWindow(at: "Desktop")
        #expect(fixture.app.windows.map(\.id) == [desktop.id, downloads.id, documents.id], "new windows open in front")
        fixture.app.keyWindowID = downloads.id
        #expect(fixture.app.windows.map(\.id) == [downloads.id, desktop.id, documents.id], "the key window moves to the front")
        #expect(fixture.app.windows.map(\.zOrder) == [0, 1, 2])
        fixture.app.updateWindowOrder(frontToBack: [documents.id, downloads.id])
        #expect(fixture.app.windows.map(\.id) == [documents.id, downloads.id, desktop.id])
        #expect(fixture.app.windows.map { $0.makeState().zOrder } == [0, 1, 2], "the session stores the order")

        // window.closeAll closes back to front, so ⇧⌘T reopens the frontmost window first.
        for window in fixture.app.windows.reversed() { fixture.app.closeWindow(window) }
        #expect(fixture.app.windows.isEmpty)
        var reopened: [String] = []
        while fixture.app.reopenClosedItem() {
            reopened.append(fixture.app.windows.first?.activeTab?.location.folderURL?.lastPathComponent ?? "")
        }
        #expect(reopened == ["Documents", "Downloads", "Desktop"])
        #expect(fixture.app.windows.first?.activeTab?.location.folderURL?.lastPathComponent == "Desktop", "the last reopened is in front")
    }

    // MARK: TAB-049

    @Test func fullPathTitlesAbbreviateHomeAndEveryWindowFollowsTheSettings() async throws {
        let fixture = try await ModelFixture.make()
        let first = try await fixture.openWindow(at: "Documents")
        let second = try await fixture.openWindow(at: "Downloads")
        let tab = try #require(first.activeTab)
        #expect(tab.titleInfo.baseTitle == "Documents")
        try await fixture.set(true, for: AppSettings.Keys.viewFullPathInTitle)
        try await eventuallyOnMain("full path") { tab.titleInfo.baseTitle == fixture.home + "/Documents" }
        #expect(first.title == fixture.home + "/Documents")
        #expect(second.title == fixture.home + "/Downloads")
        try await fixture.set(true, for: AppSettings.Keys.navigationAbbreviateHome)
        try await eventuallyOnMain("abbreviated home") { tab.titleInfo.baseTitle == "~/Documents" }
        #expect(tab.titleInfo.toolTip == "~/Documents")
        #expect(first.displayedTitle(of: tab).title == "~/Documents")
        #expect(first.title == "~/Documents")
        #expect(second.title == "~/Downloads")
        let home = first.openTab(at: .home)
        #expect(!home.titleInfo.baseTitle.contains("/"), "Home keeps its name")
        try await fixture.set(false, for: AppSettings.Keys.viewFullPathInTitle)
        try await eventuallyOnMain("folder name again") { tab.titleInfo.baseTitle == "Documents" }
        #expect(second.title == "Downloads")
    }

    // MARK: TAB-082

    @Test func aDraggedTabIsNeverAFileOperationInMacExplorer() async throws {
        let fixture = try await ModelFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        let folder = fixture.url("Documents")
        fixture.testPasteboard.pasteboard.clearContents()
        fixture.testPasteboard.pasteboard.writeObjects([DragPasteboard.folderReferenceItem(for: folder, tabID: tab.id)])
        #expect(DragPasteboard.isTabDrag(fixture.fakes.pasteboard))
        #expect(fixture.fakes.pasteboard.readFileURLs().map(\.modelPath) == [folder.modelPath], "other apps get the folder")
        #expect(DragPasteboard.registeredTypes.contains(DragPasteboard.tabType))
        let drag = fixture.app.dragPasteboard
        let targets = [drag.dropTarget(forFolder: fixture.url("Music")), drag.dropTarget(for: fixture.location("Downloads")), drag.dropTarget(for: Location.trash)]
        for target in targets {
            for flags: NSEvent.ModifierFlags in [[], .option, .command, [.option, .command]] {
                let decision = drag.decision(for: fixture.fakes.pasteboard, sequenceNumber: nil, target: target, sourceMask: [.copy, .link],
                                             modifierFlags: flags)
                #expect(decision.isRefused, "\(target) \(flags)")
            }
        }
    }

    // MARK: TABS-G17

    @Test func searchTabsInSameNamedFoldersNameTheParentOfTheirScope() async throws {
        let fixture = try await ModelFixture.make()
        fixture.fileSystem.addFolder(fixture.home + "/ProjectA/src")
        fixture.fileSystem.addFolder(fixture.home + "/ProjectB/src")
        try await LocalizationOverride.$language.withValue("en") {
            let window = try await fixture.openWindow(at: "ProjectA/src")
            let first = try #require(window.activeTab)
            let second = window.openTab(at: fixture.location("ProjectB/src"))
            try await fixture.waitUntilLoaded(second)
            await first.search.search("todo", commit: true)
            await second.search.search("todo", commit: true)
            #expect(window.displayedTitle(of: first).title == "todo – Search Results in src — ProjectA")
            #expect(window.displayedTitle(of: second).title == "todo – Search Results in src — ProjectB")
            #expect(window.displayedTitle(of: first).accessibilityTitle == "todo – Search Results in src, ProjectA")
            // Closing one removes the other's suffix.
            window.closeTab(second)
            #expect(window.displayedTitle(of: first).suffix == nil)
        }
    }
}
