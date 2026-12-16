import AppKit
import ExplorerBrowserUI
import ExplorerChromeUI
import ExplorerCore
import ExplorerDialogsUI
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// Names with a colon on disk (NAV-G002, NAV-G003): every name surface shows the display form
    /// with `/` (`AC:DC.txt` → `AC/DC.txt`), every path surface the POSIX form with `:`.
    @Suite(.timeLimit(.minutes(2))) struct ColonNamesE2ETests {
        /// The display form of `AC:DC.txt`.
        static let displayName = "AC/DC.txt"

        /// Opens the window on Documents with the colon fixtures listed.
        func documentsWindow(_ fixture: AppTestFixture) async throws -> (window: WindowModel, tab: TabModel, file: URL) {
            let file = try fixture.file("Documents/AC:DC.txt", contents: "rock")
            try fixture.file("Documents/AC-DC.txt")
            try fixture.file("Documents/ACDC.txt")
            let (window, tab) = try await fixture.openKeyWindow(at: fixture.home.appending(component: "Documents", directoryHint: .isDirectory))
            try await eventuallyOnMain(timeout: .seconds(5), "the fixtures are listed") { tab.listedNames.count == 3 }
            return (window, tab, file)
        }

        @Test func theNameColumnSortOrderAndAccessibilityUseTheDisplayForm() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let (_, tab, file) = try await documentsWindow(fixture)
            tab.updateView { $0.sort = [ExplorerCore.SortDescriptor(key: .name, ascending: true)] }
            let item = try #require(tab.contents.snapshot.items.first { $0.url.lastPathComponent == "AC:DC.txt" })
            #expect(item.displayName == Self.displayName, "the Name column shows the slash")
            // Sorting by name orders the display strings like localizedStandardCompare.
            let expected = ["AC-DC.txt", Self.displayName, "ACDC.txt"].sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            try await eventuallyOnMain(timeout: .seconds(5), "sorted by display name") {
                tab.contents.snapshot.items.map(\.displayName) == expected
            }
            // The item's accessibility label names it in the display form.
            let browser = try #require(fixture.environment.browserEnvironment.viewCache.cachedController(for: tab.id))
            try await eventuallyOnMain(timeout: .seconds(5), "the item has an accessibility element") {
                browser.accessibilityElement(for: item.id) != nil
            }
            let element = try #require(browser.accessibilityElement(for: item.id) as? NSObject)
            let label = (element as? any NSAccessibilityProtocol)?.accessibilityLabel() ?? ""
            #expect(label.hasPrefix(Self.displayName), "accessibility label \(label)")
            #expect(!label.contains("AC:DC"))
            _ = file
        }

        @Test func quickLookPropertiesAndAutoSuggestUseTheDisplayForm() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let (window, tab, file) = try await documentsWindow(fixture)
            let item = try #require(tab.contents.snapshot.items.first { $0.url.lastPathComponent == "AC:DC.txt" })
            // Quick Look title.
            let preview = await fixture.app.quickLook.item(for: item, in: tab.location)
            #expect(preview.title == Self.displayName)
            // Properties title ("AC/DC.txt Properties").
            let properties = PropertiesModel(request: PropertiesRequest(items: [file], tab: .general), app: fixture.app,
                                             dataSource: LivePropertiesDataSource(fileSystem: fixture.app.services.fileSystem,
                                                                                  sizes: fixture.environment.folderSizes.calculator,
                                                                                  versions: fixture.environment.fileVersions,
                                                                                  administrator: VettedAdministratorCommands()),
                                             environment: fixture.environment.dialogEnvironment, host: RecordingDialogHost())
            await properties.load()
            let english = LocalizationOverride.withLanguage("en") { properties.title }
            #expect(english == "\(Self.displayName) Properties")
            #expect(LocalizationOverride.withLanguage("de") { properties.title }.contains(Self.displayName))
            // AutoSuggest: typing the folder path and "AC" lists the file in the display form.
            let editor = try await AddressBarE2ETests.beginEditing(in: window, fixture: fixture)
            editor.selectAll(nil)
            editor.insertText(file.deletingLastPathComponent().path + "/AC", replacementRange: editor.selectedRange())
            func suggestionTexts() -> [String] {
                // The suggestion panel is a child of the window (hidden while the test host is
                // inactive: it hides on deactivation).
                NSApp.windows.filter { $0 !== editor.window && $0.parent === editor.window }.flatMap { panel in
                    panel.contentView.map { Self.texts(in: $0) } ?? []
                }
            }
            // A row reads "<name>  <path>": the name in the display form, the path in the POSIX form.
            func rowTitles() -> [String] { suggestionTexts().map { $0.components(separatedBy: "  ").first ?? $0 } }
            try await eventuallyOnMain(timeout: .seconds(5), "the suggestion list shows the item") { rowTitles().contains(Self.displayName) }
            #expect(!rowTitles().contains { $0.contains("AC:DC") }, "no suggestion title shows the colon")
            #expect(suggestionTexts().contains { $0.hasPrefix(Self.displayName) && $0.hasSuffix("/AC:DC.txt") }, "its path keeps the colon")
        }

        /// The texts of the labels and table cells below a view (suggestion rows).
        static func texts(in view: NSView) -> [String] {
            var result: [String] = []
            if let field = view as? NSTextField, !field.stringValue.isEmpty { result.append(field.stringValue) }
            if let table = view as? NSTableView {
                for row in 0..<table.numberOfRows {
                    for column in 0..<table.numberOfColumns {
                        if let cell = table.view(atColumn: column, row: row, makeIfNecessary: true) { result += texts(in: cell) }
                    }
                }
            }
            for child in view.subviews where !(view is NSTableView) { result += texts(in: child) }
            return result
        }

        /// The tab title, the window title and the Undo title after a rename show the slash.
        @Test func titlesAndTheUndoMenuUseTheDisplayForm() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            let folder = try fixture.folder("Documents/Titles/AC:DC.txt")
            let (window, tab) = try await fixture.openKeyWindow(at: folder)
            try await eventuallyOnMain(timeout: .seconds(5), "the tab title") { tab.titleInfo.baseTitle == Self.displayName }
            let nsWindow = try #require(try fixture.assembly(of: window).window)
            try await eventuallyOnMain(timeout: .seconds(5), "the window title") { nsWindow.title == Self.displayName }
            let segment = try #require(BreadcrumbModel(location: tab.location, context: fixture.app.breadcrumbContext).segments.last)
            #expect(segment.title == Self.displayName)
            #expect(segment.posixPath?.hasSuffix("/AC:DC.txt") == true, "the tooltip keeps the POSIX name")
            // Rename "draft.txt" to "AC/DC 2.txt" (typed with a slash): on disk the colon, in the
            // Undo menu the slash.
            let documents = fixture.home.appending(component: "Documents", directoryHint: .isDirectory)
            let draft = try fixture.file("Documents/draft.txt")
            _ = await tab.navigate(to: .appFolder(documents))
            try await fixture.waitUntilLoaded(tab)
            try await fixture.select([draft], in: tab)
            try await fixture.focusItemList(of: tab)
            _ = await fixture.environment.menuTarget.perform(.fileRename)?.value
            try await fixture.waitForInlineEditor(in: window)
            try fixture.typeAndCommit("AC/DC 2.txt", in: window)
            try await eventuallyOnMain(timeout: .seconds(10), "renamed on disk") { fixture.namesOnDisk(in: documents).contains("AC:DC 2.txt") }
            try await fixture.waitForOperations()
            try await eventuallyOnMain(timeout: .seconds(5), "the rename can be undone") { fixture.app.undo.canUndo }
            let undoTitle = fixture.app.undo.undoMenuTitle
            #expect(!undoTitle.contains("AC:DC"), "Undo title \(undoTitle)")
            #expect(undoTitle.contains("AC/DC 2.txt"), "the Undo title names the new display name: \(undoTitle)")
            let builder = try #require(fixture.menuBuilder)
            let undoItem = try #require(builder.items(for: .editUndo).first)
            _ = fixture.environment.menuTarget.validateMenuItem(undoItem)
            #expect(!undoItem.title.contains("AC:DC"), "Edit ▸ \(undoItem.title)")
            #expect(undoItem.title.contains("AC/DC 2.txt"), "Edit ▸ \(undoItem.title)")
        }

        /// The item named ":" is shown as "/" with its POSIX path as the tooltip.
        @Test func anItemNamedColonIsShownAsSlash() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let colon = try fixture.folder("Documents/:")
            let (_, tab) = try await fixture.openKeyWindow(at: colon.deletingLastPathComponent())
            try await eventuallyOnMain(timeout: .seconds(5), "the item is listed") { tab.listedNames.contains(":") }
            let item = try #require(tab.contents.snapshot.items.first { $0.name == ":" })
            #expect(item.displayName == "/")
            _ = await tab.navigate(to: .appFolder(colon))
            try await fixture.waitUntilLoaded(tab)
            let segment = try #require(BreadcrumbModel(location: tab.location, context: fixture.app.breadcrumbContext).segments.last)
            #expect(segment.title == "/")
            #expect(segment.posixPath == colon.path(percentEncoded: false).replacingOccurrences(of: "/$", with: "", options: .regularExpression))
            #expect(tab.titleInfo.toolTip.hasSuffix("/:"), "the tab tooltip names the POSIX path")
        }

        /// NAV-G003: Copy as Path, the edit text, the full-path title and the tab tooltip keep the
        /// colon; Copy Address writes a file URL and the path.
        @Test func pathSurfacesKeepTheColon() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let folder = try fixture.folder("Documents/Q1:Q2 Folder")
            let inside = try fixture.file("Documents/Q1:Q2 Folder/in:side.md")
            let (window, tab) = try await fixture.openKeyWindow(at: folder)
            let folderPath = folder.path(percentEncoded: false).replacingOccurrences(of: "/$", with: "", options: .regularExpression)
            #expect(fixture.app.editText(for: tab.location) == folderPath, "edit mode shows …/Q1:Q2 Folder")
            #expect(tab.titleInfo.toolTip.contains(folderPath), "the tab tooltip's path line")
            #expect(tab.titleInfo.baseTitle == "Q1/Q2 Folder", "the title uses the display form")
            try await fixture.set(AppSettings.Keys.viewFullPathInTitle, true)
            try await eventuallyOnMain(timeout: .seconds(5), "the full-path title") { tab.titleInfo.baseTitle == folderPath }
            let nsWindow = try #require(try fixture.assembly(of: window).window)
            try await eventuallyOnMain(timeout: .seconds(5), "the window shows the full path") { nsWindow.title == folderPath }
            // Copy as Path.
            try await fixture.select([inside], in: tab)
            _ = await fixture.environment.menuTarget.perform(.editCopyAsPath)?.value
            let pasteboard = fixture.pasteboard.pasteboard
            try await eventuallyOnMain(timeout: .seconds(5), "the path is on the pasteboard") { pasteboard.string(forType: .string) != nil }
            let insidePath = inside.path(percentEncoded: false)
            #expect(pasteboard.string(forType: .string) == "\"\(insidePath)\"")
            #expect(insidePath.hasSuffix("/Q1:Q2 Folder/in:side.md"))
            // Copy Address.
            tab.selection.setSelection([])
            _ = await fixture.environment.menuTarget.perform(.addressCopyAddress)?.value
            try await eventuallyOnMain(timeout: .seconds(5), "the address is on the pasteboard") {
                pasteboard.string(forType: .fileURL) != nil && pasteboard.string(forType: .string) == folderPath
            }
            let url = try #require(pasteboard.string(forType: .fileURL).flatMap(URL.init(string:)))
            #expect(url.path(percentEncoded: false).replacingOccurrences(of: "/$", with: "", options: .regularExpression) == folderPath)
        }
    }

    /// NAV-G007: the shared colon-name fixture (ExplorerTestSupport's `ColonNameFixture`, built with
    /// POSIX calls in a temporary folder) across the app's surfaces: every name in its display
    /// form (NFC and NFD `Café:Menü.txt`, `Reports: 2025/Summary: Final.pdf`, `Notes: v2.rtf` with
    /// its hidden extension), type-ahead with a typed colon, typed paths in both forms, search for
    /// both forms and a copy next to the original.
    @Suite(.timeLimit(.minutes(2))) struct ColonNameFixtureE2ETests {
        /// A window on the fixture's root, its folders listed.
        static func window(on fixture: ColonNameFixture, _ app: AppTestFixture, at relative: String? = nil) async throws -> (WindowModel, TabModel) {
            let folder = URL(filePath: relative.map(fixture.path) ?? fixture.root.path, directoryHint: .isDirectory)
            let (window, tab) = try await app.openKeyWindow(at: folder)
            try await app.waitUntilLoaded(tab)
            return (window, tab)
        }

        /// The listed item with a POSIX name.
        static func item(_ name: String, in tab: TabModel) -> FileItem? {
            tab.contents.snapshot.items.first { $0.name == name }
        }

        @Test func everyFixtureNameIsShownInItsDisplayForm() async throws {
            let app = try await AppTestFixture.make()
            defer { app.tearDown() }
            try await app.set(AppSettings.Keys.viewShowFileNameExtensions, true)
            let fixture = try ColonNameFixture()
            let (_, tab) = try await Self.window(on: fixture, app)
            let expected = [
                "AC:DC.txt": "AC/DC.txt", "Q1:Q2 Folder": "Q1/Q2 Folder", ":leading.txt": "/leading.txt", "trailing:": "trailing/", "a::b.txt": "a//b.txt",
                ":": "/", "12:30 Meeting.md": "12/30 Meeting.md", "Ratio 16:9.png": "Ratio 16/9.png", "Reports: 2025": "Reports/ 2025",
            ]
            try await eventuallyOnMain(timeout: .seconds(5), "the fixture is listed") { expected.keys.allSatisfy { Self.item($0, in: tab) != nil } }
            for (name, display) in expected {
                #expect(Self.item(name, in: tab)?.displayName == display, "\(name) is shown as \(display)")
            }
            #expect(!tab.contents.snapshot.items.contains { $0.displayName.contains(":") }, "no name shows a colon")
            // Notes: v2.rtf carries Finder's "Hide extension" bit: its name is shown without
            // ".rtf" unless every extension is shown.
            let notes = try #require(Self.item(ColonNameFixture.hiddenExtensionFile, in: tab))
            #expect(notes.flags.contains(.extensionHidden), "the fixture's hidden-extension bit is read")
            #expect(notes.displayName == "Notes/ v2.rtf")
            #expect(DisplayNameFormatter(showsExtensions: false).displayName(for: notes) == "Notes/ v2", "the hidden extension stays hidden")
            #expect(DisplayNameFormatter(showsExtensions: true).displayName(for: notes) == "Notes/ v2.rtf")
            // Sorting by name orders the display strings.
            tab.updateView { $0.sort = [ExplorerCore.SortDescriptor(key: .name, ascending: true)] }
            await tab.contents.waitForArrangement()
            let files = tab.contents.snapshot.items.filter { !$0.isFolderLike }.map(\.displayName)
            #expect(files == files.sorted { $0.localizedStandardCompare($1) == .orderedAscending }, "display-string order: \(files)")
            // Inside folders: the nested colon names, and the precomposed and the decomposed
            // Café/Menü.txt both shown alike, each keeping its stored form.
            _ = await tab.navigate(to: .appFolder(URL(filePath: fixture.path("Reports: 2025"), directoryHint: .isDirectory)))
            try await app.waitUntilLoaded(tab)
            #expect(Self.item("Summary: Final.pdf", in: tab)?.displayName == "Summary/ Final.pdf")
            #expect(tab.titleInfo.baseTitle == "Reports/ 2025")
            for (folder, stored) in [("nfc", ColonNameFixture.precomposedName), ("nfd", ColonNameFixture.decomposedName)] {
                _ = await tab.navigate(to: .appFolder(URL(filePath: fixture.path(folder), directoryHint: .isDirectory)))
                try await app.waitUntilLoaded(tab)
                let item = try #require(tab.contents.snapshot.items.first, "\(folder) lists its file")
                #expect(item.displayName.precomposedStringWithCanonicalMapping == "Café/Menü.txt", "\(folder): \(item.displayName)")
                #expect(Array(item.name.unicodeScalars) == Array(stored.unicodeScalars), "\(folder) keeps the stored form")
            }
        }

        /// Type-ahead `AC:` selects `AC/DC.txt` (a typed colon matches the slash of the display
        /// form).
        @Test func typeAheadWithAColonSelectsTheSlashName() async throws {
            let app = try await AppTestFixture.make()
            defer { app.tearDown() }
            let fixture = try ColonNameFixture()
            let (window, tab) = try await Self.window(on: fixture, app)
            try await eventuallyOnMain(timeout: .seconds(5), "AC/DC.txt is listed") { Self.item("AC:DC.txt", in: tab) != nil }
            try await app.focusItemList(of: tab)
            for (character, keyCode, modifiers) in [("A", UInt16(0), NSEvent.ModifierFlags.shift), ("C", 8, .shift), (":", 41, .shift)] {
                try app.pressInWindow(character, keyCode: keyCode, modifiers: modifiers, in: window)
            }
            try await eventuallyOnMain(timeout: .seconds(5), "type-ahead selects AC/DC.txt") { tab.selection.focusedItem?.name == "AC:DC.txt" }
            #expect(tab.selection.selectedItems.map(\.displayName) == ["AC/DC.txt"])
        }

        /// A typed `…/Q1:Q2 Folder` navigates; `…/Q1/Q2 Folder` (the display form as a path) is not
        /// a path and shows the can't-find alert with a "Go to “Q1/Q2 Folder”" suggestion.
        @Test func typedPathsUseThePOSIXForm() async throws {
            let app = try await AppTestFixture.make()
            defer { app.tearDown() }
            let fixture = try ColonNameFixture()
            let (window, tab) = try await Self.window(on: fixture, app)
            try await AddressBarE2ETests.type(fixture.path("Q1:Q2 Folder"), in: window, fixture: app)
            try await eventuallyOnMain(timeout: .seconds(5), "the typed POSIX path navigates") {
                tab.location.folderURL?.lastPathComponent == "Q1:Q2 Folder"
            }
            try await app.waitUntilLoaded(tab)
            #expect(Self.item("in:side.md", in: tab)?.displayName == "in/side.md")
            _ = await tab.navigate(to: .appFolder(fixture.root))
            try await app.waitUntilLoaded(tab)
            try await AddressBarE2ETests.type(fixture.root.path + "/Q1/Q2 Folder", in: window, fixture: app)
            try await eventuallyOnMain(timeout: .seconds(5), "the display form is not a path") { app.dialogs.callNames.contains("showCantFind") }
            let notFound = app.dialogs.calls.compactMap { call -> AddressResolution.NotFound? in
                if case .showCantFind(let notFound) = call { notFound } else { nil }
            }.last
            // NAV-G007: the can't-find alert offers the folder the display form names.
            #expect(notFound?.suggestion?.displayName == "Q1/Q2 Folder", "the alert offers Go to “Q1/Q2 Folder”: \(String(describing: notFound))")
            #expect(tab.location.folderURL?.standardizedFileURL.path == fixture.root.standardizedFileURL.path, "the tab stays")
        }

        /// A search for `AC/DC` and one for `AC:DC` both find `AC/DC.txt`.
        @Test func searchFindsTheNameInBothForms() async throws {
            let app = try await AppTestFixture.make()
            defer { app.tearDown() }
            let fixture = try ColonNameFixture()
            for query in ["AC/DC", "AC:DC"] {
                let (_, tab) = try await Self.window(on: fixture, app)
                await tab.search.search(query, commit: true)
                try await eventuallyOnMain(timeout: .seconds(20), "\(query) finds AC/DC.txt") {
                    tab.contents.snapshot.items.contains { $0.name == "AC:DC.txt" }
                }
                #expect(tab.contents.snapshot.items.first { $0.name == "AC:DC.txt" }?.displayName == "AC/DC.txt", "\(query): the hit shows the display form")
            }
        }

        /// ⌘C and ⌘V of `AC/DC.txt` in its own folder: on disk `AC:DC - Copy.txt`, shown
        /// `AC/DC - Copy.txt`.
        @Test func aCopyNextToTheOriginalKeepsTheColonOnDisk() async throws {
            let app = try await AppTestFixture.make()
            defer { app.tearDown() }
            let fixture = try ColonNameFixture()
            try app.prepareKeyboard()
            let (window, tab) = try await Self.window(on: fixture, app)
            try await app.select([fixture.url("AC:DC.txt")], in: tab)
            try await app.focusItemList(of: tab)
            try await app.press("c", keyCode: KeyCode.c, modifiers: .command, in: window)
            try await app.press("v", keyCode: KeyCode.v, modifiers: .command, in: window)
            try await app.waitForOperations()
            // "AC:DC - Copy.txt" („AC:DC - Kopie.txt“ in German).
            func copies() -> [String] { app.namesOnDisk(in: fixture.root).filter { $0.hasPrefix("AC:DC ") && $0.hasSuffix(".txt") } }
            try await eventuallyOnMain(timeout: .seconds(10), "the copy is on disk") { copies().count == 1 }
            let copyName = try #require(copies().first)
            #expect(copyName == "AC:DC - Copy.txt" || copyName == "AC:DC - Kopie.txt", "the copy's POSIX name keeps the colon: \(copyName)")
            try await eventuallyOnMain(timeout: .seconds(5), "the copy is listed") { Self.item(copyName, in: tab) != nil }
            #expect(Self.item(copyName, in: tab)?.displayName == FileNameCodec.display(fromPOSIX: copyName))
            #expect(Self.item(copyName, in: tab)?.displayName.hasPrefix("AC/DC") == true)
        }
    }

    /// NAV-003: the breadcrumb shows the localized names of system folders in the app's language
    /// while edit mode shows the POSIX path. Checked in this process (whatever language the host
    /// runs in) and in child processes of the app launched with `-AppleLanguages (de)` and `(en)`.
    @Suite(.timeLimit(.minutes(2))) struct LocalizedFolderNamesE2ETests {
        /// The system's localized name of a standard folder in a language (Finder's table).
        static func systemName(_ name: String, language: String) -> String? {
            let table = URL(fileURLWithPath: "/System/Library/CoreServices/SystemFolderLocalizations/\(language).lproj/SystemFolderLocalizations.strings")
            return (NSDictionary(contentsOf: table) as? [String: String])?[name]
        }

        @Test func theSystemTablesNameApplicationsProgramme() {
            #expect(Self.systemName("Applications", language: "de") == "Programme")
            #expect(Self.systemName("Applications", language: "en") == "Applications")
        }

        @Test func theBreadcrumbOfApplicationsFollowsTheProcessLanguage() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let applications = URL(fileURLWithPath: "/Applications", isDirectory: true)
            let window = await fixture.app.openWindow(at: .appFolder(applications))
            let tab = try #require(window.activeTab)
            let language = Bundle.main.preferredLocalizations.first.map { String($0.prefix(2)) } ?? "en"
            let expected = try #require(Self.systemName("Applications", language: language) ?? Self.systemName("Applications", language: "en"))
            try await eventuallyOnMain(timeout: .seconds(5), "the localized name arrives") {
                BreadcrumbModel(location: tab.location, context: fixture.app.breadcrumbContext).segments.last?.title == expected
            }
            #expect(fixture.app.editText(for: tab.location) == "/Applications", "edit mode shows the POSIX path")
            try await eventuallyOnMain(timeout: .seconds(5), "the tab title") { tab.titleInfo.baseTitle == expected }
        }

        /// The texts a child process of the app writes in the snapshot mode for /Applications.
        static func childTexts(language: String) async throws -> SnapshotTexts {
            try await snapshotTexts(arguments: [LaunchArguments.snapshotLocation, "/Applications", LaunchArguments.snapshotName, "applications",
                                                "-AppleLanguages", "(\(language))"], name: "applications")
        }

        /// Runs the app in the snapshot mode (temporary stores, no user data, then it quits) and
        /// returns the texts it wrote as `<name>.json`.
        static func snapshotTexts(arguments: [String], name: String) async throws -> SnapshotTexts {
            let output = try TemporaryDirectory(prefix: "MacExplorerChild")
            let process = Process()
            process.executableURL = Bundle.main.executableURL
            process.arguments = [LaunchArguments.snapshot, output.url.path] + arguments
            // Not a test host: no XCTest or injection variables.
            var environment = ProcessInfo.processInfo.environment.filter { key, _ in !key.hasPrefix("XC") && !key.hasPrefix("DYLD_") && !key.hasPrefix("__XC") }
            environment["LLVM_PROFILE_FILE"] = "/dev/null"
            process.environment = environment
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try process.run()
            let status = await awaitChildExit(process)
            #expect(status == 0, "the snapshot child ended normally")
            let data = try Data(contentsOf: output.url.appending(component: name + ".json"))
            return try JSONDecoder().decode(SnapshotTexts.self, from: data)
        }

        @Test(arguments: [("de", "Programme"), ("en", "Applications")])
        func aLaunchInALanguageShowsItsName(language: String, name: String) async throws {
            let texts = try await Self.childTexts(language: language)
            #expect(texts.breadcrumb.last == name, "\(language): \(texts.breadcrumb)")
            #expect(texts.editText == "/Applications")
            #expect(texts.tabTitle == name)
        }
    }
}
