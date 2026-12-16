import ExplorerCore
import Foundation

/// A button of an error sheet (OPS-065 and the entries that refine it).
public enum RecoveryButton: String, Hashable, Codable, Sendable, CaseIterable {
    case tryAgain
    case skip
    case cancel
    case ok
    /// "Continue as Administrator" (lock symbol, OPS-066).
    case continueAsAdministrator
    /// "Open Privacy Settings" (OPS-072).
    case openPrivacySettings
    /// "Open Privacy & Security Settings" for App Management (OPS-066): System Settings ▸
    /// Privacy & Security ▸ App Management.
    case openAppManagementSettings
    /// "Open Storage Settings" (OPS-069).
    case openStorageSettings
    /// "Rename…" with an inline name field (OPS-068).
    case rename
    /// "Open Disk Utility" (OPS-G030).
    case openDiskUtility
    /// "Copy Readable Parts" in More details (OPS-G033).
    case copyReadableParts
    /// "Keep Resumable Copy" (OPS-G032).
    case keepResumableCopy
    case stop
    /// "Manage Storage…" (OPS-G026).
    case manageStorage
    /// "Open %@" with the provider's app (OPS-G026).
    case openProvider
    /// "Enable" (opens Login Items & Extensions ▸ File Providers, OPS-G026).
    case enableProvider
    /// "Show in %@" (OPS-G026).
    case showInProvider
    /// "Ignore" in the attribute error sheet (PANE-136): skips the item.
    case ignore
    /// "Ignore All" in the attribute error sheet (PANE-136): skips every later failure.
    case ignoreAll

    /// The recovery the button answers with, `nil` for buttons that only open something and
    /// leave the job waiting (Open Disk Utility, Open Privacy Settings …).
    public var recovery: ErrorRecovery? {
        switch self {
        case .tryAgain, .rename, .copyReadableParts: .retry
        case .skip, .ignore: .skip
        case .ignoreAll: .skipAll
        case .cancel, .stop, .ok: .cancel
        case .continueAsAdministrator: .retryAsAdministrator
        case .keepResumableCopy: .retry
        case .openPrivacySettings, .openAppManagementSettings, .openStorageSettings, .openDiskUtility, .manageStorage, .openProvider,
             .enableProvider, .showInProvider: nil
        }
    }

    /// The localized title; `providerName` fills "Open %@" and "Show in %@".
    public func title(providerName: String? = nil) -> String {
        let provider = providerName ?? loc("ops.provider.defaultName")
        switch self {
        case .tryAgain: return loc("ops.button.tryAgain")
        case .skip: return loc("ops.button.skip")
        case .cancel: return loc("ops.button.cancel")
        case .ok: return loc("ops.button.ok")
        case .continueAsAdministrator: return loc("ops.button.continueAsAdministrator")
        case .openPrivacySettings: return loc("ops.button.openPrivacySettings")
        case .openAppManagementSettings: return loc("ops.button.openAppManagementSettings")
        case .openStorageSettings: return loc("ops.button.openStorageSettings")
        case .rename: return loc("ops.button.rename")
        case .openDiskUtility: return loc("ops.button.openDiskUtility")
        case .copyReadableParts: return loc("ops.button.copyReadableParts")
        case .keepResumableCopy: return loc("ops.button.keepResumableCopy")
        case .stop: return loc("ops.button.stop")
        case .manageStorage: return loc("ops.button.manageStorage")
        case .openProvider: return loc("ops.button.openProvider \(provider)")
        case .enableProvider: return loc("ops.button.enable")
        case .showInProvider: return loc("ops.button.showInProvider \(provider)")
        case .ignore: return loc("ops.button.ignore")
        case .ignoreAll: return loc("ops.button.ignoreAll")
        }
    }
}

/// The texts and buttons of the error sheet for an ``OperationFailure`` (OPS-065 … OPS-074,
/// OPS-G021, OPS-G026, OPS-G030 … OPS-G033). English follows the Windows wording with Mac terms;
/// German uses the du form. The dialog layer renders it (icon, item details, More details).
public struct FailurePresentation: Hashable, Sendable {
    /// The sheet title ("Destination Folder Access Denied"), `nil` for alert-style sheets.
    public var title: String?
    /// The plain-language message that names the item.
    public var message: String
    /// The informative text under the message.
    public var informativeText: String?
    /// "Error 5 (EIO): Input/output error" and the full path (More details).
    public var technicalDetails: String
    /// The buttons in dialog order; the first ``RecoveryButton/tryAgain`` is the default.
    public var buttons: [RecoveryButton]
    /// Buttons shown in More details (Copy Readable Parts).
    public var detailButtons: [RecoveryButton]
    /// The provider name for "Open %@" buttons.
    public var providerName: String?

    /// The default button (↩): Try Again when offered.
    public var defaultButton: RecoveryButton? {
        if buttons.contains(.tryAgain) { return .tryAgain }
        if buttons == [.ok] { return .ok }
        return nil
    }

