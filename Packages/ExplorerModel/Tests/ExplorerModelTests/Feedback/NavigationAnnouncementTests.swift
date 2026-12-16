import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// The texts of A11Y-G028 and A11Y-G022 in both languages.
@Suite struct NavigationAnnouncementTextTests {
    typealias Texts = NavigationAnnouncements

    @Test func navigationTexts() {
        LocalizationOverride.withLanguage("en") {
            #expect(Texts.navigationText(name: "Downloads", total: 42, shown: 42, isFiltered: false) == "Downloads, 42 items")
            #expect(Texts.navigationText(name: "Downloads", total: 1, shown: 1, isFiltered: false) == "Downloads, 1 item")
            #expect(Texts.navigationText(name: "Downloads", total: 0, shown: 0, isFiltered: false) == "Downloads, empty folder")
            #expect(Texts.navigationText(name: "Downloads", total: 42, shown: 5, isFiltered: true) == "Downloads, 42 items, 5 shown")
            #expect(Texts.navigationText(name: "Downloads", total: 42, shown: 42, isFiltered: true) == "Downloads, 42 items")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(Texts.navigationText(name: "Downloads", total: 42, shown: 42, isFiltered: false) == "Downloads, 42 Objekte")
            #expect(Texts.navigationText(name: "Dokumente", total: 0, shown: 0, isFiltered: false) == "Dokumente, leerer Ordner")
            #expect(Texts.navigationText(name: "Downloads", total: 42, shown: 5, isFiltered: true) == "Downloads, 42 Objekte, 5 angezeigt")
        }
    }

    @Test func tabTexts() {
        LocalizationOverride.withLanguage("en") {
            #expect(Texts.newTabText(name: "Home") == "New tab, Home")
            #expect(Texts.tabSelectedText(name: "Documents") == "Documents tab selected")
            #expect(Texts.tabClosedText(selectedName: "Documents") == "Tab closed. Documents tab selected")
            #expect(Texts.tabMovedText(position: 2, count: 5) == "Tab moved to position 2 of 5")
            #expect(Texts.tabMovedToNewWindowText == "Tab moved to new window")
            #expect(Texts.reopenedText(name: "Downloads") == "Reopened Downloads")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(Texts.newTabText(name: "Benutzerordner") == "Neuer Tab, Benutzerordner")
            #expect(Texts.tabSelectedText(name: "Dokumente") == "Tab „Dokumente“ ausgewählt")
            #expect(Texts.tabClosedText(selectedName: "Dokumente") == "Tab geschlossen. Tab „Dokumente“ ausgewählt")
            #expect(Texts.tabMovedText(position: 2, count: 5) == "Tab an Position 2 von 5 bewegt")
            #expect(Texts.reopenedText(name: "Downloads") == "„Downloads“ wieder geöffnet")
        }
    }

    @Test func viewAndPaneTexts() {
        LocalizationOverride.withLanguage("en") {
            #expect(Texts.layoutText(.largeIcons) == "Large Icons view")
            #expect(Texts.sortText(SortDescriptor(key: .size, ascending: false)) == "Sorted by Size, descending")
            #expect(Texts.sortText(SortDescriptor(key: .size)) == "Sorted by Size, ascending")
            #expect(Texts.groupText(.kind) == "Grouped by Kind")
            #expect(Texts.groupText(nil) == "Not grouped")
            #expect(Texts.allGroupsText(collapsed: true) == "All groups collapsed")
            #expect(Texts.hiddenItemsText(shown: true) == "Hidden items shown")
            #expect(Texts.paneText(.preview, shown: true) == "Preview pane shown")
            #expect(Texts.paneText(.navigation, shown: false) == "Navigation pane hidden")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(Texts.layoutText(.largeIcons) == "Darstellung: Große Symbole")
            #expect(Texts.sortText(SortDescriptor(key: .size, ascending: false)) == "Nach Größe sortiert, absteigend")
            #expect(Texts.paneText(.details, shown: true) == "Detailbereich eingeblendet")
            #expect(Texts.paneText(.preview, shown: false) == "Vorschaubereich ausgeblendet")
        }
    }

    @Test func everyLayoutHasItsCommand() {
        #expect(Texts.layoutCommand(.extraLargeIcons) == .viewLayoutExtraLargeIcons)
        #expect(Texts.layoutCommand(.details) == .viewLayoutDetails)
        #expect(Texts.layoutCommand(.content) == .viewLayoutContent)
    }

