import Darwin
import ExplorerCore
import Foundation
import Testing
@testable import ExplorerOperations

/// The texts and buttons of the error sheets (OPS-065 … OPS-074, OPS-G021, OPS-G026,
/// OPS-G030 … OPS-G033, PANE-136) in English and German.
struct FailurePresentationTests {
    static let item = URL(fileURLWithPath: "/tmp/Folder/a.txt")

    static func failure(_ kind: ExplorerError.Kind, code: Int32? = nil, context: FailureContext = FailureContext(), admin: Bool = false, itemName: String? = nil) -> OperationFailure {
        var error = code.map { ExplorerError.posix($0, url: item) } ?? ExplorerError(kind, url: item)
        error.kind = kind
        if let itemName { error.itemName = itemName }
        return OperationFailure(error: error, item: item, isRetryable: ErrorClassifier.isRetryable(kind), canRetryAsAdministrator: admin, context: context)
    }

    static func present(_ failure: OperationFailure, language: String) -> FailurePresentation {
        LocalizationOverride.withLanguage(language) {
            FailurePresentation(failure, sizeFormatter: SizeFormatter(units: .binary, locale: Locale(identifier: language)), diskUtilityName: language == "de" ? "Festplattendienstprogramm" : "Disk Utility")
        }
    }

    @Test func destinationAccessDeniedOffersTheAdministrator() {
        let failure = Self.failure(.accessDenied, code: EACCES, context: FailureContext(phase: .create, role: .destination), admin: true)
        let en = Self.present(failure, language: "en")
        #expect(en.title == "Destination Folder Access Denied")
        #expect(en.message == "You need permission to perform this action.")
        #expect(en.buttons == [.continueAsAdministrator, .skip, .cancel])
        let de = Self.present(failure, language: "de")
        #expect(de.title == "Zugriff auf den Zielordner verweigert")
        #expect(de.message == "Du benötigst die Berechtigung, um diesen Vorgang auszuführen.")
        #expect(LocalizationOverride.withLanguage("de") { RecoveryButton.continueAsAdministrator.title() } == "Mit Administratorrechten fortfahren")
        // DEV-161: the sheet says that an administrator can do it, for the job's verb.
        #expect(en.informativeText == "You’ll need to provide administrator permission to copy to this folder.")
        #expect(de.informativeText == "Du musst Administratorberechtigungen erteilen, um in diesen Ordner zu kopieren.")
        // Without the administrator path the sheet has no such text.
        let plain = Self.present(Self.failure(.accessDenied, code: EACCES, context: FailureContext(phase: .create, role: .destination)), language: "en")
        #expect(plain.informativeText == nil)
        #expect(plain.buttons == [.skip, .cancel])
    }

    @Test func administratorPermissionTextsFollowTheOperation() {
        let cases: [(FileOperationKind?, Bool, String, String)] = [
            (.copy, false, "You’ll need to provide administrator permission to copy to this folder.",
             "Du musst Administratorberechtigungen erteilen, um in diesen Ordner zu kopieren."),
            (nil, false, "You’ll need to provide administrator permission to copy to this folder.",
             "Du musst Administratorberechtigungen erteilen, um in diesen Ordner zu kopieren."),
            (.move, false, "You’ll need to provide administrator permission to move to this folder.",
             "Du musst Administratorberechtigungen erteilen, um in diesen Ordner zu verschieben."),
            (.moveToTrash, false, "You’ll need to provide administrator permission to delete this file.",
             "Du musst Administratorberechtigungen erteilen, um diese Datei zu löschen."),
            (.deletePermanently, true, "You’ll need to provide administrator permission to delete this folder.",
             "Du musst Administratorberechtigungen erteilen, um diesen Ordner zu löschen."),
            (.rename, false, "You’ll need to provide administrator permission to rename this file.",
             "Du musst Administratorberechtigungen erteilen, um diese Datei umzubenennen."),
            (.batchRename, true, "You’ll need to provide administrator permission to rename this folder.",
             "Du musst Administratorberechtigungen erteilen, um diesen Ordner umzubenennen."),
            (.newFolder, true, "You’ll need to provide administrator permission to create items in this folder.",
             "Du musst Administratorberechtigungen erteilen, um in diesem Ordner Objekte zu erstellen."),
        ]
        for (operation, isFolder, english, german) in cases {
            #expect(LocalizationOverride.withLanguage("en") { FailurePresentation.administratorPermissionText(for: operation, isFolder: isFolder) } == english)
            #expect(LocalizationOverride.withLanguage("de") { FailurePresentation.administratorPermissionText(for: operation, isFolder: isFolder) } == german)
        }
    }

