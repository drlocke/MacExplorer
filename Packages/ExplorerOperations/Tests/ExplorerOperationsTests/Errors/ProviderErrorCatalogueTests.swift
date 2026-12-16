import ExplorerCore
import Foundation
import Testing
@testable import ExplorerOperations

/// The provider table of OPS-G026, row by row, in English and German.
struct ProviderErrorCatalogueTests {
    struct Row: Sendable, CustomTestStringConvertible {
        var domain: String
        var code: Int
        var isRead: Bool
        var situation: ProviderErrorCatalogue.Situation
        var buttons: [RecoveryButton]
        var english: String
        var german: String
        var testDescription: String { "\(domain) \(code) → \(situation.rawValue)" }
    }

    static let provider = ProviderErrorCatalogue.fileProviderDomain
    static let rows: [Row] = [
        Row(domain: provider, code: -1003, isRead: false, situation: .storageFull, buttons: [.manageStorage, .ok],
            english: "“a.txt” couldn’t be uploaded because your OneDrive storage is full.", german: "„a.txt“ konnte nicht hochgeladen werden, da dein OneDrive-Speicher voll ist."),
        Row(domain: NSCocoaErrorDomain, code: NSUbiquitousFileNotUploadedDueToQuotaError, isRead: false, situation: .storageFull, buttons: [.manageStorage, .ok],
            english: "“a.txt” couldn’t be uploaded because your OneDrive storage is full.", german: "„a.txt“ konnte nicht hochgeladen werden, da dein OneDrive-Speicher voll ist."),
        Row(domain: provider, code: -1000, isRead: false, situation: .signedOut, buttons: [.openProvider, .skip, .cancel],
            english: "OneDrive is signed out. Sign in to OneDrive, then try again.", german: "OneDrive ist abgemeldet. Melde dich bei OneDrive an und versuche es dann erneut."),
        Row(domain: provider, code: -2001, isRead: false, situation: .providerNotRunning, buttons: [.openProvider, .tryAgain, .skip, .cancel],
            english: "OneDrive isn’t running. Open OneDrive, then try again.", german: "OneDrive wird nicht ausgeführt. Öffne OneDrive und versuche es dann erneut."),
        Row(domain: provider, code: -2013, isRead: false, situation: .providerNotRunning, buttons: [.openProvider, .tryAgain, .skip, .cancel],
            english: "OneDrive isn’t running. Open OneDrive, then try again.", german: "OneDrive wird nicht ausgeführt. Öffne OneDrive und versuche es dann erneut."),
        Row(domain: provider, code: -2014, isRead: false, situation: .providerNotRunning, buttons: [.openProvider, .tryAgain, .skip, .cancel],
            english: "OneDrive isn’t running. Open OneDrive, then try again.", german: "OneDrive wird nicht ausgeführt. Öffne OneDrive und versuche es dann erneut."),
        Row(domain: provider, code: -2011, isRead: false, situation: .domainDisabled, buttons: [.enableProvider, .cancel],
            english: "“OneDrive” is not enabled.", german: "„OneDrive“ ist nicht aktiviert."),
        Row(domain: provider, code: -2012, isRead: false, situation: .temporarilyUnavailable, buttons: [.tryAgain, .skip, .cancel],
            english: "OneDrive is temporarily unavailable.", german: "OneDrive ist vorübergehend nicht verfügbar."),
        Row(domain: provider, code: -1004, isRead: true, situation: .cannotDownload, buttons: [.tryAgain, .skip, .cancel],
            english: "“a.txt” can’t be downloaded because OneDrive can’t be reached.", german: "„a.txt“ kann nicht geladen werden, da OneDrive nicht erreichbar ist."),
        Row(domain: NSCocoaErrorDomain, code: NSUbiquitousFileUnavailableError, isRead: true, situation: .notYetUploaded, buttons: [.tryAgain, .skip, .cancel],
            english: "“a.txt” isn’t available yet because it hasn’t finished uploading from another device.", german: "„a.txt“ ist noch nicht verfügbar, da es auf einem anderen Gerät noch nicht vollständig hochgeladen wurde."),
        Row(domain: provider, code: -2005, isRead: false, situation: .cannotSynchronize, buttons: [.showInProvider, .ok],
            english: "“a.txt” can’t be synced by OneDrive.", german: "„a.txt“ kann von OneDrive nicht synchronisiert werden."),
        Row(domain: provider, code: -1006, isRead: false, situation: .deletionRejected, buttons: [.ok],
            english: "OneDrive didn’t allow “a.txt” to be deleted. It was restored.", german: "OneDrive hat das Löschen von „a.txt“ nicht zugelassen. Das Objekt wurde wiederhergestellt."),
        Row(domain: provider, code: -9999, isRead: false, situation: .extensionInternalError, buttons: [.tryAgain, .skip, .cancel],
            english: "Extension internal error.", german: "Interner Erweiterungsfehler."),
    ]

