import ExplorerCore
import ExplorerOperations
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// The ExplorerDialogsUI String Catalog checked with Core's `LocalizationAudit` (§8, D-12,
/// D-39, D-40, OPS-G038) and lookups in both languages.
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct LocalizationTests {
    static let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let catalogURL = packageRoot.appendingPathComponent("Sources/ExplorerDialogsUI/Resources/ExplorerDialogsUI.xcstrings")

    /// The key prefixes this package owns.
    static let prefixes = ["about.", "aboutMac.", "accessibility.", "ask.", "blur.", "bulkRename.", "burnDisc.", "chooseApp.", "chooseDetails.", "cleanUp.",
                           "clipboard.", "cloudConflicts.", "cloudSpace.", "commandBar.", "comparisonCopy.", "confirm.", "connect.", "createArchive.", "defaultApps.", "diagnostics.",
                           "dialog.", "disconnect.", "diskImagePassword.", "extract.", "folderPicker.", "formatSheet.", "goToFolder.",
                           "importPictures.", "item.", "manageCollection.", "moreInfo.", "navigation.", "networkLocation.", "newAlias.",
                           "newDiskImage.", "newFromTemplate.", "onboarding.", "ops.", "personalData.", "properties.", "rules.", "saveSearch.", "serverEditor.",
                           "setting.", "settings.", "sshImport.", "summary.", "viewOptions.", "volumePassword."]
    /// Keys whose German text uses „Ihr“ in the third person ("their files"), quoted from the
    /// specification.
    static let thirdPersonKeys: Set<String> = ["manageCollection.explanation"]
    /// Integer placeholders that are not counts.
    static let nonCountKeys: Set<String> = ["accessibility.fileOperations.percent %lld", "comparisonCopy.summary.newAndReplaced %lld %lld",
                                             "rules.action.label %lld", "rules.announce.position %lld %lld", "rules.preview.match %lld %lld",
                                             "serverEditor.wayPosition %@ %lld %lld"]

    @Test func resourceBundleIsAvailable() {
        #expect(ExplorerDialogsUIResources.bundle.bundleURL.pathExtension == "bundle")
    }

    @Test func catalogPassesTheAudit() throws {
        let catalog = try LocalizationAudit.Catalog(contentsOf: Self.catalogURL)
        #expect(catalog.keys.count > 140)
        let findings = LocalizationAudit.audit(catalog, options: .init(allowedKeyPrefixes: Self.prefixes, nonCountKeys: Self.nonCountKeys,
                                                                              informalAddressAllowlist: Self.thirdPersonKeys))
        #expect(findings.isEmpty, "\(findings.prefix(20))")
    }

    @Test func everyKeyIsUsedAndEveryUsedKeyExists() throws {
        let catalog = try LocalizationAudit.Catalog(contentsOf: Self.catalogURL)
        let used = try LocalizationAudit.sourceKeys(inSwiftFilesAt: Self.packageRoot.appendingPathComponent("Sources/ExplorerDialogsUI"))
        let findings = LocalizationAudit.auditUsage(of: catalog, sourceKeys: used)
        #expect(findings.isEmpty, "\(findings.prefix(20))")
    }

    @Test func compiledBundleHasTheSameKeysAndPlaceholdersInEnglishAndGerman() {
        let findings = LocalizationAudit.auditBundle(ExplorerDialogsUIResources.bundle, table: "ExplorerDialogsUI")
        #expect(findings.isEmpty, "\(findings.prefix(20))")
    }

    @Test func lookupsFollowTheForcedLanguage() {
        #expect(LocalizationOverride.withLanguage("en") { loc("ops.progress.windowTitle") } == "File Operations")
        #expect(LocalizationOverride.withLanguage("de") { loc("ops.progress.windowTitle") } == "Dateivorgänge")
        #expect(LocalizationOverride.withLanguage("de") { loc("ops.conflict.title") } == "Dateien ersetzen oder überspringen")
        #expect(LocalizationOverride.withLanguage("de") { loc("dialog.applyToAll") } == "Für alle aktuellen Objekte wiederholen")
        #expect(LocalizationOverride.withLanguage("fr") { loc("dialog.tryAgain") } == "Try Again")
    }

    @Test func pluralsAndSubstitutionsResolveInBothLanguages() {
        LocalizationOverride.withLanguage("en") {
            #expect(loc("ops.conflicts.title \(1)") == "1 File Conflict")
            #expect(loc("ops.conflicts.title \(12)") == "12 File Conflicts")
            #expect(loc("ops.conflicts.summary \(3) \(12) \(2) \(7)") == "3 of 12 files will be replaced, 2 kept, 7 skipped")
            #expect(loc("ops.conflicts.summary \(1) \(1) \(0) \(0)") == "1 of 1 file will be replaced, 0 kept, 0 skipped")
            #expect(loc("ops.conflict.doThisForNext \(2)") == "Do this for the next 2 conflicts")
            #expect(loc("ops.summary.notCopied \(2)") == "2 items couldn’t be copied")
            #expect(loc("ops.summary.notCopied \(1)") == "1 item couldn’t be copied")
            #expect(loc("ops.rename.interrupted.bytes \(12) \(255)") == "12 of 255 bytes")
            #expect(loc("confirm.openMany.open \(23)") == "Are you sure you want to open 23 items?")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(loc("ops.conflicts.title \(1)") == "1 Dateikonflikt")
            #expect(loc("ops.conflicts.title \(12)") == "12 Dateikonflikte")
            #expect(loc("ops.conflicts.summary \(3) \(12) \(2) \(7)") == "3 von 12 Dateien werden ersetzt, 2 behalten, 7 übersprungen")
            #expect(loc("ops.conflicts.summary \(1) \(12) \(2) \(9)") == "1 von 12 Dateien wird ersetzt, 2 behalten, 9 übersprungen")
            #expect(loc("ops.conflict.doThisForNext \(2)") == "Für die nächsten 2 Konflikte übernehmen")
            #expect(loc("ops.summary.notCopied \(2)") == "2 Objekte konnten nicht kopiert werden")
            #expect(loc("ops.rename.interrupted.bytes \(12) \(255)") == "12 von 255 Bytes")
            #expect(loc("confirm.openMany.open \(23)") == "Möchtest du wirklich 23 Objekte öffnen?")
        }
    }

    @Test func germanTermsFollowTheDecisions() {
        LocalizationOverride.withLanguage("de") {
            #expect(loc("ops.rename.interrupted.button") == "Umbenennen\u{00A0}…")
            #expect(loc("navigation.fixAlias") == "Alias reparieren\u{00A0}…")
            #expect(loc("ops.undo.moveToTrash") == "In den Papierkorb legen")
            #expect(loc("ops.undo.undoRemaining") == "Rest widerrufen")
            #expect(loc("navigation.cantFind.message \("xyz")") == "MacExplorer kann „xyz“ nicht finden.")
            #expect(loc("navigation.cantFind.informative") == "Überprüfe die Schreibweise und versuche es erneut.")
            #expect(loc("ops.progress.stopMoving.informative \("Downloads")") == "Bereits bewegte Objekte bleiben in „Downloads“.")
        }
    }
}