    @Test func sourceAccessDeniedOffersTryAgain() {
        let file = Self.present(Self.failure(.accessDenied, code: EACCES, context: FailureContext(phase: .sourceMetadataRead, role: .source)), language: "en")
        #expect(file.title == "File Access Denied")
        #expect(file.buttons == [.tryAgain, .skip, .cancel])
        #expect(file.defaultButton == .tryAgain)
        let folder = Self.present(Self.failure(.accessDenied, code: EACCES, context: FailureContext(phase: .sourceMetadataRead, role: .source, isFolder: true)), language: "de")
        #expect(folder.title == "Zugriff auf den Ordner verweigert")
    }

    @Test func protectedAndPrivacyTexts() {
        let protected = Self.present(Self.failure(.protectedBySystem, itemName: "Finder"), language: "en")
        #expect(protected.message == "“Finder” can’t be modified because it’s protected by macOS.")
        #expect(!protected.buttons.contains(.continueAsAdministrator))
        let privacy = Self.failure(.privacyDenied, code: EPERM, itemName: "Documents")
        #expect(Self.present(privacy, language: "en").message == "MacExplorer doesn’t have permission to access “Documents”.")
        #expect(Self.present(Self.failure(.privacyDenied, code: EPERM, itemName: "Dokumente"), language: "de").message == "MacExplorer hat keine Berechtigung, auf „Dokumente“ zuzugreifen.")
        #expect(Self.present(privacy, language: "en").buttons == [.openPrivacySettings, .skip, .cancel])
    }

    /// OPS-066: macOS App Management refuses changes of another developer's app bundle with
    /// `EPERM`; the sheet says so and opens Privacy & Security ▸ App Management.
    @Test func appManagementDenialsOpenTheirSettings() {
        let inside = URL(fileURLWithPath: "/Applications/Other.app/Contents/Resources/new.txt")
        let failure = ErrorClassifier.failure(errno: EPERM, phase: .create, url: inside, context: FailureContext(phase: .create, role: .destination))
        #expect(failure.error.kind == .privacyDenied)
        #expect(failure.context?.special == .appManagementDenied)
        #expect(!failure.canRetryAsAdministrator, "TCC is never bypassed")
        let en = Self.present(failure, language: "en")
        #expect(en.message == "MacExplorer was prevented from modifying apps on your Mac.")
        #expect(en.buttons == [.openAppManagementSettings, .skip, .cancel])
        #expect(en.title == nil)
        let de = Self.present(failure, language: "de")
        #expect(de.message == "MacExplorer wurde daran gehindert, Apps auf deinem Mac zu ändern.")
        #expect(LocalizationOverride.withLanguage("en") { RecoveryButton.openAppManagementSettings.title() } == "Open Privacy & Security Settings")
        #expect(LocalizationOverride.withLanguage("de") { RecoveryButton.openAppManagementSettings.title() } == "Einstellungen für Datenschutz & Sicherheit öffnen")
        #expect(RecoveryButton.openAppManagementSettings.recovery == nil, "the button only opens System Settings")
        // Deleting or replacing the app bundle itself is App Management too.
        let bundle = ErrorClassifier.failure(for: POSIXError(.EPERM), phase: .trash, url: URL(fileURLWithPath: "/Applications/Other.app"))
        #expect(bundle.context?.special == .appManagementDenied)
        // Plain permissions inside an app answer EACCES: Access Denied as usual.
        let permissions = ErrorClassifier.failure(errno: EACCES, phase: .create, url: inside)
        #expect(permissions.error.kind == .accessDenied && permissions.context?.special == nil)
        // SIP-protected apps stay "protected by macOS"; EPERM elsewhere stays Access Denied.
        let system = ErrorClassifier.failure(errno: EPERM, phase: .delete, url: URL(fileURLWithPath: "/System/Applications/Mail.app/Contents/Info.plist"))
        #expect(system.error.kind == .protectedBySystem && system.context?.special == nil)
        let plain = ErrorClassifier.failure(errno: EPERM, phase: .create, url: URL(fileURLWithPath: "/Users/alex/Projects/a.txt"))
        #expect(plain.error.kind == .accessDenied && plain.context?.special == nil)
        // A locked app is locked, not App Management.
        let locked = ErrorClassifier.classify(errno: EPERM, phase: .rename, flags: UInt32(UF_IMMUTABLE), applicationBundle: true)
        #expect(locked.kind == .itemLocked)
    }

