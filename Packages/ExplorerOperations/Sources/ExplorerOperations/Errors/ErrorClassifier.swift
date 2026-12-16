import Darwin
import ExplorerCore
import Foundation

/// Classifies file-system failures by `errno`, phase and volume state (OPS-G029) and decides how
/// the engine handles them: silent retries, smaller-block retries, waiting for the network or the
/// device, or a question to the user (OPS-065 … OPS-074, OPS-G021, OPS-G026, OPS-G032, OPS-G033).
///
/// The classifier is pure; the only mapping of POSIX and Cocoa errors into `ExplorerError` stays
/// in ExplorerCore (`ExplorerError.init(_:url:context:)`), the classifier only refines the classes
/// that depend on the phase and the volume.
public enum ErrorClassifier {
    /// What the engine knows about the volume of the failing item.
    public struct VolumeState: Hashable, Sendable {
        /// smbfs, afpfs, nfs, webdav and other network file systems.
        public var isNetwork: Bool
        /// The volume is still mounted.
        public var isPresent: Bool
        /// Local USB, card or optical media (a timeout there is a read failure, not a network loss).
        public var isRemovableOrOptical: Bool
        /// The item is in iCloud Drive or a File Provider domain.
        public var isUbiquitous: Bool

        public init(isNetwork: Bool = false, isPresent: Bool = true, isRemovableOrOptical: Bool = false, isUbiquitous: Bool = false) {
            self.isNetwork = isNetwork
            self.isPresent = isPresent
            self.isRemovableOrOptical = isRemovableOrOptical
            self.isUbiquitous = isUbiquitous
        }

        /// A local internal volume.
        public static let local = VolumeState()
    }

    /// How the engine handles a class.
    public enum Handling: Hashable, Sendable {
        /// Retried silently (`EINTR`).
        case retrySilently
        /// One automatic retry after 1 s with 64 KiB blocks, then the read-failed sheet (OPS-G033).
        case retryWithSmallerBlocks
        /// One automatic retry, then the write-failed sheet.
        case retryOnceThenAsk
        /// Pause with "Waiting for network…" and resume when the share returns (OPS-048).
        case waitForNetwork
        /// Pause with "Waiting for “X”…" and resume when the volume returns (OPS-G032).
        case waitForDevice
        /// Release cached descriptors, wait for the budget and retry 3 times (OPS-G021).
        case retryAfterReleasingDescriptors
        /// Ask the user (the error sheet).
        case ask
        /// An internal fault: the unexpected-error sheet plus a fault log (`EBADF`, OPS-074).
        case internalFault
        /// Not an error (a cloud write while the server is unreachable waits to upload, OPS-G024).
        case notAnError
    }

    /// The result of a classification.
    public struct Classification: Hashable, Sendable {
        public var kind: ExplorerError.Kind
        public var handling: Handling

        public init(kind: ExplorerError.Kind, handling: Handling) {
            self.kind = kind
            self.handling = handling
        }
    }

