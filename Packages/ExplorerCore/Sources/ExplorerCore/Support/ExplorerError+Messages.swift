import Foundation

// Localized messages and recovery suggestions of ExplorerError (English and German, du form).

extension ExplorerError: LocalizedError {
    /// The plain-language message; it names the item when one is known.
    public var errorDescription: String? { message }

    /// What the user can do about the error, `nil` when the message says it all.
    public var recoverySuggestion: String? { recovery }

    /// The message (``errorDescription`` without the optional).
    public var message: String {
        let name = displayItemName
        switch kind {
        case .accessDenied:
            if let name { return loc("error.accessDenied.message \(name)") }
            return loc("error.accessDenied.message")
        case .notFound:
            if let name { return loc("error.notFound.message \(name)") }
            return loc("error.notFound.message")
        case .alreadyExists:
            if let name { return loc("error.alreadyExists.message \(name)") }
            return loc("error.alreadyExists.message")
        case .diskFull:
            if let name { return loc("error.diskFull.message \(name)") }
            return loc("error.diskFull.message")
        case .nameTooLong:
            if let name { return loc("error.nameTooLong.message \(name)") }
            return loc("error.nameTooLong.message")
        case .invalidName:
            if let name { return loc("error.invalidName.message \(name)") }
            return loc("error.invalidName.message")
        case .readOnlyVolume:
            if let name { return loc("error.readOnlyVolume.message \(name)") }
            return loc("error.readOnlyVolume.message")
        case .itemLocked:
            if let name { return loc("error.itemLocked.message \(name)") }
            return loc("error.itemLocked.message")
        case .crossDeviceLinkUnsupported:
            if let name { return loc("error.crossDeviceLinkUnsupported.message \(name)") }
            return loc("error.crossDeviceLinkUnsupported.message")
        case .sourceInsideDestination:
            if let name { return loc("error.sourceInsideDestination.message \(name)") }
            return loc("error.sourceInsideDestination.message")
        case .cancelled:
            return loc("error.cancelled.message")
        case .timeout:
            if let name { return loc("error.timeout.message \(name)") }
            return loc("error.timeout.message")
        case .network(let failure):
            return networkMessage(failure, server: name)
        case .unsupported:
            if let name { return loc("error.unsupported.message \(name)") }
            return loc("error.unsupported.message")
        case .archiveError(let failure):
            return archiveMessage(failure, name: name)
        case .processFailed(let status):
            let exitStatus = Int64(status)
            if let name { return loc("error.processFailed.message \(name) \(exitStatus)") }
            return loc("error.processFailed.message")
        case .readFailed:
            if let name { return loc("error.readFailed.message \(name)") }
            return loc("error.readFailed.message")
        case .corrupt:
            if let name { return loc("error.corrupt.message \(name)") }
            return loc("error.corrupt.message")
        case .writeFailed:
            if let name { return loc("error.writeFailed.message \(name)") }
            return loc("error.writeFailed.message")
        case .deviceError:
            return loc("error.deviceError.message")
        case .deviceGone:
            if let name { return loc("error.deviceGone.message \(name)") }
            return loc("error.deviceGone.message")
        case .deviceNotReady:
            if let name { return loc("error.deviceNotReady.message \(name)") }
            return loc("error.deviceNotReady.message")
        case .networkLost:
            if let name { return loc("error.networkLost.message \(name)") }
            return loc("error.networkLost.message")
        case .sourceChanged:
            if let name { return loc("error.sourceChanged.message \(name)") }
            return loc("error.sourceChanged.message")
        case .tooManyOpenFiles:
            return loc("error.tooManyOpenFiles.message")
        case .systemFileTableFull:
            return loc("error.systemFileTableFull.message")
        case .fileInUse:
            if let name { return loc("error.fileInUse.message \(name)") }
            return loc("error.fileInUse.message")
        case .privacyDenied:
            if let name { return loc("error.privacyDenied.message \(name)") }
            return loc("error.privacyDenied.message")
        case .protectedBySystem:
            if let name { return loc("error.protectedBySystem.message \(name)") }
            return loc("error.protectedBySystem.message")
        case .fileTooLarge:
            if let name { return loc("error.fileTooLarge.message \(name)") }
            return loc("error.fileTooLarge.message")
        case .trashUnavailable:
            if let name { return loc("error.trashUnavailable.message \(name)") }
            return loc("error.trashUnavailable.message")
        case .cloudProvider:
            if let name { return loc("error.cloudProvider.message \(name)") }
            return loc("error.cloudProvider.message")
        case .specialFile:
            if let name { return loc("error.specialFile.message \(name)") }
            return loc("error.specialFile.message")
        case .notDownloaded:
            if let name { return loc("error.notDownloaded.message \(name)") }
            return loc("error.notDownloaded.message")
        case .underlying:
            if let name { return loc("error.underlying.message \(name)") }
            return loc("error.underlying.message")
        }
    }

