import ExplorerCore
import Foundation
import Testing
@testable import ExplorerChromeUI

/// The ExplorerChromeUI String Catalog checked with Core's `LocalizationAudit` and lookups in both
/// languages (D-12, D-39, D-40 terminology, du form, typographic quotes).
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
struct LocalizationTests {
    static let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let catalogURL = packageRoot.appendingPathComponent("Sources/ExplorerChromeUI/Resources/ExplorerChromeUI.xcstrings")
    static let prefixes = ["address.", "commandBar.", "commandFinder.", "detailsPane.", "navigation.", "navigationBar.", "navigationPane.", "search.ui.", "statusBar.", "suggestions.", "tabs.", "tag."]

    @Test func resourceBundleIsAvailable() {
        #expect(ExplorerChromeUIResources.bundle.bundleURL.pathExtension == "bundle")
    }

    @Test func catalogPassesTheAudit() throws {
        let catalog = try LocalizationAudit.Catalog(contentsOf: Self.catalogURL)
        #expect(catalog.keys.count >= 50)
        // "Path component 2 of 5" is positional, not a count.
        let findings = LocalizationAudit.audit(catalog, options: .init(allowedKeyPrefixes: Self.prefixes, nonCountKeys: ["address.segment.help %lld %lld"]))
        #expect(findings.isEmpty, "\(findings.prefix(20))")
    }

    @Test func everyKeyIsUsedAndEveryUsedKeyExists() throws {
        let catalog = try LocalizationAudit.Catalog(contentsOf: Self.catalogURL)
        let used = try LocalizationAudit.sourceKeys(inSwiftFilesAt: Self.packageRoot.appendingPathComponent("Sources/ExplorerChromeUI"))
        let findings = LocalizationAudit.auditUsage(of: catalog, sourceKeys: used)
        #expect(findings.isEmpty, "\(findings.prefix(20))")
    }

    @Test func compiledBundleHasTheSameKeysAndPlaceholdersInEnglishAndGerman() {
        let findings = LocalizationAudit.auditBundle(ExplorerChromeUIResources.bundle, table: "ExplorerChromeUI")
        #expect(findings.isEmpty, "\(findings.prefix(20))")
    }

    @Test func tabStripStringsInBothLanguages() {
        LocalizationOverride.withLanguage("en") {
            #expect(loc("tabs.scroll.backward") == "Scroll tab list backward")
            #expect(loc("tabs.scroll.forward") == "Scroll tab list forward")
            #expect(loc("tabs.menu.closeToLeft") == "Close Tabs to the Left")
            #expect(loc("tag.tab.tooltip \("Red")") == "Items tagged “Red” on This Mac")
            #expect(loc("tag.tab.axLabel \("Red")") == "Red, tag")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(loc("tabs.scroll.backward") == "Tab-Liste zurückblättern")
            #expect(loc("tabs.scroll.forward") == "Tab-Liste vorblättern")
            #expect(loc("tabs.menu.closeToLeft") == "Tabs links schließen")
            #expect(loc("tag.tab.tooltip \("Rot")") == "Objekte mit dem Tag „Rot“ auf diesem Mac")
            #expect(loc("tag.tab.axLabel \("Rot")") == "Rot, Tag")
        }
    }

    @Test func addressStringsInBothLanguages() {
        LocalizationOverride.withLanguage("en") {
            #expect(loc("address.segment.help \(2) \(5)") == "Path component 2 of 5")
            #expect(loc("address.chevron.showAll \("Users")") == "Show All in “Users”")
            #expect(loc("address.chevron.contentsNotVisible") == "Contents not visible")
            #expect(loc("address.suggestions.count \(1)") == "1 suggestion")
            #expect(loc("address.suggestions.count \(3)") == "3 suggestions")
            #expect(loc("address.segment.commandClickHint") == "⌘-click opens in a new tab")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(loc("address.segment.help \(2) \(5)") == "Pfadkomponente 2 von 5")
            #expect(loc("address.chevron.showAll \("Users")") == "Alle in „Users“ anzeigen")
            #expect(loc("address.chevron.contentsNotVisible") == "Inhalt nicht sichtbar")
            #expect(loc("address.chevron.loading") == "Wird geladen\u{00A0}…")
            #expect(loc("address.suggestions.count \(1)") == "1 Vorschlag")
            #expect(loc("address.suggestions.count \(3)") == "3 Vorschläge")
            #expect(loc("address.suggestion.recentFolders") == "Benutzte Ordner")
        }
    }

    @Test func navigationToolTipsInBothLanguages() {
        LocalizationOverride.withLanguage("en") {
            #expect(NavigationButtonsController.toolTip(title: "Back", destination: "Downloads", destinationKey: locKey("navigation.back.toolTip"),
                                                        shortcut: "⌘[") == "Back to “Downloads” (⌘[)")
            #expect(NavigationButtonsController.toolTip(title: "Back", destination: nil, destinationKey: locKey("navigation.back.toolTip"),
                                                        shortcut: "⌘[") == "Back (⌘[)")
            #expect(NavigationButtonsController.toolTip(title: "Refresh", destination: "Documents", destinationKey: locKey("navigation.refresh.toolTip"),
                                                        shortcut: "⌘R") == "Refresh “Documents” (⌘R)")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(NavigationButtonsController.toolTip(title: "Zurück", destination: "Downloads", destinationKey: locKey("navigation.back.toolTip"),
                                                        shortcut: "⌘Ö") == "Zurück zu „Downloads“ (⌘Ö)")
            #expect(NavigationButtonsController.toolTip(title: "Aktualisieren", destination: "Dokumente",
                                                        destinationKey: locKey("navigation.refresh.toolTip"), shortcut: "⌘R") == "„Dokumente“ aktualisieren (⌘R)")
            #expect(NavigationButtonsController.toolTip(title: "Nach oben", destination: "Benutzer", destinationKey: locKey("navigation.up.toolTip"),
                                                        shortcut: "⌘↑") == "Nach oben zu „Benutzer“ (⌘↑)")
        }
    }

    @Test func searchStringsInBothLanguages() {
        LocalizationOverride.withLanguage("en") {
            #expect(loc("search.ui.suggestions.recent") == "Recent searches")
            #expect(loc("search.ui.suggestions.filters") == "Add a Search Filter")
            #expect(loc("suggestions.accessibility.label") == "Suggestions")
            #expect(loc("suggestions.remove") == "Remove from History")
            #expect(loc("tag.showAll \("Red")") == "Show All Items Tagged “Red”")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(loc("search.ui.suggestions.recent") == "Letzte Suchvorgänge")
            #expect(loc("search.ui.suggestions.filters") == "Suchfilter hinzufügen")
            #expect(loc("search.ui.recent.none") == "Keine letzten Suchvorgänge")
            #expect(loc("suggestions.accessibility.label") == "Vorschläge")
            #expect(loc("suggestions.remove") == "Aus dem Verlauf entfernen")
            #expect(loc("tag.showAll \("Rot")") == "Alle Objekte mit dem Tag „Rot“ anzeigen")
            #expect(loc("tag.color.6") == "Rot")
        }
    }
}
