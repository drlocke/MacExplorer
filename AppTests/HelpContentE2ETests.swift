import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
import WebKit
@testable import MacExplorer

/// The bundled help pages as text.
enum HelpPages {
    /// Page file name (`windows.html`) → HTML of the bundled English help.
    static func load() throws -> [String: String] {
        let folder = HelpLibrary.bundled.root.appending(component: "en", directoryHint: .isDirectory)
        var pages: [String: String] = [:]
        for name in try FileManager.default.contentsOfDirectory(atPath: folder.path) where name.hasSuffix(".html") {
            pages[name] = try String(contentsOf: folder.appending(component: name), encoding: .utf8)
        }
        return pages
    }

    /// One page.
    static func page(_ name: String) throws -> String {
        let pages = try load()
        return try #require(pages[name], "the help has \(name)")
    }

    /// The matches of a regular expression (or of one of its groups).
    static func matches(of pattern: String, in text: String, group: Int = 0) -> [String] {
        guard let expression = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return expression.matches(in: text, range: range).compactMap { match in
            Range(match.range(at: group), in: text).map { String(text[$0]) }
        }
    }

    /// The text of HTML without tags and with the entities the pages use decoded.
    static func plainText(_ html: String) -> String {
        let blocks = html.replacingOccurrences(of: "</?(td|th|tr|li|p|br|h[1-6]|table|ul|ol|caption|pre|div|nav)\\b[^>]*>", with: " ", options: .regularExpression)
        let stripped = blocks.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        return stripped.replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
    }

    /// The section of a page from the element with `id` to the next `<h2`.
    static func section(_ id: String, in html: String) -> String? {
        guard let start = html.range(of: "id=\"\(id)\"") else { return nil }
        let rest = html[start.upperBound...]
        let end = rest.range(of: "<h2")?.lowerBound ?? rest.endIndex
        return String(rest[..<end])
    }

    /// The `(attribute value, element text)` pairs of every element with an attribute.
    static func elements(withAttribute attribute: String, in html: String) -> [(value: String, text: String)] {
        let pattern = "<([a-z]+)[^>]*\\b\(attribute)=\"([^\"]+)\"[^>]*>(.*?)</\\1>"
        guard let expression = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else { return [] }
        let range = NSRange(html.startIndex..., in: html)
        return expression.matches(in: html, range: range).compactMap { match in
            guard let value = Range(match.range(at: 2), in: html), let text = Range(match.range(at: 3), in: html) else { return nil }
            return (String(html[value]), plainText(String(html[text])))
        }
    }
}