    @Test func applicationBundlePaths() {
        #expect(ErrorClassifier.isInsideApplicationBundle("/Applications/Other.app"))
        #expect(ErrorClassifier.isInsideApplicationBundle("/Applications/Other.APP/Contents/MacOS/Other"))
        #expect(ErrorClassifier.isInsideApplicationBundle("/Users/alex/Applications/Tool.app/Contents/"))
        #expect(!ErrorClassifier.isInsideApplicationBundle("/Users/alex/Documents/notes.app.txt"))
        #expect(!ErrorClassifier.isInsideApplicationBundle("/Users/alex/.app"))
        #expect(!ErrorClassifier.isInsideApplicationBundle("/Applications"))
    }

    @Test func diskFullNamesTheVolumeAndTheNeededSpace() {
        let context = FailureContext(phase: .create, role: .destination, volumeName: "IMG", requiredBytes: 3 * 1_073_741_824)
        let en = Self.present(Self.failure(.diskFull, code: ENOSPC, context: context), language: "en")
        #expect(en.message.hasPrefix("There is not enough space on “IMG”. "))
        #expect(en.message.contains("GB is needed to copy these items."))
        #expect(en.buttons == [.tryAgain, .cancel, .openStorageSettings])
        let de = Self.present(Self.failure(.diskFull, code: ENOSPC, context: context), language: "de")
        #expect(de.message.hasPrefix("Auf „IMG“ ist nicht genügend Speicherplatz vorhanden."))
    }

    @Test func fileTooLargeAndNotFound() {
        let tooLarge = Self.present(Self.failure(.fileTooLarge, code: EFBIG, itemName: "movie.mov"), language: "de")
        #expect(tooLarge.title == "Datei zu groß")
        #expect(tooLarge.message == "Die Datei „movie.mov“ ist zu groß für das Zieldateisystem.")
        #expect(tooLarge.buttons == [.skip, .cancel])
        let missing = Self.present(Self.failure(.notFound, code: ENOENT, context: FailureContext(containingFolderName: "Downloads")), language: "de")
        #expect(missing.title == "Objekt nicht gefunden")
        #expect(missing.message == "Das Objekt wurde nicht gefunden. Es befindet sich nicht mehr in „Downloads“. Überprüfe den Speicherort und versuche es erneut.")
        #expect(missing.buttons == [.tryAgain, .skip, .cancel])
    }

    @Test func readOnlyVolumesAndNTFS() {
        let plain = Self.present(Self.failure(.readOnlyVolume, code: EROFS, context: FailureContext(volumeName: "IMG")), language: "en")
        #expect(plain.message == "The volume “IMG” is read-only.")
        #expect(plain.informativeText == nil)
        #expect(plain.buttons == [.ok])
        let ntfs = Self.present(Self.failure(.readOnlyVolume, code: EROFS, context: FailureContext(volumeName: "WIN", fileSystemType: "ntfs")), language: "de")
        #expect(ntfs.message == "Das Volume „WIN“ ist schreibgeschützt.")
        #expect(ntfs.informativeText == "macOS kann NTFS-Volumes lesen, aber nicht darauf schreiben.")
    }

