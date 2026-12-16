import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation
import Testing
@testable import ExplorerChromeUI

/// Pure parts of the chrome: layout, focus order, title-bar actions, key chords, editors and
/// colour tokens.
@MainActor
@Suite(.limitedConcurrency, .timeLimit(.minutes(2))) struct ChromeLogicTests {
    // MARK: Window layout (TAB-001, D-67, TAB-055)

    @Test func rowsWithTheTabBar() {
        let layout = WindowChromeLayout.compute(.init(size: CGSize(width: 1100, height: 700), titleBarHeight: 40, trafficLights: 12...70,
                                                      showsTabBar: true, navigationBarHeight: 36, commandBarHeight: 40, statusBarHeight: 22))
        #expect(layout.titleRow == CGRect(x: 0, y: 0, width: 1100, height: 40))
        #expect(layout.tabStrip == layout.titleRow)
        #expect(layout.titleRowLeadingInset == 82)
        #expect(layout.navigationBar == CGRect(x: 0, y: 40, width: 1100, height: 36))
        #expect(layout.commandBar == CGRect(x: 0, y: 76, width: 1100, height: 40))
        #expect(layout.chrome == CGRect(x: 0, y: 0, width: 1100, height: 116))
        #expect(layout.body == CGRect(x: 0, y: 116, width: 1100, height: 700 - 116 - 22))
        #expect(layout.statusBar == CGRect(x: 0, y: 678, width: 1100, height: 22))
        #expect(!layout.navigationBarInTitleRow)
    }

    @Test func hiddenTabBarMovesTheNavigationBarIntoTheTitleRow() {
        let layout = WindowChromeLayout.compute(.init(size: CGSize(width: 1100, height: 700), titleBarHeight: 40, trafficLights: 12...70,
                                                      showsTabBar: false, navigationBarHeight: 36))
        #expect(layout.tabStrip == nil)
        #expect(layout.navigationBarInTitleRow)
        #expect(layout.navigationBar == CGRect(x: 0, y: 0, width: 1100, height: 40))
        #expect(layout.chrome.height == 40)
        #expect(layout.body.minY == 40)
    }

    @Test func fullScreenLosesTheTrafficLightInsetAndCanHideTheChrome() {
        let visible = WindowChromeLayout.compute(.init(size: CGSize(width: 1440, height: 900), titleBarHeight: 38, trafficLights: 12...70,
                                                       showsTabBar: true, isFullScreen: true, navigationBarHeight: 36))
        #expect(visible.titleRowLeadingInset == ChromeTheme.fullScreenLeadingInset)
        let hidden = WindowChromeLayout.compute(.init(size: CGSize(width: 1440, height: 900), titleBarHeight: 38, trafficLights: nil,
                                                      showsTabBar: true, isFullScreen: true, chromeHidden: true, navigationBarHeight: 36))
        #expect(hidden.chrome.maxY <= 0)
        #expect(hidden.body.minY == 0)
        #expect(hidden.body.height == 900)
    }

    @Test func rightToLeftInsetsFromTheTrafficLightsOnTheRight() {
        let inset = WindowChromeLayout.leadingInset(trafficLights: 1030...1088, width: 1100, isRightToLeft: true)
        #expect(inset == CGFloat(82))
    }

    @Test func titleRowIsAtLeastTheTabHeightPlusMargin() {
        #expect(WindowChromeLayout.titleRowHeight(titleBarHeight: 28) == 38)
        #expect(WindowChromeLayout.titleRowHeight(titleBarHeight: 40) == 40)
    }

    // MARK: F6 (NAV-092)

    @Test func focusCycleVisitsTheAreasInOrderAndWraps() {
        let all = Set(FocusStop.allCases)
        var stop: FocusStop? = nil
        var visited: [FocusStop] = []
        for _ in 0..<(FocusStop.allCases.count + 1) {
            stop = FocusCycle.next(from: stop, forward: true, available: all)
            if let stop { visited.append(stop) }
        }
        #expect(visited == FocusStop.allCases + [.tabStrip])
        #expect(FocusCycle.next(from: .tabStrip, forward: false, available: all) == .statusBar)
        // The search scope bar is the stop after the command bar (SRCH-073).
        #expect(FocusCycle.next(from: .commandBar, forward: true, available: all) == .scopeBar)
        #expect(FocusCycle.next(from: .commandBar, forward: true, available: all.subtracting([.scopeBar])) == .navigationPane)
        #expect(FocusStop.scopeBar.area == .commandBar)
    }

    @Test func focusCycleSkipsHiddenAreas() {
        let available: Set<FocusStop> = [.addressBar, .searchField, .content]
        #expect(FocusCycle.next(from: .content, forward: true, available: available) == .addressBar)
        #expect(FocusCycle.next(from: .addressBar, forward: false, available: available) == .content)
        #expect(FocusCycle.next(from: .tabStrip, forward: true, available: available) == .addressBar)
        #expect(FocusCycle.next(from: nil, forward: false, available: available) == .content)
        #expect(FocusStop.addressBar.area == .navigationBar)
        #expect(FocusStop(area: .navigationBar) == .addressBar)
    }

    // MARK: Title-bar double-click (TAB-026)

    @Test func titleBarActionsFollowTheStoredValue() {
        #expect(TitleBarDoubleClickAction(storedValue: "Minimize") == .minimize)
        #expect(TitleBarDoubleClickAction(storedValue: "None") == TitleBarDoubleClickAction.none)
        #expect(TitleBarDoubleClickAction(storedValue: "Maximize") == .zoom)
        #expect(TitleBarDoubleClickAction(storedValue: "Fill") == .zoom)
        #expect(TitleBarDoubleClickAction(storedValue: nil) == .zoom)
        #expect(TitleBarDoubleClickAction(storedValue: nil, legacyMinimize: true) == .minimize)
    }

    // MARK: Key chords

    @Test func keyChordsFromEvents() {
        let pageDown = Events.key(0x79, characters: "\u{F72D}", modifiers: [.control, .shift, .function])
        #expect(KeyChord(keyEvent: pageDown) == KeyChord(.pageDown, [.control, .shift]))
        let f4 = Events.key(ChromeKeyCode.f4, characters: "\u{F707}", modifiers: [.function])
        #expect(KeyChord(keyEvent: f4) == KeyChord(.function(4)))
        let commandUp = Events.key(ChromeKeyCode.upArrow, characters: "\u{F700}", modifiers: [.command, .numericPad, .function])
        #expect(KeyChord(keyEvent: commandUp) == KeyChord(.upArrow, [.command]))
        let letter = Events.key(0x00, characters: "A", modifiers: [.shift])
        #expect(KeyChord(keyEvent: letter) == KeyChord(.character("a"), [.shift]))
    }

    // MARK: Address field editor (NAV-034)

    @Test func optionDeleteRemovesOnePathComponent() {
        let text = "/Users/me/Documents"
        let first = AddressFieldEditor.componentDeletionStart(in: text, from: (text as NSString).length)
        #expect((text as NSString).substring(to: first) == "/Users/me/")
        let second = AddressFieldEditor.componentDeletionStart(in: "/Users/me/", from: 10)
        #expect(("/Users/me/" as NSString).substring(to: second) == "/Users/")
        #expect(AddressFieldEditor.componentDeletionStart(in: "", from: 0) == 0)
    }

    @Test func doubleClickSelectsOnePathComponent() {
        let text = "/Users/me/Documents"
        #expect(AddressFieldEditor.componentRange(in: text, around: 2) == NSRange(location: 1, length: 5))
        #expect(AddressFieldEditor.componentRange(in: text, around: 12) == NSRange(location: 10, length: 9))
        #expect(AddressFieldEditor.componentRange(in: text, around: 6) == NSRange(location: 6, length: 1))
    }

    @Test func addressEditorDeletesComponentsWithOptionDelete() {
        let editor = AddressFieldEditor()
        editor.string = "/Users/me/Documents"
        editor.setSelectedRange(NSRange(location: 19, length: 0))
        editor.deleteWordBackward(nil)
        #expect(editor.string == "/Users/me/")
        editor.deleteWordBackward(nil)
        #expect(editor.string == "/Users/")
        #expect(editor.isVerbatim)
        #expect(editor.selectionRange(forProposedRange: NSRange(location: 3, length: 0), granularity: .selectByWord) == NSRange(location: 1, length: 5))
    }

    @Test func addressEditorPastesTheFirstLine() {
        let editor = AddressFieldEditor()
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("chrome.tests.\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        pasteboard.setString("/Users/me\n", forType: .string)
        editor.pasteboardProvider = { pasteboard }
        editor.paste(nil)
        #expect(editor.string == "/Users/me")
    }

    // MARK: Search field editor (SRCH-008, SRCH-009)

    @Test func pastedLineBreaksAndTabsBecomeOneSpace() {
        #expect(SearchFieldEditor.flattened("a\nb\tc") == "a b c")
        #expect(SearchFieldEditor.flattened("a\r\n\n b") == "a  b")
        let editor = SearchFieldEditor()
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("chrome.tests.\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        pasteboard.setString("a\nb\tc", forType: .string)
        editor.pasteboardProvider = { pasteboard }
        editor.paste(nil)
        #expect(editor.string == "a b c")
    }

    @Test func recognizedKeywordsAreColoured() {
        let english = SearchFieldEditor.highlightedRanges(in: "kind:document report", language: .english)
        #expect(english.count == 1)
        #expect(english.first?.range == NSRange(location: 0, length: 5))
        #expect(english.first?.style == .recognized)
        let unknown = SearchFieldEditor.highlightedRanges(in: "foo:bar", language: .english)
        #expect(unknown.first?.style == .unrecognized)
        let german = SearchFieldEditor.highlightedRanges(in: "größe:groß UND bericht", language: .german)
        #expect(german.contains { $0.style == .recognized && $0.range.location == 0 })
        #expect(german.contains { $0.style == .recognized && ("größe:groß UND bericht" as NSString).substring(with: $0.range) == "UND" })
    }

    @Test func editorDrawsKeywordsAsTemporaryAttributesOnly() {
        let editor = SearchFieldEditor()
        editor.language = .english
        editor.string = "kind:document report"
        editor.rehighlight()
        #expect(editor.highlightColor(at: 1) == .linkColor)
        #expect(editor.highlightColor(at: 15) == nil)
        #expect(editor.textStorage?.attribute(.foregroundColor, at: 1, effectiveRange: nil) as? NSColor != .linkColor)
        editor.colorsFilters = false
        #expect(editor.highlightColor(at: 1) == nil)
    }

    // MARK: Suggestion helpers (NAV-060, NAV-066)

    @Test func prefixMatchingIgnoresCaseAndDiacritics() {
        #expect(AddressSuggestionEngine.hasPrefix("Dokumente", "dok"))
        #expect(AddressSuggestionEngine.hasPrefix("Écoles", "eco"))
        #expect(!AddressSuggestionEngine.hasPrefix("bar", "fo"))
    }

    @Test func commonPrefixForTabCompletion() {
        #expect(AddressSuggestionEngine.commonPrefix(of: ["/x/project-a/", "/x/project-b/"]) == "/x/project-")
        #expect(AddressSuggestionEngine.commonPrefix(of: ["/x/a"]) == "/x/a")
        #expect(AddressSuggestionEngine.commonPrefix(of: []) == "")
    }

    @Test func protectedRootsAreRecognized() {
        #expect(AddressSuggestionEngine.protectedRoot(of: "/Users/alex/Desktop/x", home: "/Users/alex") == "/Users/alex/Desktop")
        #expect(AddressSuggestionEngine.protectedRoot(of: "/Volumes/USB/a", home: "/Users/alex") == "/Volumes/USB")
        #expect(AddressSuggestionEngine.protectedRoot(of: "/Users/alex/Projects", home: "/Users/alex") == nil)
        // NAV-151: Core's rules, so other apps' data in the Library is protected too.
        #expect(AddressSuggestionEngine.protectedRoot(of: "/Users/alex/Library/Containers/com.example.app/Data", home: "/Users/alex")
            == "/Users/alex/Library/Containers")
        #expect(AddressSuggestionEngine.protectedRoot(of: "/Users/alex/Library/Mail/V10", home: "/Users/alex") == "/Users/alex/Library/Mail")
        #expect(AddressSuggestionEngine.protectedRoot(of: "/Users/alex/Library/Fonts", home: "/Users/alex") == nil)
        // Both spellings of a temporary home name the same canonical root.
        #expect(AddressSuggestionEngine.protectedRoot(of: "/private/var/h/Documents/a", home: "/var/h") == "/var/h/Documents")
    }

    @Test func searchWordReplacement() {
        #expect(SearchFieldController.replacingLastWord(of: "report ro", with: "tags:=\"Rot\"") == "report tags:=\"Rot\"")
        #expect(SearchFieldController.replacingLastWord(of: "", with: "x") == "x")
        #expect(SearchFieldController.replacingLastWord(of: "a ", with: "x") == "a x")
        #expect(SearchFieldController.lastWord(of: "a bc") == "bc")
    }

    @Test func registryTagSuggestionsMatchNamesAndColourNames() {
        let tags = [TagRef(name: "Rot", color: .red), TagRef(name: "Urgent", color: .red), TagRef(name: "Blau", color: .blue)]
        LocalizationOverride.withLanguage("de") {
            #expect(SearchFieldController.registryTagSuggestions(for: "ro", tags: tags).map(\.tag.name) == ["Rot", "Urgent"])
            #expect(SearchFieldController.registryTagSuggestions(for: "red", tags: tags).map(\.tag.name) == ["Rot", "Urgent"])
            #expect(SearchFieldController.registryTagSuggestions(for: "bl", tags: tags).map(\.tag.name) == ["Blau"])
        }
    }

    // MARK: Colour tokens (TAB-012, A11Y-G091)

    @Test func selectedTabFillStandsOutAgainstTheChromeAndCarriesReadableText() {
        for kind in [Theme.AppearanceKind.light, .dark] {
            let chrome = Theme.resolve(Theme.opaqueChrome, in: kind)
            let selected = composite(ChromeTheme.value(.tabSelectedFill, in: kind), over: chrome)
            let hover = composite(ChromeTheme.value(.tabHoverFill, in: kind), over: chrome)
            let selectedContrast = contrast(selected, chrome)
            let hoverContrast = contrast(hover, chrome)
            #expect(selectedContrast >= 1.15, "\(kind): \(selectedContrast)")
            #expect(selectedContrast > hoverContrast, "\(kind)")
            let label = composite(Theme.resolve(.labelColor, in: kind), over: selected)
            #expect(contrast(label, selected) >= 4.5, "\(kind)")
        }
        #expect(ChromeTheme.tokens.count == ChromeTheme.Token.allCases.count)
    }

    private func composite(_ color: NSColor, over background: NSColor) -> NSColor {
        let front = color.usingColorSpace(.sRGB) ?? color
        let back = background.usingColorSpace(.sRGB) ?? background
        let alpha = front.alphaComponent
        return NSColor(srgbRed: front.redComponent * alpha + back.redComponent * (1 - alpha), green: front.greenComponent * alpha + back.greenComponent * (1 - alpha),
                       blue: front.blueComponent * alpha + back.blueComponent * (1 - alpha), alpha: 1)
    }

    private func contrast(_ a: NSColor, _ b: NSColor) -> Double {
        func luminance(_ color: NSColor) -> Double {
            let c = color.usingColorSpace(.sRGB) ?? color
            func channel(_ v: CGFloat) -> Double {
                let value = Double(v)
                return value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * channel(c.redComponent) + 0.7152 * channel(c.greenComponent) + 0.0722 * channel(c.blueComponent)
        }
        let la = luminance(a), lb = luminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    // MARK: Symbols (TAB-020, SEARCH-G012)

    @Test func virtualLocationsUseTheirSymbols() {
        #expect(Location.home.symbolName == "house")
        #expect(LocationSymbols.usesFolderIcon(.folder(URL(filePath: "/tmp"))))
        #expect(!LocationSymbols.usesFolderIcon(.home))
        #expect(LocationSymbols.iconURL(for: .special(.applications))?.path == "/Applications")
        let image = LocationSymbols.immediateIcon(for: .home, pointSize: 16) { nil }
        #expect(image.isTemplate)
        let tag = LocationSymbols.immediateIcon(for: .tag(TagRef(name: "Red", color: .red)), pointSize: 16) { nil }
        #expect(!tag.isTemplate)
        let colourless = LocationSymbols.immediateIcon(for: .tag(TagRef(name: "Plain")), pointSize: 16) { nil }
        #expect(colourless.isTemplate)
    }
}
