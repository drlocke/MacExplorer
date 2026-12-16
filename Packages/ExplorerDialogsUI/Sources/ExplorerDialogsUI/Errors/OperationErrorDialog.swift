import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerOperations
import Foundation

/// The error sheet of a running job (OPS-065 … OPS-074, OPS-G021, OPS-G026, OPS-G030 … OPS-G033,
/// PANE-136, DEV-161): the texts and buttons come from ExplorerOperations' `FailurePresentation`;
/// this dialog lays them out in the "Interrupted Action" layout and turns the choice into an
/// `ErrorRecoveryDecision`.
///
/// - Try Again is the default button (↩, also ⌘T), Skip is ⌘S, ⎋/⌘. choose Cancel (or Stop,
///   or OK when that is the only button).
/// - "Do this for all current items" appears while more items remain (OPS-065).
/// - Open Privacy Settings (Files and Folders, Full Disk Access or App Management, OPS-066), Open
///   Storage Settings, Open Disk Utility and the provider buttons open their target and leave the
///   sheet and the job waiting (OPS-G030).
/// - Rename… shows a name field with a live byte counter and continues with the shorter name
///   (OPS-068); Copy Readable Parts sits in More details (OPS-G033).
/// - The sheet plays the alert sound and is announced at high priority (A11Y-G012, A11Y-G121).
public final class OperationErrorDialog {
    /// The failure.
    public let failure: OperationFailure
    /// The texts and buttons.
    public let presentation: FailurePresentation
    /// The sheet.
    public let sheet: DecisionSheet
    private let environment: DialogEnvironment

    /// A dialog for `failure` of `job`; `diskUtilityName` is Disk Utility's localized name.
    public init(failure: OperationFailure, job: OperationProgress, environment: DialogEnvironment, diskUtilityName: String? = nil) {
        self.failure = failure
        self.environment = environment
        let formatter = environment.formatter
        let presentation = FailurePresentation(failure, sizeFormatter: formatter.sizes, diskUtilityName: diskUtilityName)
        self.presentation = presentation
        sheet = DecisionSheet(content: Self.content(for: failure, presentation: presentation, job: job), environment: environment)
        sheet.onAuxiliary = { [weak self] id in self?.performAuxiliary(id) }
    }

    /// The sheet content of a failure (pure; tested without windows).
    public static func content(for failure: OperationFailure, presentation: FailurePresentation, job: OperationProgress) -> DecisionSheetContent {
        let defaultButton = presentation.defaultButton
        let escape = escapeButton(in: presentation.buttons)
        let buttons = presentation.buttons.map { spec(for: $0, defaultButton: defaultButton, escape: escape, providerName: presentation.providerName) }
        let detailButtons = presentation.detailButtons.map { spec(for: $0, defaultButton: nil, escape: nil, providerName: presentation.providerName) }
        var shortcuts: [Character: String] = [:]
        if presentation.buttons.contains(.tryAgain) { shortcuts["t"] = RecoveryButton.tryAgain.rawValue }
        if presentation.buttons.contains(.skip) { shortcuts["s"] = RecoveryButton.skip.rawValue }
        let remaining = (job.remainingItems ?? 0) > 1
        let offersApplyToAll = remaining && !presentation.buttons.contains(.ignoreAll)
            && presentation.buttons.contains { $0 == .skip || $0 == .tryAgain || $0 == .ignore }
        var rename: DecisionSheetContent.RenameField?
        if presentation.buttons.contains(.rename) {
            let name = failure.item.map { FileNameCodec.displayName(of: $0) } ?? failure.error.displayItemName ?? ""
            let rules = NameValidator.NameRules.forFileSystem(failure.context?.fileSystemType ?? "apfs")
            rename = .init(buttonID: RecoveryButton.rename.rawValue, initialName: name, rules: rules, isFolder: failure.context?.isFolder ?? false)
        }
        return DecisionSheetContent(
            header: job.headline,
            title: presentation.title,
            message: presentation.message,
            informativeText: presentation.informativeText,
            item: failure.item.map { ItemSummary(url: $0, isFolder: failure.context?.isFolder) },
            buttons: buttons,
            escapeButtonID: escape?.rawValue,
            commandShortcuts: shortcuts,
            checkboxTitle: offersApplyToAll ? loc("dialog.applyToAll") : nil,
            technicalDetails: presentation.technicalDetails,
            detailButtons: detailButtons,
            rename: rename,
            isError: true
        )
    }