    @Test func folderChangeTexts() {
        let report = FileItem.file("/d/report.pdf")
        let other = FileItem.file("/d/notes.txt")
        let third = FileItem.file("/d/c.txt")
        let download = FileItem.file("/d/movie.mov")
        let partial = FileItem.file("/d/movie.mov.download")
        LocalizationOverride.withLanguage("en") {
            #expect(FolderChangeAnnouncer.text(added: [report], removed: [], focusMovedTo: nil) == "report.pdf added")
            #expect(FolderChangeAnnouncer.text(added: [], removed: [report], focusMovedTo: nil) == "report.pdf removed")
            #expect(FolderChangeAnnouncer.text(added: [report, other, third], removed: [], focusMovedTo: nil) == "3 items added")
            #expect(FolderChangeAnnouncer.text(added: [], removed: [report, other], focusMovedTo: nil) == "2 items removed")
            #expect(FolderChangeAnnouncer.text(added: [report, other, third], removed: [download], focusMovedTo: nil) == "3 items added, 1 removed")
            #expect(FolderChangeAnnouncer.text(added: [download], removed: [partial], focusMovedTo: nil) == "movie.mov finished downloading")
            #expect(FolderChangeAnnouncer.text(added: [], removed: [report], focusMovedTo: other) == "report.pdf removed. Focus moved to notes.txt")
            #expect(FolderChangeAnnouncer.text(added: [], removed: [], focusMovedTo: nil) == nil)
            #expect(FolderChangeAnnouncer.pausedText == "Folder is changing frequently. Announcements paused.")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(FolderChangeAnnouncer.text(added: [report], removed: [], focusMovedTo: nil) == "„report.pdf“ hinzugefügt")
            #expect(FolderChangeAnnouncer.text(added: [report, other, third], removed: [download], focusMovedTo: nil) == "3 Objekte hinzugefügt, 1 entfernt")
            #expect(FolderChangeAnnouncer.text(added: [download], removed: [partial], focusMovedTo: nil) == "„movie.mov“ wurde vollständig geladen")
        }
    }
}