    /// Builds the presentation of a failure.
    ///
    /// - Parameters:
    ///   - failure: the failure with its context.
    ///   - sizeFormatter: formats the needed space (follows `view.sizeUnits`, D-02).
    ///   - diskUtilityName: Disk Utility's localized name (OPS-G030).
    public init(
        _ failure: OperationFailure,
        sizeFormatter: SizeFormatter = SizeFormatter(locale: LocalizationOverride.formattingLocale),
        diskUtilityName: String? = nil
    ) {
        let error = failure.error
        let context = failure.context ?? FailureContext()
        let name = error.displayItemName ?? failure.item.map { FileNameCodec.displayName(of: $0) } ?? ""
        let diskUtility = diskUtilityName ?? loc("ops.diskUtility.name")
        var details = error.technicalDetails
        if let path = failure.item?.path(percentEncoded: false) { details += "\n" + path }
        providerName = context.providerName
        detailButtons = []
        informativeText = nil
        title = nil

        if context.operation == .setAttributes, context.special == nil {
            // PANE-136: "An error occurred applying attributes to the file: %@" with the reason.
            message = loc("ops.attributes.error \(name)")
            informativeText = error.message
            buttons = [.ignore, .ignoreAll, .tryAgain, .cancel]
            technicalDetails = details
            return
        }

        if let special = context.special {
            switch special {
            case .destinationInsideSource:
                title = loc("ops.error.interrupted.title")
                message = loc("ops.error.destinationInsideSource")
                buttons = [.skip, .cancel]
            case .sameSourceAndDestination:
                title = loc("ops.error.interrupted.title")
                message = loc("ops.error.sameSourceAndDestination")
                buttons = [.skip, .cancel]
            case .undoInDropBox:
                message = loc("ops.error.undoInDropBox")
                buttons = [.ok]
            case .appManagementDenied:
                message = loc("ops.error.appManagement")
                buttons = [.openAppManagementSettings, .skip, .cancel]
            }
            technicalDetails = details
            return
        }

        switch error.kind {
        case .accessDenied:
            if context.role == .destination || context.phase == .create || context.phase == .destinationWrite {
                title = loc("ops.error.destinationAccessDenied.title")
                message = loc("ops.error.accessDenied.message")
                buttons = (failure.canRetryAsAdministrator ? [.continueAsAdministrator] : []) + [.skip, .cancel]
            } else {
                title = context.isFolder ? loc("ops.error.folderAccessDenied.title") : loc("ops.error.fileAccessDenied.title")
                message = loc("ops.error.accessDenied.message")
                buttons = [.tryAgain] + (failure.canRetryAsAdministrator ? [.continueAsAdministrator] : []) + [.skip, .cancel]
            }
            // DEV-161: where an administrator could succeed, the sheet says so for the operation
            // ("You’ll need to provide administrator permission to copy to this folder.").
            if failure.canRetryAsAdministrator {
                informativeText = Self.administratorPermissionText(for: context.operation, isFolder: context.isFolder)
            }
        case .protectedBySystem:
            message = loc("ops.error.protectedBySystem \(name)")
            buttons = [.skip, .cancel]
        case .privacyDenied:
            message = loc("ops.error.privacyDenied \(name)")
            buttons = [.openPrivacySettings, .skip, .cancel]
        case .nameTooLong:
            title = loc("ops.error.pathTooLong.title")
            message = loc("ops.error.pathTooLong.message")
            buttons = context.role == .source ? [.skip, .cancel] : [.rename, .tryAgain, .skip, .cancel]
        case .diskFull:
            let volume = context.volumeName ?? name
            if let required = context.requiredBytes {
                message = loc("ops.error.diskFull.needed \(volume) \(sizeFormatter.string(fromByteCount: required))")
            } else {
                message = loc("ops.error.diskFull \(volume)")
            }
            buttons = [.tryAgain, .cancel, .openStorageSettings]
        case .fileTooLarge:
            title = loc("ops.error.fileTooLarge.title")
            message = loc("ops.error.fileTooLarge.message \(name)")
            buttons = [.skip, .cancel]
        case .notFound:
            title = loc("ops.error.notFound.title")
            if let folder = context.containingFolderName {
                message = loc("ops.error.notFound.message \(folder)")
            } else {
                message = loc("ops.error.notFound.messageNoFolder")
            }
            buttons = [.tryAgain, .skip, .cancel]
        case .readOnlyVolume:
            message = loc("ops.error.readOnlyVolume \(context.volumeName ?? name)")
            if context.fileSystemType?.lowercased() == "ntfs" { informativeText = loc("ops.error.readOnlyVolume.ntfs") }
            buttons = [.ok]
        case .fileInUse:
            if context.isFolder {
                title = loc("ops.error.folderInUse.title")
                message = loc("ops.error.folderInUse.message")
            } else {
                title = loc("ops.error.fileInUse.title")
                if let process = context.processName {
                    message = loc("ops.error.fileInUse.messageProcess \(process)")
                } else {
                    message = loc("ops.error.fileInUse.message")
                }
            }
            informativeText = loc("ops.error.fileInUse.recovery")
            buttons = [.tryAgain, .cancel]
        case .tooManyOpenFiles:
            message = loc("ops.error.tooManyOpenFiles")
            informativeText = loc("ops.error.tooManyOpenFiles.recovery")
            buttons = [.tryAgain, .skip, .cancel]
        case .systemFileTableFull:
            message = loc("ops.error.systemFileTableFull")
            buttons = [.tryAgain, .skip, .cancel]
        case .readFailed:
            title = loc("ops.error.interrupted.title")
            message = loc("ops.error.readFailed \(name) \(context.volumeName ?? name)")
            informativeText = loc("ops.error.firstAid \(diskUtility)")
            buttons = [.tryAgain, .skip, .cancel, .openDiskUtility]
            detailButtons = [.copyReadableParts]
            details += "\n" + loc("ops.error.finderCode \(Int64(-36))") // lint:allow More details: one complete line each
            if let offset = context.failureOffset { details += "\n" + loc("ops.error.offset \(offset)") } // lint:allow More details: one complete line each
            if context.attempts > 0 { details += "\n" + loc("ops.error.attempts \(context.attempts)") } // lint:allow More details: one complete line each
        case .corrupt:
            message = loc("ops.error.corrupt")
            informativeText = loc("ops.error.firstAid \(diskUtility)")
            buttons = [.skip, .cancel, .openDiskUtility]
        case .writeFailed:
            message = loc("ops.error.writeFailed")
            buttons = [.tryAgain, .skip, .cancel]
        case .deviceError:
            title = loc("ops.error.interrupted.title")
            message = loc("ops.error.deviceError")
            informativeText = loc("ops.error.firstAid \(diskUtility)")
            buttons = [.tryAgain, .skip, .cancel, .openDiskUtility]
        case .deviceGone, .deviceNotReady:
            message = loc("ops.question.deviceDisconnected \(context.volumeName ?? name)")
            informativeText = loc("ops.question.deviceDisconnected.detail")
            buttons = [.keepResumableCopy, .stop]
        case .networkLost:
            message = loc("ops.error.networkLost")
            buttons = [.tryAgain, .cancel]
        case .sourceInsideDestination:
            title = loc("ops.error.interrupted.title")
            message = loc("ops.error.destinationInsideSource")
            buttons = [.skip, .cancel]
        case .cloudProvider(let code):
            let provider = context.providerName ?? loc("ops.provider.defaultName")
            let situation = ProviderErrorCatalogue.situation(domain: error.domain, code: code, isRead: context.phase.isSourceSide)
                ?? .extensionInternalError
            message = situation.message(itemName: name, providerName: provider)
            buttons = situation.buttons
        case .underlying:
            message = Self.unexpectedMessage(for: context.operation)
            informativeText = error.technicalDetails
            buttons = [.tryAgain, .skip, .cancel]
        case .cancelled:
            message = error.message
            buttons = [.ok]
        default:
            message = error.message
            informativeText = error.recoverySuggestion
            buttons = (failure.isRetryable ? [.tryAgain] : []) + [.skip, .cancel]
        }
        technicalDetails = details
    }

