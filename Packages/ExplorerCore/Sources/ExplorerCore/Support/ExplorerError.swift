import Foundation

/// The only error type that crosses package boundaries (plan §4.6, D-42).
///
/// Every error carries its class (``Kind``), the item it concerns and the technical origin
/// (domain, code, POSIX name) for the "More details" disclosure. POSIX and Cocoa errors are
/// mapped in exactly one place, ``init(_:url:context:)``. Messages name the item, explain the
/// reason in plain language and come with a recovery suggestion; German uses the du form.
public struct ExplorerError: Error, Hashable, Sendable {
    /// The error classes the areas need (plan §4.6, D-42, OPS-G029).
    public enum Kind: Hashable, Sendable {
        /// `EACCES`/`EPERM`: no permission for the item.
        case accessDenied
        /// `ENOENT`: the item does not exist (any more).
        case notFound
        /// `EEXIST`: an item with the name already exists.
        case alreadyExists
        /// `ENOSPC`/`EDQUOT`: not enough space on the destination.
        case diskFull
        /// `ENAMETOOLONG`: the name or path is too long for the file system.
        case nameTooLong
        /// The name contains characters the file system rejects.
        case invalidName
        /// `EROFS`: the volume is mounted read-only.
        case readOnlyVolume
        /// The item is locked (`uchg`).
        case itemLocked
        /// `EXDEV`: a hard link or rename across volumes.
        case crossDeviceLinkUnsupported
        /// A folder would be copied or moved into itself.
        case sourceInsideDestination
        /// The user cancelled the operation.
        case cancelled
        /// The operation or tool did not finish in time.
        case timeout
        /// Connecting to a server failed.
        case network(NetworkFailure)
        /// The operation is not supported for the item or the volume.
        case unsupported
        /// Reading or writing an archive failed.
        case archiveError(ArchiveFailure)
        /// A command-line tool exited with a non-zero status.
        case processFailed(exitStatus: Int32)
        /// `EIO` while reading.
        case readFailed
        /// The data is damaged.
        case corrupt
        /// `EIO` while writing.
        case writeFailed
        /// The device reported an error.
        case deviceError
        /// `ENXIO`/`ENODEV`: the device was disconnected.
        case deviceGone
        /// The device is not ready (no medium, still mounting).
        case deviceNotReady
        /// The connection to the server was lost during the operation.
        case networkLost
        /// The source changed while it was being copied.
        case sourceChanged
        /// `EMFILE`: the process ran out of file descriptors.
        case tooManyOpenFiles
        /// `ENFILE`: the system file table is full.
        case systemFileTableFull
        /// `EBUSY`/`ETXTBSY`: another process uses the item.
        case fileInUse
        /// macOS privacy protection (TCC) denied access.
        case privacyDenied
        /// The item is protected by System Integrity Protection.
        case protectedBySystem
        /// `EFBIG`: the file is too large for the destination file system (FAT32).
        case fileTooLarge
        /// The volume has no Trash (network shares, read-only media).
        case trashUnavailable
        /// A File Provider domain reported an error.
        case cloudProvider(code: Int)
        /// Sockets, FIFOs and device files cannot be copied.
        case specialFile
        /// A cloud-only (dataless) item could not be read because downloading was not allowed.
        case notDownloaded
        /// Any other error; the technical details carry domain and code (OPS-074).
        case underlying

