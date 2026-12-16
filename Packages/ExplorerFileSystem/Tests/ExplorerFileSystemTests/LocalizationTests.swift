import ExplorerCore
import Foundation
import Testing
@testable import ExplorerFileSystem

/// The ExplorerFileSystem String Catalog checked with Core's ``LocalizationAudit`` and the
/// English and German lookups of the package's texts.
struct LocalizationTests {
    static let packageRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let catalogURL = packageRoot.appendingPathComponent("Sources/ExplorerFileSystem/Resources/ExplorerFileSystem.xcstrings")
    static var catalogExists: Bool { FileManager.default.fileExists(atPath: catalogURL.path) }

    /// Keys whose integer placeholder is not a count.
    static let nonCountKeys: Set<String> = ["fs.trash.deletedOnAnotherMac %lld"]

    @Test func resourceBundleIsAvailable() {
        #expect(ExplorerFileSystemResources.bundle.bundleURL.pathExtension == "bundle")
    }

    @Test(.enabled(if: LocalizationTests.catalogExists))
    func catalogPassesTheAudit() throws {
        let catalog = try LocalizationAudit.Catalog(contentsOf: Self.catalogURL)
        // The fixed Type texts (symbolic link, alias, shortcuts …) moved to Core's
        // TypeDescriptionResolver, which every package shares.
        #expect(catalog.keys.count >= 40)
        let findings = LocalizationAudit.audit(catalog, options: .init(nonCountKeys: Self.nonCountKeys, glossary: .builtIn))
        #expect(findings.isEmpty, "\(findings.prefix(20))")
    }

    @Test(.enabled(if: LocalizationTests.catalogExists))
    func everyKeyIsUsedAndEveryUsedKeyExists() throws {
        let catalog = try LocalizationAudit.Catalog(contentsOf: Self.catalogURL)
        let used = try LocalizationAudit.sourceKeys(inSwiftFilesAt: Self.packageRoot.appendingPathComponent("Sources/ExplorerFileSystem"))
        let findings = LocalizationAudit.auditUsage(of: catalog, sourceKeys: used)
        #expect(findings.isEmpty, "\(findings.prefix(20))")
    }

    @Test func compiledBundleHasTheSameKeysAndPlaceholdersInEnglishAndGerman() {
        let findings = LocalizationAudit.auditBundle(ExplorerFileSystemResources.bundle, table: "ExplorerFileSystem")
        #expect(findings.isEmpty, "\(findings.prefix(20))")
    }

    @Test func typeDescriptionsInBothLanguages() {
        let types = TypeDescriptions()
        #expect(LocalizationOverride.withLanguage("en") { types.typeDescription(kind: .symlink, name: "x", contentType: nil) } == "Symbolic Link")
        #expect(LocalizationOverride.withLanguage("de") { types.typeDescription(kind: .symlink, name: "x", contentType: nil) } == "Symbolischer Link")
        #expect(LocalizationOverride.withLanguage("en") { types.typeDescription(kind: .file, name: "a.url", contentType: nil) } == "Internet Shortcut")
        #expect(LocalizationOverride.withLanguage("de") { types.typeDescription(kind: .file, name: "a.webloc", contentType: nil) } == "Internetverknüpfung")
        #expect(LocalizationOverride.withLanguage("de") { types.typeDescription(kind: .file, name: "a.lnk", contentType: nil) } == "Windows-Verknüpfung")
        #expect(LocalizationOverride.withLanguage("en") { types.typeDescription(kind: .file, name: "a.zip", contentType: .zip) } == "Compressed (zipped) Folder")
        #expect(LocalizationOverride.withLanguage("de") { types.typeDescription(kind: .file, name: "a.zip", contentType: .zip) } == "ZIP-komprimierter Ordner")
        #expect(LocalizationOverride.withLanguage("de") { types.typeDescription(kind: .folder, name: "Ordner", contentType: .folder) } == "Ordner")
        #expect(LocalizationOverride.withLanguage("en") { types.typeDescription(kind: .file, name: "noext", contentType: nil) } == "File")
        #expect(LocalizationOverride.withLanguage("de") { types.typeDescription(kind: .file, name: "a.qqq9", contentType: nil) } == "QQQ9-Datei")
    }

