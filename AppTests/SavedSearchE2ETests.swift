import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerSearch
import ExplorerStores
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// Saved searches opened from other apps and from Quick access (SRCH-090), and files dropped
    /// onto the Dock icon (OPS-030).
    @Suite(.timeLimit(.minutes(2))) struct SavedSearchE2ETests {
        /// Writes a saved search for `query` in `folder`.
        func saveSearch(_ query: String, in folder: URL, fixture: AppTestFixture, name: String = "Invoices") async throws -> URL {
            let scope = SearchScope(location: .appFolder(folder), includesSubfolders: true)
            guard case .search(let request) = SearchURLCodec.Decoded(query: query).location(defaultScope: scope, options: SearchOptions(snapshotOf: fixture.app.settings)) else {
                throw CocoaError(.featureUnsupported)
            }
            let file = try fixture.folder("Saved").appending(component: name + "." + SavedSearchStore.fileExtension)
            try await fixture.app.stores.savedSearches.write(SavedSearch(request: request, rawQuery: "kMDItemFSName == \"*\(query)*\"c"), to: file)
            return file
        }

        /// The search tab of a window, if one shows a search.
        func searchTab(in app: AppModel) -> TabModel? {
            app.windows.flatMap(\.tabs).first { if case .search = $0.location { true } else { false } }
        }

        @Test func aSavedSearchOpenedFromAnotherAppRunsItsSearch() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let documents = fixture.home.appending(component: "Documents", directoryHint: .isDirectory)
            try fixture.file("Documents/invoice 1.txt")
            let saved = try await saveSearch("invoice", in: documents, fixture: fixture)
            // A file created after saving appears: the search re-runs.
            try fixture.file("Documents/invoice 2.txt")
            _ = try await fixture.openWindow(at: fixture.home)
            let requests = ExternalRequests()
            requests.connect(fixture.app)
            requests.open([saved])
            await requests.waitUntilIdle()
            let tab = try #require(searchTab(in: fixture.app), "the saved search opened as a search")
            guard case .search(let request) = tab.location else { return }
            #expect(request.scope.folderURL?.lastPathComponent == "Documents")
            try await eventuallyOnMain(timeout: .seconds(15), "both invoices are found") {
                Set(tab.listedNames).isSuperset(of: ["invoice 1.txt", "invoice 2.txt"])
            }
            #expect(!fixture.app.windows.flatMap(\.tabs).contains { $0.location.folderURL?.lastPathComponent == "Saved" }, "the file is not revealed")
        }

        @Test func anUnreadableSavedSearchIsReportedAndRevealed() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let broken = try fixture.file("Saved/Broken.savedSearch", contents: "not a property list")
            _ = try await fixture.openWindow(at: fixture.home)
            let requests = ExternalRequests()
            requests.connect(fixture.app)
            requests.open([broken])
            await requests.waitUntilIdle()
            #expect(searchTab(in: fixture.app) == nil)
            try await eventuallyOnMain(timeout: .seconds(5), "the file's folder is shown") {
                fixture.app.windows.flatMap(\.tabs).contains { $0.location.folderURL?.lastPathComponent == "Saved" }
            }
        }

        /// A saved search pinned to Quick access opens its search from the navigation pane (the
        /// pane opens a node without a location through its item, like a click does).
        @Test func aPinnedSavedSearchOpensFromTheNavigationPane() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let documents = fixture.home.appending(component: "Documents", directoryHint: .isDirectory)
            try fixture.file("Documents/invoice 3.txt")
            let saved = try await saveSearch("invoice", in: documents, fixture: fixture, name: "Pinned Invoices")
            _ = await fixture.app.stores.quickAccess.pinSavedSearch(saved)
            let window = try await fixture.openWindow(at: fixture.home)
            let tree = window.navigationTree
            tree.activate()
            await tree.waitUntilReady()
            func pins() -> [NavigationNode] { (tree.rootNodes + tree.children(of: "heading:quickAccess")).filter(\.isPinned) }
            try await eventuallyOnMain(timeout: .seconds(5), "the pin is in Quick access") {
                pins().contains { $0.title == "Pinned Invoices" }
            }
            let node = try #require(pins().first { $0.title == "Pinned Invoices" })
            #expect(node.location == nil && node.isPinned)
            await fixture.app.openIntents.open([node.item], gesture: .primary, surface: .navigationPane, modifiers: [], in: window.activeTab)
            try await eventuallyOnMain(timeout: .seconds(5), "the tab shows the search") {
                if case .search = window.activeTab?.location { true } else { false }
            }
        }

        /// OPS-030: items dropped onto the Dock icon arrive as an open request: folders open in
        /// tabs, files are revealed with the files selected.
        @Test func itemsDroppedOnTheDockIconOpenFoldersAndRevealFiles() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let projects = try fixture.folder("Documents/Projects")
            let notes = try fixture.file("Downloads/notes.txt")
            let window = try await fixture.openWindow(at: fixture.home)
            try fixture.makeFront(window)
            let requests = ExternalRequests()
            requests.connect(fixture.app)
            requests.open([projects, notes])
            await requests.waitUntilIdle()
            try await eventuallyOnMain(timeout: .seconds(5), "the folder and the file's folder are shown") {
                let tabs = fixture.app.windows.flatMap(\.tabs)
                let folder = tabs.contains { $0.location.folderURL?.lastPathComponent == "Projects" }
                let revealed = tabs.contains { $0.location.folderURL?.lastPathComponent == "Downloads" && $0.selection.selectedItems.map(\.name) == ["notes.txt"] }
                return folder && revealed
            }
            #expect(window.tabs.count >= 3, "both open as tabs of the front window")
        }
    }
}
