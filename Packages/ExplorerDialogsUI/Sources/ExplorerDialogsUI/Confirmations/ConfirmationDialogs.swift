import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerOperations
import Foundation

/// The confirmation, rename, navigation, undo and generic alerts of `DialogPresenting`
/// (round 1 of ExplorerDialogsUI). Each method has the contract's signature plus the anchor; the
/// DialogCoordinator of a later round forwards to it.
///
/// Every alert is a standard `NSAlert` shown as a sheet on the anchor's browser window (else
/// app-modal) through the ``DialogPresentationHost``; ↩ is the default button, ⎋ and ⌘. the
/// cancel answer (CMD-458), and a dismissed sheet (task cancellation) returns the cancel answer.
public final class ConfirmationDialogs {
    /// The environment.
    public let environment: DialogEnvironment
    /// Shows the windows.
    public let host: any DialogPresentationHost
    /// Resolves anchors to windows.
    public let placement: DialogPlacementResolver
    /// The most recent alert (tests drive it through ``AlertDialog/choose(_:)``).
    public private(set) var currentAlert: AlertDialog?

    /// Dialogs over `environment`, shown by `host` where `placement` says.
    public init(environment: DialogEnvironment, host: any DialogPresentationHost, placement: DialogPlacementResolver) {
        self.environment = environment
        self.host = host
        self.placement = placement
    }

    private func run(_ content: AlertContent, accessory: NSView? = nil, anchor: DialogAnchor) async -> AlertResult {
        // The alert is system-drawn; its accessory (the item summary) is MacExplorer's and
        // follows the app text size and Increase Contrast (A11Y-G081, OPS-052).
        if let accessory { environment.textScaling.register(accessory) }
        return await AlertRunner.run(content, accessoryView: accessory, environment: environment, host: host,
                              placement: placement.placement(for: DialogAnchor(windowID: anchor.windowID))) { [weak self] alert in
            self?.currentAlert = alert
        }
    }

    // MARK: Delete

    /// The one delete confirmation of an operation (OPS-076, OPS-077, DEV-099, DEV-100,
    /// MAC-G041 … MAC-G044). With exactly one item in `items`, its icon, type, size and date are
    /// shown (OPS-076). "Don't ask again" of a cloud warning turns
    /// `files.iCloud.warnBeforeRemoving` off (MAC-G040).
    public func confirmDelete(_ confirmation: DeleteConfirmation, items: [URL] = [], anchor: DialogAnchor) async -> DeleteConfirmationResponse {
        let accessory = items.count == 1 ? items.first.map {
            ItemSummaryView(summary: ItemSummary(url: $0), environment: environment, width: 300)
        } : nil
        let result = await run(ConfirmationContent.delete(confirmation), accessory: accessory, anchor: anchor)
        let response = ConfirmationContent.deleteResponse(result, confirmation: confirmation)
        if response.suppressesFutureConfirmations, case .cloud = confirmation.kind {
            environment.setBool(AppSettings.Keys.filesICloudWarnBeforeRemoving, false)
        }
        return response
    }

    // MARK: Rename

    /// The extension change warning (OPS-088).
    public func confirmExtensionChange(_ request: ExtensionChangeRequest, anchor: DialogAnchor) async -> ExtensionChangeChoice {
        let result = await run(ConfirmationContent.extensionChange(request), anchor: anchor)
        return ExtensionChangeChoice(rawValue: result.buttonID) ?? .cancel
    }

    /// The dot-name question (OPS-093); `true` = Use “.”.
    public func confirmLeadingDot(_ request: LeadingDotRequest, anchor: DialogAnchor) async -> Bool {
        await run(ConfirmationContent.leadingDot(request), anchor: anchor).buttonID == "use"
    }

    /// A rename onto an existing name (OPS-089, OPS-063): both items with size and date.
    public func resolveRenameConflict(_ request: RenameConflictRequest, anchor: DialogAnchor) async -> RenameConflictChoice {
        var accessory: NSView?
        if case .file = request.kind {
            var item = ItemSummary(url: request.item)
            item.size = request.itemSize
            item.dateModified = request.itemDateModified
            var existing = ItemSummary(url: request.existing)
            existing.size = request.existingSize
            existing.dateModified = request.existingDateModified
            let stack = NSStackView(views: [
                ItemSummaryView(summary: item, heading: loc("ops.rename.conflict.item"), environment: environment, iconSize: 32, loadsDetails: false, width: 300),
                ItemSummaryView(summary: existing, heading: loc("ops.rename.conflict.existing"), environment: environment, iconSize: 32,
                                loadsDetails: false, width: 300),
            ])
            stack.orientation = .vertical
            stack.alignment = .leading
            stack.spacing = DialogMetrics.spacing
            accessory = stack
        }
        let result = await run(ConfirmationContent.renameConflict(request), accessory: accessory, anchor: anchor)
        return RenameConflictChoice(rawValue: result.buttonID) ?? .cancel
    }

