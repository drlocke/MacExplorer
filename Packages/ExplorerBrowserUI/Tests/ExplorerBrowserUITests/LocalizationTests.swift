import ExplorerCore
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// Every string of the package exists in English and German (D-12, D-39, D-40).
@Suite(.timeLimit(.minutes(2)))
struct LocalizationTests {
    @Test func resourceBundleIsAvailable() {
        #expect(ExplorerBrowserUIResources.bundle.bundleURL.pathExtension == "bundle")
    }

    @Test func bothLanguagesAreCompiled() throws {
        let localizations = ExplorerBrowserUIResources.bundle.localizations
        #expect(localizations.contains("en"))
        #expect(localizations.contains("de"))
    }

    @Test func germanTermsFollowTheDecisionLog() {
        LocalizationOverride.$language.withValue("de") {
            #expect(loc("state.access.properties") == "Eigenschaften …")
            #expect(loc("state.access.writeOnly.message").contains("setze sie ein"))
            #expect(loc("state.empty") == "Dieser Ordner ist leer.")
            #expect(loc("state.empty.accessibilityValue") == "Leerer Ordner")
            #expect(loc("filter.computing") == "Filter werden berechnet …")
            #expect(loc("filter.date.prompt") == "Wähle ein Datum oder einen Datumsbereich aus:")
            #expect(loc("rename.cancelled") == "Umbenennen abgebrochen")
            #expect(loc("rename.renamedTo \("a.txt")") == "Umbenannt in „a.txt“")
            #expect(loc("state.loading.announcement \("Downloads")") == "„Downloads“ wird geladen")
            #expect(loc("column.moved \("Größe") \(2) \(4)") == "Größe, Spalte 2 von 4")
        }
        LocalizationOverride.$language.withValue("en") {
            #expect(loc("state.noMatches") == "No items match your search.")
            #expect(loc("state.loading.accessibilityValue") == "Loading")
            #expect(loc("infoTip.line \("Type") \("Text")") == "Type: Text")
            #expect(loc("state.access.denied.title") == "You don’t have permission to see the contents of this folder.")
        }
    }
}