    /// Classifies a POSIX error (the table of OPS-G029).
    ///
    /// - Parameters:
    ///   - code: the `errno` value.
    ///   - phase: the phase of the failing call.
    ///   - volume: the state of the item's volume.
    ///   - privacyProtected: the item is under a location protected by macOS privacy (TCC), so
    ///     `EPERM` is a privacy denial (OPS-072).
    ///   - flags: the item's `st_flags`, when known (`UF_IMMUTABLE` → locked, `SF_IMMUTABLE` or
    ///     `SF_RESTRICTED` → protected by macOS).
    ///   - systemProtectedPath: the item is below a SIP-protected path (`/System`, `/usr` …).
    ///   - applicationBundle: the item is an app bundle or inside one, so `EPERM` there is
    ///     macOS App Management (a privacy denial, OPS-066).
    public static func classify(
        errno code: Int32,
        phase: IOPhase,
        volume: VolumeState = .local,
        privacyProtected: Bool = false,
        flags: UInt32? = nil,
        systemProtectedPath: Bool = false,
        applicationBundle: Bool = false
    ) -> Classification {
        switch code {
        case EINTR, EAGAIN:
            return Classification(kind: .underlying, handling: .retrySilently)
        case EIO:
            if !volume.isPresent { return Classification(kind: .deviceGone, handling: .waitForDevice) }
            switch phase {
            case .sourceDataRead:
                return Classification(kind: .readFailed, handling: .retryWithSmallerBlocks)
            case .sourceMetadataRead:
                return Classification(kind: .corrupt, handling: .ask)
            case .destinationWrite, .destinationFlush, .destinationMetadata, .create, .rename, .delete, .trash:
                return Classification(kind: .writeFailed, handling: .retryOnceThenAsk)
            case .other:
                return Classification(kind: .readFailed, handling: .ask)
            }
        case EDEVERR:
            return Classification(kind: .deviceError, handling: .ask)
        case ENXIO, ENODEV:
            return Classification(kind: .deviceGone, handling: .waitForDevice)
        case EBADF:
            if !volume.isPresent { return Classification(kind: .deviceGone, handling: .waitForDevice) }
            return Classification(kind: .underlying, handling: .internalFault)
        case EPWROFF:
            return Classification(kind: .deviceNotReady, handling: .waitForDevice)
        case ENOTCONN, ESTALE, ECONNRESET, ENETRESET, ENETDOWN:
            if volume.isNetwork { return Classification(kind: .networkLost, handling: .waitForNetwork) }
            if !volume.isPresent { return Classification(kind: .deviceGone, handling: .waitForDevice) }
            return Classification(kind: .networkLost, handling: .ask)
        case ETIMEDOUT:
            if volume.isNetwork { return Classification(kind: .networkLost, handling: .waitForNetwork) }
            if volume.isRemovableOrOptical, phase == .sourceDataRead {
                return Classification(kind: .readFailed, handling: .retryWithSmallerBlocks)
            }
            return Classification(kind: .timeout, handling: .ask)
        case EMFILE:
            return Classification(kind: .tooManyOpenFiles, handling: .retryAfterReleasingDescriptors)
        case ENFILE:
            return Classification(kind: .systemFileTableFull, handling: .ask)
        case EPERM:
            if let flags, flags & UInt32(SF_IMMUTABLE | SF_RESTRICTED) != 0 { return Classification(kind: .protectedBySystem, handling: .ask) }
            if systemProtectedPath { return Classification(kind: .protectedBySystem, handling: .ask) }
            if let flags, flags & UInt32(UF_IMMUTABLE | UF_APPEND) != 0 { return Classification(kind: .itemLocked, handling: .ask) }
            if privacyProtected { return Classification(kind: .privacyDenied, handling: .ask) }
            // Plain permissions answer EACCES; EPERM on an app bundle is App Management (TCC).
            if applicationBundle { return Classification(kind: .privacyDenied, handling: .ask) }
            return Classification(kind: .accessDenied, handling: .ask)
        case EACCES:
            if systemProtectedPath { return Classification(kind: .protectedBySystem, handling: .ask) }
            return Classification(kind: .accessDenied, handling: .ask)
        default:
            let kind = ExplorerError.posix(code).kind
            return Classification(kind: kind, handling: .ask)
        }
    }

    /// Classifies an early end of file while copying (the source shrank or its vnode was
    /// revoked): a changed source when the volume is still there, a disconnected device otherwise.
    public static func classifyEarlyEndOfFile(volume: VolumeState) -> Classification {
        volume.isPresent ? Classification(kind: .sourceChanged, handling: .ask) : Classification(kind: .deviceGone, handling: .waitForDevice)
    }

    // MARK: - Failures

