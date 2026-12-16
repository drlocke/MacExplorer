import ExplorerCore
import Foundation

/// The cloud-provider error catalogue of OPS-G026: provider-specific messages and buttons for
/// iCloud Drive and File Provider domains (OneDrive, Dropbox, Google Drive …). The mapping table
/// is data, so every row is unit-tested.
public enum ProviderErrorCatalogue {
    /// `NSFileProviderErrorDomain`.
    public static let fileProviderDomain = "NSFileProviderErrorDomain"

    /// The situations of the table.
    public enum Situation: String, Hashable, Sendable, CaseIterable {
        /// Storage full (`insufficientQuota` −1003, `NSUbiquitousFileNotUploadedDueToQuotaError` 4354).
        case storageFull
        /// Signed out (`notAuthenticated` −1000).
        case signedOut
        /// Provider not running (`providerNotFound` −2001, `providerDomainNotFound` −2013,
        /// `applicationExtensionNotFound` −2014).
        case providerNotRunning
        /// The domain is disabled (`domainDisabled` −2011).
        case domainDisabled
        /// Temporarily unavailable (`providerDomainTemporarilyUnavailable` −2012): automatic
        /// retries after 1, 5 and 15 s first.
        case temporarilyUnavailable
        /// Server unreachable on write (`serverUnreachable` −1004,
        /// `NSUbiquitousFileUbiquityServerNotAvailable` 4355): not an error (OPS-G024).
        case serverUnreachableOnWrite
        /// An online-only file can't be downloaded (the same codes on a read).
        case cannotDownload
        /// Not yet uploaded by another device (`NSUbiquitousFileUnavailableError` 4353).
        case notYetUploaded
        /// Can't be synced (`cannotSynchronize` −2005).
        case cannotSynchronize
        /// A folder shared with the user as read-only (`EACCES`/`EPERM` and read-only share
        /// permissions).
        case readOnlyShare
        /// Deletion rejected (`deletionRejected` −1006).
        case deletionRejected
        /// The provider asks for authentication.
        case authenticationNeeded
        /// Anything else in `NSFileProviderErrorDomain`, also `localVersionConflictingWithServer`.
        case extensionInternalError

        /// Whether Try Again makes sense.
        public var isRetryable: Bool {
            switch self {
            case .providerNotRunning, .temporarilyUnavailable, .cannotDownload, .notYetUploaded, .extensionInternalError: true
            default: false
            }
        }

        /// The delays of the automatic retries before the sheet appears.
        public var automaticRetryDelays: [Duration] {
            self == .temporarilyUnavailable ? [.seconds(1), .seconds(5), .seconds(15)] : []
        }

        /// Whether the situation is reported at all (server unreachable on write is not).
        public var isError: Bool { self != .serverUnreachableOnWrite }

        /// The buttons of the sheet.
        public var buttons: [RecoveryButton] {
            switch self {
            case .storageFull: [.manageStorage, .ok]
            case .signedOut: [.openProvider, .skip, .cancel]
            case .providerNotRunning: [.openProvider, .tryAgain, .skip, .cancel]
            case .domainDisabled: [.enableProvider, .cancel]
            case .temporarilyUnavailable: [.tryAgain, .skip, .cancel]
            case .serverUnreachableOnWrite: []
            case .cannotDownload: [.tryAgain, .skip, .cancel]
            case .notYetUploaded: [.tryAgain, .skip, .cancel]
            case .cannotSynchronize: [.showInProvider, .ok]
            case .readOnlyShare: [.ok]
            case .deletionRejected: [.ok]
            case .authenticationNeeded: [.openProvider, .cancel]
            case .extensionInternalError: [.tryAgain, .skip, .cancel]
            }
        }

        /// The message, naming the item and the provider.
        public func message(itemName: String, providerName: String) -> String {
            switch self {
            case .storageFull: loc("ops.provider.storageFull \(itemName) \(providerName)")
            case .signedOut: loc("ops.provider.signedOut \(providerName)")
            case .providerNotRunning: loc("ops.provider.notRunning \(providerName)")
            case .domainDisabled: loc("ops.provider.domainDisabled \(providerName)")
            case .temporarilyUnavailable: loc("ops.provider.temporarilyUnavailable \(providerName)")
            case .serverUnreachableOnWrite: loc("ops.provider.waitingToUpload \(providerName)")
            case .cannotDownload: loc("ops.provider.cannotDownload \(itemName) \(providerName)")
            case .notYetUploaded: loc("ops.provider.notYetUploaded \(itemName)")
            case .cannotSynchronize: loc("ops.provider.cannotSynchronize \(itemName) \(providerName)")
            case .readOnlyShare: loc("ops.provider.readOnlyShare \(itemName)")
            case .deletionRejected: loc("ops.provider.deletionRejected \(providerName) \(itemName)")
            case .authenticationNeeded: loc("ops.provider.authenticationNeeded")
            case .extensionInternalError: loc("ops.provider.internalError")
            }
        }
    }

    /// The situation for a provider error. `isRead` distinguishes downloads (server unreachable →
    /// can't be downloaded) from writes (server unreachable → waiting to upload).
    public static func situation(for error: NSError, isRead: Bool = false) -> Situation? {
        situation(domain: error.domain, code: error.code, isRead: isRead)
    }

    /// The situation for a domain and code (see ``Situation``).
    public static func situation(domain: String, code: Int, isRead: Bool = false) -> Situation? {
        switch domain {
        case fileProviderDomain:
            switch code {
            case -1003: return .storageFull
            case -1000: return .signedOut
            case -2001, -2013, -2014: return .providerNotRunning
            case -2011: return .domainDisabled
            case -2012: return .temporarilyUnavailable
            case -1004: return isRead ? .cannotDownload : .serverUnreachableOnWrite
            case -2005: return .cannotSynchronize
            case -1006: return .deletionRejected
            default: return .extensionInternalError
            }
        case NSCocoaErrorDomain:
            switch code {
            case NSUbiquitousFileNotUploadedDueToQuotaError: return .storageFull
            case NSUbiquitousFileUbiquityServerNotAvailable: return isRead ? .cannotDownload : .serverUnreachableOnWrite
            case NSUbiquitousFileUnavailableError: return .notYetUploaded
            default: return nil
            }
        default:
            return nil
        }
    }

    /// The situation for an access error on an item shared with the user as read-only.
    public static func readOnlyShareSituation(posixCode: Int32?, sharedReadOnly: Bool) -> Situation? {
        guard sharedReadOnly, let posixCode, posixCode == EACCES || posixCode == EPERM else { return nil }
        return .readOnlyShare
    }
}
