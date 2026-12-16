import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// A11Y-G136: every announcement template of A11Y-G021 to A11Y-G028 that the model posts, in
/// English and German, in one suite. The detailed variants (partial results, milestones, busy
/// folders) are in OperationAnnouncementTextTests and NavigationAnnouncementTextTests; the
/// type-ahead and rename texts the inline editor posts (A11Y-G025, A11Y-G026) are tested with
/// the editor in ExplorerBrowserUITests (TypeSelectTests, InlineRenameTests), and their shared
/// validation messages here.
@MainActor
@Suite struct AnnouncementTextTests {
    private func both(_ check: (_ language: String) -> Void) {
        for language in ["en", "de"] {
            LocalizationOverride.withLanguage(language) { check(language) }
        }
    }

    // MARK: A11Y-G021 · File operations

    @Test func fileOperationTexts() {
        typealias Texts = OperationAnnouncements
        both { language in
            let english = language == "en"
            #expect(Texts.startText(verb: .copy, count: 12, destination: english ? "Downloads" : "Downloads", source: "")
                == (english ? "Copying 12 items to Downloads" : "12 Objekte werden nach „Downloads“ kopiert"))
            #expect(Texts.finishedText(verb: .copy, count: 12, destination: "Downloads", source: "")
                == (english ? "Copied 12 items to Downloads" : "12 Objekte nach „Downloads“ kopiert"))
            #expect(Texts.finishedText(verb: .move, count: 3, destination: english ? "Documents" : "Dokumente", source: "")
                == (english ? "Moved 3 items to Documents" : "3 Objekte nach „Dokumente“ verschoben"))
            #expect(Texts.finishedText(verb: .trash, count: 1, destination: "", source: "")
                == (english ? "Moved 1 item to the Trash" : "1 Objekt in den Papierkorb gelegt"))
            #expect(Texts.finishedText(verb: .delete, count: 2, destination: "", source: "")
                == (english ? "Deleted 2 items permanently" : "2 Objekte endgültig gelöscht"))
            #expect(Texts.finishedText(verb: .compress, count: 5, destination: "Archive.zip", source: "")
                == (english ? "Compressed 5 items into Archive.zip" : "5 Objekte in „Archive.zip“ komprimiert"))
            #expect(Texts.finishedText(verb: .extract, count: 1, destination: "", source: "Archive.zip")
                == (english ? "Extracted Archive.zip" : "„Archive.zip“ extrahiert"))
            #expect(Texts.partialText(verb: .copy, done: 10, total: 12, skipped: 2, destination: "Downloads", locale: Locale(identifier: english ? "en_US" : "de_DE"))
                == (english ? "Copied 10 of 12 items to Downloads. 2 items were skipped." : "10 von 12 Objekten nach „Downloads“ kopiert. 2 Objekte wurden übersprungen."))
            #expect(Texts.failedText(verb: .copy, reason: english ? "The disk is full." : "Das Volume ist voll.")
                == (english ? "Copy failed: The disk is full." : "Kopieren fehlgeschlagen: Das Volume ist voll."))
            #expect(Texts.cancelledText(verb: .move) == (english ? "Move cancelled" : "Verschieben abgebrochen"))
            #expect(Texts.progressText(verb: .copy, destination: "Downloads", source: "", percent: 25, locale: Locale(identifier: english ? "en_US" : "de_DE")).contains("25"))
        }
    }

    // MARK: A11Y-G022 · Folder content changes

    @Test func folderChangeTexts() {
        let report = FileItem.file("/d/report.pdf")
        let notes = FileItem.file("/d/notes.txt")
        let third = FileItem.file("/d/c.txt")
        both { language in
            let english = language == "en"
            #expect(FolderChangeAnnouncer.text(added: [report], removed: [], focusMovedTo: nil) == (english ? "report.pdf added" : "„report.pdf“ hinzugefügt"))
            #expect(FolderChangeAnnouncer.text(added: [report, notes, third], removed: [FileItem.file("/d/x")], focusMovedTo: nil)
                == (english ? "3 items added, 1 removed" : "3 Objekte hinzugefügt, 1 entfernt"))
            let moved = FolderChangeAnnouncer.text(added: [], removed: [report], focusMovedTo: notes)
            #expect(moved?.hasSuffix(english ? "Focus moved to notes.txt" : "Fokus auf „notes.txt“ verschoben") == true, "\(moved ?? "nil")")
            #expect(!FolderChangeAnnouncer.pausedText.isEmpty)
        }
        LocalizationOverride.withLanguage("en") {
            #expect(FolderChangeAnnouncer.pausedText == "Folder is changing frequently. Announcements paused.")
        }
    }

    // MARK: A11Y-G023 · Search

    @Test func searchTexts() {
        both { language in
            let english = language == "en"
            #expect(SearchAnnouncements.searchingText(scopeName: english ? "Documents" : "Dokumente")
                == (english ? "Searching Documents" : "„Dokumente“ wird durchsucht"))
            #expect(SearchAnnouncements.resultsText(count: 23) == (english ? "23 results" : "23 Ergebnisse"))
            #expect(SearchAnnouncements.resultsText(count: 1) == (english ? "1 result" : "1 Ergebnis"))
            #expect(SearchAnnouncements.resultsText(count: 0)
                == (english ? "No items match your search." : "Es wurden keine Suchergebnisse gefunden."))
            #expect(SearchAnnouncements.moreResultsText(count: 2) == (english ? "2 more results" : "2 weitere Ergebnisse"))
        }
    }

    /// SRCH-110: the search texts the model provides (the empty state, the cleared results,
    /// the announcements) in German, and the German review rules for every search key of the
    /// model's catalog: translated, „Objekte“ instead of „Elemente“, typographic quotes, a space
    /// before „…“.
    @Test func searchTextsFollowTheGermanReviewRules() throws {
        LocalizationOverride.withLanguage("de") {
            #expect(SearchAnnouncements.noResultsText == "Es wurden keine Suchergebnisse gefunden.")
            #expect(NavigationTexts.searchClearedMessage == "Suchergebnisse wurden entfernt, um Speicher freizugeben.")
            #expect(NavigationTexts.searchAgainTitle == "Erneut suchen")
        }
        LocalizationOverride.withLanguage("en") {
            #expect(NavigationTexts.searchAgainTitle == "Search Again")
        }
        let catalog = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appending(components: "Sources", "ExplorerModel", "Resources", "ExplorerModel.xcstrings")
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: catalog))
        let root = try #require(object as? [String: Any])
        let strings = try #require(root["strings"] as? [String: Any])
        let searchKeys = strings.keys.filter { $0.hasPrefix("search.") || $0.hasPrefix("accessibility.search.") }
        #expect(searchKeys.count >= 6)
        func germanValues(_ node: Any) -> [(state: String, value: String)] {
            guard let dictionary = node as? [String: Any] else { return [] }
            if let unit = dictionary["stringUnit"] as? [String: Any], let value = unit["value"] as? String {
                return [((unit["state"] as? String) ?? "", value)]
            }
            return dictionary.values.flatMap(germanValues)
        }
        for key in searchKeys {
            let entry = try #require(strings[key] as? [String: Any])
            let localizations = try #require(entry["localizations"] as? [String: Any])
            let german = germanValues(localizations["de"] as Any)
            #expect(!german.isEmpty, "\(key) has a German value")
            for (state, value) in german {
                #expect(state == "translated", "\(key)")
                #expect(!value.contains("Element"), "\(key): „Objekte“, never „Elemente“")
                #expect(!value.contains("\""), "\(key): typographic quotes")
                if let ellipsis = value.firstIndex(of: "…"), ellipsis > value.startIndex {
                    #expect(value[value.index(before: ellipsis)].isWhitespace, "\(key): a space before „…“")
                }
            }
        }
    }

    // MARK: A11Y-G024 · Selection

    @Test func selectionTexts() {
        let harness = ContentsHarness(items: (0..<340).map { ContentsHarness.file("f\($0).txt", size: 0) })
        let selection = SelectionModel(contents: harness.contents, scheduler: harness.scheduler)
        both { language in
            let english = language == "en"
            selection.selectAll()
            #expect(selection.announcementText(cause: .selectAll) == (english ? "All 340 items selected" : "Alle 340 Objekte ausgewählt"))
            selection.selectNone()
            #expect(selection.announcementText(cause: .selectNone) == (english ? "Selection cleared" : "Auswahl aufgehoben"))
            selection.select(ContentsHarness.id("f0.txt"))
            selection.extend(to: ContentsHarness.id("f11.txt"), cause: .keyboardRange)
            let range = selection.announcementText(cause: .keyboardRange)
            #expect(range == (english ? "\(selection.count) items selected" : "\(selection.count) Objekte ausgewählt"), "\(range)")
        }
    }

    // MARK: A11Y-G025, A11Y-G026 · The messages the model shares with the inline editor

    @Test func nameValidationTexts() {
        both { language in
            let english = language == "en"
            #expect(NameValidator.Issue.tooLong.localizedDescription == (english ? "The name is too long." : "Der Name ist zu lang."))
        }
    }

    // MARK: A11Y-G027 · Clipboard

    @Test func clipboardTexts() {
        both { language in
            let english = language == "en"
            #expect(FileClipboard.cutText(names: ["a", "b", "c"]) == (english ? "3 items cut" : "3 Objekte ausgeschnitten"))
            #expect(FileClipboard.cutText(names: ["report.pdf"]) == (english ? "report.pdf cut" : "„report.pdf“ ausgeschnitten"))
            #expect(FileClipboard.copiedText(names: ["a", "b", "c"]) == (english ? "3 items copied" : "3 Objekte kopiert"))
            #expect(FileClipboard.copiedText(names: ["report.pdf"]) == (english ? "report.pdf copied" : "„report.pdf“ kopiert"))
            #expect(FileClipboard.pathsCopiedText(count: 1) == (english ? "Path copied" : "Pfad kopiert"))
            #expect(FileClipboard.pathsCopiedText(count: 3) == (english ? "3 paths copied" : "3 Pfade kopiert"))
            #expect(FileClipboard.cutCancelledText == (english ? "Cut cancelled" : "Ausschneiden aufgehoben"))
            #expect(FileClipboard.cutCancelledExternallyText
                == (english ? "Cut cancelled. The clipboard changed." : "Ausschneiden aufgehoben. Die Zwischenablage wurde geändert."))
            #expect(FileClipboard.nothingToPasteText == (english ? "Nothing to paste" : "Nichts zum Einsetzen"))
        }
    }

    // MARK: A11Y-G028 · Navigation, tabs and views

    @Test func navigationTabAndViewTexts() {
        typealias Texts = NavigationAnnouncements
        both { language in
            let english = language == "en"
            #expect(Texts.navigationText(name: "Downloads", total: 42, shown: 42, isFiltered: false) == (english ? "Downloads, 42 items" : "Downloads, 42 Objekte"))
            #expect(Texts.navigationText(name: "Downloads", total: 0, shown: 0, isFiltered: false)
                == (english ? "Downloads, empty folder" : "Downloads, leerer Ordner"))
            #expect(Texts.navigationText(name: "Downloads", total: 42, shown: 5, isFiltered: true)
                == (english ? "Downloads, 42 items, 5 shown" : "Downloads, 42 Objekte, 5 angezeigt"))
            #expect(Texts.newTabText(name: english ? "Home" : "Start") == (english ? "New tab, Home" : "Neuer Tab, Start"))
            #expect(Texts.tabSelectedText(name: "Documents") == (english ? "Documents tab selected" : "Tab „Documents“ ausgewählt"))
            #expect(Texts.tabClosedText(selectedName: "Documents")
                == (english ? "Tab closed. Documents tab selected" : "Tab geschlossen. Tab „Documents“ ausgewählt"))
            #expect(Texts.tabMovedText(position: 2, count: 5) == (english ? "Tab moved to position 2 of 5" : "Tab an Position 2 von 5 bewegt"))
            #expect(Texts.reopenedText(name: "Downloads") == (english ? "Reopened Downloads" : "„Downloads“ wieder geöffnet"))
            #expect(Texts.layoutText(.largeIcons) == (english ? "Large Icons view" : "Darstellung: Große Symbole"))
            #expect(Texts.sortText(ExplorerCore.SortDescriptor(key: .size, ascending: false))
                == (english ? "Sorted by Size, descending" : "Nach Größe sortiert, absteigend"))
            #expect(Texts.groupText(.kind).isEmpty == false)
            #expect(Texts.hiddenItemsText(shown: true) == (english ? "Hidden items shown" : Texts.hiddenItemsText(shown: true)))
            for pane in [NavigationAnnouncements.Pane.navigation, .details, .preview] {
                #expect(Texts.paneText(pane, shown: true) != Texts.paneText(pane, shown: false))
            }
            #expect(Texts.paneText(.preview, shown: true) == (english ? "Preview pane shown" : "Vorschaubereich eingeblendet"))
            #expect(Texts.paneText(.details, shown: false) == (english ? "Details pane hidden" : "Detailbereich ausgeblendet"))
            #expect(Texts.paneText(.navigation, shown: false) == (english ? "Navigation pane hidden" : "Navigationsbereich ausgeblendet"))
        }
        LocalizationOverride.withLanguage("en") {
            #expect(Texts.groupText(.kind) == "Grouped by Kind")
        }
    }
}
