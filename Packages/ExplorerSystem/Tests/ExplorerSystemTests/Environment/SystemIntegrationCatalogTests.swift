import ExplorerCore
import Foundation
import Testing
@testable import ExplorerSystem

/// The system-integration keys of the ExplorerSystem String Catalog checked with Core's
/// ``LocalizationAudit`` (en + de, placeholders, plurals, du form, glossary, ellipsis spacing).
struct SystemIntegrationCatalogTests {
    static let packageRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let catalogURL = packageRoot.appendingPathComponent("Sources/ExplorerSystem/Resources/ExplorerSystem.xcstrings")
    static var catalogExists: Bool { FileManager.default.fileExists(atPath: catalogURL.path) }

    /// The key prefixes of this work package.
    static let prefixes = ["apps.", "terminal.", "security.", "appleEvents.", "defaultViewer.", "reset.", "finderImport.", "finderSidebar.",
                           "dock.", "versions.", "git.", "image.", "ai.", "sound.", "shortcuts."]

    /// Integer placeholders that are not counts.
    static let nonCountKeys: Set<String> = ["ai.section.slide %lld", "shortcuts.system.switchToDesktop %lld"]

    static let sourceFolders = ["Apps", "Integration", "Versions", "Git", "Actions", "Environment"]

    @Test(.enabled(if: SystemIntegrationCatalogTests.catalogExists))
    func keysPassTheAudit() throws {
        let catalog = try LocalizationAudit.Catalog(contentsOf: Self.catalogURL)
        let keys = Set(catalog.keys.filter { key in Self.prefixes.contains { key.hasPrefix($0) } })
        #expect(keys.count > 100)
        let findings = LocalizationAudit.audit(catalog, options: .init(nonCountKeys: Self.nonCountKeys))
            .filter { keys.contains($0.key) }
        #expect(findings.isEmpty, "\(findings.prefix(20))")
    }

    @Test(.enabled(if: SystemIntegrationCatalogTests.catalogExists))
    func everyKeyIsUsedAndEveryUsedKeyExists() throws {
        let catalog = try LocalizationAudit.Catalog(contentsOf: Self.catalogURL)
        var used = Set<String>()
        for folder in Self.sourceFolders {
            let url = Self.packageRoot.appendingPathComponent("Sources/ExplorerSystem/\(folder)")
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            used.formUnion(try LocalizationAudit.sourceKeys(inSwiftFilesAt: url))
        }
        let findings = LocalizationAudit.auditUsage(of: catalog, sourceKeys: used)
            .filter { finding in Self.prefixes.contains { finding.key.hasPrefix($0) } }
        #expect(findings.isEmpty, "\(findings.prefix(20))")
    }

    @Test func compiledBundleHasTheSameKeysAndPlaceholdersInEnglishAndGerman() {
        let findings = LocalizationAudit.auditBundle(ExplorerSystemResources.bundle, table: "ExplorerSystem")
            .filter { finding in Self.prefixes.contains { finding.key.hasPrefix($0) } }
        #expect(findings.isEmpty, "\(findings.prefix(20))")
    }

    @Test func lookupsFollowTheForcedLanguage() {
        #expect(integrationString("versions.empty", language: "en") == "No previous versions available.")
        #expect(integrationString("versions.empty", language: "de") == "Keine Vorgängerversionen verfügbar.")
        #expect(integrationString("versions.empty", language: "fr") == "No previous versions available.")
        #expect(LocalizationOverride.withLanguage("de") { ApplicationService.openConfirmationMessage(count: 23) } == "Möchtest du wirklich 23 Objekte öffnen?")
        #expect(LocalizationOverride.withLanguage("en") { ApplicationService.openConfirmationMessage(count: 1) } == "Are you sure you want to open 1 item?")
    }

    @Test func securityTextsNeverClaimAMalwareScan() throws {
        let catalog = try LocalizationAudit.Catalog(contentsOf: Self.catalogURL)
        for entry in catalog.entries where entry.key.hasPrefix("security.") {
            for values in entry.values.values {
                for value in values {
                    let text = value.text.lowercased()
                    for word in ["malware", "virus", "viren", "scan", "schadsoftware"] {
                        #expect(!text.contains(word), "\(entry.key): \(value.text)")
                    }
                }
            }
        }
    }
}