    /// "You’ll need to provide administrator permission to copy to this folder." (DEV-161) with
    /// the verb of the job: copy (also duplicate), move, delete, rename or create.
    public static func administratorPermissionText(for operation: FileOperationKind?, isFolder: Bool) -> String {
        switch operation {
        case .move, .restoreFromTrash, .newFolderWithSelection:
            return loc("ops.error.administratorPermission.move")
        case .moveToTrash, .deletePermanently, .emptyTrash:
            return isFolder ? loc("ops.error.administratorPermission.deleteFolder") : loc("ops.error.administratorPermission.deleteFile")
        case .rename, .batchRename:
            return isFolder ? loc("ops.error.administratorPermission.renameFolder") : loc("ops.error.administratorPermission.renameFile")
        case .newFolder, .newDocument, .pasteAsNewFile, .createAlias, .pasteAlias, .createSymbolicLink, .createHardLink,
             .createInternetShortcut, .compress, .extract:
            return loc("ops.error.administratorPermission.create")
        default:
            return loc("ops.error.administratorPermission.copy")
        }
    }

    /// "An unexpected error is keeping you from copying the file." with the verb of the job.
    static func unexpectedMessage(for operation: FileOperationKind?) -> String {
        switch operation {
        case .move, .restoreFromTrash, .newFolderWithSelection: loc("ops.error.unexpected.moving")
        case .moveToTrash, .deletePermanently, .emptyTrash: loc("ops.error.unexpected.deleting")
        case .rename, .batchRename: loc("ops.error.unexpected.renaming")
        default: loc("ops.error.unexpected.copying")
        }
    }
}
