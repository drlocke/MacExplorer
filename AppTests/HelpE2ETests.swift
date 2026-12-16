import AppKit
import ExplorerCommands
import ExplorerCore
import ExplorerDialogsUI
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// Help ▸ MacExplorer Help and the Help menu's topic search (MAC-G084, CMD-043, CMD-356). The
    /// help is English only (D-61); its generated parts follow the app language.
    @Suite(.timeLimit(.minutes(2))) struct HelpE2ETests {
        @Test func theBundleCarriesTheEnglishHelp() throws {
            let library = HelpLibrary.bundled
            #expect(HelpLibrary.languages == ["en"], "D-61: the in-app help is English only")
            let start = try #require(library.pageFile(HelpLibrary.startPage, language: "en"), "en start page")
            #expect(start.path.contains("/Help/en/"))
            let topics = library.topics(language: "en")
            #expect(Set(topics.map(\.id)).isSuperset(of: ["search-syntax", AppCommandPanels.HelpTopicID.comingFromWindows, AppCommandPanels.HelpTopicID.whatsNew]),
                    "every anchor the commands open is in the index")
            #expect(Set(topics.map(\.id)).count == topics.count, "topic identities are unique")
            for topic in topics {
                let url = try #require(library.url(for: topic, language: "en"))
                let html = try String(contentsOf: URL(fileURLWithPath: url.path), encoding: .utf8)
                if let anchor = topic.anchor { #expect(html.contains("id=\"\(anchor)\""), "\(topic.page) has the anchor \(anchor)") }
            }
            #expect(!FileManager.default.fileExists(atPath: library.root.appending(component: "de").path), "no second help language is bundled (D-61)")
        }

        /// Every page is accessible HTML (A11Y-G141): a language, a title, one top heading, alt
        /// text for every image, and links that reach existing pages and anchors.
        @Test func thePagesAreAccessibleAndTheirLinksResolve() throws {
            let pages = try HelpPages.load()
            #expect(pages.count >= 8)
            for (name, html) in pages {
                #expect(html.contains("<html lang=\"en\">"), "\(name) declares its language")
                #expect(html.contains("<title>"), "\(name) has a title")
                #expect(html.components(separatedBy: "<h1").count == 2, "\(name) has exactly one top heading")
                for image in HelpPages.matches(of: #"<img[^>]*>"#, in: html) {
                    #expect(image.contains("alt=\""), "\(name): \(image) has alt text")
                }
                for link in HelpPages.matches(of: #"href="([^"]+)""#, in: html, group: 1) where !link.hasPrefix("http") && !link.hasSuffix(".css") {
                    let parts = link.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
                    let target = parts[0].isEmpty ? name : parts[0]
                    let page = try #require(pages[target], "\(name) links to an existing page \(target)")
                    if parts.count == 2 { #expect(page.contains("id=\"\(parts[1])\""), "\(name) → \(link) reaches an anchor") }
                }
            }
        }

        /// MAC-G084: every anchor a "?" button of a Settings pane, a Properties tab or a dialog
        /// opens (ExplorerDialogsUI's `ContextHelp.allAnchors`) is a topic of the index, and its
        /// page has the anchor, so no button lands on the start page.
        @Test func everyContextHelpAnchorIsATopic() throws {
            let library = HelpLibrary.bundled
            let topics = library.topics(language: "en")
            let anchors = ContextHelp.allAnchors
            #expect(anchors.count >= 19, "Settings panes, Properties tabs and dialogs: \(anchors)")
            for anchor in anchors {
                let topic = try #require(topics.first { $0.id == anchor }, "the help has a topic for the “?” anchor \(anchor)")
                let url = try #require(library.url(forAnchor: anchor, language: "en"))
                #expect(url.lastPathComponent == topic.page + ".html")
                if let pageAnchor = topic.anchor {
                    #expect(url.fragment == pageAnchor, "\(anchor) opens its section")
                    let html = try String(contentsOf: URL(fileURLWithPath: url.path), encoding: .utf8)
                    #expect(html.contains("id=\"\(pageAnchor)\""), "\(topic.page).html has the section \(pageAnchor)")
                }
            }
            for tab in SettingsTab.allCases { #expect(anchors.contains(ContextHelp.anchor(for: tab)), "Settings ▸ \(tab.rawValue) has a topic") }
        }

        @Test func everyLanguageShowsTheEnglishHelp() {
            #expect(HelpLibrary.language(for: "de") == "en")
            #expect(HelpLibrary.language(for: "de-CH") == "en")
            #expect(HelpLibrary.language(for: "en-GB") == "en")
            #expect(HelpLibrary.language(for: "fr") == "en", "a French system shows English")
            #expect(HelpLibrary.language(for: nil) == "en")
            let library = HelpLibrary.bundled
            #expect(library.url(forAnchor: "search-syntax", language: "fr")?.path.contains("/Help/en/") == true)
        }

        @Test func anchorsOpenTheirTopicAndUnknownAnchorsTheStartPage() throws {
            let library = HelpLibrary.bundled
            let search = try #require(library.url(forAnchor: "search-syntax", language: "en"))
            #expect(search.fragment == "search-syntax")
            #expect(search.path.hasSuffix("/en/index.html"))
            let windows = try #require(library.url(forAnchor: AppCommandPanels.HelpTopicID.comingFromWindows, language: "en"))
            #expect(windows.path.hasSuffix("/en/windows.html"))
            #expect(windows.fragment == "coming-from-windows")
            let unknown = try #require(library.url(forAnchor: "no-such-topic", language: "en"))
            #expect(unknown.path.hasSuffix("/en/index.html"))
            let start = try #require(library.url(forAnchor: nil, language: "en"))
            #expect(start.fragment == nil)
        }

        /// ⌘? (Help ▸ MacExplorer Help) and the search options' syntax link reach the help window
        /// through the command layer.
        @Test func helpCommandsOpenTheHelpWindow() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let panels = fixture.environment.panels!
            #expect(fixture.app.dispatcher.state(of: .helpMacExplorerHelp, in: try #require(fixture.environment.menuTarget.context())).isEnabled)
            _ = await fixture.environment.menuTarget.perform(.helpMacExplorerHelp)?.value
            let help = try #require(panels.helpWindow)
            #expect(help.requestedURL?.lastPathComponent == "index.html")
            _ = await fixture.environment.menuTarget.perform(.helpComingFromWindows)?.value
            #expect(help.requestedURL?.fragment == AppCommandPanels.HelpTopicID.comingFromWindows)
            #expect(help.requestedURL?.lastPathComponent == "windows.html")
            _ = await fixture.environment.menuTarget.perform(.helpWhatsNew)?.value
            #expect(help.requestedURL?.fragment == AppCommandPanels.HelpTopicID.whatsNew)
            let german = LocalizationOverride.withLanguage("de") { () -> URL? in
                panels.showHelp(anchor: "search-syntax")
                return help.requestedURL
            }
            #expect(german?.path.contains("/Help/en/") == true, "the German app shows the English help (D-61)")
            #expect(help.generatedContent?() != nil, "the window fills the generated parts")
        }

        /// The Help menu's search field lists help topics by title and keyword; choosing one opens
        /// its page.
        @Test(arguments: [("quick look", "quick-look"), ("ribbon", "ribbon"), ("alfred", "automation"), ("voiceover", "voiceover"),
                          ("app shortcuts", "app-shortcuts"), ("airdrop", "what-stays-in-finder"), ("azerty", "key-position"),
                          ("rename", "rename"), ("index sheet", "quick-look-full-screen")])
        func theHelpMenuSearchFindsTopics(text: String, topic: String) throws {
            let library = HelpLibrary.bundled
            let found = LocalizationOverride.withLanguage("de") { library.search(text, language: HelpLibrary.currentLanguage, limit: 5) }
            #expect(found.first?.id == topic, "\(text) finds \(topic) first (found \(found.map(\.id)))")
            #expect(library.search("\(text) zzz", language: "en", limit: 5).isEmpty)
        }

        @Test func choosingASearchResultOpensItsTopic() throws {
            let library = HelpLibrary.bundled
            var opened: [HelpLibrary.Topic] = []
            let handler = HelpSearchHandler(library: library) { opened.append($0) }
            var found: [Any] = []
            LocalizationOverride.withLanguage("en") {
                handler.searchForItems(withSearch: "search", resultLimit: 3) { found = $0 }
            }
            let item = try #require(found.first as? HelpTopicItem)
            #expect(handler.localizedTitles(forItem: item) == [item.topic.title])
            handler.performAction(forItem: item)
            #expect(opened.map(\.id) == [item.topic.id])
        }
    }

    /// Help ▸ Keyboard Shortcuts (CMD-520): every bound command of the active preset with its Mac
    /// and Windows chords and scope; the search field filters; the titles follow the language.
    @Suite(.timeLimit(.minutes(2))) struct KeyboardShortcutsWindowE2ETests {
        @Test func theTableListsTheBoundCommandsWithBothChords() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let rows = LocalizationOverride.withLanguage("en") { KeyboardShortcutTable.rows(for: fixture.app) }
            #expect(rows.count > 50)
            let copy = try #require(rows.first { $0.command == .editCopy })
            #expect(copy.macShortcut.contains("⌘C"))
            #expect(copy.windowsShortcut.contains("Ctrl+C"))
            let rename = try #require(rows.first { $0.command == .fileRename })
            #expect(rename.macShortcut.contains("F2"))
            #expect(!rows.contains { $0.command == .fileBatchRename }, "unbound commands are not listed")
            #expect(Set(rows.map(\.command)).count == rows.count, "one row per command")
            let german = LocalizationOverride.withLanguage("de") { KeyboardShortcutTable.rows(for: fixture.app) }
            #expect(german.first { $0.command == .editCopy }?.title == LocalizationOverride.withLanguage("de") { CommandCatalog.title(of: .editCopy) })
            #expect(german.first { $0.command == .editCopy }?.windowsShortcut.contains("Strg+C") == true)
        }

        @Test func theWindowFiltersAndOpensThroughTheHelpMenu() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            _ = await fixture.environment.menuTarget.perform(.helpKeyboardShortcuts)?.value
            let window = try #require(fixture.environment.panels.shortcutsWindow)
            #expect(window.rows.count == window.allRows.count)
            window.searchField.stringValue = "⌘C"
            window.applyFilter()
            #expect(window.rows.contains { $0.command == .editCopy })
            #expect(window.rows.allSatisfy { $0.macShortcut.contains("⌘C") || $0.title.contains("⌘C") })
            #expect(window.tableView.numberOfRows == window.rows.count)
            window.searchField.stringValue = ""
            window.applyFilter()
            #expect(window.rows.count == window.allRows.count)
            #expect(window.printButton.keyEquivalent == "p" && window.printButton.keyEquivalentModifierMask == .command, "⌘P prints the table")
        }

        /// MENUS-G6: on a German keyboard, where ⌘? cannot be typed, the window names F1 and the
        /// Help search key ⇧⌘ß.
        @Test func aGermanKeyboardShowsTheHelpHint() async throws {
            let german = KeyboardLayoutInfo(identifier: "com.apple.keylayout.German", localizedName: "Deutsch", languageCode: "de")
            #expect(KeyboardShortcutsWindowController.showsGermanHelpHint(for: german))
            #expect(!KeyboardShortcutsWindowController.showsGermanHelpHint(for: .us))
            #expect(LocalizationOverride.withLanguage("de") { loc("shortcuts.helpHint.german") } == "Hilfe: F1 oder ⇧⌘ß (deutsche Tastatur)")
            #expect(LocalizationOverride.withLanguage("en") { loc("shortcuts.helpHint.german") } == "Help: F1 or ⇧⌘ß (German keyboard)")
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            _ = await fixture.environment.menuTarget.perform(.helpKeyboardShortcuts)?.value
            let window = try #require(fixture.environment.panels.shortcutsWindow)
            #expect(window.helpHint.isHidden == !KeyboardShortcutsWindowController.showsGermanHelpHint(for: fixture.app.keyBindings.layout))
            #expect(!window.helpHint.stringValue.isEmpty)
        }

        @Test func theTableFollowsAPresetSwitch() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            _ = await fixture.environment.menuTarget.perform(.helpKeyboardShortcuts)?.value
            let window = try #require(fixture.environment.panels.shortcutsWindow)
            let before = window.allRows.first { $0.command == .editCopyAsPath }?.macShortcut
            try await fixture.set(AppSettings.Keys.keyboardPreset, .finder)
            try await eventuallyOnMain(timeout: .seconds(5), "the rows follow the preset") {
                window.allRows.first { $0.command == .editCopyAsPath }?.macShortcut != before
            }
        }
    }

    /// Help ▸ Collect Diagnostics… (MAC-G072): the bundle's parts, the redaction of names and
    /// the ZIP on the (fixture's) Desktop.
    @Suite(.timeLimit(.minutes(2))) struct DiagnosticsE2ETests {
        /// A collector over the fixture: its Desktop, a crash-report folder and a fixed log.
        static func collector(_ fixture: AppTestFixture, reports: URL) -> DiagnosticsCollector {
            let home = fixture.home
            return DiagnosticsCollector(app: fixture.app, destination: fixture.environment.configuration.diagnosticsDestination,
                                        crashReportsDirectory: reports,
                                        metricKitDirectory: fixture.directory.url.appending(component: "MetricKit", directoryHint: .isDirectory),
                                        homeDirectory: home,
                                        readLog: { _ in "{\"subsystem\":\"de.macexplorer\",\"category\":\"app\",\"eventMessage\":\"opened \(home.path)/Documents\"}\n" },
                                        now: { Date(timeIntervalSinceReferenceDate: 812_000_000) })
        }

        /// The files of a ZIP (extracted with `ditto`).
        static func unzip(_ archive: URL, into folder: URL) throws -> [String: String] {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            process.arguments = ["-x", "-k", archive.path, folder.path]
            try process.run()
            process.waitUntilExit()
            var files: [String: String] = [:]
            let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey])
            while let url = enumerator?.nextObject() as? URL {
                guard (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else { continue }
                files[url.lastPathComponent] = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            }
            return files
        }

        @Test func theBundleHasEveryPartAndNoNamesByDefault() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let reports = try fixture.folder("Library/Logs/DiagnosticReports")
            for index in 1...7 {
                let url = reports.appending(component: "MacExplorer-2026-09-\(10 + index).ips")
                try Data("crash \(index) at \(fixture.home.path)/Documents".utf8).write(to: url)
                try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceReferenceDate: Double(800_000_000 + index * 1_000))], ofItemAtPath: url.path)
            }
            try Data("other app".utf8).write(to: reports.appending(component: "Safari-2026-09-01.ips"))
            try await fixture.set(AppSettings.Keys.searchWebSearchURL, "https://search.example.org/find?q=%@")
            let window = try await fixture.openWindow(at: fixture.home.appending(component: "Documents", directoryHint: .isDirectory))
            _ = window
            let collector = Self.collector(fixture, reports: reports)
            let archive = try await collector.collect(DiagnosticsOptions())
            #expect(archive.deletingLastPathComponent().standardizedFileURL == fixture.environment.configuration.diagnosticsDestination.standardizedFileURL)
            #expect(archive.lastPathComponent == DiagnosticsCollector.archiveName(for: Date(timeIntervalSinceReferenceDate: 812_000_000)))
            let files = try Self.unzip(archive, into: fixture.directory.url.appending(component: "Unzipped", directoryHint: .isDirectory))
            #expect(files["info.txt"]?.contains("macOS") == true)
            #expect(files["settings.json"] != nil)
            #expect(files["macexplorer.log"] != nil)
            let crashReports = files.keys.filter { $0.hasSuffix(".ips") }
            #expect(crashReports.count == DiagnosticsCollector.crashReportLimit)
            #expect(crashReports.allSatisfy { $0.hasPrefix("MacExplorer") }, "only MacExplorer's reports")
            #expect(crashReports.contains("MacExplorer-2026-09-17.ips"), "the newest ones")
            for (name, text) in files {
                #expect(!text.contains(fixture.home.path), "\(name) has no home path")
                #expect(!text.contains("search.example.org"), "\(name) has no server names from the settings")
            }
            #expect(files["info.txt"]?.contains("Open tabs") == false)
        }

        @Test func includingNamesKeepsPathsAndListsTheTabs() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try await fixture.set(AppSettings.Keys.searchWebSearchURL, "https://search.example.org/find?q=%@")
            try await fixture.openWindow(at: fixture.home.appending(component: "Documents", directoryHint: .isDirectory))
            let collector = Self.collector(fixture, reports: fixture.directory.url.appending(component: "NoReports"))
            var options = DiagnosticsOptions()
            options.includesNames = true
            options.includesCrashReports = false
            let archive = try await collector.collect(options)
            let files = try Self.unzip(archive, into: fixture.directory.url.appending(component: "Unzipped", directoryHint: .isDirectory))
            #expect(files["info.txt"]?.contains("Open tabs") == true)
            #expect(files["info.txt"]?.contains("/Documents") == true)
            #expect(files["settings.json"]?.contains("search.example.org") == true)
            #expect(!files.keys.contains { $0.hasSuffix(".ips") })
            // A second bundle in the same minute gets its own name.
            let second = try await collector.collect(options)
            #expect(second != archive)
        }

        @Test func theWindowOffersThePartsAndCreatesTheBundle() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            _ = await fixture.environment.menuTarget.perform(.helpCollectDiagnostics)?.value
            let window = try #require(fixture.environment.panels.diagnosticsWindow)
            #expect(window.checkBoxes.map(\.part) == DiagnosticsWindowController.Part.allCases)
            #expect(window.options.includesNames == false, "names are off by default")
            #expect(window.options.includesLogs)
            for part in DiagnosticsWindowController.Part.allCases where part != .names { window.setPart(part, included: false) }
            #expect(!window.createButton.isEnabled, "nothing to collect")
            window.setPart(.systemInfo, included: true)
            #expect(window.createButton.isEnabled)
            let archive = try #require(await window.createBundle(reveals: false))
            #expect(FileManager.default.fileExists(atPath: archive.path))
            #expect(DiagnosticsCollector.archiveName(for: Date()).hasSuffix(".zip"))
            let german = LocalizationOverride.withLanguage("de") { DiagnosticsCollector.archiveName(for: Date(timeIntervalSinceReferenceDate: 812_000_000)) }
            #expect(german.hasPrefix("MacExplorer-Diagnosedaten "))
        }

        /// MAC-G071: the MetricKit reports are kept (the newest 20) and go into the bundle.
        @Test func metricKitReportsAreKeptAndCollected() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let folder = fixture.directory.url.appending(component: "MetricKit", directoryHint: .isDirectory)
            for day in 0..<(MetricKitRecorder.limit + 3) {
                let date = Date(timeIntervalSince1970: Double(1_000_000 + day * 86_400))
                let written = MetricKitRecorder.write([Data("{\"day\":\(day)}".utf8)], kind: "metrics", to: folder, now: date)
                for file in written { try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: file.path) }
            }
            MetricKitRecorder.write([Data("{\"crash\":1}".utf8)], kind: "diagnostics", to: folder, now: Date(timeIntervalSince1970: 9_000_000))
            let kept = try FileManager.default.contentsOfDirectory(atPath: folder.path)
            #expect(kept.count == MetricKitRecorder.limit)
            #expect(kept.contains { $0.hasPrefix("diagnostics-") })
            let collector = Self.collector(fixture, reports: fixture.directory.url.appending(component: "NoReports"))
            let archive = try await collector.collect(DiagnosticsOptions())
            let files = try Self.unzip(archive, into: fixture.directory.url.appending(component: "Unzipped", directoryHint: .isDirectory))
            #expect(files.keys.contains { $0.hasPrefix("diagnostics-") && $0.hasSuffix(".json") }, "the bundle carries the MetricKit JSON")
        }

        @Test func settingsWithoutNamesAreRedacted() {
            #expect(DiagnosticsCollector.redacted(.string("/Users/alex/Documents")) == .string("<redacted>"))
            #expect(DiagnosticsCollector.redacted(.string("smb://server/share")) == .string("<redacted>"))
            #expect(DiagnosticsCollector.redacted(.string("fileserver.example.com")) == .string("<redacted>"))
            #expect(DiagnosticsCollector.redacted(.string("details")) == .string("details"))
            #expect(DiagnosticsCollector.redacted(.bool(true)) == .bool(true))
            #expect(DiagnosticsCollector.redacted(.array([.string("~/Code"), .int(3)])) == .array([.string("<redacted>"), .int(3)]))
            #expect(DiagnosticsCollector.redacted(.object(["path": .string("/x"), "data": .string("AAAA")])) == .string("<redacted>"))
        }
    }

    /// The panels the command handlers open (ExplorerCommands' `CommandPanelPresenting`).
    @Suite(.timeLimit(.minutes(2))) struct CommandPanelsE2ETests {
        @Test func theCommandLayerGetsThePanels() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            #expect(fixture.environment.commandEnvironment.panels === fixture.environment.panels)
            let context = try #require(fixture.environment.menuTarget.context())
            for command in [CommandID.helpMacExplorerHelp, .helpKeyboardShortcuts, .helpComingFromWindows, .helpWhatsNew, .helpCollectDiagnostics] {
                #expect(fixture.app.dispatcher.state(of: command, in: context).isEnabled, "\(command.rawValue) is enabled")
            }
        }

        /// Ask About This File… (DEV-136), Visual Look Up (DEV-131) and Default Apps… (DEV-188)
        /// have their windows now: nothing keeps them unavailable, their handlers decide. Without
        /// a selection Visual Look Up stays hidden and Ask About This File… disabled; Default
        /// Apps… is enabled wherever panels exist (PanelSheetsE2ETests opens all three).
        @Test func askVisualLookUpAndDefaultAppsFollowTheirHandlers() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let context = try #require(fixture.environment.menuTarget.context())
            #expect(fixture.app.dispatcher.state(of: .imageVisualLookUp, in: context).isHidden, "no image is selected")
            #expect(!fixture.app.dispatcher.state(of: .toolsAskAboutFile, in: context).isEnabled, "no document is selected")
            #expect(fixture.app.dispatcher.state(of: .toolsDefaultApps, in: context).isEnabled)
            for command in [CommandID.toolsAskAboutFile, .imageVisualLookUp, .toolsDefaultApps] {
                let handler = try #require(fixture.app.commands.handler(for: command))
                #expect(!String(describing: type(of: handler)).contains("Unavailable"), "no placeholder handler shadows \(command.rawValue)")
            }
        }

        @Test func tagsHomeAndGalleryOpenTheirEditors() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let file = try fixture.file("Documents/tagged.txt")
            let panels = fixture.environment.panels!
            panels.editTags(of: [file], anchor: .window(nil))
            let call = try #require(fixture.dialogs.calls.last)
            guard case .showProperties(let request) = call else {
                Issue.record("Tags… should open Properties, got \(call)")
                return
            }
            #expect(request.items == [file])
            #expect(request.tab == .general, "the tag editor is on the General tab")
            panels.customizeHome(anchor: .window(nil))
            #expect(fixture.dialogs.callNames.last == "showSettings")
        }

        @Test func attachFilesOffersEveryPictureSizeWithItsEstimate() {
            let request = AttachFilesRequest(pictures: [URL(fileURLWithPath: "/tmp/a.jpg")], otherFiles: [],
                                             estimatedTotals: [.small: 120_000, .medium: 240_000, .original: 3_000_000], defaultSize: .medium)
            let content = LocalizationOverride.withLanguage("en") {
                AppCommandPanels.attachFilesContent(request, formatter: DialogFormatter(settings: AppSettings()))
            }
            #expect(content.choices.map(\.id) == MailPictureSize.allCases.map(\.rawValue))
            #expect(content.selectedID == MailPictureSize.medium.rawValue, "Medium is preselected")
            #expect(content.choices.first { $0.id == MailPictureSize.medium.rawValue }?.detail?.isEmpty == false)
            #expect(content.choices.first { $0.id == MailPictureSize.smaller.rawValue }?.detail == nil, "no estimate, no detail")
            #expect(content.confirmTitle == LocalizationOverride.withLanguage("en") { AttachFilesRequest.attachButton })
        }

        @Test func addPhonePhotosChoicesCarryOut() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let window = try await fixture.openWindow(at: fixture.home)
            let content = AppCommandPanels.phonePhotosContent()
            #expect(content.choices.map(\.id) == AppCommandPanels.PhonePhotosChoice.allCases.map(\.rawValue))
            await AppCommandPanels.perform(.photosLibrary, app: fixture.app, windowID: window.id)
            try await eventuallyOnMain(timeout: .seconds(5), "the Photos library is included") {
                fixture.app.settings[AppSettings.Keys.navigationGalleryIncludePhotosLibrary]
            }
            #expect(window.activeTab?.location == .gallery)
            await AppCommandPanels.perform(.connectedDevice, app: fixture.app, windowID: window.id)
            #expect(window.activeTab?.location == .thisMac)
        }

        @Test func thePerformanceHUDToggles() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try await fixture.openWindow(at: fixture.home)
            let context = try #require(fixture.environment.menuTarget.context())
            #expect(fixture.app.dispatcher.state(of: .debugPerformanceHUD, in: context).checkState == .off)
            _ = await fixture.environment.menuTarget.perform(.debugPerformanceHUD)?.value
            let hud = try #require(fixture.environment.panels.performanceHUD)
            let sample = try #require(hud.sample)
            #expect(sample.footprint > 0)
            #expect(sample.windows == 1 && sample.tabs == 1)
            #expect(sample.lines.count == 6)
            #expect(fixture.app.dispatcher.state(of: .debugPerformanceHUD, in: context).checkState == .on)
            _ = await fixture.environment.menuTarget.perform(.debugPerformanceHUD)?.value
            #expect(fixture.environment.panels.performanceHUD == nil)
        }
    }
}
