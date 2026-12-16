import ExplorerCore
import Foundation
import Testing
@testable import ExplorerStores

/// The ExplorerStores String Catalog checked with Core's ``LocalizationAudit`` (§8, MAC-G088).
struct LocalizationTests {
    static let packageRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let catalogURL = packageRoot.appendingPathComponent("Sources/ExplorerStores/Resources/ExplorerStores.xcstrings")
    static var catalogExists: Bool { FileManager.default.fileExists(atPath: catalogURL.path) }

    /// Keys with integer placeholders that are not counts (a number in a name, a count shown
    /// as a plain figure in a preview row).
    static let nonCountKeys: Set<String> = ["library.new.numberedName %@ %lld", "transfer.preview.line %@ %lld"]

    /// The key prefixes this package owns.
    static let prefixes = ["favorites.", "library.", "network.", "savedSearch.", "settings.", "transfer."]

    @Test func resourceBundleIsAvailable() {
        #expect(ExplorerStoresResources.bundle.bundleURL.pathExtension == "bundle")
    }

    @Test(.enabled(if: LocalizationTests.catalogExists))
    func catalogPassesTheAudit() throws {
        let catalog = try LocalizationAudit.Catalog(contentsOf: Self.catalogURL)
        #expect(catalog.keys.count > 20)
        let findings = LocalizationAudit.audit(catalog, options: .init(allowedKeyPrefixes: Self.prefixes, nonCountKeys: Self.nonCountKeys))
        #expect(findings.isEmpty, "\(findings.prefix(20))")
    }

    @Test(.enabled(if: LocalizationTests.catalogExists))
    func everyKeyIsUsedAndEveryUsedKeyExists() throws {
        let catalog = try LocalizationAudit.Catalog(contentsOf: Self.catalogURL)
        let used = try LocalizationAudit.sourceKeys(inSwiftFilesAt: Self.packageRoot.appendingPathComponent("Sources/ExplorerStores"))
        let findings = LocalizationAudit.auditUsage(of: catalog, sourceKeys: used)
        #expect(findings.isEmpty, "\(findings.prefix(20))")
    }

    @Test func compiledBundleHasTheSameKeysAndPlaceholdersInEnglishAndGerman() {
        let findings = LocalizationAudit.auditBundle(ExplorerStoresResources.bundle, table: "ExplorerStores")
        #expect(findings.isEmpty, "\(findings.prefix(20))")
    }

    @Test func lookupsFollowTheForcedLanguage() {
        #expect(LocalizationOverride.withLanguage("en") { loc("library.new.name") } == "New Library")
        #expect(LocalizationOverride.withLanguage("de") { loc("library.new.name") } == "Neue Bibliothek")
        #expect(LocalizationOverride.withLanguage("fr") { loc("library.new.name") } == "New Library")
        #expect(LocalizationOverride.withLanguage("de-AT") { loc("library.new.name") } == "Neue Bibliothek")
        #expect(LocalizationOverride.withLanguage("de") { locDynamic("transfer.section.tags") } == "Tags")
    }

    @Test func germanTextsUseTheBindingTerminology() {
        LocalizationOverride.withLanguage("de") {
            #expect(loc("settings.managed.footnote").contains("deiner"))
            #expect(SearchMSImport.folderChoicePrompt(for: "X").hasPrefix("Wähle"))
            #expect(!loc("transfer.section.pins").contains("Einfügen"))
        }
    }
}
