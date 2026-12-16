import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

/// The external entry points of one fixture: Apple Events, the URL scheme and the Services.
@MainActor
struct ExternalEntryPoints {
    let requests = ExternalRequests()
    let urls: URLSchemeHandler
    let events: AppleEventHandler
    let services: ServicesProvider
    let reopened: ReopenRecorder

    final class ReopenRecorder {
        var calls: [Bool] = []
    }

    init(app: AppModel) {
        let recorder = ReopenRecorder()
        reopened = recorder
        urls = URLSchemeHandler(requests: requests)
        events = AppleEventHandler(requests: requests, urls: urls) { recorder.calls.append($0) }
        services = ServicesProvider(requests: requests)
        requests.connect(app)
    }
}

extension AppE2E {
    /// Open-documents, reveal, reopen and URL events (DEV-191, DEV-193, MAC-G062, TAB-034).
    @Suite(.timeLimit(.minutes(2))) struct AppleEventRevealE2ETests {
        @Test func openDocumentsWithFoldersOpensTabsInTheFrontWindow() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let window = try await fixture.openWindow(at: fixture.home)
            let entry = ExternalEntryPoints(app: fixture.app)
            let one = try fixture.folder("Documents/One")
            let two = try fixture.folder("Documents/Two")
            fixture.app.openRouter.frontmostWindowOnActiveSpace = { window }
            entry.events.handleOpenDocuments(AppleEventHandler.openDocumentsEvent(for: [one, two]), withReplyEvent: .null())
            await entry.requests.waitUntilIdle()
            #expect(fixture.app.windows.count == 1)
            #expect(window.tabs.map { $0.location.folderURL?.lastPathComponent } == ["alex", "One", "Two"])
        }

