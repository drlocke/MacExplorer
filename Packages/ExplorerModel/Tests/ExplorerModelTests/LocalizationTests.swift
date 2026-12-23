import ExplorerCore
import Foundation
import Testing
@testable import ExplorerModel

/// The ExplorerModel String Catalog checked with Core's ``LocalizationAudit`` (§8, D-12, D-39, D-40).
nonisolated struct LocalizationTests {
    static let packageRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let catalogURL = packageRoot.appendingPathComponent("Sources/ExplorerModel/Resources/ExplorerModel.xcstrings")
    static var catalogExists: Bool { FileManager.default.fileExists(atPath: catalogURL.path) }

    /// Keys with integer placeholders that are not counts (positions).
    static let nonCountKeys: Set<String> = [
        "accessibility.tab.moved %lld %lld", "comparison.difference.position %lld %lld", "comparison.progress.contents %lld %lld",
        "comparison.result.bytes.first %lld", "rules.status.tooManyItems %lld",
    ]

    /// The key prefixes this package owns.
    static let prefixes = [
        "accessibility.", "clipboard.", "cloudSpace.", "commandFinder.", "comparison.", "dialog.", "drop.", "dropBox.", "gallery.", "home.", "link.", "loading.", "location.", "metadata.",
        "navigation.", "navigationPane.", "open.", "operation.", "paste.", "quickLook.", "redo.", "rename.", "rules.", "search.", "selection.", "servers.",
        "shortcuts.", "status.", "storage.", "tab.", "trash.", "tree.", "undo.", "volumePolicy.",
    ]

    @Test func resourceBundleIsAvailable() {
        #expect(ExplorerModelResources.bundle.bundleURL.pathExtension == "bundle")
    }

    @Test(.enabled(if: LocalizationTests.catalogExists))
    func catalogPassesTheAudit() throws {
        let catalog = try LocalizationAudit.Catalog(contentsOf: Self.catalogURL)
        #expect(catalog.keys.count > 150)
        let findings = LocalizationAudit.audit(catalog, options: .init(allowedKeyPrefixes: Self.prefixes, nonCountKeys: Self.nonCountKeys))
        #expect(findings.isEmpty, "\(findings.prefix(20))")
    }

    @Test(.enabled(if: LocalizationTests.catalogExists))
    func everyKeyIsUsedAndEveryUsedKeyExists() throws {
        let catalog = try LocalizationAudit.Catalog(contentsOf: Self.catalogURL)
        let used = try LocalizationAudit.sourceKeys(inSwiftFilesAt: Self.packageRoot.appendingPathComponent("Sources/ExplorerModel"))
        let findings = LocalizationAudit.auditUsage(of: catalog, sourceKeys: used)
        #expect(findings.isEmpty, "\(findings.prefix(20))")
    }

    @Test func compiledBundleHasTheSameKeysAndPlaceholdersInEnglishAndGerman() {
        let findings = LocalizationAudit.auditBundle(ExplorerModelResources.bundle, table: "ExplorerModel")
        #expect(findings.isEmpty, "\(findings.prefix(20))")
    }

    @Test func lookupsFollowTheForcedLanguage() {
        #expect(LocalizationOverride.withLanguage("en") { NavigationTexts.unavailableTitle } == "Location is not available")
        #expect(LocalizationOverride.withLanguage("de") { NavigationTexts.unavailableTitle } == "Speicherort nicht verfügbar")
        #expect(LocalizationOverride.withLanguage("fr") { NavigationTexts.unavailableTitle } == "Location is not available")
        #expect(LocalizationOverride.withLanguage("de-AT") { loc("clipboard.nothingToPaste") } == "Nichts zum Einsetzen")
    }

    @Test func pluralsAndSubstitutionsResolve() {
        LocalizationOverride.withLanguage("en") {
            #expect(loc("clipboard.copied \(1)") == "1 item copied")
            #expect(loc("clipboard.copied \(3)") == "3 items copied")
            #expect(loc("accessibility.operation.copy.finished \(12) \("Downloads")") == "Copied 12 items to Downloads")
            #expect(loc("accessibility.operation.copy.finished \(1) \("Downloads")") == "Copied 1 item to Downloads")
            #expect(loc("metadata.confirm \("Dimensions") \(4812) \("server")").hasPrefix("Sorting by Dimensions needs to read 4"))
        }
        LocalizationOverride.withLanguage("de") {
            #expect(loc("clipboard.copied \(3)") == "3 Objekte kopiert")
            #expect(loc("accessibility.operation.trash.finished \(1)") == "1 Objekt in den Papierkorb gelegt")
            #expect(loc("accessibility.operation.copy.start \(12) \("Downloads")") == "12 Objekte werden nach „Downloads“ kopiert")
        }
    }

    @Test func germanTextsUseTheBindingTerminology() {
        LocalizationOverride.withLanguage("de") {
            #expect(loc("clipboard.nothingToPaste").contains("Einsetzen"))
            #expect(loc("accessibility.pane.navigation.shown").hasPrefix("Navigationsbereich"))
            #expect(loc("accessibility.pane.details.shown").hasPrefix("Detailbereich"))
            #expect(loc("accessibility.pane.preview.shown").hasPrefix("Vorschaubereich"))
            #expect(loc("drop.caption.delete") == "Endgültig löschen")
            #expect(loc("loading.workingOnIt") == "Wird bearbeitet\u{00A0}…")
            #expect(loc("navigation.accessDenied \("X")").hasPrefix("Du hast"))
        }
    }
}