    // MARK: Navigation

    /// "Location is not available" (NAV-150).
    public func showLocationUnavailable(_ request: LocationUnavailableRequest, anchor: DialogAnchor) async -> LocationUnavailableChoice {
        let result = await run(ConfirmationContent.locationUnavailable(request), anchor: anchor)
        return LocationUnavailableChoice(rawValue: result.buttonID) ?? .ok
    }

    /// A typed path blocked by an ancestor (NAV-151): without Full Disk Access the alert explains
    /// it and [Open Privacy Settings] opens Privacy & Security ▸ Full Disk Access.
    public func showAccessDenied(_ request: AccessDeniedRequest, anchor: DialogAnchor) async {
        let offers = environment.lacksFullDiskAccess()
        let result = await run(ConfirmationContent.accessDenied(request, offersFullDiskAccess: offers), anchor: anchor)
        if result.buttonID == "privacy" { environment.systemActions.openPrivacySettings(fullDiskAccess: true) }
    }

    /// The drop-box warning (NAV-G022); `true` = OK.
    public func confirmDropBox(_ request: DropBoxWarningRequest, anchor: DialogAnchor) async -> Bool {
        await run(ConfirmationContent.dropBox(request), anchor: anchor).buttonID == "ok"
    }

    /// A broken alias or link (NAV-155, DEV-178).
    public func showBrokenAlias(_ request: BrokenAliasRequest, anchor: DialogAnchor) async -> BrokenAliasChoice {
        let result = await run(ConfirmationContent.brokenAlias(request), anchor: anchor)
        return BrokenAliasChoice(rawValue: result.buttonID) ?? .ok
    }

    /// "Connect to “server” to open “X”?" (DEV-176); `true` = Connect.
    public func confirmConnect(server: String, itemName: String, anchor: DialogAnchor) async -> Bool {
        await run(ConfirmationContent.connect(server: server, itemName: itemName), anchor: anchor).buttonID == "connect"
    }

    /// Opening, printing or editing more than `files.confirmOpeningMoreThan` items (D-68,
    /// CMD-196); `true` = go ahead.
    public func confirmOpeningMany(count: Int, verb: OpenManyVerb = .open, anchor: DialogAnchor) async -> Bool {
        await run(ConfirmationContent.openMany(count: count, verb: verb), anchor: anchor).buttonID == "open"
    }

    /// "MacExplorer can’t find “xyz”." (NAV-052); `true` = go to the suggested close match.
    public func showCantFind(_ notFound: AddressResolution.NotFound, anchor: DialogAnchor) async -> Bool {
        await run(ConfirmationContent.cantFind(notFound), anchor: anchor).buttonID == "goTo"
    }

    // MARK: Undo and views

    /// A problem found before an undo or redo (OPS-110, DEVICES-G9).
    public func showUndoProblem(_ request: UndoProblemRequest, anchor: DialogAnchor) async -> UndoProblemChoice {
        let content = ConfirmationContent.undoProblem(request)
        let result = await run(content, anchor: anchor)
        return UndoProblemChoice(rawValue: result.buttonID) ?? .cancel
    }

    /// The network metadata confirmation (VIEWS-G272); `true` = Continue.
    public func confirmMetadataRead(_ request: MetadataReadConfirmation, anchor: DialogAnchor) async -> Bool {
        await run(ConfirmationContent.metadataRead(request), anchor: anchor).buttonID == "continue"
    }

    // MARK: Generic

    /// A generic alert (`AlertRequest`); ⎋ and a dismissed sheet answer the cancel button.
    public func showAlert(_ request: AlertRequest, anchor: DialogAnchor) async -> AlertResponse {
        let result = await run(ConfirmationContent.alert(request), anchor: anchor)
        return AlertResponse(buttonID: result.buttonID, suppressesFutureAlerts: request.suppressionTitle != nil && result.isCheckboxOn)
    }
}