    @Test func pluralsOfContainsAndDisconnectedNote() {
        let english = LocalizationOverride.withLanguage("en") { FolderSizeSnapshot(fileCount: 1_000, folderCount: 50).containsText }
        let german = LocalizationOverride.withLanguage("de") { FolderSizeSnapshot(fileCount: 1_000, folderCount: 50).containsText }
        #expect(english == "Contains: 1,000 Files, 50 Folders")
        #expect(german == "Enthält: 1.000 Dateien, 50 Ordner")
        #expect(LocalizationOverride.withLanguage("en") { FolderSizeSnapshot(fileCount: 1, folderCount: 1).containsText } == "Contains: 1 File, 1 Folder")
        #expect(LocalizationOverride.withLanguage("de") { FolderSizeSnapshot(fileCount: 1, folderCount: 0).containsText } == "Enthält: 1 Datei, 0 Ordner")
        #expect(LocalizationOverride.withLanguage("en") { TrashSnapshot.disconnectedNote(count: 3, volumeName: "KINGSTON") }
            == "3 items on “KINGSTON” aren’t shown because the drive isn’t connected.")
        #expect(LocalizationOverride.withLanguage("en") { TrashSnapshot.disconnectedNote(count: 1, volumeName: "KINGSTON") }
            == "1 item on “KINGSTON” isn’t shown because the drive isn’t connected.")
        #expect(LocalizationOverride.withLanguage("de") { TrashSnapshot.disconnectedNote(count: 3, volumeName: "KINGSTON") }
            == "3 Objekte auf „KINGSTON“ werden nicht angezeigt, da das Laufwerk nicht verbunden ist.")
    }

    @Test func featureTextsInBothLanguages() {
        func both(_ text: @autoclosure () -> String) -> (String, String) {
            (LocalizationOverride.withLanguage("en") { text() }, LocalizationOverride.withLanguage("de") { text() })
        }
        #expect(both(ListingBatch.limitedAccessText) == ("Limited access", "Eingeschränkter Zugriff"))
        #expect(both(FolderSizeSnapshot.someItemsUnreadableText) == ("Some items couldn’t be read.", "Einige Objekte konnten nicht gelesen werden."))
        #expect(both(TrashInventory.unknownOriginText) == ("Unknown", "Unbekannt"))
        #expect(both(TrashInventory.trashTitle) == ("Trash", "Papierkorb"))
        #expect(both(TrashInventory.otherComputersGroupTitle) == ("Items deleted on other computers", "Auf anderen Computern gelöschte Objekte"))
        #expect(both(ArchiveMessages.onlyZipAcceptsItems)
            == ("Items can only be added to ZIP archives.", "Objekte können nur zu ZIP-Archiven hinzugefügt werden."))
        #expect(both(ArchiveMessages.zstandardToolMissing)
            == ("Zstandard archives need the “zstd” tool, which isn’t installed on this Mac.",
                "Zstandard-Archive benötigen das Programm „zstd“, das auf diesem Mac nicht installiert ist."))
        #expect(both(ArchiveMessages.encryptionUnsupported)
            == ("This archive is encrypted with a method MacExplorer can’t open.",
                "Dieses Archiv ist mit einem Verfahren verschlüsselt, das MacExplorer nicht öffnen kann."))
        #expect(both(ArchiveMessages.readOnlyBadge) == ("Read-only", "Schreibgeschützt"))
        #expect(both(ArchiveMessages.passwordNeededTitle) == ("Password needed", "Kennwort erforderlich"))
        #expect(both(ArchiveMessages.passwordPrompt(fileName: "X.zip"))
            == ("The file “X.zip” is password protected. Enter the password below.",
                "Die Datei „X.zip“ ist kennwortgeschützt. Gib unten das Kennwort ein."))
        #expect(both(ArchiveMessages.wrongPassword) == ("The password is incorrect.", "Das Kennwort ist falsch."))
        #expect(both(ArchiveMessages.extractAllPrompt)
            == ("This app might need other files in the archive. Extract all files first?",
                "Diese App benötigt eventuell weitere Dateien aus dem Archiv. Zuerst alle Dateien extrahieren?"))
        #expect(both(LinkResolver.connectPrompt(server: "server", itemName: "X"))
            == ("Connect to “server” to open “X”?", "Mit „server“ verbinden, um „X“ zu öffnen?"))
        #expect(both(LinkResolver.showOriginalTitle) == ("Show Original", "Original zeigen"))
        #expect(both(SimplifiedPrivilege.readWrite.localizedName) == ("Read & Write", "Lesen & Schreiben"))
        #expect(both(SimplifiedPrivilege.readOnly.localizedName) == ("Read only", "Nur lesen"))
        #expect(both(SimplifiedPrivilege.writeOnly.localizedName) == ("Write only (Drop Box)", "Nur schreiben (Briefkasten)"))
        #expect(both(SimplifiedPrivilege.noAccess.localizedName) == ("No Access", "Keine Rechte"))
        #expect(both(PartialDownloadDetector.statusText()) == ("Incomplete download", "Download unvollständig"))
        #expect(both(PartialDownloadDetector.badgeText) == ("Partial download", "Unvollständiger Download"))
        #expect(both(QuarantineInfo.blockedExplanation)
            == ("This file came from another computer and might be blocked to help protect this Mac.",
                "Diese Datei stammt von einem anderen Computer und wurde möglicherweise zum Schutz dieses Macs blockiert."))
        #expect(both(QuarantineInfo.unblockAppWarning)
            == ("Removing the quarantine skips the macOS first-launch safety check.",
                "Durch das Entfernen der Quarantäne wird die Sicherheitsprüfung von macOS beim ersten Öffnen übersprungen."))
        let root = TrashRoot(url: URL(filePath: "/Volumes/X/.Trashes/501"), kind: .otherUser(uid: 501), volumeRoot: URL(filePath: "/Volumes/X"),
                             volumeName: "X", volumeUUID: nil)
        #expect(both(root.otherComputerLabel ?? "") == ("Deleted on another Mac (user 501)", "Auf einem anderen Mac gelöscht (Benutzer 501)"))
        #expect(both(TrashInventory.unreadableRootText(volumeName: "X"))
            == ("The Trash items on “X” can’t be read.", "Die Papierkorbobjekte auf „X“ können nicht gelesen werden."))
    }
}