        @Test func openDocumentsOpensANewWindowWhenExternalFoldersDoNotUseTabs() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try await fixture.set(AppSettings.Keys.generalOpenExternalFoldersInNewTab, false)
            let window = try await fixture.openWindow(at: fixture.home)
            fixture.app.openRouter.frontmostWindowOnActiveSpace = { window }
            let entry = ExternalEntryPoints(app: fixture.app)
            let folder = try fixture.folder("Documents/Elsewhere")
            entry.events.handleOpenDocuments(AppleEventHandler.openDocumentsEvent(for: [folder]), withReplyEvent: .null())
            await entry.requests.waitUntilIdle()
            #expect(fixture.app.windows.count == 2)
        }

        @Test func filesAreRevealedAndShareOneTabPerFolder() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let a = try fixture.file("Documents/Reports/a.txt")
            let b = try fixture.file("Documents/Reports/b.txt")
            let c = try fixture.file("Downloads/c.txt")
            let entry = ExternalEntryPoints(app: fixture.app)
            entry.events.handleOpenDocuments(AppleEventHandler.openDocumentsEvent(for: [a, b, c]), withReplyEvent: .null())
            await entry.requests.waitUntilIdle()
            let tabs = fixture.app.allTabs
            #expect(tabs.count == 2)
            let reports = try #require(tabs.first { $0.location.folderURL?.lastPathComponent == "Reports" })
            try await fixture.waitUntilLoaded(reports)
            try await eventuallyOnMain(timeout: .seconds(5), "both files are selected") {
                reports.selection.selectedIDs == [ItemID(url: a), ItemID(url: b)]
            }
        }

        @Test func aMixedListOpensFoldersAndRevealsFiles() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let folder = try fixture.folder("Music/Albums")
            let file = try fixture.file("Movies/clip.txt")
            let entry = ExternalEntryPoints(app: fixture.app)
            entry.events.handleOpenDocuments(AppleEventHandler.openDocumentsEvent(for: [folder, file]), withReplyEvent: .null())
            await entry.requests.waitUntilIdle()
            let names = Set(fixture.app.allTabs.compactMap { $0.location.folderURL?.lastPathComponent })
            #expect(names == ["Albums", "Movies"])
        }

        @Test func makeObjectsVisibleReveals() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let file = try fixture.file("Desktop/todo.txt")
            let entry = ExternalEntryPoints(app: fixture.app)
            entry.events.handleReveal(AppleEventHandler.revealEvent(for: [file]), withReplyEvent: .null())
            await entry.requests.waitUntilIdle()
            let tab = try #require(fixture.app.allTabs.first)
            #expect(tab.location.folderURL?.lastPathComponent == "Desktop")
            try await fixture.waitUntilLoaded(tab)
            try await eventuallyOnMain(timeout: .seconds(5), "the file is selected") { tab.selection.selectedIDs == [ItemID(url: file)] }
        }

        @Test func reopenWithoutFolderParameterOpensANewWindow() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let entry = ExternalEntryPoints(app: fixture.app)
            let event = NSAppleEventDescriptor(eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEReopenApplication), targetDescriptor: nil,
                                               returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
            event.setParam(NSAppleEventDescriptor(boolean: false), forKeyword: AppleEventHandler.activatesWithoutWindowKeyword)
            entry.events.handleReopen(event, withReplyEvent: .null())
            await entry.requests.waitUntilIdle()
            #expect(fixture.app.windows.count == 1)
            #expect(entry.reopened.calls.isEmpty)
            let dockClick = NSAppleEventDescriptor(eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEReopenApplication), targetDescriptor: nil,
                                                   returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
            entry.events.handleReopen(dockClick, withReplyEvent: .null())
            await entry.requests.waitUntilIdle()
            #expect(entry.reopened.calls.count == 1, "a Dock click follows the reopen rule")
        }

        @Test func requestsBeforeTheModelAreQueued() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let folder = try fixture.folder("Documents/Early")
            let requests = ExternalRequests()
            #expect(requests.open([folder]) == nil, "queued until the model exists")
            #expect(fixture.app.windows.isEmpty)
            requests.connect(fixture.app)
            await requests.waitUntilIdle()
            #expect(fixture.app.allTabs.first?.location.folderURL?.lastPathComponent == "Early")
        }

        @Test func fileDescriptorsOfEveryFormAreRead() {
            let url = URL(fileURLWithPath: "/Users/alex/Documents/a.txt")
            #expect(AppleEventHandler.fileURLs(in: AppleEventHandler.openDocumentsEvent(for: [url]).paramDescriptor(forKeyword: keyDirectObject)) == [url])
            #expect(AppleEventHandler.fileURL(of: NSAppleEventDescriptor(string: "/Users/alex")) == URL(fileURLWithPath: "/Users/alex"))
            #expect(AppleEventHandler.fileURL(of: NSAppleEventDescriptor(string: "file:///Users/alex/")) == URL(string: "file:///Users/alex/"))
            #expect(AppleEventHandler.fileURL(of: NSAppleEventDescriptor(string: "relative")) == nil)
            #expect(AppleEventHandler.fileURLs(in: nil).isEmpty)
        }
    }

    /// `macexplorer://` URLs (DEV-195, DEV-129, SRCH-092).
    @Suite(.timeLimit(.minutes(2))) struct URLSchemeE2ETests {
        func handle(_ text: String, entry: ExternalEntryPoints) async -> URLSchemeHandler.Outcome? {
            var outcome: URLSchemeHandler.Outcome?
            entry.urls.onHandled = { _, result in outcome = result }
            entry.urls.handle(text)
            await entry.requests.waitUntilIdle()
            return outcome
        }

        static func encoded(_ path: String) -> String {
            var allowed = CharacterSet.alphanumerics
            allowed.insert(charactersIn: "-._~")
            return path.addingPercentEncoding(withAllowedCharacters: allowed) ?? path
        }

        @Test func openRoutesAFolder() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let folder = try fixture.folder("Documents/Q&A #1/Übersicht")
            let entry = ExternalEntryPoints(app: fixture.app)
            let outcome = await handle("macexplorer://open?path=\(Self.encoded(folder.path))", entry: entry)
            #expect(outcome == .opened)
            #expect(fixture.app.allTabs.first?.location.folderURL?.lastPathComponent == "Übersicht")
        }

        @Test func newWindowAndTabParameters() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let window = try await fixture.openWindow(at: fixture.home)
            fixture.app.openRouter.frontmostWindowOnActiveSpace = { window }
            let entry = ExternalEntryPoints(app: fixture.app)
            let documents = Self.encoded(fixture.home.appending(component: "Documents").path)
            #expect(await handle("macexplorer://open?path=\(documents)&newWindow=1", entry: entry) == .opened)
            #expect(fixture.app.windows.count == 2)
            #expect(await handle("macexplorer://open?path=\(documents)&tab=1", entry: entry) == .opened)
            #expect(window.tabs.count == 2)
        }

        @Test func revealSelectsTheItem() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let file = try fixture.file("Documents/letter.txt")
            let entry = ExternalEntryPoints(app: fixture.app)
            #expect(await handle("macexplorer://reveal?path=\(Self.encoded(file.path))", entry: entry) == .revealed)
            let tab = try #require(fixture.app.allTabs.first)
            try await fixture.waitUntilLoaded(tab)
            try await eventuallyOnMain(timeout: .seconds(5), "selected") { tab.selection.selectedIDs == [ItemID(url: file)] }
        }

        @Test func aMissingFolderIsReported() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let entry = ExternalEntryPoints(app: fixture.app)
            let missing = Self.encoded(fixture.home.appending(component: "Nowhere").path)
            let outcome = await handle("macexplorer://open?path=\(missing)", entry: entry)
            #expect(outcome == .notFound("Nowhere"))
            #expect(fixture.app.windows.isEmpty)
            // The alert goes through the dialog presenter (a recording one here: a real app-modal
            // alert would hold the main queue until someone clicks it).
            try await eventuallyOnMain(timeout: .seconds(5), "the alert is requested") {
                fixture.dialogs.calls.contains { if case .showAlert(let request) = $0 { request.style == .warning } else { false } }
            }
            let message = LocalizationOverride.withLanguage("en") { loc("url.folderNotFound \("Nowhere")") }
            #expect(message == "The folder “Nowhere” can’t be found.")
            #expect(LocalizationOverride.withLanguage("de") { loc("url.folderNotFound \("Nowhere")") } == "Der Ordner „Nowhere“ wurde nicht gefunden.")
        }

        @Test func searchURLsOpenASearch() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let documents = try fixture.folder("Documents")
            let entry = ExternalEntryPoints(app: fixture.app)
            let outcome = await handle("macexplorer://search?q=report%20kind%3Adocument&scope=\(Self.encoded(documents.path))", entry: entry)
            #expect(outcome == .opened)
            let location = try #require(fixture.app.allTabs.first?.location)
            guard case .search(let request) = location else {
                Issue.record("expected a search, got \(location)")
                return
            }
            #expect(request.query == "report kind:document")
            #expect(request.scope.folderURL?.lastPathComponent == "Documents")
        }

        @Test func otherSchemesAreIgnored() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let entry = ExternalEntryPoints(app: fixture.app)
            #expect(entry.urls.handle("https://example.com") == nil)
            #expect(URLSchemeHandler.isHandled("MacExplorer://open?path=%2F"))
            #expect(URLSchemeHandler.isHandled("search-ms:query=x"))
        }
    }

    /// The Services (DEV-194, SRCH-093).
    @Suite(.timeLimit(.minutes(2))) struct ServicesE2ETests {
        func pasteboard(urls: [URL] = [], text: String? = nil) -> NSPasteboard {
            let pasteboard = NSPasteboard(name: NSPasteboard.Name("MacExplorerServicesTests-\(UUID().uuidString)"))
            pasteboard.clearContents()
            if !urls.isEmpty { pasteboard.writeObjects(urls.map { $0 as NSURL }) }
            if let text { pasteboard.setString(text, forType: .string) }
            return pasteboard
        }

        @Test func openInMacExplorerOpensFoldersAndTextPaths() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let folder = try fixture.folder("Documents/Service")
            let entry = ExternalEntryPoints(app: fixture.app)
            var error: NSString?
            let board = pasteboard(urls: [folder])
            defer { board.releaseGlobally() }
            entry.services.openInMacExplorer(board, userData: nil, error: &error)
            await entry.requests.waitUntilIdle()
            #expect(error == nil)
            #expect(fixture.app.allTabs.first?.location.folderURL?.lastPathComponent == "Service")
            let text = try fixture.folder("Pictures/Typed")
            let textBoard = pasteboard(text: "\"\(text.path)\"")
            defer { textBoard.releaseGlobally() }
            entry.services.openInMacExplorer(textBoard, userData: nil, error: &error)
            await entry.requests.waitUntilIdle()
            #expect(fixture.app.allTabs.contains { $0.location.folderURL?.lastPathComponent == "Typed" })
        }

        @Test func newTabHereAddsTabsToTheFrontWindow() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let window = try await fixture.openWindow(at: fixture.home)
            fixture.app.openRouter.frontmostWindowOnActiveSpace = { window }
            let folder = try fixture.folder("Downloads/Here")
            let entry = ExternalEntryPoints(app: fixture.app)
            var error: NSString?
            let board = pasteboard(urls: [folder])
            defer { board.releaseGlobally() }
            entry.services.newTabHere(board, userData: nil, error: &error)
            await entry.requests.waitUntilIdle()
            #expect(window.tabs.count == 2)
            #expect(window.activeTab?.location.folderURL?.lastPathComponent == "Here")
        }

        @Test func revealSelectsTheFile() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let file = try fixture.file("Music/song.txt")
            let entry = ExternalEntryPoints(app: fixture.app)
            var error: NSString?
            let board = pasteboard(urls: [file])
            defer { board.releaseGlobally() }
            entry.services.revealInMacExplorer(board, userData: nil, error: &error)
            await entry.requests.waitUntilIdle()
            let tab = try #require(fixture.app.allTabs.first)
            try await fixture.waitUntilLoaded(tab)
            try await eventuallyOnMain(timeout: .seconds(5), "selected") { tab.selection.selectedIDs == [ItemID(url: file)] }
        }

        @Test func searchInMacExplorerSearchesTheText() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let window = try await fixture.openWindow(at: fixture.home.appending(component: "Documents", directoryHint: .isDirectory))
            fixture.app.openRouter.frontmostWindowOnActiveSpace = { window }
            let entry = ExternalEntryPoints(app: fixture.app)
            var error: NSString?
            let board = pasteboard(text: "quarterly budget")
            defer { board.releaseGlobally() }
            entry.services.searchInMacExplorer(board, userData: nil, error: &error)
            await entry.requests.waitUntilIdle()
            #expect(window.tabs.count == 2)
            guard case .search(let request)? = window.activeTab?.location else {
                Issue.record("expected a search tab")
                return
            }
            #expect(request.query == "quarterly budget")
        }

        @Test func anEmptyPasteboardReportsAnError() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let entry = ExternalEntryPoints(app: fixture.app)
            var error: NSString?
            let board = pasteboard()
            defer { board.releaseGlobally() }
            entry.services.revealInMacExplorer(board, userData: nil, error: &error)
            #expect(error != nil)
        }

        @Test func pathsAreReadFromText() {
            let urls = ServicesProvider.paths(in: "/Users/alex/a.txt\n  'file with spaces'\nfile:///Users/alex/b/\n\"/Volumes/Data\"\nrelative/path")
            #expect(urls.map(\.path) == ["/Users/alex/a.txt", "/Users/alex/b", "/Volumes/Data"])
        }
    }

    /// The Dock menu (TAB-051).
    @Suite(.timeLimit(.minutes(2))) struct DockMenuE2ETests {
        @Test func theDockMenuFollowsTheLayout() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let dock = try #require(fixture.environment.dockMenu)
            await dock.refresh()?.value
            let menu = LocalizationOverride.withLanguage("de") { dock.makeMenu() }
            let commands = menu.items.compactMap { ($0.representedObject as? MenuItemCommand)?.command }
            #expect(commands == [.goPinnedFolders, .goFrequentFolders, .fileNewWindow, .tabNew, .windowGatherWindows, .windowCloseAll])
            #expect(menu.items.first?.submenu?.items.map(\.title) == ["Desktop", "Downloads", "Documents"])
            #expect(menu.items.first { ($0.representedObject as? MenuItemCommand)?.command == .windowCloseAll }?.isEnabled == false)
            #expect(menu.items.first { ($0.representedObject as? MenuItemCommand)?.command == .fileNewWindow }?.title == "Neues Fenster")
        }

        @Test func frequentFoldersAreAbsentWithoutTheirPrivacySetting() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try await fixture.set(AppSettings.Keys.privacyShowFrequentFolders, false)
            let menu = try #require(fixture.environment.dockMenu).makeMenu()
            #expect(!menu.items.contains { ($0.representedObject as? MenuItemCommand)?.command == .goFrequentFolders })
        }

        @Test func choosingAPinnedFolderRoutesLikeAnExternalOpen() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let dock = try #require(fixture.environment.dockMenu)
            await dock.refresh()?.value
            let menu = dock.makeMenu()
            let downloads = try #require(menu.items.first?.submenu?.items.first { $0.title == "Downloads" })
            let command = try #require(downloads.representedObject as? MenuItemCommand)
            await dock.perform(command)?.value
            #expect(fixture.app.allTabs.first?.location.folderURL?.lastPathComponent == "Downloads")
        }

        @Test func newTabWithoutAWindowOpensAWindow() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let dock = try #require(fixture.environment.dockMenu)
            await dock.perform(MenuItemCommand(command: .tabNew))?.value
            #expect(fixture.app.windows.count == 1)
        }
    }
}
