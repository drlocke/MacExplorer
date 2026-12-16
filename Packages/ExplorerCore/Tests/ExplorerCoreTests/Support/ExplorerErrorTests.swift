import Foundation
import Testing
@testable import ExplorerCore

struct ExplorerErrorTests {
    private let file = URL(fileURLWithPath: "/Fixture/a.bin")

    // MARK: Mapping (plan §4.6)

    @Test(arguments: [
        (EACCES, "accessDenied"), (EPERM, "accessDenied"), (ENOENT, "notFound"), (EEXIST, "alreadyExists"), (ENOSPC, "diskFull"),
        (EDQUOT, "diskFull"), (ENAMETOOLONG, "nameTooLong"), (EROFS, "readOnlyVolume"), (EXDEV, "crossDeviceLinkUnsupported"),
        (ECANCELED, "cancelled"), (ETIMEDOUT, "timeout"), (EIO, "readFailed"), (EDEVERR, "deviceError"), (ENXIO, "deviceGone"),
        (ENODEV, "deviceGone"), (EPWROFF, "deviceNotReady"), (ENOTCONN, "networkLost"), (ESTALE, "networkLost"),
        (ECONNRESET, "networkLost"), (EMFILE, "tooManyOpenFiles"), (ENFILE, "systemFileTableFull"), (EBUSY, "fileInUse"),
        (ETXTBSY, "fileInUse"), (EFBIG, "fileTooLarge"), (ENOTSUP, "unsupported"), (EDEADLK, "notDownloaded"),
        (EHOSTUNREACH, "network.unreachable"), (EAUTH, "network.authenticationFailed"), (ELOOP, "underlying"),
    ])
    func posixMapping(code: Int32, classID: String) {
        #expect(ExplorerError.posix(code, url: file).kind.classID == classID)
        #expect(ExplorerError(POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO), url: file).kind.classID == classID)
    }

    @Test(arguments: [
        (ENOENT, "network.unreachable"), (EHOSTUNREACH, "network.unreachable"), (ETIMEDOUT, "network.unreachable"),
        (ECONNREFUSED, "network.unreachable"), (EAUTH, "network.authenticationFailed"), (EACCES, "network.authenticationFailed"),
        (EINVAL, "network.invalidAddress"), (ENOTSUP, "network.unsupportedServer"), (EEXIST, "network.alreadyMounted"),
        (ECANCELED, "network.userCancelled"),
    ])
    func networkMapping(code: Int32, classID: String) {
        #expect(ExplorerError.posix(code, context: .networkConnection).kind.classID == classID)
    }

    @Test func privacyContextTurnsEPERMIntoAPrivacyDenial() {
        #expect(ExplorerError.posix(EPERM, context: .privacyProtectedLocation).kind == .privacyDenied)
        #expect(ExplorerError.posix(EACCES, context: .privacyProtectedLocation).kind == .accessDenied)
    }

    @Test(arguments: [
        (NSFileNoSuchFileError, "notFound"), (NSFileReadNoSuchFileError, "notFound"), (NSFileReadNoPermissionError, "accessDenied"),
        (NSFileWriteNoPermissionError, "accessDenied"), (NSFileWriteFileExistsError, "alreadyExists"), (NSFileWriteOutOfSpaceError, "diskFull"),
        (NSFileWriteVolumeReadOnlyError, "readOnlyVolume"), (NSFileReadInvalidFileNameError, "invalidName"), (NSFileReadCorruptFileError, "corrupt"),
        (NSFileReadTooLargeError, "fileTooLarge"), (NSFileLockingError, "fileInUse"), (NSUserCancelledError, "cancelled"),
        (NSFeatureUnsupportedError, "unsupported"), (NSUbiquitousFileUnavailableError, "cloudProvider"), (NSFileReadUnknownError, "readFailed"),
        (NSFileWriteUnknownError, "writeFailed"), (99_999, "underlying"),
    ])
    func cocoaMapping(code: Int, classID: String) {
        #expect(ExplorerError(NSError(domain: NSCocoaErrorDomain, code: code), url: file).kind.classID == classID)
    }