    /// The recovery suggestion, `nil` when there is none.
    public var recovery: String? {
        switch kind {
        case .accessDenied: loc("error.accessDenied.recovery")
        case .notFound: loc("error.notFound.recovery")
        case .alreadyExists: loc("error.alreadyExists.recovery")
        case .diskFull: loc("error.diskFull.recovery")
        case .nameTooLong: loc("error.nameTooLong.recovery")
        case .invalidName: loc("error.invalidName.recovery")
        case .readOnlyVolume: loc("error.readOnlyVolume.recovery")
        case .itemLocked: loc("error.itemLocked.recovery")
        case .crossDeviceLinkUnsupported: loc("error.crossDeviceLinkUnsupported.recovery")
        case .sourceInsideDestination: loc("error.sourceInsideDestination.recovery")
        case .timeout: loc("error.timeout.recovery")
        case .readFailed, .corrupt: loc("error.readFailed.recovery")
        case .writeFailed: loc("error.writeFailed.recovery")
        case .deviceGone: loc("error.deviceGone.recovery")
        case .deviceNotReady: loc("error.deviceNotReady.recovery")
        case .networkLost: loc("error.networkLost.recovery")
        case .sourceChanged: loc("error.sourceChanged.recovery")
        case .tooManyOpenFiles: loc("error.tooManyOpenFiles.recovery")
        case .systemFileTableFull: loc("error.systemFileTableFull.recovery")
        case .fileInUse: loc("error.fileInUse.recovery")
        case .privacyDenied: loc("error.privacyDenied.recovery")
        case .trashUnavailable: loc("error.trashUnavailable.recovery")
        case .notDownloaded: loc("error.notDownloaded.recovery")
        case .underlying: loc("error.underlying.recovery")
        case .archiveError(.wrongPassword): loc("error.archive.wrongPassword.recovery")
        case .cancelled, .network, .unsupported, .archiveError, .processFailed, .deviceError, .protectedBySystem,
             .fileTooLarge, .cloudProvider, .specialFile:
            nil
        }
    }

    private func networkMessage(_ failure: NetworkFailure, server: String?) -> String {
        switch failure {
        case .unreachable:
            if let server { return loc("error.network.unreachable.message \(server)") }
            return loc("error.network.unreachable.message")
        case .authenticationFailed: return loc("error.network.authenticationFailed.message")
        case .invalidAddress: return loc("error.network.invalidAddress.message")
        case .unsupportedServer: return loc("error.network.unsupportedServer.message")
        case .alreadyMounted:
            if let server { return loc("error.network.alreadyMounted.message \(server)") }
            return loc("error.network.alreadyMounted.message")
        case .guestAccessDenied: return loc("error.network.guestAccessDenied.message")
        case .userCancelled: return loc("error.network.userCancelled.message")
        }
    }

    private func archiveMessage(_ failure: ArchiveFailure, name: String?) -> String {
        switch failure {
        case .unsupportedFormat:
            if let name { return loc("error.archive.unsupportedFormat.message \(name)") }
            return loc("error.archive.unsupportedFormat.message")
        case .encryptionUnsupported:
            if let name { return loc("error.archive.encryptionUnsupported.message \(name)") }
            return loc("error.archive.encryptionUnsupported.message")
        case .wrongPassword:
            if let name { return loc("error.archive.wrongPassword.message \(name)") }
            return loc("error.archive.wrongPassword.message")
        case .corrupt:
            if let name { return loc("error.archive.corrupt.message \(name)") }
            return loc("error.archive.corrupt.message")
        case .unsafePath:
            if let name { return loc("error.archive.unsafePath.message \(name)") }
            return loc("error.archive.unsafePath.message")
        case .tooLarge:
            if let name { return loc("error.archive.tooLarge.message \(name)") }
            return loc("error.archive.tooLarge.message")
        }
    }
}

extension ExplorerError: CustomNSError {
    /// The `NSError` domain of bridged errors.
    public static var errorDomain: String { "de.macexplorer.ExplorerError" }

    /// The POSIX code when known, otherwise the underlying code.
    public var errorCode: Int { posixCode.map(Int.init) ?? code }

    /// The localized description, recovery suggestion and URL for `NSError` bridging.
    public var errorUserInfo: [String: Any] {
        var info: [String: Any] = [NSLocalizedDescriptionKey: message]
        if let recovery { info[NSLocalizedRecoverySuggestionErrorKey] = recovery }
        if let url { info[NSURLErrorKey] = url }
        return info
    }
}

extension ExplorerError: CustomStringConvertible {
    /// A log-friendly description (class and technical details, no user data beyond the class).
    public var description: String { "ExplorerError(\(kind.classID), \(domain) \(code))" }
}
