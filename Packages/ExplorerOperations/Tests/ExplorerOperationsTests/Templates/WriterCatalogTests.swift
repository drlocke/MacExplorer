import ExplorerCore
import Foundation
import Testing
@testable import ExplorerOperations

/// The writer work package's part of the ExplorerOperations String Catalog checked with Core's
/// ``LocalizationAudit`` (MAC-G088, OPS-G037, OPS-G040, OPS-G041): complete English and German
/// values, matching placeholders, macOS/Windows German terminology, typographic quotes and
/// ellipses, every used key present and every key used.
@Suite(.timeLimit(.minutes(3)))
struct WriterCatalogTests {
    static let packageRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let catalogURL = packageRoot.appendingPathComponent("Sources/ExplorerOperations/Resources/ExplorerOperations.xcstrings")
    static var catalogExists: Bool { FileManager.default.fileExists(atPath: catalogURL.path) }

    /// The key prefixes of the writer jobs (archives, extraction, metadata, attributes,
    /// permissions, administrator prompts, templates).
    static let writerPrefixes = ["template.", "archive.", "extract.", "metadata.", "attributes.", "permissions.", "admin."]
    /// The source folders of the writer jobs.
    static let writerFolders = ["Archives", "Metadata", "Templates", "Privileged", "Permissions"]

    static func isWriterKey(_ key: String) -> Bool { writerPrefixes.contains { key.hasPrefix($0) } }

    /// Keys with integer placeholders that are not counts.
    static let nonCountKeys: Set<String> = []

    @Test(.enabled(if: WriterCatalogTests.catalogExists))
    func writerKeysPassTheAudit() throws {
        let catalog = try LocalizationAudit.Catalog(contentsOf: Self.catalogURL)
        let keys = Set(catalog.keys.filter(Self.isWriterKey))
        #expect(keys.count > 100)
        let findings = LocalizationAudit.audit(catalog, options: .init(nonCountKeys: Self.nonCountKeys)).filter { keys.contains($0.key) }
        #expect(findings.isEmpty, "\(findings.prefix(20))")
    }

    @Test(.enabled(if: WriterCatalogTests.catalogExists))
    func everyWriterKeyIsUsedAndEveryUsedKeyExists() throws {
        let catalog = try LocalizationAudit.Catalog(contentsOf: Self.catalogURL)
        var used = Set<String>()
        for folder in Self.writerFolders {
            used.formUnion(try LocalizationAudit.sourceKeys(inSwiftFilesAt: Self.packageRoot.appendingPathComponent("Sources/ExplorerOperations/\(folder)")))
        }
        #expect(!used.isEmpty)
        let findings = LocalizationAudit.auditUsage(of: catalog, sourceKeys: used).filter { finding in
            // Unused keys of other work packages sharing the catalog are theirs to check.
            finding.rule == .missingKey || Self.isWriterKey(finding.key)
        }
        #expect(findings.isEmpty, "\(findings.prefix(20))")
    }

    @Test func compiledBundleHasTheSameKeysAndPlaceholdersInEnglishAndGerman() {
        let findings = LocalizationAudit.auditBundle(ExplorerOperationsResources.bundle, table: "ExplorerOperations")
            .filter { Self.isWriterKey($0.key) }
        #expect(findings.isEmpty, "\(findings.prefix(20))")
    }

    @Test func lookupsFollowTheForcedLanguage() {
        #expect(LocalizationOverride.withLanguage("en") { loc("template.textDocument.newName") } == "New Text Document")
        #expect(LocalizationOverride.withLanguage("de") { loc("template.textDocument.newName") } == "Neues Textdokument")
        #expect(LocalizationOverride.withLanguage("fr") { loc("template.textDocument.newName") } == "New Text Document")
        #expect(LocalizationOverride.withLanguage("de-AT") { loc("template.textDocument.newName") } == "Neues Textdokument")
    }

    /// Task-local languages reach the private I/O queues of the jobs (names built there).
    @Test func theForcedLanguageReachesTheIOQueue() async throws {
        let queue = WriterIOQueue(label: "test.language")
        let german = try await LocalizationOverride.withLanguage("de") { try await queue.run { loc("template.bitmapImage.newName") } }
        #expect(german == "Neues Bitmapbild")
        let english = try await LocalizationOverride.withLanguage("en") { try await queue.run { loc("template.bitmapImage.newName") } }
        #expect(english == "New Bitmap Image")
    }
}
