import ExplorerCore
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerOperations
import ExplorerSearch
import ExplorerStores
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerCommands

/// The tag commands (MAC-G022 … MAC-G024, SEARCH-G013, SEARCH-G014, CMD-257).
@MainActor
@Suite(.timeLimit(.minutes(10)), .limitedConcurrency) struct TagCommandsTests {
    private func setup() async throws -> (CommandFixture, WindowModel, TabModel) {
        let fixture = try await CommandFixture.make()
        let red = FinderTag(name: "Red", color: .red)
        fixture.fileSystem.addFile(fixture.home + "/Documents/a.txt", tags: [red])
        fixture.fileSystem.addFile(fixture.home + "/Documents/b.txt", tags: [red])
        fixture.fileSystem.addFile(fixture.home + "/Documents/c.txt")
        let store = fixture.app.stores.tags
        _ = store.add("Red", color: .red)
        _ = store.add("Blue", color: .blue)
        _ = store.addToFavorites("Red")
        _ = store.addToFavorites("Blue")
        let window = try await fixture.openWindow(at: "Documents")
        return (fixture, window, try #require(window.activeTab))
    }

    private func writtenChanges(_ fixture: CommandFixture) -> (targets: [String], changes: [PropertyChange])? {
        guard case .writeProperties(let targets, let changes)? = fixture.lastIntent else { return nil }
        return (targets.map(\.lastPathComponent), changes)
    }

    // MARK: MAC-G024

    @Test func favoriteTagTogglesAreTitledWithTheirTagsAndHideEmptySlots() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/a.txt"], in: tab)
        let first = fixture.state(.fileToggleFavoriteTag1)
        #expect(first.title == .text("Red"))
        #expect(first.tagColor == .red, "the menus draw the row's circles in it")
        #expect(fixture.title(.fileToggleFavoriteTag1, in: fixture.context()) == "Red")
        #expect(fixture.state(.fileToggleFavoriteTag2).title == .text("Blue"))
        #expect(fixture.state(.fileToggleFavoriteTag3).isHidden, "empty slot")
        #expect(ExplorerCommandHandlers.favoriteTag(slot: 1, in: fixture.app)?.color == .red)
    }

    @Test func aFavoriteTagIsMixedForAPartlyTaggedSelectionAndAddedToTheRest() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/a.txt", "Documents/b.txt", "Documents/c.txt"], in: tab)
        #expect(fixture.state(.fileToggleFavoriteTag1).checkState == .mixed)
        #expect(await fixture.perform(.fileToggleFavoriteTag1) == .performed)
        let written = try #require(writtenChanges(fixture))
        #expect(written.targets == ["c.txt"], "only the item without the tag")
        #expect(written.changes == [.addTags([FinderTag(name: "Red", color: .red)])])
    }

    @Test func aFavoriteTagOnEveryItemIsRemovedFromAll() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/a.txt", "Documents/b.txt"], in: tab)
        #expect(fixture.state(.fileToggleFavoriteTag1).isChecked)
        await fixture.perform(.fileToggleFavoriteTag1)
        let written = try #require(writtenChanges(fixture))
        #expect(Set(written.targets) == ["a.txt", "b.txt"])
        #expect(written.changes == [.removeTags(["Red"])])
    }

    @Test func tagCommandsAreDisabledWhileRenaming() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/a.txt"], in: tab)
        #expect(fixture.state(.fileToggleFavoriteTag1).isEnabled)
        let context = fixture.app.dispatcher.context(for: nil, surface: .keyboard, focus: .renameField)
        #expect(!fixture.app.dispatcher.state(of: .fileToggleFavoriteTag1, in: context).isEnabled)
        #expect(!fixture.app.dispatcher.state(of: .fileRemoveAllTags, in: context).isEnabled)
    }

    @Test func removeAllTagsClearsTheTagsOfTaggedItems() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/c.txt"], in: tab)
        #expect(!fixture.state(.fileRemoveAllTags).isEnabled, "nothing to remove")
        try await fixture.select(["Documents/a.txt", "Documents/c.txt"], in: tab)
        #expect(await fixture.perform(.fileRemoveAllTags) == .performed)
        let written = try #require(writtenChanges(fixture))
        #expect(written.targets == ["a.txt"])
        #expect(written.changes == [.tags([])])
    }

    @Test func tagsEditorOpensThePanelForTheSelection() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/a.txt", "Documents/b.txt"], in: tab)
        #expect(await fixture.perform(.fileEditTags) == .performed)
        #expect(fixture.panels.calls == ["editTags:2"])
        fixture.environment.panels = nil
        #expect(!fixture.state(.fileEditTags).isEnabled)
    }

    // MARK: Favorites strip (MAC-G023)

    @Test func addToAndRemoveFromFavoriteTagsAlternate() async throws {
        let (fixture, window, tab) = try await setup()
        let store = fixture.app.stores.tags
        _ = store.add("Green", color: .green)
        let green = fixture.app.dispatcher.contextMenuContext(tab: tab, window: window, targetKind: .navigationTag, clickedLocation: .tag(TagRef(name: "Green")))
        #expect(fixture.app.dispatcher.state(of: .tagAddToFavorites, in: green).isEnabled)
        #expect(fixture.app.dispatcher.state(of: .tagRemoveFromFavorites, in: green).isHidden)
        await fixture.app.dispatcher.perform(.tagAddToFavorites, in: green)
        #expect(store.entry(named: "Green")?.favoriteSlot == 3)
        #expect(fixture.app.dispatcher.state(of: .tagAddToFavorites, in: green).isHidden)
        await fixture.app.dispatcher.perform(.tagRemoveFromFavorites, in: green)
        #expect(store.entry(named: "Green")?.favoriteSlot == nil)
    }

    // MARK: Registry edits (MAC-G023, SEARCH-G014)

    /// Answers the tag query of the next registry edit with the given files.
    private func answerTagQuery(_ fixture: CommandFixture, with paths: [String]) async throws {
        try await eventuallyOnMain("the tag query starts") {
            fixture.fakes.search.startedRequests.contains { if case .tag = $0.scope { true } else { false } }
        }
        let hits = paths.map { SearchHit(item: FileItem(url: fixture.url($0), kind: .file), sources: [.spotlight]) }
        fixture.fakes.search.send(.added(hits))
        fixture.fakes.search.finishStream()
    }

    @Test func renameTagWithANewNameRewritesTheItemsAndTheRegistry() async throws {
        let (fixture, window, tab) = try await setup()
        let context = fixture.app.dispatcher.contextMenuContext(tab: tab, window: window, targetKind: .navigationTag, clickedLocation: .tag(TagRef(name: "Red")))
        var withName = context
        withName.payload = .string("Rot")
        let task = Task { await fixture.app.dispatcher.perform(.navRenameTag, in: withName) }
        try await answerTagQuery(fixture, with: ["Documents/a.txt", "Documents/b.txt"])
        #expect(await task.value == .performed)
        #expect(fixture.app.stores.tags.entry(named: "Rot")?.color == .red)
        #expect(fixture.app.stores.tags.entry(named: "Red") == nil)
        let written = try #require(writtenChanges(fixture))
        #expect(Set(written.targets) == ["a.txt", "b.txt"])
        #expect(written.changes == [.renameTag(from: "Red", to: FinderTag(name: "Rot", color: .red))])
    }

    @Test func renameTagWithoutANameOpensTheTagManagement() async throws {
        let (fixture, window, tab) = try await setup()
        let context = fixture.app.dispatcher.contextMenuContext(tab: tab, window: window, targetKind: .navigationTag, clickedLocation: .tag(TagRef(name: "Red")))
        await fixture.app.dispatcher.perform(.navRenameTag, in: context)
        guard case .showSettings(let settingsTab)? = fixture.dialogs.calls.last else {
            Issue.record("expected Settings")
            return
        }
        #expect(settingsTab == .navigation)
    }

    @Test func renameTagOntoAnExistingNameReportsIt() async throws {
        let (fixture, window, tab) = try await setup()
        var context = fixture.app.dispatcher.contextMenuContext(tab: tab, window: window, targetKind: .navigationTag, clickedLocation: .tag(TagRef(name: "Red")))
        context.payload = .string("Blue")
        let task = Task { await fixture.app.dispatcher.perform(.navRenameTag, in: context) }
        try await answerTagQuery(fixture, with: ["Documents/a.txt"])
        #expect(await task.value == .performed)
        #expect(fixture.app.stores.tags.entry(named: "Red") != nil, "unchanged")
        #expect(fixture.jobs.intents.isEmpty)
        #expect(fixture.app.feedback.message(for: window.id)?.kind == .error)
    }

    @Test func deleteTagAsksWithTheItemCountAndRemovesItEverywhere() async throws {
        let (fixture, window, tab) = try await setup()
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "delete") }
        let context = fixture.app.dispatcher.contextMenuContext(tab: tab, window: window, targetKind: .navigationTag, clickedLocation: .tag(TagRef(name: "Red")))
        let task = Task { await fixture.app.dispatcher.perform(.navDeleteTag, in: context) }
        try await answerTagQuery(fixture, with: ["Documents/a.txt", "Documents/b.txt"])
        #expect(await task.value == .performed)
        guard case .showAlert(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the confirmation")
            return
        }
        LocalizationOverride.withLanguage("en") {
            #expect(CommandTexts.deleteTagQuestion("Red") == "Delete the tag “Red”?")
            #expect(CommandTexts.deleteTagDetail(12) == "The tag will be removed from 12 items.")
        }
        #expect(request.buttons.first?.role == .destructive)
        #expect(request.message == CommandTexts.deleteTagQuestion("Red"))
        #expect(request.informativeText == CommandTexts.deleteTagDetail(2))
        #expect(fixture.app.stores.tags.entry(named: "Red") == nil)
        #expect(writtenChanges(fixture)?.changes == [.removeTags(["Red"])])
    }

    /// MAC-G023: items on a volume Spotlight does not index are reported with "Also Scan a
    /// Folder…"; the chosen folder is scanned (index bypassed) and its tagged items are included.
    @Test func deleteTagReportsUnindexedVolumesAndScansAChosenFolder() async throws {
        let (fixture, window, tab) = try await setup()
        let data = FakeVolumeEvents.volume(name: "Data", mountPoint: "/Volumes/Data", uuid: "DATA")
        try await fixture.setVolumes([data])
        fixture.environment.indexStatus = FakeIndexStatus(["/Volumes/Data": .disabled])
        let folder = URL(filePath: "/Volumes/Data/Projects", directoryHint: .isDirectory)
        fixture.dialogs.chosenFolder = folder
        fixture.dialogs.alertResponse = { request in
            AlertResponse(buttonID: request.message == CommandTexts.deleteTagQuestion("Red") ? "delete" : "scan")
        }
        let context = fixture.app.dispatcher.contextMenuContext(tab: tab, window: window, targetKind: .navigationTag, clickedLocation: .tag(TagRef(name: "Red")))
        let task = Task { await fixture.app.dispatcher.perform(.navDeleteTag, in: context) }
        try await answerTagQuery(fixture, with: ["Documents/a.txt"])
        try await eventuallyOnMain("the chosen folder is scanned") {
            fixture.fakes.search.startedRequests.contains { request in
                if case .folder(let url) = request.scope { return url.commandPath == folder.commandPath }
                return false
            }
        }
        var tagged = FileItem(url: folder.appending(component: "x.txt"), kind: .file)
        tagged.tags = [FinderTag(name: "Red", color: .red)]
        let untagged = FileItem(url: folder.appending(component: "y.txt"), kind: .file)
        fixture.fakes.search.send(.added([SearchHit(item: tagged, sources: [.crawler]), SearchHit(item: untagged, sources: [.crawler])]))
        fixture.fakes.search.finishStream()
        #expect(await task.value == .performed)
        let alerts = fixture.dialogs.calls.compactMap { call -> AlertRequest? in
            if case .showAlert(let request) = call { return request }
            return nil
        }
        let coverage = try #require(alerts.first)
        #expect(coverage.message == CommandTexts.tagCoverageMessage("“Data”"))
        #expect(coverage.buttons.map(\.id) == ["continue", "scan", "cancel"])
        #expect(coverage.buttons[1].title == CommandTexts.alsoScanFolderButton)
        LocalizationOverride.withLanguage("en") { #expect(CommandTexts.alsoScanFolderButton == "Also Scan a Folder…") }
        LocalizationOverride.withLanguage("de") {
            #expect(CommandTexts.alsoScanFolderButton.replacingOccurrences(of: "\u{00A0}", with: " ") == "Auch einen Ordner durchsuchen …")
        }
        #expect(alerts.last?.informativeText == CommandTexts.deleteTagDetail(2))
        #expect(Set(writtenChanges(fixture)?.targets ?? []) == ["a.txt", "x.txt"])
    }

    /// MAC-G023: Cancel in the coverage report changes nothing.
    @Test func cancellingTheCoverageReportChangesNothing() async throws {
        let (fixture, window, tab) = try await setup()
        try await fixture.setVolumes([FakeVolumeEvents.volume(name: "Data", mountPoint: "/Volumes/Data", uuid: "DATA")])
        fixture.environment.indexStatus = FakeIndexStatus(["/Volumes/Data": .disabled])
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "cancel") }
        var context = fixture.app.dispatcher.contextMenuContext(tab: tab, window: window, targetKind: .navigationTag, clickedLocation: .tag(TagRef(name: "Red")))
        context.payload = .string("Rot")
        let task = Task { await fixture.app.dispatcher.perform(.navRenameTag, in: context) }
        try await answerTagQuery(fixture, with: ["Documents/a.txt"])
        #expect(await task.value == .cancelled)
        #expect(fixture.app.stores.tags.entry(named: "Rot") == nil)
        #expect(writtenChanges(fixture) == nil)
    }

    @Test func tagColorRecolorsTheRegistryAndTheItems() async throws {
        let (fixture, window, tab) = try await setup()
        var context = fixture.app.dispatcher.contextMenuContext(tab: tab, window: window, targetKind: .navigationTag, clickedLocation: .tag(TagRef(name: "Red")))
        context.payload = .integer(TagColor.orange.rawValue)
        #expect(!fixture.app.dispatcher.state(of: .navTagColor, in: context).isChecked)
        let task = Task { await fixture.app.dispatcher.perform(.navTagColor, in: context) }
        try await answerTagQuery(fixture, with: ["Documents/a.txt"])
        #expect(await task.value == .performed)
        #expect(fixture.app.stores.tags.entry(named: "Red")?.color == .orange)
        #expect(fixture.app.dispatcher.state(of: .navTagColor, in: context).isChecked)
        #expect(writtenChanges(fixture)?.changes == [.recolorTag(name: "Red", color: .orange)])
    }

    @Test func tagColorAcceptsTheNavigationPanesStringPayload() async throws {
        let (fixture, window, tab) = try await setup()
        var context = fixture.app.dispatcher.contextMenuContext(tab: tab, window: window, targetKind: .navigationTag, clickedLocation: .tag(TagRef(name: "Red")))
        context.payload = .string(String(TagColor.red.rawValue))
        #expect(fixture.app.dispatcher.state(of: .navTagColor, in: context).isChecked, "the pane's check mark")
        context.payload = .string(String(TagColor.blue.rawValue))
        let task = Task { await fixture.app.dispatcher.perform(.navTagColor, in: context) }
        try await answerTagQuery(fixture, with: ["Documents/a.txt"])
        #expect(await task.value == .performed)
        #expect(fixture.app.stores.tags.entry(named: "Red")?.color == .blue)
        #expect(TagCommands.colorIndex(in: .string("x")) == nil)
    }

    @Test func tagColorMenuListsNoneAndTheSevenColours() async throws {
        let (fixture, window, tab) = try await setup()
        let context = fixture.app.dispatcher.contextMenuContext(tab: tab, window: window, targetKind: .navigationTag, clickedLocation: .tag(TagRef(name: "Red")))
        let entries = await fixture.handlers.menus.entries(for: .tagColors, parent: .navTagColor, in: context)
        #expect(entries.count == 8)
        #expect(entries.filter { $0.check == .on }.map(\.payload) == [.integer(TagColor.red.rawValue)])
        #expect(entries.first?.tagColorIndex == nil)
        LocalizationOverride.withLanguage("de") {
            #expect(CommandTexts.noTagColor == "Keine")
        }
    }

    // MARK: SEARCH-G013

    @Test func showAllItemsWithThisColorSearchesEveryTagOfTheColour() async throws {
        let (fixture, window, tab) = try await setup()
        _ = fixture.app.stores.tags.add("Urgent", color: .red)
        let context = fixture.app.dispatcher.contextMenuContext(tab: tab, window: window, targetKind: .tagToken, clickedLocation: .tag(TagRef(name: "Red")))
        #expect(await fixture.app.dispatcher.perform(.searchShowAllWithColor, in: context) == .performed)
        guard case .search(let request) = tab.location else {
            Issue.record("expected a search")
            return
        }
        #expect(request.scope == .thisMac)
        #expect(request.query.contains("\"Red\"") && request.query.contains("\"Urgent\"") && request.query.contains(" OR "))
    }

    @Test func colourQueriesEscapeQuotesAndBackslashes() {
        let query = TagCommands.colorQuery(names: ["Say \"hi\"", "A\\B"])
        #expect(query.contains("\"Say \\\"hi\\\"\""))
        #expect(query.contains("\"A\\\\B\""))
    }
}