/// The events of A11Y-G028 and A11Y-G022 through the app model.
@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct NavigationAnnouncementEventTests {
    private func texts(_ fixture: ModelFixture) -> [String] { fixture.fakes.announcements.texts }

    /// Advances past the throttle so the next post goes out at once.
    private func pass(_ fixture: ModelFixture) {
        fixture.scheduler.advance(by: AnnouncementCenter.minimumInterval + 0.01)
    }

    /// Waits for a post, advancing the throttle's clock while earlier posts drain.
    private func waitForPost(_ fixture: ModelFixture, _ text: String) async throws {
        try await eventuallyOnMain("announces \(text)") {
            fixture.scheduler.advance(by: 0.1)
            return fixture.fakes.announcements.texts.contains(text)
        }
    }

    /// Opens a key window at a folder and waits until its announcements and the folder watch
    /// settled (changes sent before the watch exists are not seen, as with FSEvents).
    private func openKeyWindow(_ fixture: ModelFixture, at folder: String) async throws -> WindowModel {
        let window = try await fixture.openWindow(at: folder)
        fixture.app.keyWindowID = window.id
        let path = fixture.home + "/" + folder
        try await eventuallyOnMain("watch of \(folder)") { fixture.fakes.watcher.contentSubscriptionCount(for: path) == 1 }
        await fixture.settle()
        fixture.scheduler.advance(by: 1)
        return window
    }

    @Test func navigationAnnouncesTheFolderAndItsCount() async throws {
        try await LocalizationOverride.$language.withValue("en") {
            let fixture = try await ModelFixture.make()
            fixture.files(["a.txt", "b.txt"], in: "Documents")
            let window = try await openKeyWindow(fixture, at: "Downloads")
            let tab = try #require(window.activeTab)
            _ = await tab.navigate(to: fixture.location("Documents"))
            try await waitForPost(fixture, "Documents, 2 items")
            pass(fixture)
            _ = await tab.navigate(to: fixture.location("Music"))
            try await waitForPost(fixture, "Music, empty folder")
        }
    }

    @Test func backgroundWindowsStaySilent() async throws {
        try await LocalizationOverride.$language.withValue("en") {
            let fixture = try await ModelFixture.make()
            let window = try await fixture.openWindow(at: "Downloads")
            fixture.app.keyWindowID = nil
            let tab = try #require(window.activeTab)
            pass(fixture)
            _ = await tab.navigate(to: fixture.location("Documents"))
            try await fixture.waitUntilLoaded(tab)
            await fixture.settle()
            #expect(!texts(fixture).contains { $0.hasPrefix("Documents") })
        }
    }

    @Test func tabEventsAreAnnounced() async throws {
        try await LocalizationOverride.$language.withValue("en") {
            let fixture = try await ModelFixture.make()
            let window = try await openKeyWindow(fixture, at: "Downloads")
            let first = try #require(window.activeTab)
            let second = window.openTab(at: fixture.location("Documents"))
            try await fixture.waitUntilLoaded(second)
            try await waitForPost(fixture, "New tab, Documents")
            // The new tab's navigation follows the tab announcement.
            try await waitForPost(fixture, "Documents, empty folder")
            pass(fixture)
            window.selectAndAnnounce(first)
            #expect(texts(fixture).last == "Downloads tab selected")
            pass(fixture)
            window.closeTab(first)
            #expect(texts(fixture).last == "Tab closed. Documents tab selected")
        }
    }

    @Test func viewChangesAreAnnounced() async throws {
        try await LocalizationOverride.$language.withValue("en") {
            let fixture = try await ModelFixture.make()
            let window = try await openKeyWindow(fixture, at: "Downloads")
            let tab = try #require(window.activeTab)
            tab.updateView { $0.setLayout(.largeIcons) }
            #expect(texts(fixture).last == "Large Icons view")
            pass(fixture)
            tab.updateView { $0.sort = [SortDescriptor(key: .size, ascending: false)] }
            #expect(texts(fixture).last == "Sorted by Size, descending")
            pass(fixture)
            tab.updateView { $0.groupBy = .kind }
            #expect(texts(fixture).last == "Grouped by Kind")
        }
    }

    // MARK: A11Y-G022

    @Test func externalChangesInTheActiveTabAreCoalesced() async throws {
        try await LocalizationOverride.$language.withValue("en") {
            let fixture = try await ModelFixture.make()
            let window = try await openKeyWindow(fixture, at: "Downloads")
            let folder = fixture.home + "/Downloads"
            let report = fixture.fileSystem.addFile(folder + "/report.pdf")
            fixture.fakes.watcher.sendChanges(DirectoryChangeSet(added: [report.url]), in: folder)
            try await eventuallyOnMain { window.activeTab?.contents.snapshot.contains(report.id) == true }
            #expect(!texts(fixture).contains("report.pdf added"), "the 2 s window is still open")
            fixture.scheduler.advance(by: FolderChangeAnnouncer.window + 0.2)
            #expect(texts(fixture).last == "report.pdf added")
        }
    }

    @Test func busyFoldersPauseTheAnnouncements() async throws {
        try await LocalizationOverride.$language.withValue("en") {
            let fixture = try await ModelFixture.make()
            let window = try await openKeyWindow(fixture, at: "Downloads")
            let folder = fixture.home + "/Downloads"
            for index in 0..<FolderChangeAnnouncer.busyWindowLimit {
                let item = fixture.fileSystem.addFile(folder + "/file\(index).txt")
                fixture.fakes.watcher.sendChanges(DirectoryChangeSet(added: [item.url]), in: folder)
                try await eventuallyOnMain { window.activeTab?.contents.snapshot.contains(item.id) == true }
                fixture.scheduler.advance(by: FolderChangeAnnouncer.window + 0.1)
            }
            #expect(texts(fixture).last == FolderChangeAnnouncer.pausedText)
            let quiet = fixture.fileSystem.addFile(folder + "/quiet.txt")
            fixture.fakes.watcher.sendChanges(DirectoryChangeSet(added: [quiet.url]), in: folder)
            try await eventuallyOnMain { window.activeTab?.contents.snapshot.contains(quiet.id) == true }
            fixture.scheduler.advance(by: FolderChangeAnnouncer.window + 0.1)
            #expect(!texts(fixture).contains("quiet.txt added"))
        }
    }
}