    /// What the job's progress row shows while this sheet waits (A11Y-G012): the error title
    /// (the message for alert-style errors) and the Skip / Try Again buttons the sheet offers.
    public var rowError: FileOperationRow.PendingError {
        let buttons = [RecoveryButton.skip, .tryAgain].filter(presentation.buttons.contains).map { button in
            FileOperationRow.PendingError.Button(id: button.rawValue, title: button.title(providerName: presentation.providerName))
        }
        return FileOperationRow.PendingError(text: presentation.title ?? presentation.message, buttons: buttons)
    }

    /// The button pressed by ⎋: Cancel, else Stop, else OK.
    static func escapeButton(in buttons: [RecoveryButton]) -> RecoveryButton? {
        [.cancel, .stop, .ok].first { buttons.contains($0) }
    }

    static func spec(for button: RecoveryButton, defaultButton: RecoveryButton?, escape: RecoveryButton?, providerName: String?) -> DialogButtonSpec {
        let role: DialogButtonRole
        if button == defaultButton {
            role = .default
        } else if button == escape {
            role = .cancel
        } else if button.recovery == nil {
            role = .auxiliary
        } else {
            role = .normal
        }
        let title = button == .rename ? loc("ops.rename.interrupted.button") : button.title(providerName: providerName)
        return DialogButtonSpec(id: button.rawValue, title: title, role: role,
                                symbolName: button == .continueAsAdministrator ? "lock.fill" : nil)
    }

    /// Presents the sheet; task cancellation answers Cancel.
    public func run(host: any DialogPresentationHost, placement: DialogPlacement) async -> ErrorRecoveryDecision {
        let cancel = DecisionSheetResult(buttonID: RecoveryButton.cancel.rawValue)
        let result = await sheet.run(host: host, placement: placement, cancelResult: cancel)
        return Self.decision(for: result)
    }

    /// The decision for a sheet result (pure).
    public static func decision(for result: DecisionSheetResult) -> ErrorRecoveryDecision {
        guard let button = RecoveryButton(rawValue: result.buttonID) else { return ErrorRecoveryDecision(.cancel) }
        switch button {
        case .rename:
            guard let name = result.renamedName else { return ErrorRecoveryDecision(.retry, appliesToAll: false) }
            return ErrorRecoveryDecision(.retry, appliesToAll: false, action: .rename(name))
        case .copyReadableParts:
            return ErrorRecoveryDecision(.retry, appliesToAll: false, action: .copyReadableParts)
        case .ignoreAll:
            return ErrorRecoveryDecision(.skipAll, appliesToAll: true)
        default:
            let recovery = button.recovery ?? .cancel
            let appliesToAll = result.isCheckboxOn && recovery != .cancel && recovery != .retryAsAdministrator
            return ErrorRecoveryDecision(recovery, appliesToAll: appliesToAll)
        }
    }

    // MARK: Auxiliary buttons

    private func performAuxiliary(_ id: String) {
        guard let button = RecoveryButton(rawValue: id) else { return }
        let actions = environment.systemActions
        switch button {
        case .openPrivacySettings:
            actions.openPrivacySettings(fullDiskAccess: !Self.isInFilesAndFoldersScope(failure.item))
        case .openAppManagementSettings:
            actions.openAppManagementSettings()
        case .openStorageSettings:
            actions.openStorageSettings()
        case .openDiskUtility:
            actions.openDiskUtility()
        case .manageStorage:
            actions.openProviderApplication(providerName: presentation.providerName, managesStorage: true)
        case .openProvider:
            actions.openProviderApplication(providerName: presentation.providerName, managesStorage: false)
        case .enableProvider:
            actions.openFileProviderSettings()
        case .showInProvider:
            actions.showInProvider(failure.item, providerName: presentation.providerName)
        default:
            break
        }
    }

    /// Whether an item lies in a folder of Privacy & Security ▸ Files and Folders (Desktop,
    /// Documents, Downloads of a home folder); other protected places need Full Disk Access.
    static func isInFilesAndFoldersScope(_ item: URL?) -> Bool {
        guard let item else { return false }
        let components = item.standardizedFileURL.pathComponents
        guard components.count >= 4, components[1] == "Users" else { return false }
        return ["Desktop", "Documents", "Downloads"].contains(components[3])
    }
}
