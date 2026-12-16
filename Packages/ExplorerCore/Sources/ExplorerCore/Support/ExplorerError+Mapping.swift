import Foundation

// The single mapping point of POSIX, Cocoa, URL, OSStatus and File Provider errors into
// ExplorerError (plan §4.6).

public extension ExplorerError {
    /// Maps any error to an ``ExplorerError``. An `ExplorerError` passes through (with `url`
    /// filled in when it had none); `CancellationError` becomes ``Kind/cancelled``.
    init(_ error: any Error, url: URL? = nil, context: MappingContext = .fileSystem) {
        if var explorerError = error as? ExplorerError {
            if explorerError.url == nil { explorerError.url = url }
            self = explorerError
            return
        }
        if error is CancellationError {
            self.init(.cancelled, url: url, domain: "Swift.CancellationError", code: 0)
            return
        }
        let nsError = error as NSError
        let description = nsError.localizedDescription
        let kind = Self.kind(for: nsError, context: context)
        let posix = Self.posixCode(of: nsError)
        self.init(kind, url: url ?? (nsError.userInfo[NSURLErrorKey] as? URL), domain: nsError.domain, code: nsError.code,
                  posixCode: posix, underlyingDescription: posix.map { String(cString: strerror($0)) } ?? description)
    }

    /// The class of a POSIX error number in a context.
    static func kindForPOSIX(_ code: Int32, context: MappingContext) -> Kind {
        if context == .networkConnection {
            switch code {
            case ENOENT, EHOSTUNREACH, ETIMEDOUT, ECONNREFUSED, ENETUNREACH, EHOSTDOWN: return .network(.unreachable)
            case EAUTH, ENEEDAUTH, EACCES, EPERM: return .network(.authenticationFailed)
            case EINVAL: return .network(.invalidAddress)
            case ENOTSUP, EOPNOTSUPP, EPROTONOSUPPORT: return .network(.unsupportedServer)
            case EEXIST: return .network(.alreadyMounted)
            case ECANCELED: return .network(.userCancelled)
            default: break
            }
        }
        switch code {
        case EPERM: return context == .privacyProtectedLocation ? .privacyDenied : .accessDenied
        case EACCES: return .accessDenied
        case ENOENT, ENOTDIR: return .notFound
        case EEXIST, ENOTEMPTY: return .alreadyExists
        case ENOSPC, EDQUOT: return .diskFull
        case ENAMETOOLONG: return .nameTooLong
        case EILSEQ: return .invalidName
        case EROFS: return .readOnlyVolume
        case EXDEV: return .crossDeviceLinkUnsupported
        case ECANCELED: return .cancelled
        case ETIMEDOUT: return .timeout
        case EHOSTUNREACH, ECONNREFUSED, ENETUNREACH, EHOSTDOWN: return .network(.unreachable)
        case EAUTH, ENEEDAUTH: return .network(.authenticationFailed)
        case ENOTSUP, EOPNOTSUPP: return .unsupported
        case EIO: return .readFailed
        case EDEVERR: return .deviceError
        case ENXIO, ENODEV: return .deviceGone
        case EPWROFF: return .deviceNotReady
        case ENOTCONN, ESTALE, ECONNRESET, ENETRESET, ENETDOWN: return .networkLost
        case EMFILE: return .tooManyOpenFiles
        case ENFILE: return .systemFileTableFull
        case EBUSY, ETXTBSY: return .fileInUse
        case EFBIG: return .fileTooLarge
        case EDEADLK: return .notDownloaded
        default: return .underlying
        }
    }

    /// The POSIX error number behind an `NSError` (its own code or an underlying POSIX error).
    private static func posixCode(of error: NSError) -> Int32? {
        if error.domain == NSPOSIXErrorDomain { return Int32(truncatingIfNeeded: error.code) }
        if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError { return posixCode(of: underlying) }
        return nil
    }

    private static func kind(for error: NSError, context: MappingContext) -> Kind {
        switch error.domain {
        case NSPOSIXErrorDomain:
            return kindForPOSIX(Int32(truncatingIfNeeded: error.code), context: context)
        case NSCocoaErrorDomain:
            return cocoaKind(error, context: context)
        case NSURLErrorDomain:
            return urlKind(error.code)
        case NSOSStatusErrorDomain:
            return osStatusKind(error.code, context: context)
        case "NSFileProviderErrorDomain":
            return .cloudProvider(code: error.code)
        default:
            if let posix = posixCode(of: error) { return kindForPOSIX(posix, context: context) }
            return .underlying
        }
    }

