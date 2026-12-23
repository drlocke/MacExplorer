import ExplorerCore
import Foundation
import Testing
@testable import ExplorerCommands

/// The ExplorerCommands String Catalog checked with Core's ``LocalizationAudit`` (§8, D-12, D-39, D-40).
nonisolated struct LocalizationTests {
    static let packageRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let catalogURL = packageRoot.appendingPathComponent("Sources/ExplorerCommands/Resources/ExplorerCommands.xcstrings")
    static var catalogExists: Bool { FileManager.default.fileExists(atPath: catalogURL.path) }

    /// Keys with integer placeholders that are not counts (positions).
    static let nonCountKeys: Set<String> = [
        "accessibility.column.moved %@ %lld", "accessibility.item.moved %@ %lld %lld", "cloud.conflicts.question %@ %lld", "column.filter.bucket %@ %lld",
        "servers.feedback.checkedAll %lld %lld",
    ]

    /// The key prefixes this package owns.
    static let prefixes = [
        "accessibility.", "address.", "clipboard.", "cloud.", "column.", "command.", "common.", "compare.", "debug.", "defaultBrowser.", "drive.", "file.", "help.",
        "image.", "library.", "media.", "nav.", "network.", "open.", "otherSide.", "print.", "search.", "server.", "servers.", "share.", "tag.", "tools.", "trash.", "update.", "view.", "window.",
        "workspace.",
    ]

    @Test func resourceBundleIsAvailable() {
        #expect(ExplorerCommandsResources.bundle.bundleURL.pathExtension == "bundle")
    }

    @Test(.enabled(if: LocalizationTests.catalogExists))
    func catalogPassesTheAudit() throws {
        let catalog = try LocalizationAudit.Catalog(contentsOf: Self.catalogURL)
        #expect(catalog.keys.count > 30)
        let findings = LocalizationAudit.audit(catalog, options: .init(allowedKeyPrefixes: Self.prefixes, nonCountKeys: Self.nonCountKeys))
        #expect(findings.isEmpty, "\(findings.prefix(20))")
    }

    @Test(.enabled(if: LocalizationTests.catalogExists))
    func everyKeyIsUsedAndEveryUsedKeyExists() throws {
        let catalog = try LocalizationAudit.Catalog(contentsOf: Self.catalogURL)
        let used = try LocalizationAudit.sourceKeys(inSwiftFilesAt: Self.packageRoot.appendingPathComponent("Sources/ExplorerCommands"))
        let findings = LocalizationAudit.auditUsage(of: catalog, sourceKeys: used)
        #expect(findings.isEmpty, "\(findings.prefix(20))")
    }

    @Test func compiledBundleHasTheSameKeysAndPlaceholdersInEnglishAndGerman() {
        let findings = LocalizationAudit.auditBundle(ExplorerCommandsResources.bundle, table: "ExplorerCommands")
        #expect(findings.isEmpty, "\(findings.prefix(20))")
    }

    @Test func lookupsFollowTheForcedLanguage() {
        #expect(LocalizationOverride.withLanguage("en") { CommandTexts.nothingToPaste } == "Nothing to paste")
        #expect(LocalizationOverride.withLanguage("de") { CommandTexts.nothingToPaste } == "Nichts zum Einsetzen")
        #expect(LocalizationOverride.withLanguage("fr") { CommandTexts.nothingToPaste } == "Nothing to paste")
    }

    @Test func pluralsAndPositionalPlaceholdersResolve() {
        LocalizationOverride.withLanguage("en") {
            #expect(CommandTexts.closeWindowQuestion(4) == "Close this window with 4 tabs?")
            #expect(CommandTexts.linesCopied(1) == "1 line copied")
            #expect(CommandTexts.columnMoved("Title", position: 3) == "Title column moved to position 3")
            #expect(CommandTexts.cantFind("regedit") == "MacExplorer can’t find “regedit”.")
            #expect(CommandTexts.makeDefaultDetail(changes: "A", stays: "B") == "These open in MacExplorer:\nA\n\nThese stay with Finder:\nB")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(CommandTexts.closeWindowQuestion(4) == "Dieses Fenster mit 4 Tabs schließen?")
            #expect(CommandTexts.closeWindowQuestion(1) == "Dieses Fenster mit 1 Tab schließen?")
            #expect(CommandTexts.linesCopied(3) == "3 Zeilen kopiert")
            #expect(CommandTexts.columnMoved("Titel", position: 2) == "Spalte „Titel“ an Position 2 verschoben")
            #expect(CommandTexts.noApplicationMessage("X") == "Es ist kein Programm zum Öffnen des Dokuments „X“ festgelegt.")
        }
    }

    @Test func germanTextsUseTheBindingTerminologyAndTheDuForm() {
        LocalizationOverride.withLanguage("de") {
            #expect(CommandTexts.nothingToPaste.contains("Einsetzen"))
            #expect(CommandTexts.cantFind("x") == "MacExplorer kann „x“ nicht finden.")
            #expect(CommandTexts.chooseApplicationButton == "Programm auswählen\u{00A0}…")
            #expect(CommandTexts.showProtectedFilesQuestion.hasPrefix("Du hast"))
            #expect(CommandTexts.noRecentSearches == "Keine letzten Suchvorgänge")
        }
    }
}
