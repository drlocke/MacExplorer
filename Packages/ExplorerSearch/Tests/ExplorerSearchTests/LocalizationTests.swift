import ExplorerCore
import Foundation
import Testing
@testable import ExplorerSearch

/// The ExplorerSearch String Catalog checked with ``LocalizationAudit`` (SRCH-110, D-12,
/// D-39, D-40) and the English and German texts of the search messages.
struct LocalizationTests {
    static let packageRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let catalogURL = packageRoot.appendingPathComponent("Sources/ExplorerSearch/Resources/ExplorerSearch.xcstrings")
    static var catalogExists: Bool { FileManager.default.fileExists(atPath: catalogURL.path) }

    @Test func resourceBundleIsAvailable() {
        #expect(ExplorerSearchResources.bundle.bundleURL.pathExtension == "bundle")
    }

    @Test(.enabled(if: LocalizationTests.catalogExists))
    func catalogPassesTheAudit() throws {
        let catalog = try LocalizationAudit.Catalog(contentsOf: Self.catalogURL)
        #expect(catalog.keys.count >= 30)
        let findings = LocalizationAudit.audit(catalog, options: .init(allowedKeyPrefixes: ["search."]))
        #expect(findings.isEmpty, "\(findings.prefix(20))")
    }

    @Test(.enabled(if: LocalizationTests.catalogExists))
    func everyKeyIsUsedAndEveryUsedKeyExists() throws {
        let catalog = try LocalizationAudit.Catalog(contentsOf: Self.catalogURL)
        let used = try LocalizationAudit.sourceKeys(inSwiftFilesAt: Self.packageRoot.appendingPathComponent("Sources/ExplorerSearch"))
            .filter { $0.hasPrefix("search.") }
        let findings = LocalizationAudit.auditUsage(of: catalog, sourceKeys: used)
        #expect(findings.isEmpty, "\(findings.prefix(20))")
    }

    @Test func compiledBundleHasTheSameKeysAndPlaceholdersInEnglishAndGerman() {
        let findings = LocalizationAudit.auditBundle(ExplorerSearchResources.bundle, table: "ExplorerSearch")
        #expect(findings.isEmpty, "\(findings.prefix(20))")
    }

    @Test func statusTextsInBothLanguages() {
        var progress = SearchProgress()
        #expect(LocalizationOverride.withLanguage("en") { progress.statusText } == "Searching…")
        #expect(LocalizationOverride.withLanguage("de") { progress.statusText } == "Suche läuft\u{00A0}…")
        progress.isSearchingNetwork = true
        #expect(LocalizationOverride.withLanguage("en") { progress.statusText } == "Searching network location…")
        #expect(LocalizationOverride.withLanguage("de") { progress.statusText }.hasPrefix("Netzwerkort wird durchsucht"))
        // Unsupported languages fall back to English.
        #expect(LocalizationOverride.withLanguage("fr") { progress.statusText } == "Searching network location…")
    }

    @Test func sourceStatusAndSkipMessagesInBothLanguages() {
        let both = SearchSummary(sourcesUsed: [.spotlight, .crawler])
        let spotlight = SearchSummary(sourcesUsed: [.spotlight])
        let crawler = SearchSummary(sourcesUsed: [.nameIndex])
        #expect(LocalizationOverride.withLanguage("de") { both.sourceStatusText } == "Mit Spotlight und direkt in Ordnern durchsucht")
        #expect(LocalizationOverride.withLanguage("en") { spotlight.sourceStatusText } == "Searched with Spotlight")
        #expect(LocalizationOverride.withLanguage("de") { crawler.sourceStatusText } == "Ordner direkt durchsucht")
        #expect(SearchSummary(sourcesUsed: []).sourceStatusText == nil)
        #expect(LocalizationOverride.withLanguage("en") { SkippedFolderReason.privacyDenied.localizedDescription } == "Needs Full Disk Access")
        #expect(LocalizationOverride.withLanguage("de") { SkippedFolderReason.permissionDenied.localizedDescription } == "Keine Berechtigung")
        #expect(LocalizationOverride.withLanguage("de") { SkippedArchiveReason.tooManyEntries.localizedDescription } == "Mehr als 100.000 Objekte")
        #expect(LocalizationOverride.withLanguage("en") { SkippedArchiveReason.encrypted.localizedDescription } == "Encrypted")
        for reason in [SkippedFolderReason.permissionDenied, .privacyDenied, .unreachable, .notFound, .readFailed] {
            let english = LocalizationOverride.withLanguage("en") { reason.localizedDescription }
            let german = LocalizationOverride.withLanguage("de") { reason.localizedDescription }
            #expect(!english.hasPrefix("search.") && !german.hasPrefix("search.") && english != german, "\(reason)")
        }
        for reason in [SkippedArchiveReason.encrypted, .tooManyEntries, .suspiciousCompressionRatio, .unreadable] {
            let english = LocalizationOverride.withLanguage("en") { reason.localizedDescription }
            #expect(!english.hasPrefix("search."), "\(reason)")
        }
    }

    @Test func germanEllipsesHaveASpace() {
        let german = LocalizationOverride.withLanguage("de") { SearchSummary(skippedFolders: [SkippedFolder(url: URL(fileURLWithPath: "/x"), reason: .privacyDenied)]).grantFullDiskAccessTitle }
        #expect(german.map(LocalizationAudit.germanEllipsisIsSpaced) == true)
    }
}
