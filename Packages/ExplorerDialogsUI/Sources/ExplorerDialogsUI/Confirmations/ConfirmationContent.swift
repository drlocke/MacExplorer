import ExplorerCore
import ExplorerModel
import ExplorerOperations
import Foundation

/// The verb of the "open many items" confirmation (D-68, CMD-196): Open, Print… and Edit share
/// the threshold `files.confirmOpeningMoreThan`.
public nonisolated enum OpenManyVerb: String, Hashable, Sendable {
    case open, print, edit
}

/// The contents of the confirmation and navigation alerts (pure; every text and button is
/// tested in English and German without windows).
public nonisolated enum ConfirmationContent {
    // MARK: Delete (OPS-076, OPS-077, OPS-078, DEV-099, DEV-100, MAC-G041 … MAC-G044)

    /// The one delete confirmation of an operation: Delete Permanently and Empty Trash default to
    /// Cancel (↩ and ⎋), Move to Trash and Restore to the confirm button; cloud warnings bring
    /// their title and "Don't ask again".
    public static func delete(_ confirmation: DeleteConfirmation) -> AlertContent {
        let message: String
        var informative: String?
        if let title = confirmation.title {
            message = title
            informative = [confirmation.message, confirmation.informativeText].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n\n")
        } else {
            message = confirmation.message
            informative = confirmation.informativeText
        }
        let buttons: [DialogButtonSpec]
        if confirmation.cancelIsDefault {
            buttons = [
                DialogButtonSpec(id: "confirm", title: confirmation.confirmTitle, role: confirmation.isDestructive ? .destructive : .normal),
                DialogButtonSpec(id: "cancel", title: confirmation.cancelTitle, role: .default),
            ]
        } else {
            buttons = [
                DialogButtonSpec(id: "confirm", title: confirmation.confirmTitle, role: .default),
                DialogButtonSpec(id: "cancel", title: confirmation.cancelTitle, role: .cancel),
            ]
        }
        return AlertContent(
            message: message,
            informativeText: informative?.isEmpty == true ? nil : informative,
            style: confirmation.isDestructive ? .critical : .warning,
            buttons: buttons,
            checkboxTitle: confirmation.offersSuppression ? loc("dialog.dontAskAgain") : nil,
            escapeResultID: "cancel"
        )
    }

    /// The response of a delete alert.
    public static func deleteResponse(_ result: AlertResult, confirmation: DeleteConfirmation) -> DeleteConfirmationResponse {
        let confirmed = result.buttonID == "confirm"
        return DeleteConfirmationResponse(confirmed: confirmed, suppressesFutureConfirmations: confirmed && confirmation.offersSuppression && result.isCheckboxOn)
    }

    // MARK: Rename (OPS-088, OPS-089, OPS-093, OPS-063)

    /// The extension warning: [Keep “.txt”] (↩, the safe choice like Finder) and [Use “.md”];
    /// ⎋ returns to the editor.
    public static func extensionChange(_ request: ExtensionChangeRequest) -> AlertContent {
        AlertContent(
            message: request.message,
            style: .warning,
            buttons: [
                DialogButtonSpec(id: ExtensionChangeChoice.useNew.rawValue, title: request.useTitle, role: .normal),
                DialogButtonSpec(id: ExtensionChangeChoice.keepOld.rawValue, title: request.keepTitle, role: .default),
            ],
            escapeResultID: ExtensionChangeChoice.cancel.rawValue
        )
    }

    /// The dot-name question: [Use “.”] and [Cancel] (↩, returns to the editor).
    public static func leadingDot(_ request: LeadingDotRequest) -> AlertContent {
        AlertContent(
            message: request.message,
            informativeText: request.informativeText,
            style: .warning,
            buttons: [
                DialogButtonSpec(id: "use", title: request.useTitle, role: .normal),
                DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .default),
            ],
            escapeResultID: "cancel"
        )
    }

    /// A rename onto an existing name: [Rename to “b (2).txt”] or [Merge], and [Cancel]; a type
    /// mismatch only has [OK].
    public static func renameConflict(_ request: RenameConflictRequest) -> AlertContent {
        switch request.kind {
        case .file:
            return AlertContent(
                message: request.message,
                informativeText: request.informativeText,
                style: .warning,
                buttons: [
                    DialogButtonSpec(id: RenameConflictChoice.renameToSuggestion.rawValue,
                                     title: request.confirmTitle ?? loc("dialog.rename"), role: .default),
                    DialogButtonSpec(id: RenameConflictChoice.cancel.rawValue, title: loc("dialog.cancel"), role: .cancel),
                ]
            )
        case .folder:
            return AlertContent(
                message: request.message,
                informativeText: request.informativeText,
                style: .warning,
                buttons: [
                    DialogButtonSpec(id: RenameConflictChoice.merge.rawValue, title: request.confirmTitle ?? loc("dialog.merge"), role: .default),
                    DialogButtonSpec(id: RenameConflictChoice.cancel.rawValue, title: loc("dialog.cancel"), role: .cancel),
                ]
            )
        case .typeMismatch:
            return AlertContent(
                message: request.message,
                informativeText: request.informativeText,
                style: .warning,
                buttons: [DialogButtonSpec(id: RenameConflictChoice.cancel.rawValue, title: loc("dialog.ok"), role: .default)],
                escapeResultID: RenameConflictChoice.cancel.rawValue
            )
        }
    }

    // MARK: Navigation (NAV-052, NAV-150, NAV-151, NAV-155, DEV-176, DEV-178, NAV-G022)

    /// "Location is not available": [OK] (↩, ⎋), [Try Again] and, for a known network volume,
    /// [Reconnect].
    public static func locationUnavailable(_ request: LocationUnavailableRequest) -> AlertContent {
        var buttons = [
            DialogButtonSpec(id: LocationUnavailableChoice.ok.rawValue, title: loc("dialog.ok"), role: .default),
            DialogButtonSpec(id: LocationUnavailableChoice.tryAgain.rawValue, title: loc("dialog.tryAgain"), role: .normal),
        ]
        if request.offersReconnect {
            buttons.append(DialogButtonSpec(id: LocationUnavailableChoice.reconnect.rawValue, title: loc("navigation.reconnect"), role: .normal))
        }
        return AlertContent(message: request.title, informativeText: request.message, style: .warning, buttons: buttons,
                            escapeResultID: LocationUnavailableChoice.ok.rawValue)
    }

    /// "You don't have permission to access “X”." with [OK]; without Full Disk Access also the
    /// guidance and [Open Privacy Settings] (NAV-151, DEV-199).
    public static func accessDenied(_ request: AccessDeniedRequest, offersFullDiskAccess: Bool) -> AlertContent {
        var buttons = [DialogButtonSpec(id: "ok", title: loc("dialog.ok"), role: .default)]
        if offersFullDiskAccess {
            buttons.append(DialogButtonSpec(id: "privacy", title: loc("navigation.openPrivacySettings"), role: .normal))
        }
        return AlertContent(message: request.message, informativeText: offersFullDiskAccess ? loc("navigation.accessDenied.fullDiskAccess") : nil,
                            style: .warning, buttons: buttons, escapeResultID: "ok")
    }

    /// A broken alias: [OK] (↩, ⎋), [Fix Alias…], [Delete Alias]; a broken link: [OK].
    public static func brokenAlias(_ request: BrokenAliasRequest) -> AlertContent {
        var buttons = [DialogButtonSpec(id: BrokenAliasChoice.ok.rawValue, title: loc("dialog.ok"), role: .default)]
        if request.isAlias {
            buttons.append(DialogButtonSpec(id: BrokenAliasChoice.fixAlias.rawValue, title: loc("navigation.fixAlias"), role: .normal))
            buttons.append(DialogButtonSpec(id: BrokenAliasChoice.deleteAlias.rawValue, title: loc("navigation.deleteAlias"), role: .normal))
        }
        let informative = request.rawTarget.flatMap { $0.isEmpty ? nil : loc("navigation.brokenAlias.original \($0)") }
        return AlertContent(message: request.message, informativeText: informative, style: .warning, buttons: buttons,
                            escapeResultID: BrokenAliasChoice.ok.rawValue)
    }

    /// "MacExplorer can’t find “xyz”." with "Check the spelling and try again." and, for a close
    /// match, [Go to “Documents”] (NAV-052).
    public static func cantFind(_ notFound: AddressResolution.NotFound) -> AlertContent {
        var buttons = [DialogButtonSpec(id: "ok", title: loc("dialog.ok"), role: .default)]
        if let suggestion = notFound.suggestion {
            buttons.append(DialogButtonSpec(id: "goTo", title: loc("navigation.cantFind.goTo \(suggestion.displayName)"), role: .normal))
        }
        let informative = [notFound.localizedHint, loc("navigation.cantFind.informative")].compactMap { $0 }.joined(separator: " ")
        return AlertContent(message: loc("navigation.cantFind.message \(notFound.input)"), informativeText: informative, style: .warning,
                            buttons: buttons, escapeResultID: "ok")
    }

    /// "Connect to “server” to open “X”?" [Connect] (↩) [Cancel] (DEV-176).
    public static func connect(server: String, itemName: String) -> AlertContent {
        AlertContent(
            message: loc("navigation.connect.message \(server) \(itemName)"),
            style: .informational,
            buttons: [
                DialogButtonSpec(id: "connect", title: loc("navigation.connect.button"), role: .default),
                DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel),
            ]
        )
    }

    /// The drop-box warning (NAV-G022): [OK] (↩) [Cancel] (⎋).
    public static func dropBox(_ request: DropBoxWarningRequest) -> AlertContent {
        AlertContent(
            message: request.message,
            style: .warning,
            buttons: [
                DialogButtonSpec(id: "ok", title: loc("dialog.ok"), role: .default),
                DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel),
            ]
        )
    }

    /// "Are you sure you want to open 23 items?" [Open] (↩) [Cancel] (⎋); Print and Edit use
    /// their own verb (CMD-196, D-68).
    public static func openMany(count: Int, verb: OpenManyVerb) -> AlertContent {
        let message: String
        let button: String
        switch verb {
        case .open:
            message = loc("confirm.openMany.open \(count)")
            button = loc("confirm.openMany.openButton")
        case .print:
            message = loc("confirm.openMany.print \(count)")
            button = loc("confirm.openMany.printButton")
        case .edit:
            message = loc("confirm.openMany.edit \(count)")
            button = loc("confirm.openMany.editButton")
        }
        return AlertContent(
            message: message,
            style: .warning,
            buttons: [
                DialogButtonSpec(id: "open", title: button, role: .default),
                DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel),
            ]
        )
    }

    /// The network metadata confirmation (VIEWS-G272): [Continue] (↩) [Cancel] (⎋).
    public static func metadataRead(_ request: MetadataReadConfirmation) -> AlertContent {
        AlertContent(
            message: request.message,
            style: .informational,
            buttons: [
                DialogButtonSpec(id: "continue", title: loc("dialog.continue"), role: .default),
                DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel),
            ]
        )
    }

    // MARK: Undo (OPS-110, DEVICES-G9)

    /// The undo problem sheet: OK / Skip This Step, Undo Remaining / Cancel, OK, or Move to Trash
    /// / Cancel. The message's first sentence is the bold line, the rest the informative text.
    public static func undoProblem(_ request: UndoProblemRequest) -> AlertContent {
        let (message, informative) = splitFirstSentence(request.message)
        let buttons: [DialogButtonSpec]
        let escape: UndoProblemChoice
        switch request.kind {
        case .volumeDisconnected:
            buttons = [
                DialogButtonSpec(id: UndoProblemChoice.keep.rawValue, title: loc("dialog.ok"), role: .default),
                DialogButtonSpec(id: UndoProblemChoice.skipStep.rawValue, title: loc("ops.undo.skipStep"), role: .normal),
            ]
            escape = .keep
        case .partial:
            buttons = [
                DialogButtonSpec(id: UndoProblemChoice.proceed.rawValue, title: request.isRedo ? loc("ops.undo.redoRemaining") : loc("ops.undo.undoRemaining"),
                                 role: .default),
                DialogButtonSpec(id: UndoProblemChoice.cancel.rawValue, title: loc("dialog.cancel"), role: .cancel),
            ]
            escape = .cancel
        case .impossible:
            buttons = [DialogButtonSpec(id: UndoProblemChoice.keep.rawValue, title: loc("dialog.ok"), role: .default)]
            escape = .keep
        case .needsConfirmation:
            buttons = [
                DialogButtonSpec(id: UndoProblemChoice.proceed.rawValue, title: loc("ops.undo.moveToTrash"), role: .default),
                DialogButtonSpec(id: UndoProblemChoice.cancel.rawValue, title: loc("dialog.cancel"), role: .cancel),
            ]
            escape = .cancel
        }
        return AlertContent(message: message, informativeText: informative, style: .warning, buttons: buttons, escapeResultID: escape.rawValue)
    }

    /// Splits "First sentence. Rest." into the bold line and the informative text.
    static func splitFirstSentence(_ text: String) -> (String, String?) {
        guard let range = text.range(of: ". ") else { return (text, nil) }
        let first = String(text[..<range.lowerBound]) + "."
        let rest = String(text[range.upperBound...]).trimmingCharacters(in: .whitespaces)
        return rest.isEmpty ? (text, nil) : (first, rest)
    }

    // MARK: Generic alerts

    /// Any other alert of the specs (`AlertRequest`): buttons in the given macOS order.
    public static func alert(_ request: AlertRequest) -> AlertContent {
        let buttons = request.buttons.map { button -> DialogButtonSpec in
            let role: DialogButtonRole = switch button.role {
            case .default: .default
            case .cancel: .cancel
            case .destructive: .destructive
            case .normal: .normal
            }
            return DialogButtonSpec(id: button.id, title: button.title, role: role)
        }
        let style: AlertContent.Style = switch request.style {
        case .informational: .informational
        case .warning: .warning
        case .critical: .critical
        }
        return AlertContent(message: request.message, informativeText: request.informativeText, style: style, buttons: buttons,
                            keepsButtonOrder: true, checkboxTitle: request.suppressionTitle, playsAlertSound: request.playsAlertSound)
    }
}
