import ExplorerCore
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerCommands

/// The same validation for every surface (CMD-019) and the item custom actions that run through
/// the dispatcher (A11Y-G008).
@MainActor
@Suite(.timeLimit(.minutes(10)), .limitedConcurrency) struct ItemActionRoutingTests {
    private func setup() async throws -> (CommandFixture, WindowModel, TabModel) {
        let fixture = try await CommandFixture.make()
        fixture.files(["a.txt", "b.txt", "c.txt"], in: "Documents")
        fixture.folder("Documents/Folder")
        let window = try await fixture.openWindow(at: "Documents")
        return (fixture, window, try #require(window.activeTab))
    }

    /// The command bar's clipboard, organize and share buttons.
    static let barCommands: [CommandID] = [.editCut, .editCopy, .editPaste, .fileRename, .fileMoveToTrash, .fileNewFolder, .fileProperties, .shareShare]

    @Test func menuBarAndCommandBarAgreeInFiveContexts() async throws {
        let (fixture, window, tab) = try await setup()
        let selections: [[String]] = [[], ["Documents/a.txt"], ["Documents/Folder"], ["Documents/a.txt", "Documents/b.txt"]]
        for selection in selections {
            try await fixture.select(selection, in: tab)
            for command in Self.barCommands {
                let menu = fixture.app.dispatcher.state(of: command, in: fixture.context(window, surface: .menuBar))
                let bar = fixture.app.dispatcher.state(of: command, in: fixture.context(window, surface: .commandBar))
                #expect(menu.isEnabled == bar.isEnabled, "\(command) with \(selection)")
            }
            if selection == ["Documents/Folder"] {
                // CMD-019: with a folder selected Share is enabled.
                #expect(fixture.app.dispatcher.state(of: .shareShare, in: fixture.context(window, surface: .commandBar)).isEnabled)
            }
        }
        await tab.search.search("a", commit: true)
        for command in Self.barCommands {
            let menu = fixture.app.dispatcher.state(of: command, in: fixture.context(window, surface: .menuBar))
            let bar = fixture.app.dispatcher.state(of: command, in: fixture.context(window, surface: .commandBar))
            #expect(menu.isEnabled == bar.isEnabled, "\(command) in search results")
        }
    }

    @Test func noSelectionDimsTheItemButtonsButKeepsNewFolder() async throws {
        let (fixture, _, _) = try await setup()
        for command in [CommandID.editCut, .editCopy, .fileRename, .fileMoveToTrash] {
            #expect(!fixture.state(command, surface: .commandBar).isEnabled, "\(command)")
        }
        #expect(fixture.state(.fileNewFolder, surface: .commandBar).isEnabled)
    }

    @Test func actionsOfAClickedItemActOnThatItemOrTheWholeSelection() async throws {
        let (fixture, window, tab) = try await setup()
        let file = try #require(tab.contents.item(withID: fixture.id("Documents/c.txt")))
        let single = fixture.app.dispatcher.contextMenuContext(tab: tab, window: window, targetKind: .file, clickedItem: file)
        for command in [CommandID.fileOpen, .fileRename, .editCopy, .editCut, .editCopyAsPath, .fileMoveToTrash, .fileProperties] {
            #expect(fixture.app.dispatcher.state(of: command, in: single).isEnabled, "\(command)")
        }
        #expect(single.items.map(\.id) == [file.id], "an unselected clicked item is the target")
        try await fixture.select(["Documents/a.txt", "Documents/b.txt", "Documents/c.txt"], in: tab)
        let multiple = fixture.app.dispatcher.contextMenuContext(tab: tab, window: window, targetKind: .file, clickedItem: file)
        LocalizationOverride.withLanguage("en") { #expect(fixture.title(.editCut, in: multiple) == "Cut 3 Items") }
        LocalizationOverride.withLanguage("de") { #expect(fixture.title(.editCut, in: multiple) == "3 Objekte ausschneiden") }
        #expect(await fixture.app.dispatcher.perform(.editCut, in: multiple) == .performed)
        #expect(fixture.app.clipboard.cutItemIDs.count == 3)
    }

    @Test func pasteIntoFolderIsOfferedOnlyWhileTheClipboardHoldsFiles() async throws {
        let (fixture, window, tab) = try await setup()
        let folder = try #require(tab.contents.item(withID: fixture.id("Documents/Folder")))
        let menu = fixture.app.dispatcher.contextMenuContext(tab: tab, window: window, targetKind: .folder, clickedItem: folder)
        #expect(!fixture.app.dispatcher.state(of: .editPaste, in: menu).isEnabled)
        #expect(fixture.app.dispatcher.state(of: .fileOpenInNewTab, in: menu).isEnabled)
        try await fixture.select(["Documents/a.txt"], in: tab)
        await fixture.perform(.editCopy)
        let refreshed = fixture.app.dispatcher.contextMenuContext(tab: tab, window: window, targetKind: .folder, clickedItem: folder)
        #expect(fixture.app.dispatcher.state(of: .editPaste, in: refreshed).isEnabled)
    }

    @Test func refreshInSearchResultsRerunsTheSearch() async throws {
        let (fixture, _, tab) = try await setup()
        await tab.search.search("a", commit: true)
        let started = fixture.fakes.search.startedRequests.count
        await fixture.perform(.viewRefresh)
        try await eventuallyOnMain("the search runs again") { fixture.fakes.search.startedRequests.count > started }
    }

    // MARK: CMD-192

    @Test func optionClicksOnButtonsRunTheAlternate() async throws {
        let (fixture, window, tab) = try await setup()
        try await fixture.select(["Documents/a.txt"], in: tab)
        let bar = fixture.context(window, surface: .commandBar, modifiers: [.option])
        #expect(fixture.app.dispatcher.state(of: .fileMoveToTrash, in: bar).alternate == .fileDeletePermanently)
        #expect(await fixture.app.dispatcher.perform(.fileMoveToTrash, in: bar) == .performed)
        #expect(fixture.jobs.deleteRequests.last?.permanently == true, "⌥-click on Delete deletes permanently")
        let menu = fixture.context(window, surface: .menuBar, modifiers: [.option])
        #expect(fixture.app.dispatcher.state(of: .fileMoveToTrash, in: menu).alternate == nil, "menus pair their own [⌥] items")
        let plain = fixture.context(window, surface: .commandBar)
        #expect(fixture.app.dispatcher.state(of: .fileMoveToTrash, in: plain).alternate == nil)
    }

    @Test func optionClickOnATabsCloseButtonClosesTheOtherTabs() async throws {
        let (fixture, window, _) = try await setup()
        window.openTab(at: fixture.location("Downloads"))
        window.openTab(at: fixture.location("Desktop"))
        let middle = window.tabs[1]
        let context = CommandContext(app: fixture.app, window: window, tab: middle, surface: .tabStrip, clickedTabID: middle.id, modifiers: [.option])
        #expect(fixture.app.dispatcher.state(of: .tabClose, in: context).alternate == .tabCloseOthers)
        await fixture.app.dispatcher.perform(.tabClose, in: context)
        #expect(window.tabs.count == 1)
        #expect(window.activeTab === middle)
    }
}