extension AppE2E {
    /// The content the acceptance criteria require in the help (OPS-010, OPS-023, OPS-030,
    /// OPS-G001, CMD-049, CMD-175, CMD-508, MENUS-G5, MENUS-G21, MENUS-G22, MAC-G006, MAC-G009,
    /// MAC-G061, MAC-G062, DEV-198, A11Y-G111, A11Y-G141) and the parts generated from the
    /// command catalog.
    @Suite(.timeLimit(.minutes(2))) struct HelpContentE2ETests {
        /// The text of a page section without markup.
        func text(_ page: String, _ section: String) throws -> String {
            let html = try HelpPages.page(page)
            let part = try #require(HelpPages.section(section, in: html), "\(page) has the section \(section)")
            return HelpPages.plainText(part)
        }

        @Test func cutAndPasteWithFinderIsExplained() throws {
            let finder = try text("files.html", "finder-clipboard")
            #expect(finder.contains("Cut and paste with Finder"))
            #expect(finder.contains("Copy in MacExplorer, paste in Finder: Finder copies"))
            #expect(finder.contains("moves them"))
            #expect(finder.contains("Cut in MacExplorer, paste in Finder: Finder does not know about cutting, so it copies"))
        }

        @Test func comingFromWindowsExplainsTheMacKeys() throws {
            let page = HelpPages.plainText(try HelpPages.page("windows.html"))
            // OPS-023: ⌥ = copy while dragging, ⌘/⇧ = move, ⌥⌘ = alias.
            #expect(page.contains("hold ⌥ Option to copy, ⌘ or ⇧ to move and ⌥⌘ to make an alias"))
            // CMD-049.
            #expect(page.contains("Use Help ▸ Search to run any command"))
            // CMD-508: Space = Quick Look, ⌘D = Duplicate, ⌘E = Eject.
            let mac = try text("windows.html", "mac-keys")
            #expect(mac.contains("Space shows the selected items with Quick Look"))
            #expect(mac.contains("⌘D duplicates the selection"))
            #expect(mac.contains("⌘E ejects the selected drive"))
            // MENUS-G21.
            #expect(page.contains("Views: ⌃⇧1…⌃⇧8 (the Control key, as on Windows). ⇧⌘3/4/5 stay screenshots."))
            // MENUS-G5 and MENUS-G6.
            #expect(page.contains("German keyboard: Back ⌘Ö, Forward ⌘Ä, previous/next tab ⇧⌘Ö/⇧⌘Ä or ⌃⇥."))
            #expect(page.contains("Help is F1 or ⇧⌘ß"))
            #expect(page.contains("Shortcuts adapt to your keyboard layout; the menus always show the keys to press on your keyboard."))
        }

        @Test func dragModifiersAreDecidedAtTheDropAndStickyKeysAreDocumented() throws {
            let drag = try text("files.html", "drag-and-drop")
            #expect(drag.contains("when you release the mouse button"))
            #expect(drag.contains("⌥ Option Copy"))
            #expect(drag.contains("⌘ Command or ⇧ Shift Move"))
            #expect(drag.contains("⌥⌘ Option-Command Make an alias"))
            #expect(drag.contains("Always ask what to do when dropping"))
            #expect(drag.contains("With Sticky Keys, lock the modifier"), "A11Y-G111")
            #expect(try text("files.html", "dock-drop").contains("folders open in new tabs, and files are shown in their folder"), "OPS-030")
        }

        @Test func theRenamePageSaysNameFieldsNeverAutocorrect() throws {
            let rename = try text("files.html", "rename")
            #expect(rename.contains("Name fields never change what you type."))
            #expect(rename.contains("Spelling correction, automatic capitalisation, smart quotes, smart dashes and text replacements are always off"))
        }

        @Test func theQuickLookPageDocumentsTheIndexSheetAndTheFinderOnlyTools() throws {
            let quickLook = HelpPages.plainText(try HelpPages.page("quick-look.html"))
            #expect(quickLook.contains("The preview pane (⇧⌘P)"), "CMD-508: the preview pane is ⇧⌘P")
            #expect(!quickLook.contains("⌥⌘P"))
            #expect(quickLook.contains("press ⌘↩ (Command-Return) in Quick Look to see all items as a grid"), "MAC-G006")
            #expect(quickLook.contains("Markup, Rotate and Trim inside the Quick Look panel are available only in Finder"), "MAC-G009")
        }

        @Test func appShortcutsMatchLocalizedTitles() throws {
            let page = try text("keyboard.html", "app-shortcuts")
            #expect(page.contains("macOS matches an App Shortcut by the menu item’s title in the language MacExplorer runs in."))
            #expect(page.contains("Set by macOS (App Shortcuts)"))
        }

        @Test func whatStaysInFinderListsEverySurface() throws {
            let stays = try text("finder.html", "what-stays-in-finder")
            for surface in ["The icons on the desktop", "The Finder icon in the Dock", "The Trash icon in the Dock", "The AirDrop window",
                            "Time Machine’s “time travel” view", "iPhone and iPad management", "Open and Save panels of other apps",
                            "tell application \"Finder\""] {
                #expect(stays.contains(surface), "MAC-G062: \(surface)")
            }
            let moves = try text("finder.html", "what-moves")
            for surface in ["Folder windows", "“Show in Finder” in other apps", "Services"] {
                #expect(moves.contains(surface), "DEV-198: \(surface)")
            }
            #expect(try text("finder.html", "instead-of-finder").contains("MacExplorer never quits Finder and never changes Finder’s settings"))
        }

        @Test func theAutomationPageHasCopyableSnippets() throws {
            let page = try HelpPages.page("automation.html")
            let plain = HelpPages.plainText(page)
            #expect(plain.contains("Using MacExplorer with Alfred, Raycast, Keyboard Maestro and other tools"))
            for section in ["alfred", "raycast", "keyboard-maestro", "terminal", "shortcuts-app"] {
                #expect(page.contains("id=\"\(section)\""), "MAC-G061: \(section)")
            }
            #expect(HelpPages.matches(of: "<pre><code>", in: page).count >= 2, "copyable code blocks")
            for action in ["Get Selected Items", "Get Current Folder", "Open Folder in MacExplorer", "Reveal in MacExplorer", "Search Files in MacExplorer"] {
                #expect(plain.contains(action))
            }
        }

        @Test func theAccessibilityChapterHasItsSixPagesAndTheStatement() throws {
            let page = try HelpPages.page("accessibility.html")
            for (id, heading) in [("voiceover", "Using MacExplorer with VoiceOver"), ("keyboard-only", "Using MacExplorer without a mouse"),
                                  ("voice-control", "Voice Control and Switch Control"), ("trackpad", "Using a trackpad or one-button mouse"),
                                  ("seeing", "Seeing the screen"), ("hearing", "Hearing"),
                                  ("accessibility-statement", "Accessibility statement and known limitations")] {
                #expect(page.contains("<h2 id=\"\(id)\">\(heading)</h2>"), "A11Y-G141: \(heading)")
            }
            let statement = try text("accessibility.html", "accessibility-statement")
            #expect(statement.contains("Menus, system dialogs and the Quick Look panel do not grow with MacExplorer’s text size"))
            #expect(statement.contains("Quick Look extension"))
            #expect(statement.contains("Increase Contrast"))
            #expect(statement.contains("private preferences"))
            #expect(try text("accessibility.html", "voice-control").contains("Cut and paste by voice"))
        }

        /// A11Y-G141: "Seeing the screen" explains the Differentiate Without Colour badges and
        /// their meaning (A11Y-G092), and the tag shapes are the ones ``TagDotShape`` draws.
        @Test func seeingTheScreenExplainsTheDifferentiateWithoutColourBadges() throws {
            let seeing = try text("accessibility.html", "seeing")
            #expect(seeing.contains("Badges with Differentiate Without Colour"))
            for (badge, meaning) in [("Scissors", "The item is cut and moves when you paste."), ("Eye with a slash", "The item is hidden"),
                                     ("Archive box", "The item is compressed"), ("Lock", "The item is encrypted"),
                                     ("Shapes instead of dots", "One shape per tag colour")] {
                #expect(seeing.contains("\(badge) "), "A11Y-G141 names the badge \(badge)")
                #expect(seeing.contains(meaning), "A11Y-G141 explains \(badge)")
            }
            let names: [TagColor: String] = [.red: "red", .orange: "orange", .yellow: "yellow", .green: "green", .blue: "blue", .purple: "purple", .gray: "grey"]
            for (color, name) in names {
                let shape = TagDotShape(color)
                #expect(seeing.contains("\(name) \(shape.rawValue)"), "the help names the \(name) tag's shape \(shape.rawValue)")
            }
            #expect(try HelpPages.page("accessibility.html").contains("<table id=\"colour-badges\">\n<caption>"), "the badge table has a caption")
        }

        /// SRCH-039: the four Windows 7 search check boxes are not offered; "Coming from Windows"
        /// maps each of them to its setting in Settings ▸ Search.
        @Test func theWindows7SearchOptionsMapToTheirSettings() throws {
            let options = try text("windows.html", "search-options")
            for row in ["Find partial matches Match names: Anywhere in the name",
                        "Use natural language search Natural language search",
                        "Include subfolders in search results when searching in file folders When performing a search: Search the Current Folder",
                        "Don’t use the index when searching in file folders for system files Don’t use the Spotlight index when searching folders"] {
                #expect(options.contains(row), "SRCH-039: \(row)")
            }
        }

        /// A11Y-G141: the keyboard page has every row K1–K34, and each row's static text names
        /// exactly the chords the catalog's keyboard alternative table names.
        @Test func theKeyboardAlternativeRowsMatchTheCatalog() throws {
            let page = try HelpPages.page("accessibility.html")
            let cells = HelpPages.elements(withAttribute: "data-mx-keys", in: page)
            #expect(cells.map(\.value) == (1...34).map { "K\($0)" })
            for row in CommandCatalog.keyboardAlternatives {
                let pattern = "<th scope=\"row\">\(row.id)</th>(.*?)</tr>"
                let line = try #require(HelpPages.matches(of: pattern, in: page, group: 1).first, "\(row.id) is in the table")
                let text = HelpPages.plainText(line)
                for key in row.keys {
                    let chord = LocalizationOverride.withLanguage("en") { key.shortcut.displayString() }
                    #expect(text.contains(chord), "\(row.id) names \(chord) like the catalog (\(text))")
                }
            }
        }

        /// No hand-written shortcut differs from the catalog: every annotated key in the pages
        /// shows one of its command's Windows-preset chords.
        @Test func everyAnnotatedShortcutIsTheCatalogChord() throws {
            var checked = 0
            for (name, html) in try HelpPages.load() {
                for element in HelpPages.elements(withAttribute: "data-mx-command", in: html) {
                    let id = CommandID(element.value)
                    let descriptor = try #require(CommandCatalog.descriptor(for: id), "\(name): \(element.value) is a catalog command")
                    let chords = LocalizationOverride.withLanguage("en") { KeyBindingPreset.windows.bindings(for: descriptor.id).map { $0.displayString() } }
                    #expect(chords.contains(element.text), "\(name): \(element.value) shows \(element.text), the catalog has \(chords)")
                    checked += 1
                }
            }
            #expect(checked > 40)
        }

        /// CMD-175: the ribbon table lists every ribbon research ID CMD-040…CMD-174; mapped IDs are
        /// generated from the menu-bar commands that carry them, the others are documented as not
        /// applicable.
        @Test func theRibbonTableCoversEveryRibbonCommand() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let page = try HelpPages.page("windows.html")
            let table = try #require(HelpPages.section("ribbon", in: page))
            let mapped = HelpPages.elements(withAttribute: "data-mx-feature", in: table).map(\.value)
            let notApplicable = HelpPages.elements(withAttribute: "data-mx-na", in: table).map(\.value)
            let ribbon = Array(40...49) + Array(60...77) + Array(100...107) + Array(120...133) + Array(140...174)
            #expect(Set(mapped + notApplicable) == Set(ribbon.map { String(format: "CMD-%03d", $0) }))
            #expect(mapped.count + notApplicable.count == 85, "one row per ribbon command")
            for id in notApplicable { #expect(CommandCatalog.notApplicableFeatureIDs.contains(id), "\(id) is documented as not applicable") }
            let content = LocalizationOverride.withLanguage("en") { HelpGeneratedContent.make(for: fixture.app) }
            for id in mapped {
                let entries = try #require(content.features[id], "\(id) has menu-bar commands")
                #expect(!entries.isEmpty)
                #expect(entries.allSatisfy { $0.path.contains(" ▸ ") || $0.path == "…" }, "\(id): \(entries.map(\.path))")
            }
            let copy = try #require(content.features["CMD-061"])
            #expect(copy.contains(HelpGeneratedContent.MenuEntry(path: "Edit ▸ Copy", shortcut: "⌘C")))
            let german = LocalizationOverride.withLanguage("de") { HelpGeneratedContent.make(for: fixture.app) }
            #expect(german.features["CMD-061"]?.first?.path == "Bearbeiten ▸ Kopieren", "menu paths follow the app language")
        }

        @Test func theShortcutReferenceListsEveryBoundCommand() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let content = LocalizationOverride.withLanguage("en") { HelpGeneratedContent.make(for: fixture.app) }
            let rows = LocalizationOverride.withLanguage("en") { KeyboardShortcutTable.rows(for: fixture.app) }
            #expect(content.reference.count == rows.count)
            let copy = try #require(content.reference.first { $0.title == "Copy" })
            #expect(copy.path == "Edit ▸ Copy")
            #expect(copy.mac.contains("⌘C"))
            #expect(copy.windows.contains("Ctrl+C"))
            #expect(content.commands["edit.copy"] == "⌘C")
            #expect(!(content.keys["K3"] ?? []).isEmpty)
            let script = try #require(HelpGeneratedContent.fillScript(content))
            #expect(script.hasPrefix("(function (data)"))
            #expect(!script.contains("innerHTML"), "the page is filled with text nodes only")
        }

        /// The help window fills a loaded page: the ribbon cells and the shortcut reference show
        /// the catalog's menu paths and chords.
        @Test func theHelpWindowFillsTheLoadedPage() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let panels = try #require(fixture.environment.panels)
            panels.showHelp(anchor: "keyboard-shortcuts")
            let window = try #require(panels.helpWindow)
            var filled: [URL?] = []
            window.onPageFilled = { filled.append($0) }
            let url = try #require(HelpLibrary.bundled.url(forAnchor: "keyboard-shortcuts", language: "en"))
            window.loadWithoutShowing(url)
            try await eventuallyOnMain(timeout: .seconds(30), "the page is loaded and filled") { !filled.isEmpty }
            let view = try #require(window.contentView)
            let rows = try await view.evaluateJavaScript("document.querySelectorAll('#mx-shortcut-reference tr').length") as? Int
            #expect((rows ?? 0) > 50, "the reference table was generated")
            let marker = try await view.evaluateJavaScript("document.documentElement.getAttribute('data-mx-filled')") as? String
            #expect(Int(marker ?? "0") ?? 0 > 0)
        }
    }
}
