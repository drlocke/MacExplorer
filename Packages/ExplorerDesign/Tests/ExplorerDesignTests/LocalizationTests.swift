import ExplorerCore
import Foundation
import Testing
@testable import ExplorerDesign

/// The ExplorerDesign String Catalog checked with Core's `LocalizationAudit` and lookups in both
/// languages (D-12, D-39, D-40 terminology).
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
struct LocalizationTests {
    static let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let catalogURL = packageRoot.appendingPathComponent("Sources/ExplorerDesign/Resources/ExplorerDesign.xcstrings")

    @Test func resourceBundleIsAvailable() {
        #expect(ExplorerDesignResources.bundle.bundleURL.pathExtension == "bundle")
    }

    @Test func catalogPassesTheAudit() throws {
        let catalog = try LocalizationAudit.Catalog(contentsOf: Self.catalogURL)
        #expect(catalog.keys.count >= 30)
        let findings = LocalizationAudit.audit(catalog, options: .init(allowedKeyPrefixes: ["design."]))
        #expect(findings.isEmpty, "\(findings.prefix(20))")
    }

    @Test func everyKeyIsUsedAndEveryUsedKeyExists() throws {
        let catalog = try LocalizationAudit.Catalog(contentsOf: Self.catalogURL)
        let used = try LocalizationAudit.sourceKeys(inSwiftFilesAt: Self.packageRoot.appendingPathComponent("Sources/ExplorerDesign"))
        let findings = LocalizationAudit.auditUsage(of: catalog, sourceKeys: used)
        #expect(findings.isEmpty, "\(findings.prefix(20))")
    }

    @Test func compiledBundleHasTheSameKeysAndPlaceholdersInEnglishAndGerman() {
        let findings = LocalizationAudit.auditBundle(ExplorerDesignResources.bundle, table: "ExplorerDesign")
        #expect(findings.isEmpty, "\(findings.prefix(20))")
    }

    @Test func dropMenuTitlesFollowTheGermanDecisions() {
        LocalizationOverride.withLanguage("de") {
            #expect(DropMenu.Choice.copy.title == "Hierher kopieren")
            #expect(DropMenu.Choice.move.title == "Hierher bewegen")
            #expect(DropMenu.Choice.createAlias.title == "Alias hier erstellen")
            #expect(DropMenu.Choice.cancel.title == "Abbrechen")
            #expect(DropMenu.Choice.extractHere.title == "Hier extrahieren")
        }
        LocalizationOverride.withLanguage("en") {
            #expect(DropMenu.Choice.copy.title == "Copy Here")
            #expect(DropMenu.Choice.move.title == "Move Here")
            #expect(DropMenu.Choice.createAlias.title == "Create Alias Here")
            #expect(DropMenu.Choice.cancel.title == "Cancel")
        }
    }

    @Test func dropDescriptionsInBothLanguages() {
        LocalizationOverride.withLanguage("en") {
            #expect(DropDescription(operation: .move, destinationName: "Docs").text == "Move to “Docs”")
            #expect(DropDescription(operation: .copy, destinationName: "Docs").text == "Copy to “Docs”")
            #expect(DropDescription(operation: .createAlias, destinationName: "Docs").text == "Create Alias in “Docs”")
            #expect(DropDescription(operation: .openWith(applicationName: "Preview")).text == "Open with Preview")
            #expect(DropDescription(operation: .moveToTrash).text == "Move to Trash")
        }
        LocalizationOverride.withLanguage("de") {
            // The Windows word order of the drop caption (VIEW-145): „Nach „Dokumente“ verschieben“.
            #expect(DropDescription(operation: .move, destinationName: "Dokumente").text == "Nach „Dokumente“ verschieben")
            #expect(DropDescription(operation: .copy, destinationName: "Docs").text == "Nach „Docs“ kopieren")
            #expect(DropDescription(operation: .createAlias, destinationName: "Docs").text == "Alias in „Docs“ erstellen")
            #expect(DropDescription(operation: .openWith(applicationName: "Vorschau")).text == "Öffnen mit Vorschau")
            #expect(DropDescription(operation: .moveToTrash).text == "In den Papierkorb legen")
        }
    }

    @Test func accessibilityWordsAreLowercaseStatesInEnglishAndGerman() {
        LocalizationOverride.withLanguage("en") {
            #expect(ItemStyle.MiniBadge.compressed.accessibilityDescription == "compressed")
            #expect(ItemStyle.MiniBadge.encrypted.accessibilityDescription == "encrypted")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(ItemStyle.MiniBadge.compressed.accessibilityDescription == "komprimiert")
            #expect(ItemStyle.MiniBadge.encrypted.accessibilityDescription == "verschlüsselt")
            #expect(ItemStyle.MiniBadge.hidden.accessibilityDescription == "ausgeblendet")
        }
    }
}
