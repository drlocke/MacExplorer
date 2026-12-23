import Foundation
import Testing
@testable import ExplorerCore

/// The ExplorerCore String Catalog of WP-1a checked with ``LocalizationAudit`` (MAC-G088, OPS-G040).
struct CoreCatalogTests {
    static let packageRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let catalogURL = packageRoot.appendingPathComponent("Sources/ExplorerCore/Resources/ExplorerCore.xcstrings")
    static var catalogExists: Bool { FileManager.default.fileExists(atPath: catalogURL.path) }

    /// The prefixes of the model work package.
    static let modelPrefixes = ["property.", "bucket.", "format.", "error.", "kind.", "folderType.", "a11y.item."]

    /// Keys with integer placeholders that are not counts.
    static let nonCountKeys: Set<String> = [
        "bucket.header %@ %lld", "a11y.item.position %lld %lld", "a11y.item.cloud.syncingPercent %lld",
        "error.technicalDetails %lld %@ %@", "error.processFailed.message %@ %lld", "rules.pause.tooManyItems %lld",
    ]

    @Test(.enabled(if: CoreCatalogTests.catalogExists))
    func modelKeysPassTheAudit() throws {
        let catalog = try LocalizationAudit.Catalog(contentsOf: Self.catalogURL)
        let modelKeys = Set(catalog.keys.filter { key in Self.modelPrefixes.contains { key.hasPrefix($0) } })
        // 655 after the AQS keyword lists moved from the catalog into AQSKeywordTable (data, not UI text).
        #expect(modelKeys.count > 600)
        let findings = LocalizationAudit.audit(catalog, options: .init(nonCountKeys: Self.nonCountKeys))
            .filter { modelKeys.contains($0.key) }
        #expect(findings.isEmpty, "\(findings.prefix(20))")
    }

    @Test(.enabled(if: CoreCatalogTests.catalogExists))
    func everyKeyUsesTypographicApostrophesAndEllipses() throws {
        // The whole catalog, not only the model keys: ’ in English contractions, “…” without
        // a space in English and after a no-break space in German (D-12).
        let catalog = try LocalizationAudit.Catalog(contentsOf: Self.catalogURL)
        let rules: Set<LocalizationAudit.Rule> = [.asciiApostrophe, .asciiEllipsis, .englishEllipsisSpacing, .germanEllipsisSpacing]
        let findings = LocalizationAudit.audit(catalog, options: .init(nonCountKeys: Self.nonCountKeys)).filter { rules.contains($0.rule) }
        #expect(findings.isEmpty, "\(findings.prefix(20))")
    }

    @Test(.enabled(if: CoreCatalogTests.catalogExists))
    func everyModelKeyIsUsedAndEveryUsedKeyExists() throws {
        let catalog = try LocalizationAudit.Catalog(contentsOf: Self.catalogURL)
        let used = try LocalizationAudit.sourceKeys(inSwiftFilesAt: Self.packageRoot.appendingPathComponent("Sources/ExplorerCore"))
        let findings = LocalizationAudit.auditUsage(of: catalog, sourceKeys: used)
            .filter { finding in Self.modelPrefixes.contains { finding.key.hasPrefix($0) } }
        #expect(findings.isEmpty, "\(findings.prefix(20))")
    }

    @Test func compiledBundleHasTheSameKeysAndPlaceholdersInEnglishAndGerman() {
        let findings = LocalizationAudit.auditBundle(ExplorerCoreResources.bundle, table: "ExplorerCore")
        #expect(findings.isEmpty, "\(findings.prefix(20))")
    }

    @Test func lookupsFollowTheForcedLanguage() {
        #expect(LocalizationOverride.withLanguage("en") { loc("bucket.date.today") } == "Today")
        #expect(LocalizationOverride.withLanguage("de") { loc("bucket.date.today") } == "Heute")
        #expect(LocalizationOverride.withLanguage("fr") { loc("bucket.date.today") } == "Today")
        #expect(LocalizationOverride.withLanguage("de-CH") { loc("bucket.date.today") } == "Heute")
        #expect(LocalizationOverride.withLanguage("de") { FormattingLocalization.loc("format.size.bytes \(Int64(1_023))", locale: Locale(identifier: "en_US")) } == "1,023 Bytes")
    }
}