        /// A stable identifier of the class, used for per-class policies such as
        /// "Do this for all current items" (OPS-065).
        public var classID: String {
            switch self {
            case .accessDenied: "accessDenied"
            case .notFound: "notFound"
            case .alreadyExists: "alreadyExists"
            case .diskFull: "diskFull"
            case .nameTooLong: "nameTooLong"
            case .invalidName: "invalidName"
            case .readOnlyVolume: "readOnlyVolume"
            case .itemLocked: "itemLocked"
            case .crossDeviceLinkUnsupported: "crossDeviceLinkUnsupported"
            case .sourceInsideDestination: "sourceInsideDestination"
            case .cancelled: "cancelled"
            case .timeout: "timeout"
            case .network(let failure): "network.\(failure.rawValue)"
            case .unsupported: "unsupported"
            case .archiveError(let failure): "archive.\(failure.rawValue)"
            case .processFailed: "processFailed"
            case .readFailed: "readFailed"
            case .corrupt: "corrupt"
            case .writeFailed: "writeFailed"
            case .deviceError: "deviceError"
            case .deviceGone: "deviceGone"
            case .deviceNotReady: "deviceNotReady"
            case .networkLost: "networkLost"
            case .sourceChanged: "sourceChanged"
            case .tooManyOpenFiles: "tooManyOpenFiles"
            case .systemFileTableFull: "systemFileTableFull"
            case .fileInUse: "fileInUse"
            case .privacyDenied: "privacyDenied"
            case .protectedBySystem: "protectedBySystem"
            case .fileTooLarge: "fileTooLarge"
            case .trashUnavailable: "trashUnavailable"
            case .cloudProvider: "cloudProvider"
            case .specialFile: "specialFile"
            case .notDownloaded: "notDownloaded"
            case .underlying: "underlying"
            }
        }
    }

    /// Network connection failures (DEV-053).
    public enum NetworkFailure: String, Hashable, Sendable, CaseIterable {
        /// `ENOENT`, `EHOSTUNREACH`, `ETIMEDOUT`, `ECONNREFUSED` while connecting.
        case unreachable
        /// `EAUTH` (80) or `EACCES` while connecting.
        case authenticationFailed
        /// `EINVAL`: the address is malformed.
        case invalidAddress
        /// `ENOTSUP`: the protocol is not supported on this Mac (DEV-051).
        case unsupportedServer
        /// `EEXIST`: the share is already mounted; reuse it silently.
        case alreadyMounted
        /// The server refuses guest access.
        case guestAccessDenied
        /// The user cancelled the authentication (−128, `ECANCELED`); no alert.
        case userCancelled
    }

    /// Archive failures (DEV-053 area 8, D-53).
    public enum ArchiveFailure: String, Hashable, Sendable, CaseIterable {
        /// The archive format is not supported.
        case unsupportedFormat
        /// The encryption method is not supported (encrypted 7z/RAR, D-53).
        case encryptionUnsupported
        /// The password is wrong.
        case wrongPassword
        /// The archive is damaged.
        case corrupt
        /// An entry path would leave the destination (DEV-090).
        case unsafePath
        /// The archive expands beyond the safe limits (DEV-090).
        case tooLarge
    }

    /// How an error was produced, which decides the class of ambiguous codes.
    public enum MappingContext: Hashable, Sendable {
        /// File-system work (the default).
        case fileSystem
        /// Connecting to a network server: `ENOENT`, `EACCES`, `EINVAL`, `ENOTSUP`, `EEXIST`
        /// mean the DEV-053 network failures.
        case networkConnection
        /// An item under a location protected by macOS privacy (TCC): `EPERM` is a privacy denial (OPS-072).
        case privacyProtectedLocation
    }

    /// The error class.
    public var kind: Kind
    /// The item the error concerns.
    public var url: URL?
    /// The name shown in the message (display form); defaults to the last component of ``url``.
    /// For volume, device, server and tool errors it names the volume, device, server or tool.
    public var itemName: String?
    /// The domain of the original error (`NSPOSIXErrorDomain`, `NSCocoaErrorDomain`, …).
    public var domain: String
    /// The code of the original error.
    public var code: Int
    /// The POSIX error number behind the error, if known.
    public var posixCode: Int32?
    /// The system's description of the original error (shown only in More details).
    public var underlyingDescription: String?

    /// An error of `kind`; the other values describe the item and the underlying error.
    public init(
        _ kind: Kind,
        url: URL? = nil,
        itemName: String? = nil,
        domain: String = "de.macexplorer.ExplorerError",
        code: Int = 0,
        posixCode: Int32? = nil,
        underlyingDescription: String? = nil
    ) {
        self.kind = kind
        self.url = url
        self.itemName = itemName
        self.domain = domain
        self.code = code
        self.posixCode = posixCode
        self.underlyingDescription = underlyingDescription
    }