    @Test(arguments: rows)
    func tableRow(_ row: Row) {
        let situation = ProviderErrorCatalogue.situation(domain: row.domain, code: row.code, isRead: row.isRead)
        #expect(situation == row.situation)
        #expect(row.situation.buttons == row.buttons)
        let english = LocalizationOverride.withLanguage("en") { row.situation.message(itemName: "a.txt", providerName: "OneDrive") }
        let german = LocalizationOverride.withLanguage("de") { row.situation.message(itemName: "a.txt", providerName: "OneDrive") }
        #expect(english == row.english)
        #expect(german == row.german)
    }

    @Test func serverUnreachableOnWriteIsNoError() {
        let situation = ProviderErrorCatalogue.situation(domain: Self.provider, code: -1004, isRead: false)
        #expect(situation == .serverUnreachableOnWrite)
        #expect(situation?.isError == false)
        #expect(situation?.buttons.isEmpty == true)
        #expect(ProviderErrorCatalogue.situation(domain: NSCocoaErrorDomain, code: NSUbiquitousFileUbiquityServerNotAvailable, isRead: false) == .serverUnreachableOnWrite)
        #expect(ProviderErrorCatalogue.situation(domain: NSCocoaErrorDomain, code: NSUbiquitousFileUbiquityServerNotAvailable, isRead: true) == .cannotDownload)
    }

    @Test func temporarilyUnavailableRetriesAutomatically() {
        #expect(ProviderErrorCatalogue.Situation.temporarilyUnavailable.automaticRetryDelays == [.seconds(1), .seconds(5), .seconds(15)])
        #expect(ProviderErrorCatalogue.Situation.storageFull.automaticRetryDelays.isEmpty)
        #expect(ProviderErrorCatalogue.Situation.temporarilyUnavailable.isRetryable)
        #expect(!ProviderErrorCatalogue.Situation.storageFull.isRetryable)
    }

    @Test func readOnlySharesAndUnknownDomains() {
        #expect(ProviderErrorCatalogue.readOnlyShareSituation(posixCode: EACCES, sharedReadOnly: true) == .readOnlyShare)
        #expect(ProviderErrorCatalogue.readOnlyShareSituation(posixCode: EPERM, sharedReadOnly: true) == .readOnlyShare)
        #expect(ProviderErrorCatalogue.readOnlyShareSituation(posixCode: EACCES, sharedReadOnly: false) == nil)
        #expect(ProviderErrorCatalogue.situation(domain: NSPOSIXErrorDomain, code: Int(EIO)) == nil)
        #expect(ProviderErrorCatalogue.situation(domain: NSCocoaErrorDomain, code: NSFileReadNoSuchFileError) == nil)
        let readOnly = LocalizationOverride.withLanguage("de") { ProviderErrorCatalogue.Situation.readOnlyShare.message(itemName: "Team", providerName: "iCloud Drive") }
        #expect(readOnly == "Du kannst zu „Team“ keine Objekte hinzufügen, da der Ordner schreibgeschützt mit dir geteilt wird.")
    }

    @Test func cloudFailuresPresentTheProviderSheet() {
        var error = ExplorerError(.cloudProvider(code: -1000), url: URL(fileURLWithPath: "/tmp/a.txt"), domain: Self.provider, code: -1000)
        error.itemName = "a.txt"
        let failure = OperationFailure(error: error, item: error.url, context: FailureContext(phase: .destinationWrite, providerName: "Dropbox"))
        let presentation = LocalizationOverride.withLanguage("en") { FailurePresentation(failure) }
        #expect(presentation.message == "Dropbox is signed out. Sign in to Dropbox, then try again.")
        #expect(presentation.buttons == [.openProvider, .skip, .cancel])
        #expect(presentation.providerName == "Dropbox")
    }
}
