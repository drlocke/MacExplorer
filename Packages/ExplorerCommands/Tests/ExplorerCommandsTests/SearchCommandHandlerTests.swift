import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerSearch
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerCommands

/// The basic search commands (SRCH-002, SRCH-030, SRCH-066, SRCH-074, SRCH-079, SRCH-080,
/// SRCH-086, SRCH-109, SEARCH-G004).
@MainActor
@Suite(.timeLimit(.minutes(10)), .limitedConcurrency) struct SearchCommandHandlerTests {
    private func setup() async throws -> (CommandFixture, WindowModel, TabModel) {
        let fixture = try await CommandFixture.make()
        fixture.files(["report.pdf", "notes.txt"], in: "Documents")
        let window = try await fixture.openWindow(at: "Documents")
        return (fixture, window, try #require(window.activeTab))
    }

    private func query(of tab: TabModel) -> String? {
        if case .search(let request) = tab.location { return request.query }
        return nil
    }

    // MARK: SRCH-102

    /// "Turn On Indexing for This Volume…" is offered for a local volume whose indexing is off
    /// (by a folder on it, as the non-indexed notice passes it) and runs `mdutil -i on` through
    /// the administrator path only after the confirmation; Cancel and a dismissed
    /// authentication run nothing more.
    @Test func turnOnIndexingRunsMdutilAfterTheConfirmation() async throws {
        let (fixture, window, _) = try await setup()
        let data = FakeVolumeEvents.volume(name: "Data", mountPoint: "/Volumes/Data", uuid: "DATA")
        let indexed = FakeVolumeEvents.volume(name: "Photos", mountPoint: "/Volumes/Photos", uuid: "PHOTOS")
        let share = FakeVolumeEvents.volume(name: "Projects", mountPoint: "/Volumes/Projects", uuid: "SHARE", kind: .network, fileSystemType: "smbfs",
                                            remountURL: URL(string: "smb://nas/Projects"), volumeClass: .network)
        try await fixture.setVolumes([data, indexed, share])
        let administrator = RecordingAdministrator()
        let index = FakeIndexStatus(["/Volumes/Data": .disabled, "/Volumes/Photos": .enabled])
        fixture.environment.administrator = administrator
        fixture.environment.indexStatus = index
        let folder = URL(filePath: "/Volumes/Data/Projects", directoryHint: .isDirectory)

        let state = fixture.state(.searchChangeIndexedLocations, payload: .url(folder))
        #expect(state.isEnabled)
        LocalizationOverride.withLanguage("en") {
            #expect(fixture.title(.searchChangeIndexedLocations, in: fixture.context(payload: .url(folder))) == "Turn On Indexing for This Volume…")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(fixture.title(.searchChangeIndexedLocations, in: fixture.context(payload: .url(folder))) == "Indizierung für dieses Volume einschalten\u{00A0}…")
        }
        #expect(fixture.state(.searchChangeIndexedLocations, payload: .url(share.mountPoint)).isHidden, "not for network shares")
        _ = fixture.state(.searchChangeIndexedLocations, payload: .url(indexed.mountPoint))
        try await eventuallyOnMain("the indexed volume's state is read") {
            fixture.state(.searchChangeIndexedLocations, payload: .url(indexed.mountPoint)).isHidden
        }
        #expect(fixture.state(.searchChangeIndexedLocations).isEnabled, "without a volume it opens Settings ▸ Search")

        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "cancel") }
        #expect(await fixture.perform(.searchChangeIndexedLocations, payload: .url(folder)) == .cancelled)
        #expect(administrator.requests.isEmpty, "nothing runs before the confirmation")
        guard case .showAlert(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the confirmation")
            return
        }
        #expect(request.message == CommandTexts.turnOnIndexingQuestion("Data"))
        #expect(request.buttons.map(\.id) == ["turnOn", "cancel"])

        administrator.state.update { $0.error = ExplorerError(.cancelled) }
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "turnOn") }
        #expect(await fixture.perform(.searchChangeIndexedLocations, payload: .url(folder)) == .cancelled)
        #expect(index.state.current.invalidated.isEmpty)

        administrator.state.update { $0.error = nil }
        #expect(await fixture.perform(.searchChangeIndexedLocations, payload: .url(folder)) == .performed)
        let run = try #require(administrator.requests.last)
        #expect(run.executable.path == "/usr/bin/mdutil")
        #expect(run.arguments == ["-i", "on", "/Volumes/Data"])
        #expect(index.state.current.invalidated == ["/Volumes/Data"])
        #expect(fixture.app.feedback.message(for: window.id)?.text == CommandTexts.indexingTurnedOn("Data"))
        // Indexing is on now: the item is no longer offered.
        #expect(fixture.state(.searchChangeIndexedLocations, payload: .url(folder)).isHidden)
    }

    /// SRCH-102: a volume whose Spotlight state cannot be read is not offered; invoking the
    /// command anyway runs nothing, asks nothing and reports nothing misleading.
    @Test func turnOnIndexingRunsNothingWhenTheStateIsUnknown() async throws {
        let (fixture, window, _) = try await setup()
        let data = FakeVolumeEvents.volume(name: "Data", mountPoint: "/Volumes/Data", uuid: "DATA")
        try await fixture.setVolumes([data])
        let administrator = RecordingAdministrator()
        fixture.environment.administrator = administrator
        fixture.environment.indexStatus = FakeIndexStatus([:])
        _ = fixture.state(.searchChangeIndexedLocations, payload: .url(data.mountPoint))
        try await eventuallyOnMain("the unknown state is read") {
            fixture.state(.searchChangeIndexedLocations, payload: .url(data.mountPoint)).isHidden
        }
        #expect(await fixture.perform(.searchChangeIndexedLocations, payload: .url(data.mountPoint)) == .unavailable)
        #expect(administrator.requests.isEmpty)
        #expect(fixture.dialogs.calls.isEmpty)
        #expect(fixture.app.feedback.message(for: window.id) == nil)
    }

    // MARK: SRCH-027

    /// Runs a search in Documents and delivers `report.pdf` as its result.
    private func showResults(_ fixture: CommandFixture, in tab: TabModel) async throws {
        await tab.search.search("report", commit: true)
        try await eventuallyOnMain("the search starts") { !fixture.fakes.search.startedRequests.isEmpty }
        fixture.fakes.search.send(.added([SearchHit(item: FileItem(url: fixture.url("Documents/report.pdf"), kind: .file), sources: [.spotlight])]))
        try await eventuallyOnMain("the result appears") { tab.contents.item(withID: fixture.id("Documents/report.pdf")) != nil }
    }

    /// SRCH-027: in results the paste and new-item commands are disabled; the item commands
    /// work on selected results; F2 renames the result and Move to Trash trashes its file.
    @Test func fileOperationsOnResultsFollowTheValidationMatrix() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/notes.txt"], in: tab)
        await fixture.perform(.editCopy)
        try await showResults(fixture, in: tab)
        tab.selection.setSelection([], focus: nil)
        for command in [CommandID.editPaste, .editPasteAlias, .fileNewFolder, .fileNewTextDocument] {
            #expect(!fixture.state(command).isEnabled, "\(command) with files on the pasteboard")
        }
        #expect(!fixture.state(.fileNewMenu, surface: .commandBar).isEnabled, "the command bar's New")
        let pasteboard = fixture.testPasteboard.pasteboard
        pasteboard.clearContents()
        pasteboard.setString("text", forType: .string)
        #expect(!fixture.state(.editPasteAsNewFile).isEnabled, "Paste as New File with text on the pasteboard")
        tab.selection.setSelection([fixture.id("Documents/report.pdf")], focus: fixture.id("Documents/report.pdf"))
        for command in [CommandID.editCut, .editCopy, .fileRename, .fileMoveToTrash, .fileProperties, .fileQuickLook] {
            #expect(fixture.state(command).isEnabled, "\(command) on a selected result")
        }
        #expect(await fixture.perform(.fileRename, surface: .keyboard) == .performed)
        #expect(tab.rename.session?.itemID == fixture.id("Documents/report.pdf"), "F2 edits the result's name in place")
        tab.rename.cancel()
        #expect(await fixture.perform(.fileMoveToTrash) == .performed)
        #expect(fixture.jobs.deleteRequests.last?.items.map(\.commandPath) == [fixture.url("Documents/report.pdf").commandPath])
        #expect(fixture.jobs.deleteRequests.last?.permanently == false)
    }

    /// SRCH-027: a drop on the background of results is refused; a drop on a folder result is
    /// accepted like a drop on that folder.
    @Test func dropsOnResultsGoOnlyIntoFolderResults() async throws {
        let (fixture, _, tab) = try await setup()
        fixture.files(["incoming.txt"], in: "Downloads")
        try fixture.realFolder("Documents/Archive")
        try await showResults(fixture, in: tab)
        let pasteboard = fixture.testPasteboard.pasteboard
        pasteboard.clearContents()
        pasteboard.writeObjects([fixture.url("Downloads/incoming.txt") as NSURL])
        let drags = fixture.app.dragPasteboard
        let background = drags.dropTarget(for: tab.location)
        let refused = drags.decision(for: fixture.app.services.pasteboard, sequenceNumber: nil, target: background, sourceMask: [.copy, .move, .link],
                                     modifierFlags: [])
        #expect(refused.isRefused, "the results background takes no drop")
        let folder = drags.dropTarget(forFolder: fixture.folderURL("Documents/Archive"))
        let accepted = drags.decision(for: fixture.app.services.pasteboard, sequenceNumber: nil, target: folder, sourceMask: [.copy, .move, .link],
                                      modifierFlags: [])
        #expect(!accepted.isRefused, "a folder result takes the drop")
    }

    // MARK: SRCH-002

    @Test func findFocusesTheSearchField() async throws {
        let (fixture, window, _) = try await setup()
        #expect(await fixture.perform(.searchFind, surface: .keyboard) == .performed)
        #expect(fixture.chrome(window).calls == ["focusSearchField"])
        #expect(fixture.chrome(window).searchQueries == [nil])
    }

    // MARK: SEARCH-G004, SRCH-074

    @Test func findInCurrentFolderNamesTheFolderAndIsDisabledOnFixedScopes() async throws {
        let (fixture, _, _) = try await setup()
        let name = fixture.app.titles.info(for: fixture.location("Documents"), cachedTitle: nil).baseTitle
        LocalizationOverride.withLanguage("en") {
            #expect(fixture.title(.searchFindInCurrentFolder, in: fixture.context()) == "Find in “\(name)”")
        }
        #expect(fixture.state(.searchFindInCurrentFolder).isEnabled)
        try await fixture.openWindow(at: .thisMac)
        #expect(!fixture.state(.searchFindInCurrentFolder).isEnabled)
        try await fixture.openWindow(at: .home)
        #expect(!fixture.state(.searchFindInCurrentFolder).isEnabled)
    }

    @Test func findInThisMacRerunsATypedQueryThere() async throws {
        let (fixture, window, tab) = try await setup()
        await tab.search.search("report", commit: true)
        #expect(await fixture.perform(.searchFindInThisMac, surface: .keyboard) == .performed)
        #expect(tab.search.scope == .thisMac)
        #expect(query(of: tab) == "report")
        #expect(fixture.chrome(window).calls.last == "focusSearchField")
        await fixture.perform(.searchFindInCurrentFolder)
        #expect(tab.search.scope == SearchScope(location: fixture.location("Documents"), includesSubfolders: true))
    }

    @Test func findInThisMacWithoutAQueryPresetsTheNextSearch() async throws {
        let (fixture, window, tab) = try await setup()
        #expect(await fixture.perform(.searchFindInThisMac, surface: .keyboard) == .performed)
        #expect(tab.search.presetScope == .thisMac, "SEARCH-G004: the next search runs in This Mac")
        #expect(fixture.chrome(window).calls.last == "focusSearchField")
        await fixture.perform(.searchFindInCurrentFolder)
        #expect(tab.search.presetScope == SearchScope(location: fixture.location("Documents"), includesSubfolders: true))
    }

    @Test func searchInScopesAreRadioItemsOfTheShownSearch() async throws {
        let (fixture, _, tab) = try await setup()
        #expect(!fixture.state(.searchScopeThisMac).isEnabled, "no search shown")
        await tab.search.search("report", commit: true)
        #expect(fixture.state(.searchScopeAllSubfolders).isChecked, "the default scope: the folder with subfolders")
        #expect(!fixture.state(.searchScopeCurrentFolder).isChecked)
        #expect(!fixture.state(.searchScopeShared).isEnabled, "no server volume mounted")
        await fixture.perform(.searchScopeCurrentFolder)
        #expect(tab.search.scope == SearchScope(location: fixture.location("Documents"), includesSubfolders: false))
        #expect(fixture.state(.searchScopeCurrentFolder).isChecked)
        try await fixture.waitForSetting(AppSettings.Keys.uiSearchPreviousScope, .currentFolderOnly)
        await fixture.perform(.searchScopeThisMac)
        #expect(tab.search.scope == .thisMac)
        #expect(fixture.state(.searchScopeThisMac).isChecked)
    }

    // MARK: SRCH-066, SRCH-080

    @Test func advancedOptionsToggleTheirSettingsAndRerunTheSearch() async throws {
        let (fixture, _, tab) = try await setup()
        #expect(!fixture.state(.searchIncludeFileContents).isChecked)
        #expect(fixture.state(.searchIncludeSystemFiles).isChecked == fixture.app.settings[AppSettings.Keys.searchIncludeSystemFiles])
        #expect(!fixture.state(.searchIncludeZippedFolders).isChecked)
        await tab.search.search("report", commit: true)
        let started = fixture.fakes.search.startedRequests.count
        await fixture.perform(.searchIncludeFileContents)
        try await fixture.waitForSetting(AppSettings.Keys.searchAlwaysSearchContents, true)
        #expect(tab.search.request?.options.includesFileContents == true)
        #expect(fixture.fakes.search.startedRequests.count > started, "the search re-runs")
        await fixture.perform(.searchIncludeZippedFolders)
        try await fixture.waitForSetting(AppSettings.Keys.searchIncludeCompressedFiles, true)
        #expect(tab.search.request?.options.includesArchives == true)
    }

    // MARK: SRCH-079, SRCH-086

    @Test func recentSearchesRunInTheCurrentLocationAndClear() async throws {
        let (fixture, _, tab) = try await setup()
        for index in 0..<12 { _ = fixture.app.stores.searchHistory.record("query \(index)") }
        let entries = await fixture.handlers.menus.entries(for: .recentSearches, parent: .searchRecentSearches, in: fixture.context())
        let queries = entries.compactMap { entry -> String? in
            if case .string(let text)? = entry.payload { return text }
            return nil
        }
        #expect(queries.count == 10)
        #expect(queries.first == "query 11", "newest first")
        #expect(entries.last?.command == .searchClearHistory)
        await fixture.perform(.searchRecentSearches, payload: .string("report"))
        #expect(query(of: tab) == "report")
        await fixture.perform(.searchClearHistory)
        #expect(fixture.app.stores.searchHistory.storedEntries.isEmpty)
        #expect(!fixture.state(.searchClearHistory).isEnabled)
    }

    @Test func recentSearchesWithoutHistoryRecording() async throws {
        let fixture = try await CommandFixture.make(settings: [AppSettings.Keys.privacySaveSearchHistory.name: .bool(false)])
        try await fixture.openWindow(at: "Documents")
        let entries = await fixture.handlers.menus.entries(for: .recentSearches, parent: .searchRecentSearches, in: fixture.context())
        #expect(entries.count == 1)
        #expect(entries.first?.isEnabled == false)
        LocalizationOverride.withLanguage("de") { #expect(CommandTexts.noRecentSearches == "Keine letzten Suchvorgänge") }
    }

    // MARK: SRCH-030, SRCH-109

    @Test func closeSearchReturnsToTheFolder() async throws {
        let (fixture, _, tab) = try await setup()
        #expect(!fixture.state(.searchClose).isEnabled)
        await tab.search.search("report", commit: true)
        #expect(fixture.state(.searchClose).isEnabled)
        await fixture.perform(.searchClose)
        #expect(tab.location.folderURL?.lastPathComponent == "Documents")
        #expect(fixture.browser(tab)?.calls.contains("focusItemList") == true)
    }

    @Test func searchInNewTabRunsTheQueryNextToTheCurrentTab() async throws {
        let (fixture, window, tab) = try await setup()
        window.openTab(at: fixture.location("Downloads"))
        window.select(tab)
        #expect(!fixture.state(.searchInNewTab).isEnabled)
        #expect(await fixture.perform(.searchInNewTab, payload: .string("notes")) == .performed)
        #expect(window.tabs.count == 3)
        let newTab = window.tabs[1]
        #expect(window.activeTab === newTab, "right after the current tab")
        #expect(query(of: newTab) == "notes")
        #expect(newTab.search.scope == SearchScope(location: fixture.location("Documents"), includesSubfolders: true))
        #expect(tab.location.folderURL?.lastPathComponent == "Documents", "the current tab keeps its location")
    }
}