    /// A POSIX error number mapped to its class (the same mapping as ``init(_:url:context:)``).
    public static func posix(_ code: Int32, url: URL? = nil, itemName: String? = nil, context: MappingContext = .fileSystem) -> ExplorerError {
        ExplorerError(
            kindForPOSIX(code, context: context), url: url, itemName: itemName, domain: NSPOSIXErrorDomain, code: Int(code),
            posixCode: code, underlyingDescription: String(cString: strerror(code))
        )
    }

    /// A network connection error for a server address (DEV-053).
    public static func network(_ failure: NetworkFailure, server: String? = nil, posixCode: Int32? = nil) -> ExplorerError {
        ExplorerError(
            .network(failure), itemName: server, domain: posixCode == nil ? "de.macexplorer.ExplorerError" : NSPOSIXErrorDomain,
            code: Int(posixCode ?? 0), posixCode: posixCode, underlyingDescription: posixCode.map { String(cString: strerror($0)) }
        )
    }

    // MARK: - Presentation

    /// The name shown in messages, if the error concerns a named item.
    public var displayItemName: String? {
        if let itemName, !itemName.isEmpty { return itemName }
        guard let url else { return nil }
        let name = url.lastPathComponent
        guard !name.isEmpty, name != "/" else { return url.path }
        return DisplayNameFormatter.defaultDisplayComponent(name)
    }

    /// The POSIX name of ``posixCode`` ("EIO").
    public var posixName: String? { posixCode.flatMap(Self.posixName(for:)) }

    /// "Error 5 (EIO): Input/output error" (More details, OPS-065, OPS-074).
    public var technicalDetails: String {
        let symbol = posixName ?? domain
        let message = underlyingDescription ?? posixCode.map { String(cString: strerror($0)) } ?? domain
        let number = Int64(posixCode.map(Int.init) ?? code)
        return loc("error.technicalDetails \(number) \(symbol) \(message)")
    }

    /// The technical details in English for the log ("Error 5 (EIO): Input/output error",
    /// "Error 260 (NSCocoaErrorDomain)"): the POSIX message of the C library, never the
    /// localized system description, so log lines stay English in every UI language (D-38).
    public var logDescription: String {
        if let posixCode {
            return "Error \(posixCode) (\(posixName ?? domain)): \(String(cString: strerror(posixCode)))"
        }
        return "Error \(code) (\(domain))"
    }

    /// The English log text of any error (D-38). Foundation and system errors (`NSError`,
    /// `CocoaError`, `POSIXError`, `URLError`), whose descriptions carry localized text, are
    /// mapped through ``init(_:url:context:)`` to their code and domain; Swift errors keep their
    /// own description (`DecodingError` names the failing key), which is never localized.
    public static func logDescription(of error: any Error) -> String {
        if let explorer = error as? ExplorerError { return explorer.logDescription }
        if type(of: error) is NSError.Type || error is CocoaError || error is POSIXError || error is URLError {
            return ExplorerError(error).logDescription
        }
        return String(describing: error)
    }

    /// Whether an alert should be shown (user cancellations and reused mounts are silent, DEV-053).
    public var shouldPresentAlert: Bool {
        switch kind {
        case .cancelled, .network(.userCancelled), .network(.alreadyMounted): false
        default: true
        }
    }

    /// Whether Try Again makes sense.
    public var isRetryable: Bool {
        switch kind {
        case .cancelled, .protectedBySystem, .crossDeviceLinkUnsupported, .sourceInsideDestination, .specialFile,
             .network(.invalidAddress), .network(.unsupportedServer), .archiveError(.unsafePath),
             .archiveError(.unsupportedFormat), .archiveError(.encryptionUnsupported):
            false
        default:
            true
        }
    }

    /// Whether "Continue as Administrator" may be offered (OPS-066); never for SIP-protected items.
    public var offersAdministratorRetry: Bool {
        switch kind {
        case .accessDenied, .itemLocked: true
        default: false
        }
    }
}