    @Test func underlyingPOSIXErrorsRefineCocoaErrors() {
        let underlying = NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC))
        let error = ExplorerError(NSError(domain: NSCocoaErrorDomain, code: NSFileWriteUnknownError, userInfo: [NSUnderlyingErrorKey: underlying]))
        #expect(error.kind == .diskFull)
        #expect(error.posixCode == ENOSPC)
        let io = NSError(domain: NSCocoaErrorDomain, code: NSFileWriteUnknownError,
                         userInfo: [NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(EIO))])
        #expect(ExplorerError(io).kind == .writeFailed)
    }

    @Test func otherDomains() {
        #expect(ExplorerError(NSError(domain: NSURLErrorDomain, code: NSURLErrorCannotFindHost)).kind == .network(.unreachable))
        #expect(ExplorerError(NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut)).kind == .timeout)
        #expect(ExplorerError(NSError(domain: NSURLErrorDomain, code: NSURLErrorNetworkConnectionLost)).kind == .networkLost)
        #expect(ExplorerError(NSError(domain: NSOSStatusErrorDomain, code: -128)).kind == .cancelled)
        #expect(ExplorerError(NSError(domain: NSOSStatusErrorDomain, code: -128), context: .networkConnection).kind == .network(.userCancelled))
        #expect(ExplorerError(NSError(domain: NSOSStatusErrorDomain, code: -43)).kind == .notFound)
        #expect(ExplorerError(NSError(domain: "NSFileProviderErrorDomain", code: -1003)).kind == .cloudProvider(code: -1003))
        #expect(ExplorerError(CancellationError()).kind == .cancelled)
        let existing = ExplorerError(.diskFull)
        #expect(ExplorerError(existing, url: file).url == file)
        struct Custom: Error {}
        #expect(ExplorerError(Custom()).kind == .underlying)
    }

    // MARK: Messages (DEV-053, OPS-G021, OPS-066, OPS-069, OPS-071, OPS-072)

    @Test func networkMessagesInBothLanguages() {
        let server = #"\\server\share"#
        LocalizationOverride.withLanguage("en") {
            #expect(ExplorerError.network(.unreachable, server: server).message
                == "MacExplorer can’t reach “\(server)”. Check the spelling of the name, or check your network connection.")
            #expect(ExplorerError.network(.authenticationFailed).message == "Access is denied, or the user name or password is incorrect.")
            #expect(ExplorerError.network(.invalidAddress).message == "The server address isn’t valid.")
            #expect(ExplorerError.network(.unsupportedServer).message == "This kind of server isn’t supported on this Mac.")
            #expect(ExplorerError.network(.guestAccessDenied).message == "The server doesn’t allow guest access. Connect as a registered user.")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(ExplorerError.network(.unreachable, server: server).message
                == "MacExplorer kann „\(server)“ nicht erreichen. Überprüfe die Schreibweise oder deine Netzwerkverbindung.")
            #expect(ExplorerError.network(.authenticationFailed).message == "Zugriff verweigert, oder Benutzername oder Passwort sind falsch.")
            #expect(ExplorerError.network(.invalidAddress).message == "Die Serveradresse ist ungültig.")
            #expect(ExplorerError.network(.unsupportedServer).message == "Diese Art von Server wird auf diesem Mac nicht unterstützt.")
            #expect(ExplorerError.network(.guestAccessDenied).message == "Der Server erlaubt keinen Gastzugriff. Verbinde dich als registrierter Benutzer.")
        }
    }

    @Test func silentErrors() {
        #expect(!ExplorerError.posix(ECANCELED, context: .networkConnection).shouldPresentAlert)
        #expect(!ExplorerError(NSError(domain: NSOSStatusErrorDomain, code: -128), context: .networkConnection).shouldPresentAlert)
        #expect(!ExplorerError.posix(EEXIST, context: .networkConnection).shouldPresentAlert)
        #expect(!ExplorerError(.cancelled).shouldPresentAlert)
        #expect(ExplorerError.posix(ENOENT, context: .networkConnection).shouldPresentAlert)
    }

    @Test func technicalDetails() {
        LocalizationOverride.withLanguage("en") {
            #expect(ExplorerError.posix(EIO, url: file).technicalDetails == "Error 5 (EIO): Input/output error")
            #expect(ExplorerError.posix(EMFILE).technicalDetails == "Error 24 (EMFILE): Too many open files")
            #expect(ExplorerError.posix(ENOTSUP).technicalDetails == "Error 45 (ENOTSUP): Operation not supported")
            #expect(ExplorerError.posix(EAUTH, context: .networkConnection).technicalDetails.hasPrefix("Error 80 (EAUTH)"))
        }
        LocalizationOverride.withLanguage("de") {
            #expect(ExplorerError.posix(EIO).technicalDetails == "Fehler 5 (EIO): Input/output error")
        }
        #expect(ExplorerError.posixName(for: 1) == "EPERM")
        #expect(ExplorerError.posixName(for: 106) == "EQFULL")
        #expect(ExplorerError.posixName(for: 0) == nil)
        #expect(ExplorerError.posixName(for: 999) == nil)
    }

    @Test func messagesNameTheItem() {
        LocalizationOverride.withLanguage("en") {
            #expect(ExplorerError.posix(ENOENT, url: file).message == "“a.bin” can’t be found.")
            #expect(ExplorerError.posix(EMFILE).message == "MacExplorer has too many files open.")
            #expect(ExplorerError.posix(EMFILE).recovery == "Close some tabs or windows, then try again.")
            #expect(ExplorerError.posix(ENFILE).message == "Your Mac has too many files open.")
            #expect(ExplorerError(.readOnlyVolume, itemName: "IMG").message == "The volume “IMG” is read-only.")
            #expect(ExplorerError(.privacyDenied, itemName: "Documents").message == "MacExplorer doesn’t have permission to access “Documents”.")
            #expect(ExplorerError(.protectedBySystem, url: URL(fileURLWithPath: "/System/x")).message == "“x” can’t be modified because it’s protected by macOS.")
            #expect(ExplorerError(.fileTooLarge, url: file).message == "The file “a.bin” is too large for the destination file system.")
            #expect(ExplorerError(.deviceGone, itemName: "IMG").message == "“IMG” was disconnected.")
            #expect(ExplorerError(.archiveError(.unsafePath), itemName: "../../x").message == "“../../x” was skipped because it points outside the destination folder.")
            #expect(ExplorerError(.corrupt).message == "The file or directory is corrupted and unreadable.")
            #expect(ExplorerError(.processFailed(exitStatus: 2), itemName: "tar").message == "The tool “tar” failed with exit status 2.")
            #expect(ExplorerError(.notFound, url: URL(fileURLWithPath: "/Fixture/AC:DC.txt")).message == "“AC/DC.txt” can’t be found.")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(ExplorerError.posix(ENOENT, url: file).message == "„a.bin“ wurde nicht gefunden.")
            #expect(ExplorerError.posix(EMFILE).message == "MacExplorer hat zu viele Dateien geöffnet.")
            #expect(ExplorerError.posix(EMFILE).recovery == "Schließe einige Tabs oder Fenster und versuche es dann erneut.")
            #expect(ExplorerError.posix(ENFILE).message == "Auf deinem Mac sind zu viele Dateien geöffnet.")
            #expect(ExplorerError(.readOnlyVolume, itemName: "IMG").message == "Das Volume „IMG“ ist schreibgeschützt.")
            #expect(ExplorerError(.privacyDenied, itemName: "Dokumente").message == "MacExplorer hat keine Berechtigung, auf „Dokumente“ zuzugreifen.")
            #expect(ExplorerError(.deviceGone, itemName: "IMG").message == "„IMG“ wurde getrennt.")
            #expect(ExplorerError(.fileTooLarge, url: file).message == "Die Datei „a.bin“ ist zu groß für das Zieldateisystem.")
        }
    }

    @Test(arguments: ["en", "de"])
    func everyKindHasALocalizedMessage(language: String) {
        let kinds: [ExplorerError.Kind] = [
            .accessDenied, .notFound, .alreadyExists, .diskFull, .nameTooLong, .invalidName, .readOnlyVolume, .itemLocked,
            .crossDeviceLinkUnsupported, .sourceInsideDestination, .cancelled, .timeout, .unsupported, .processFailed(exitStatus: 1),
            .readFailed, .corrupt, .writeFailed, .deviceError, .deviceGone, .deviceNotReady, .networkLost, .sourceChanged,
            .tooManyOpenFiles, .systemFileTableFull, .fileInUse, .privacyDenied, .protectedBySystem, .fileTooLarge, .trashUnavailable,
            .cloudProvider(code: 1), .specialFile, .notDownloaded, .underlying,
        ] + ExplorerError.NetworkFailure.allCases.map { .network($0) } + ExplorerError.ArchiveFailure.allCases.map { .archiveError($0) }
        LocalizationOverride.withLanguage(language) {
            for kind in kinds {
                for error in [ExplorerError(kind), ExplorerError(kind, itemName: "Item")] {
                    let message = error.message
                    #expect(!message.isEmpty && !message.hasPrefix("error."), "\(kind)")
                    #expect(error.errorDescription == message)
                    if let recovery = error.recovery { #expect(!recovery.hasPrefix("error."), "\(kind)") }
                }
            }
        }
    }

    @Test func presentationFlagsAndBridging() {
        #expect(ExplorerError(.accessDenied).offersAdministratorRetry)
        #expect(!ExplorerError(.protectedBySystem).offersAdministratorRetry)
        #expect(!ExplorerError(.protectedBySystem).isRetryable)
        #expect(ExplorerError(.readFailed).isRetryable)
        let nsError = ExplorerError.posix(ENOENT, url: file) as NSError
        #expect(nsError.domain == ExplorerError.errorDomain)
        #expect(nsError.code == Int(ENOENT))
        #expect(nsError.userInfo[NSURLErrorKey] as? URL == file)
        #expect(ExplorerError.posix(EIO).description == "ExplorerError(readFailed, NSPOSIXErrorDomain 5)")
        #expect(ExplorerError.Kind.network(.unreachable).classID == "network.unreachable")
    }

    // MARK: Log lines (D-38)

    @Test func logDescriptionsStayEnglishInEveryLanguage() {
        let posix = ExplorerError.posix(EIO, url: file)
        let english = LocalizationOverride.withLanguage("en") { posix.logDescription }
        let german = LocalizationOverride.withLanguage("de") { posix.logDescription }
        #expect(english == "Error 5 (EIO): Input/output error")
        #expect(german == english)
        // The localized system description of a Cocoa error never reaches the log.
        let cocoa = NSError(domain: NSCocoaErrorDomain, code: NSFileReadCorruptFileError,
                            userInfo: [NSLocalizedDescriptionKey: "Die Datei ist beschädigt."])
        let mapped = ExplorerError.logDescription(of: cocoa)
        #expect(mapped == "Error \(NSFileReadCorruptFileError) (NSCocoaErrorDomain)")
        #expect(!mapped.contains("beschädigt"))
        let wrapped = NSError(domain: NSCocoaErrorDomain, code: NSFileReadNoPermissionError,
                              userInfo: [NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(EACCES)),
                                         NSLocalizedDescriptionKey: "Keine Berechtigung."])
        #expect(ExplorerError.logDescription(of: wrapped) == "Error 13 (EACCES): Permission denied")
        #expect(ExplorerError.logDescription(of: CocoaError(.fileNoSuchFile)) == "Error \(CocoaError.fileNoSuchFile.rawValue) (NSCocoaErrorDomain)")
        #expect(ExplorerError.logDescription(of: POSIXError(.ENOENT)) == "Error 2 (ENOENT): No such file or directory")
        // Swift errors keep their own (English) description.
        #expect(ExplorerError.logDescription(of: CancellationError()) == "CancellationError()")
        let decoding = DecodingError.keyNotFound(TestKey.name, .init(codingPath: [], debugDescription: "No value for name."))
        #expect(ExplorerError.logDescription(of: decoding).contains("No value for name."))
    }
}

/// A coding key for the decoding error of the log tests.
private enum TestKey: String, CodingKey {
    case name
}