    @Test func fileInUseNamesTheProcess() {
        let en = Self.present(Self.failure(.fileInUse, code: EBUSY, context: FailureContext(processName: "Preview")), language: "en")
        #expect(en.title == "File In Use")
        #expect(en.message == "The action can’t be completed because the file is open in Preview.")
        #expect(en.informativeText == "Close the file and try again.")
        #expect(en.buttons == [.tryAgain, .cancel])
        let folder = Self.present(Self.failure(.fileInUse, code: EBUSY, context: FailureContext(isFolder: true)), language: "de")
        #expect(folder.title == "Ordner wird verwendet")
    }

    @Test func descriptorExhaustionTexts() {
        let emfile = Self.present(Self.failure(.tooManyOpenFiles, code: EMFILE), language: "en")
        #expect(emfile.message == "MacExplorer has too many files open.")
        #expect(emfile.informativeText == "Close some tabs or windows, then try again.")
        #expect(emfile.buttons == [.tryAgain, .skip, .cancel])
        #expect(emfile.technicalDetails.contains("Error 24 (EMFILE)"))
        let deEMFILE = Self.present(Self.failure(.tooManyOpenFiles, code: EMFILE), language: "de")
        #expect(deEMFILE.message == "MacExplorer hat zu viele Dateien geöffnet.")
        let enfile = Self.present(Self.failure(.systemFileTableFull, code: ENFILE), language: "de")
        #expect(enfile.message == "Auf deinem Mac sind zu viele Dateien geöffnet. Beende Apps, die du nicht verwendest, und versuche es dann erneut.")
    }

    @Test func readFailuresOfferDiskUtilityAndTheRescueCopy() {
        let context = FailureContext(phase: .sourceDataRead, role: .source, volumeName: "USB", attempts: 1, failureOffset: 8_192)
        let en = Self.present(Self.failure(.readFailed, code: EIO, context: context, itemName: "a.bin"), language: "en")
        #expect(en.title == "Interrupted Action")
        #expect(en.message == "“a.bin” can’t be read from “USB”.")
        #expect(en.informativeText == "The disk may be damaged. You can check it with First Aid in Disk Utility.")
        #expect(en.buttons == [.tryAgain, .skip, .cancel, .openDiskUtility])
        #expect(en.detailButtons == [.copyReadableParts])
        #expect(en.technicalDetails.contains("-36"))
        #expect(en.technicalDetails.contains("8,192"))
        let de = Self.present(Self.failure(.readFailed, code: EIO, context: context, itemName: "a.bin"), language: "de")
        #expect(de.title == "Unterbrochene Aktion")
        #expect(de.message == "„a.bin“ kann nicht von „USB“ gelesen werden.")
        #expect(de.informativeText == "Das Medium ist möglicherweise beschädigt. Du kannst es mit „Erste Hilfe“ im Festplattendienstprogramm überprüfen.")
    }

    @Test func corruptWriteDeviceAndNetworkTexts() {
        #expect(Self.present(Self.failure(.corrupt, code: EIO), language: "en").message == "The file or directory is corrupted and unreadable.")
        #expect(Self.present(Self.failure(.writeFailed, code: EIO), language: "de").message == "Auf das Zielmedium kann nicht geschrieben werden.")
        #expect(Self.present(Self.failure(.deviceError, code: EDEVERR), language: "en").message == "The request could not be performed because of an I/O device error.")
        let gone = Self.present(Self.failure(.deviceGone, code: ENXIO, context: FailureContext(volumeName: "IMG")), language: "de")
        #expect(gone.message == "„IMG“ wurde getrennt.")
        #expect(gone.buttons == [.keepResumableCopy, .stop])
        #expect(Self.present(Self.failure(.networkLost, code: ENOTCONN), language: "en").message == "The specified network name is no longer available.")
    }