    private static func cocoaKind(_ error: NSError, context: MappingContext) -> Kind {
        switch error.code {
        case NSFileNoSuchFileError, NSFileReadNoSuchFileError: return .notFound
        case NSFileLockingError, NSFileManagerUnmountBusyError: return .fileInUse
        case NSFileReadNoPermissionError, NSFileWriteNoPermissionError:
            if let posix = posixCode(of: error), posix == EPERM, context == .privacyProtectedLocation { return .privacyDenied }
            return .accessDenied
        case NSFileReadInvalidFileNameError, NSFileWriteInvalidFileNameError: return .invalidName
        case NSFileReadCorruptFileError: return .corrupt
        case NSFileReadInapplicableStringEncodingError, NSFileReadUnknownStringEncodingError,
             NSFileWriteInapplicableStringEncodingError, NSFileReadUnsupportedSchemeError, NSFileWriteUnsupportedSchemeError,
             NSFeatureUnsupportedError:
            return .unsupported
        case NSFileReadTooLargeError: return .fileTooLarge
        case NSFileWriteFileExistsError: return .alreadyExists
        case NSFileWriteOutOfSpaceError: return .diskFull
        case NSFileWriteVolumeReadOnlyError: return .readOnlyVolume
        case NSUserCancelledError: return context == .networkConnection ? .network(.userCancelled) : .cancelled
        case NSUbiquitousFileUnavailableError, NSUbiquitousFileNotUploadedDueToQuotaError, NSUbiquitousFileUbiquityServerNotAvailable:
            return .cloudProvider(code: error.code)
        case NSFileReadUnknownError:
            if let posix = posixCode(of: error) { return kindForPOSIX(posix, context: context) }
            return .readFailed
        case NSFileWriteUnknownError:
            if let posix = posixCode(of: error) {
                let kind = kindForPOSIX(posix, context: context)
                return kind == .readFailed ? .writeFailed : kind
            }
            return .writeFailed
        default:
            if let posix = posixCode(of: error) { return kindForPOSIX(posix, context: context) }
            return .underlying
        }
    }

    private static func urlKind(_ code: Int) -> Kind {
        switch code {
        case NSURLErrorCancelled: .cancelled
        case NSURLErrorTimedOut: .timeout
        case NSURLErrorCannotFindHost, NSURLErrorCannotConnectToHost, NSURLErrorNotConnectedToInternet, NSURLErrorDNSLookupFailed:
            .network(.unreachable)
        case NSURLErrorNetworkConnectionLost: .networkLost
        case NSURLErrorUserAuthenticationRequired, NSURLErrorUserCancelledAuthentication: .network(.authenticationFailed)
        case NSURLErrorBadURL, NSURLErrorUnsupportedURL: .network(.invalidAddress)
        case NSURLErrorFileDoesNotExist: .notFound
        case NSURLErrorNoPermissionsToReadFile: .accessDenied
        case NSURLErrorCannotCreateFile, NSURLErrorCannotWriteToFile: .writeFailed
        default: .underlying
        }
    }

    private static func osStatusKind(_ code: Int, context: MappingContext) -> Kind {
        switch code {
        case -128: context == .networkConnection ? .network(.userCancelled) : .cancelled
        case -36: .readFailed
        case -43, -120, -35: .notFound
        case -48: .alreadyExists
        case -54, -5000: .accessDenied
        case -34: .diskFull
        case -61: .readOnlyVolume
        case -47: .fileInUse
        case -37: .invalidName
        default: .underlying
        }
    }

    /// The symbolic name of a Darwin error number ("EIO"), `nil` for unknown numbers.
    static func posixName(for code: Int32) -> String? {
        let index = Int(code) - 1
        guard index >= 0, index < posixNames.count else { return nil }
        return posixNames[index]
    }

    /// Darwin error names 1…106 (`sys/errno.h`).
    private static let posixNames: [String] = [
        "EPERM", "ENOENT", "ESRCH", "EINTR", "EIO", "ENXIO", "E2BIG", "ENOEXEC", "EBADF", "ECHILD",
        "EDEADLK", "ENOMEM", "EACCES", "EFAULT", "ENOTBLK", "EBUSY", "EEXIST", "EXDEV", "ENODEV", "ENOTDIR",
        "EISDIR", "EINVAL", "ENFILE", "EMFILE", "ENOTTY", "ETXTBSY", "EFBIG", "ENOSPC", "ESPIPE", "EROFS",
        "EMLINK", "EPIPE", "EDOM", "ERANGE", "EAGAIN", "EINPROGRESS", "EALREADY", "ENOTSOCK", "EDESTADDRREQ", "EMSGSIZE",
        "EPROTOTYPE", "ENOPROTOOPT", "EPROTONOSUPPORT", "ESOCKTNOSUPPORT", "ENOTSUP", "EPFNOSUPPORT", "EAFNOSUPPORT",
        "EADDRINUSE", "EADDRNOTAVAIL", "ENETDOWN", "ENETUNREACH", "ENETRESET", "ECONNABORTED", "ECONNRESET", "ENOBUFS",
        "EISCONN", "ENOTCONN", "ESHUTDOWN", "ETOOMANYREFS", "ETIMEDOUT", "ECONNREFUSED", "ELOOP", "ENAMETOOLONG",
        "EHOSTDOWN", "EHOSTUNREACH", "ENOTEMPTY", "EPROCLIM", "EUSERS", "EDQUOT", "ESTALE", "EREMOTE", "EBADRPC",
        "ERPCMISMATCH", "EPROGUNAVAIL", "EPROGMISMATCH", "EPROCUNAVAIL", "ENOLCK", "ENOSYS", "EFTYPE", "EAUTH",
        "ENEEDAUTH", "EPWROFF", "EDEVERR", "EOVERFLOW", "EBADEXEC", "EBADARCH", "ESHLIBVERS", "EBADMACHO", "ECANCELED",
        "EIDRM", "ENOMSG", "EILSEQ", "ENOATTR", "EBADMSG", "EMULTIHOP", "ENODATA", "ENOLINK", "ENOSR", "ENOSTR",
        "EPROTO", "ETIME", "EOPNOTSUPP", "ENOPOLICY", "ENOTRECOVERABLE", "EOWNERDEAD", "EQFULL",
    ]
}