    /// A failure for a POSIX error, with retryability and the administrator offer.
    public static func failure(
        errno code: Int32,
        phase: IOPhase,
        url: URL?,
        volume: VolumeState = .local,
        privacyProtected: Bool = false,
        flags: UInt32? = nil,
        context: FailureContext? = nil
    ) -> OperationFailure {
        let systemProtected = url.map { isSystemProtectedPath($0.path) } ?? false
        let applicationBundle = code == EPERM && url.map { isInsideApplicationBundle($0.path) } == true
        let classification = classify(errno: code, phase: phase, volume: volume, privacyProtected: privacyProtected,
                                      flags: flags, systemProtectedPath: systemProtected, applicationBundle: applicationBundle)
        var error = ExplorerError.posix(code, url: url, context: privacyProtected ? .privacyProtectedLocation : .fileSystem)
        error.kind = classification.kind
        var failureContext = context ?? FailureContext(phase: phase)
        failureContext.phase = phase
        if applicationBundle, !privacyProtected, classification.kind == .privacyDenied { failureContext.special = .appManagementDenied }
        return makeFailure(error: error, url: url, context: failureContext)
    }

    /// A failure for any error (Cocoa, File Provider, POSIX), mapped through ExplorerCore and
    /// refined by phase and volume state.
    public static func failure(
        for error: any Error,
        phase: IOPhase,
        url: URL?,
        volume: VolumeState = .local,
        privacyProtected: Bool = false,
        context: FailureContext? = nil
    ) -> OperationFailure {
        var mapped = ExplorerError(error, url: url, context: privacyProtected ? .privacyProtectedLocation : .fileSystem)
        var failureContext = context ?? FailureContext(phase: phase)
        failureContext.phase = phase
        if let posix = mapped.posixCode, !mapped.kind.isCloudProvider, mapped.kind != .cancelled {
            let applicationBundle = posix == EPERM && url.map { isInsideApplicationBundle($0.path) } == true
            let classification = classify(errno: posix, phase: phase, volume: volume, privacyProtected: privacyProtected,
                                          systemProtectedPath: url.map { isSystemProtectedPath($0.path) } ?? false,
                                          applicationBundle: applicationBundle)
            mapped.kind = classification.kind
            if applicationBundle, !privacyProtected, classification.kind == .privacyDenied { failureContext.special = .appManagementDenied }
        }
        return makeFailure(error: mapped, url: url, context: failureContext)
    }

    /// Builds the failure with the retry and administrator flags of its class.
    public static func makeFailure(error: ExplorerError, url: URL?, context: FailureContext?) -> OperationFailure {
        OperationFailure(
            error: error,
            item: url,
            isRetryable: isRetryable(error.kind),
            canRetryAsAdministrator: canRetryAsAdministrator(error.kind),
            context: context
        )
    }

    /// Whether Try Again makes sense for a class.
    public static func isRetryable(_ kind: ExplorerError.Kind) -> Bool {
        switch kind {
        case .cancelled, .protectedBySystem, .crossDeviceLinkUnsupported, .sourceInsideDestination, .specialFile,
             .fileTooLarge, .readOnlyVolume, .invalidName, .unsupported, .archiveError(.unsafePath),
             .archiveError(.unsupportedFormat), .archiveError(.encryptionUnsupported):
            false
        default:
            true
        }
    }

    /// Whether "Continue as Administrator" is offered (OPS-066): only for permission problems,
    /// never for SIP-protected items or privacy denials (TCC is never bypassed).
    public static func canRetryAsAdministrator(_ kind: ExplorerError.Kind) -> Bool {
        switch kind {
        case .accessDenied, .itemLocked: true
        default: false
        }
    }

    // MARK: - Protected locations