    @Test func unexpectedErrorsUseTheVerbOfTheJob() {
        let copying = Self.present(Self.failure(.underlying, context: FailureContext(operation: .copy)), language: "en")
        #expect(copying.message.hasPrefix("An unexpected error is keeping you from copying the file."))
        let deleting = Self.present(Self.failure(.underlying, context: FailureContext(operation: .moveToTrash)), language: "de")
        #expect(deleting.message.hasPrefix("Ein unerwarteter Fehler verhindert das Löschen der Datei."))
        let renaming = Self.present(Self.failure(.underlying, context: FailureContext(operation: .batchRename)), language: "en")
        #expect(renaming.message.contains("renaming"))
    }

    @Test func specialSituations() {
        var inside = FailureContext()
        inside.special = .destinationInsideSource
        let nested = Self.present(Self.failure(.sourceInsideDestination, context: inside), language: "de")
        #expect(nested.message == "Der Zielordner ist ein Unterordner des Quellordners.")
        #expect(nested.buttons == [.skip, .cancel])
        var same = FailureContext()
        same.special = .sameSourceAndDestination
        #expect(Self.present(Self.failure(.alreadyExists, context: same), language: "en").message == "The source and destination file names are the same.")
        var dropBox = FailureContext()
        dropBox.special = .undoInDropBox
        #expect(Self.present(Self.failure(.accessDenied, context: dropBox), language: "de").message == "Widerrufen nicht möglich, da sich die Objekte in einem Briefkasten befinden.")
    }

    @Test func pathTooLongOffersRename() {
        let destination = Self.present(Self.failure(.nameTooLong, code: ENAMETOOLONG, context: FailureContext(phase: .create, role: .destination)), language: "en")
        #expect(destination.title == "Destination Path Too Long")
        #expect(destination.buttons == [.rename, .tryAgain, .skip, .cancel])
        let source = Self.present(Self.failure(.nameTooLong, code: ENAMETOOLONG, context: FailureContext(phase: .sourceMetadataRead, role: .source)), language: "de")
        #expect(source.title == "Zielpfad zu lang")
        #expect(source.buttons == [.skip, .cancel])
    }

    @Test func attributeFailuresOfferIgnore() {
        let failure = Self.failure(.itemLocked, code: EPERM, context: FailureContext(phase: .destinationMetadata, operation: .setAttributes), itemName: "a.txt")
        let en = Self.present(failure, language: "en")
        #expect(en.message == "An error occurred applying attributes to the file: a.txt")
        #expect(en.buttons == [.ignore, .ignoreAll, .tryAgain, .cancel])
        #expect(RecoveryButton.ignore.recovery == .skip)
        #expect(RecoveryButton.ignoreAll.recovery == .skipAll)
        #expect(LocalizationOverride.withLanguage("de") { RecoveryButton.ignoreAll.title() } == "Alle ignorieren")
    }

    @Test func buttonRecoveriesAndTitles() {
        #expect(RecoveryButton.tryAgain.recovery == .retry)
        #expect(RecoveryButton.rename.recovery == .retry)
        #expect(RecoveryButton.copyReadableParts.recovery == .retry)
        #expect(RecoveryButton.continueAsAdministrator.recovery == .retryAsAdministrator)
        #expect(RecoveryButton.openDiskUtility.recovery == nil)
        #expect(RecoveryButton.stop.recovery == .cancel)
        LocalizationOverride.withLanguage("de") {
            #expect(RecoveryButton.tryAgain.title() == "Erneut versuchen")
            #expect(RecoveryButton.skip.title() == "Überspringen")
            #expect(RecoveryButton.openProvider.title(providerName: "OneDrive") == "OneDrive öffnen")
            #expect(RecoveryButton.rename.title() == "Umbenennen\u{00A0}…")
        }
        for button in RecoveryButton.allCases {
            let en = LocalizationOverride.withLanguage("en") { button.title(providerName: "X") }
            #expect(!en.hasPrefix("ops."), "\(button) has no English title")
        }
    }
}
