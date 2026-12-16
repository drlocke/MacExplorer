import AppIntents
import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// The App Intents and App Shortcuts (DEV-195, SRCH-093, MAC-G061, MAC-G082, SEARCH-G007): each
    /// intent acts on the app model like the matching external request; titles, descriptions,
    /// parameters and phrases exist in English and German.
    @Suite(.timeLimit(.minutes(2))) struct AppIntentsE2ETests {
        /// A fixture served by the app delegate (the intents find the model there).
        func fixture() async throws -> AppTestFixture {
            let fixture = try await AppTestFixture.make()
            try fixture.adoptInDelegate()
            return fixture
        }

        func file(_ url: URL) -> IntentFile { IntentFile(fileURL: url, filename: url.lastPathComponent) }

        @Test func openFolderOpensTheFolderInATab() async throws {
            let fixture = try await fixture()
            defer { fixture.tearDown() }
            let projects = try fixture.folder("Documents/Projects")
            let window = try await fixture.openWindow(at: fixture.home)
            try fixture.makeFront(window)
            let intent = OpenFolderIntent()
            intent.folder = file(projects)
            _ = try await intent.perform()
            try await eventuallyOnMain(timeout: .seconds(5), "a tab shows the folder") {
                window.tabs.contains { $0.location.folderURL?.standardizedFileURL.path == projects.standardizedFileURL.path }
            }
            let missing = OpenFolderIntent()
            missing.folder = file(fixture.home.appending(component: "Nowhere", directoryHint: .isDirectory))
            await #expect(throws: IntentFailure.self) { _ = try await missing.perform() }
        }

        @Test func revealFileSelectsTheItemInItsFolder() async throws {
            let fixture = try await fixture()
            defer { fixture.tearDown() }
            let report = try fixture.file("Documents/report.txt")
            _ = try await fixture.openWindow(at: fixture.home)
            let intent = RevealFileIntent()
            intent.file = file(report)
            _ = try await intent.perform()
            try await eventuallyOnMain(timeout: .seconds(5), "the folder shows the item selected") {
                fixture.app.windows.flatMap(\.tabs).contains { tab in
                    tab.location.folderURL?.lastPathComponent == "Documents" && tab.selection.selectedItems.map(\.name) == ["report.txt"]
                }
            }
        }

        @Test func newWindowOpensAWindowAtTheFolder() async throws {
            let fixture = try await fixture()
            defer { fixture.tearDown() }
            let downloads = fixture.home.appending(component: "Downloads", directoryHint: .isDirectory)
            let before = fixture.app.windows.count
            let intent = NewWindowIntent()
            intent.folder = file(downloads)
            _ = try await intent.perform()
            #expect(fixture.app.windows.count == before + 1)
            #expect(fixture.app.windows.last?.activeTab?.location.folderURL?.lastPathComponent == "Downloads")
            _ = try await NewWindowIntent().perform()
            #expect(fixture.app.windows.count == before + 2, "without a folder the window opens at the start location")
        }

        @Test func searchFilesOpensASearchOfTheFolder() async throws {
            let fixture = try await fixture()
            defer { fixture.tearDown() }
            let documents = fixture.home.appending(component: "Documents", directoryHint: .isDirectory)
            try fixture.file("Documents/invoice 2026.txt")
            let window = try await fixture.openWindow(at: fixture.home)
            _ = try await SearchFilesIntent(query: "invoice", folder: documents).perform()
            let tab = try #require(window.activeTab)
            guard case .search(let request) = tab.location else {
                Issue.record("the new tab shows a search, not \(tab.location)")
                return
            }
            #expect(request.scope.folderURL?.lastPathComponent == "Documents")
            #expect(window.tabs.count == 2, "the search opens in a new tab of the front window")
            _ = try await SearchFilesIntent(query: "   ", folder: nil).perform()
            #expect(window.tabs.count == 2, "an empty query does nothing")
        }

        @Test func showItemsWithTagOpensTheTagView() async throws {
            let fixture = try await fixture()
            defer { fixture.tearDown() }
            let window = try await fixture.openWindow(at: fixture.home)
            let intent = ShowItemsWithTagIntent()
            intent.tag = "Finance"
            _ = try await intent.perform()
            try await eventuallyOnMain(timeout: .seconds(5), "a tab shows the tag") {
                fixture.app.windows.flatMap(\.tabs).contains { tab in
                    if case .tag(let tag) = tab.location { return tag.name == "Finance" }
                    return false
                }
            }
            _ = window
        }

        /// MAC-G061: the selection and the folder of the front window come back as files.
        @Test func theFrontWindowsSelectionAndFolderAreReturned() async throws {
            let fixture = try await fixture()
            defer { fixture.tearDown() }
            let one = try fixture.file("Documents/one.txt")
            let two = try fixture.file("Documents/two.txt")
            let (window, tab) = try await fixture.openKeyWindow(at: fixture.home.appending(component: "Documents", directoryHint: .isDirectory))
            try await fixture.select([one, two], in: tab)
            #expect(IntentRunner.frontWindow(of: fixture.app) === window)
            #expect(IntentRunner.selectedItems(in: fixture.app).map(\.lastPathComponent) == ["one.txt", "two.txt"])
            #expect(IntentRunner.currentFolder(in: fixture.app)?.lastPathComponent == "Documents")
            _ = try await GetSelectedItemsIntent().perform()
            _ = try await GetCurrentFolderIntent().perform()
            _ = await tab.navigate(to: .home)
            #expect(IntentRunner.currentFolder(in: fixture.app) == nil, "Home is no folder")
            await #expect(throws: IntentFailure.self) { _ = try await GetCurrentFolderIntent().perform() }
        }

        /// MAC-G061: ⌘C on two files puts two `public.file-url` items and the legacy
        /// `NSFilenamesPboardType` path list on the pasteboard, which launchers read.
        @Test func copyingTwoFilesWritesFileURLsAndAPathList() async throws {
            let fixture = try await fixture()
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            let one = try fixture.file("Documents/one.txt")
            let two = try fixture.file("Documents/two.txt")
            let (window, tab) = try await fixture.openKeyWindow(at: fixture.home.appending(component: "Documents", directoryHint: .isDirectory))
            try await fixture.select([one, two], in: tab)
            try await fixture.focusItemList(of: tab)
            try await fixture.press("c", keyCode: KeyCode.c, modifiers: .command, in: window)
            let pasteboard = fixture.pasteboard.pasteboard
            func fileURLs() -> [URL] {
                (pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
            }
            try await eventuallyOnMain(timeout: .seconds(5), "the files are on the pasteboard") { fileURLs().count == 2 }
            #expect(fileURLs().map(\.lastPathComponent) == ["one.txt", "two.txt"])
            let fileItems = (pasteboard.pasteboardItems ?? []).filter { $0.types.contains(.fileURL) }
            #expect(fileItems.count == 2, "one public.file-url item per file")
            let paths = pasteboard.propertyList(forType: NSPasteboard.PasteboardType("NSFilenamesPboardType")) as? [String]
            #expect(paths?.map { ($0 as NSString).lastPathComponent } == ["one.txt", "two.txt"], "the legacy path list")
        }

        /// MAC-G082: every intent text has an English and a German value, and the intents use
        /// exactly the declared keys.
        @Test func intentTextsAreLocalized() throws {
            let titles: [LocalizedStringResource] = [OpenFolderIntent.title, RevealFileIntent.title, NewWindowIntent.title, SearchFilesIntent.title,
                                                     ShowItemsWithTagIntent.title, GetSelectedItemsIntent.title, GetCurrentFolderIntent.title]
            for title in titles { #expect(AppIntentStrings.keys.contains(title.key), "\(title.key) is declared") }
            for failure in [IntentFailure.notReady, .noFolder, .itemNotFound] {
                #expect(AppIntentStrings.keys.contains(failure.localizedStringResource.key))
            }
            let english = try strings(language: "en")
            let german = try strings(language: "de")
            for key in AppIntentStrings.keys {
                let en = try #require(english[key], "en \(key)")
                let de = try #require(german[key], "de \(key)")
                #expect(!en.isEmpty && !de.isEmpty)
                if key != "intent.showTag.tag" { #expect(en != de, "\(key) is translated") }
            }
            #expect(german["intent.getSelectedItems.title"] == "Ausgewählte Objekte abrufen")
            #expect(german["intent.getCurrentFolder.title"] == "Aktuellen Ordner abrufen")
        }

        /// MAC-G082: every App Shortcut phrase exists in English and German and names the app.
        @Test func appShortcutPhrasesNameTheAppInBothLanguages() throws {
            let catalog = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .appending(components: "App", "Resources", "AppShortcuts.xcstrings")
            let data = try Data(contentsOf: catalog)
            let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
            let strings = try #require(json["strings"] as? [String: [String: Any]])
            #expect(strings.count >= 5)
            for (phrase, entry) in strings {
                #expect(phrase.contains("${applicationName}"), "\(phrase) names the app")
                let localizations = try #require(entry["localizations"] as? [String: [String: Any]])
                for language in ["en", "de"] {
                    let set = try #require(localizations[language]?["stringSet"] as? [String: Any], "\(phrase) has \(language) phrases")
                    #expect(set["state"] as? String == "translated")
                    let values = try #require(set["values"] as? [String])
                    #expect(!values.isEmpty)
                    for value in values { #expect(value.contains("${applicationName}"), "\(language): \(value) names the app") }
                }
            }
        }

        /// The compiled `Localizable.strings` of a language in the app bundle.
        private func strings(language: String) throws -> [String: String] {
            let path = try #require(Bundle.main.path(forResource: "Localizable", ofType: "strings", inDirectory: nil, forLocalization: language))
            return try #require(NSDictionary(contentsOfFile: path) as? [String: String])
        }
    }
}