    /// Paths protected by System Integrity Protection (OPS-066): `/System`, `/usr` except
    /// `/usr/local`, `/bin`, `/sbin` and the sealed system volume.
    public static func isSystemProtectedPath(_ path: String) -> Bool {
        let normalized = Location.normalizedPath(path)
        let roots = ["/System", "/usr", "/bin", "/sbin", "/System/Volumes/Preboot"]
        let exempt = ["/usr/local", "/System/Volumes/Data"]
        if exempt.contains(where: { normalized == $0 || normalized.hasPrefix($0 + "/") }) { return false }
        return roots.contains { normalized == $0 || normalized.hasPrefix($0 + "/") }
    }

    /// Whether `path` is an app bundle (`….app`) or lies inside one: macOS App Management
    /// guards other developers' apps against changes (OPS-066).
    public static func isInsideApplicationBundle(_ path: String) -> Bool {
        Location.normalizedPath(path).split(separator: "/").contains { component in
            component.count > 4 && component.lowercased().hasSuffix(".app")
        }
    }

    /// Locations whose access macOS privacy protection (TCC) guards (OPS-072): Desktop,
    /// Documents, Downloads, iCloud Drive, other apps' data in the Library, and removable and
    /// network volumes under `/Volumes`.
    public static func isPrivacyProtectedPath(_ path: String, homeDirectory: String = NSHomeDirectory()) -> Bool {
        privacyProtectedRoot(of: path, homeDirectory: homeDirectory) != nil
    }

    /// The protected location that contains `path` ("~/Documents", "/Volumes/USB"), named in
    /// "MacExplorer doesn't have permission to access “Documents”." (OPS-072); `nil` outside.
    public static func privacyProtectedRoot(of path: String, homeDirectory: String = NSHomeDirectory()) -> String? {
        let normalized = Location.normalizedPath(path)
        let home = Location.normalizedPath(homeDirectory)
        let protectedInHome = ["Desktop", "Documents", "Downloads", "Library/Mobile Documents", "Library/CloudStorage",
                               "Library/Mail", "Library/Messages", "Library/Safari", "Library/Containers", "Library/Group Containers",
                               "Pictures/Photos Library.photoslibrary", "Library/Application Support/AddressBook",
                               "Library/Calendars", "Library/Reminders"]
        for relative in protectedInHome {
            let root = home + "/" + relative
            if normalized == root || normalized.hasPrefix(root + "/") { return root }
        }
        if normalized.hasPrefix("/Volumes/") {
            let components = normalized.split(separator: "/")
            return components.count >= 2 ? "/Volumes/" + components[1] : nil
        }
        return nil
    }

    // MARK: - Cloud reclassification (OPS-G026)

    /// Replaces a bare POSIX failure on a ubiquitous item by the provider error the system
    /// recorded for the item (`ubiquitousItemDownloadingErrorKey` for reads,
    /// `ubiquitousItemUploadingErrorKey` for writes), which usually holds the real cause behind an
    /// `EDEADLK`, `EIO` or `EPERM`.
    ///
    /// A server that can't be reached while writing is no error (the write waits to upload,
    /// OPS-G024): the failure keeps its own class then.
    public static func reclassify(_ failure: OperationFailure, providerError: NSError?) -> OperationFailure {
        guard let providerError else { return failure }
        let isRead = failure.context?.phase.isSourceSide ?? false
        if ProviderErrorCatalogue.situation(for: providerError, isRead: isRead) == .serverUnreachableOnWrite { return failure }
        var result = failure
        var mapped = ExplorerError(providerError, url: failure.item)
        if providerError.domain == "NSFileProviderErrorDomain" || providerError.domain == NSCocoaErrorDomain {
            mapped.kind = .cloudProvider(code: providerError.code)
        }
        result.error = mapped
        result.isRetryable = ProviderErrorCatalogue.situation(for: providerError, isRead: isRead)?.isRetryable ?? true
        result.canRetryAsAdministrator = false
        return result
    }
}

extension ExplorerError.Kind {
    /// Whether the class is a cloud provider error (OPS-G026).
    var isCloudProvider: Bool {
        if case .cloudProvider = self { return true }
        return false
    }
}
