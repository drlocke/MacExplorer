import ExplorerCore
import Foundation
import Testing
@testable import ExplorerOperations

/// The ExplorerOperations String Catalog checked with ``LocalizationAudit`` (OPS-G037,
/// OPS-G040, MAC-G088): English and German for every key, placeholders, plurals, style and
/// terminology (D-12), and every key used by the sources.
struct OperationsCatalogTests {
    static let packageRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let catalogURL = packageRoot.appendingPathComponent("Sources/ExplorerOperations/Resources/ExplorerOperations.xcstrings")
    static var catalogExists: Bool { FileManager.default.fileExists(atPath: catalogURL.path) }

    /// Keys with integer placeholders that need no plural forms: codes, offsets, and the
    /// recovery status fragments ("5 moved, 7 still in …", "3 of 7 copied."), which follow a
    /// headline that carries the plural and read the same for every count in English and German.
    static let nonCountKeys: Set<String> = [
        "ops.error.attempts %lld", "ops.error.finderCode %lld", "ops.error.offset %lld",
        "ops.recovery.status.copy %lld %lld", "ops.recovery.status.move %lld %lld %@",
    ]

    /// The keys of the engine work package ("ops."); the package's other work packages audit
    /// their own prefixes.
    static let enginePrefix = "ops."

    static var options: LocalizationAudit.Options {
        LocalizationAudit.Options(nonCountKeys: nonCountKeys, titleCaseKeyPatterns: [#"^ops\.button\."#])
    }

    @Test(.enabled(if: OperationsCatalogTests.catalogExists))
    func everyEngineKeyPassesTheAudit() throws {
        let catalog = try LocalizationAudit.Catalog(contentsOf: Self.catalogURL)
        #expect(catalog.keys.filter { $0.hasPrefix(Self.enginePrefix) }.count > 200)
        let findings = LocalizationAudit.audit(catalog, options: Self.options).filter { $0.key.hasPrefix(Self.enginePrefix) }
        #expect(findings.isEmpty, "\(findings.prefix(20))")
    }

    @Test(.enabled(if: OperationsCatalogTests.catalogExists))
    func everyEngineKeyIsUsedAndEveryUsedKeyExists() throws {
        let catalog = try LocalizationAudit.Catalog(contentsOf: Self.catalogURL)
        let used = try LocalizationAudit.sourceKeys(inSwiftFilesAt: Self.packageRoot.appendingPathComponent("Sources/ExplorerOperations"))
        let findings = LocalizationAudit.auditUsage(of: catalog, sourceKeys: used).filter { $0.key.hasPrefix(Self.enginePrefix) }
        #expect(findings.isEmpty, "\(findings.prefix(20))")
    }

    @Test func theCompiledBundleMatchesInEnglishAndGerman() {
        let findings = LocalizationAudit.auditBundle(ExplorerOperationsResources.bundle, table: "ExplorerOperations")
        #expect(findings.isEmpty, "\(findings.prefix(20))")
    }

    @Test func lookupsFollowTheForcedLanguage() {
        #expect(LocalizationOverride.withLanguage("en") { loc("ops.button.tryAgain") } == "Try Again")
        #expect(LocalizationOverride.withLanguage("de") { loc("ops.button.tryAgain") } == "Erneut versuchen")
        #expect(LocalizationOverride.withLanguage("fr") { loc("ops.button.tryAgain") } == "Try Again", "other languages fall back to English")
    }
}
