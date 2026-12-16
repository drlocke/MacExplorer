import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// The drop decisions of the chrome's drop targets (tabs TAB-029, breadcrumb segments NAV-019,
/// the location icon, navigation-pane nodes): the Model's drop targets and decisions
/// (`DragPasteboard`, `DropPolicy`: Windows/Mac drop semantics, volumes from the app's volume
/// list, no file-system access while the drag moves), the drop-box warning, the drop menu and the
/// drop-description HUD.
@MainActor
final class ChromeDropSupport {
    let app: AppModel
    let dependencies: ChromeDependencies
    weak var window: WindowModel?

    /// How a drop's pasteboard is read (the system pasteboard wrapper; tests make a private
    /// pasteboard act as the drag pasteboard, so file promises can be received from it).
    var pasteboardAccess: (NSPasteboard) -> any PasteboardAccessing = { SystemPasteboard($0) }

    init(app: AppModel, dependencies: ChromeDependencies, window: WindowModel?) {
        self.app = app
        self.dependencies = dependencies
        self.window = window
    }

    /// The types chrome drop targets register (file drags, promises, web URLs, text and the
    /// Model's tab type `DragPasteboard.tabType`, so a dragged tab is recognised and refused).
    static var registeredTypes: [NSPasteboard.PasteboardType] { DragPasteboard.registeredTypes }

    /// Whether a drag carries a MacExplorer tab (TAB-082: never a file operation, never springs).
    static func isTabDrag(_ pasteboard: NSPasteboard) -> Bool {
        DragPasteboard.isTabDrag(SystemPasteboard(pasteboard))
    }

    // MARK: Targets

    /// What a drop on a location does (the Model's rules: the location provider's drop
    /// behaviour, or TAB-029's fixed rules for locations without a provider).
    func dropTarget(for location: Location) -> DropTarget {
        app.dragPasteboard.dropTarget(for: location)
    }

    /// The drop target of a navigation-pane node (PANE-026, OPS-033, MAC-G021).
    func dropTarget(for destination: NavigationDropDestination) -> DropTarget {
        app.dragPasteboard.dropTarget(for: destination)
    }

    /// The dragged file URLs (read while the drag hovers; no file access).
    static func fileURLs(in pasteboard: NSPasteboard) -> [URL] {
        (pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
    }

    // MARK: Decisions

    /// The decision for a drag over `location` (also used at drop time, so the caption equals the
    /// performed operation, A11Y-G111).
    func decision(for info: any NSDraggingInfo, location: Location, isSecondaryButton: Bool) -> DropDecision {
        decision(for: info, target: dropTarget(for: location), isSecondaryButton: isSecondaryButton)
    }

    /// The decision for a drag over a drop target: the Model's decision (which knows the
    /// right-drags MacExplorer started); a secondary-button drag the chrome saw starting over it
    /// shows the drop menu too (OPS-025).
    func decision(for info: any NSDraggingInfo, target: DropTarget, isSecondaryButton: Bool) -> DropDecision {
        let pasteboard = info.draggingPasteboard
        guard !Self.isTabDrag(pasteboard) else { return .refused }
        var decision = app.dragPasteboard.decision(for: SystemPasteboard(pasteboard), sequenceNumber: info.draggingSequenceNumber, target: target,
                                                   sourceMask: info.draggingSourceOperationMask, modifierFlags: dependencies.events.modifierFlags)
        if isSecondaryButton, !decision.isRefused, !Self.fileURLs(in: pasteboard).isEmpty { decision.showsMenu = true }
        return decision
    }

    /// The drop-description HUD text of a decision.
    func description(for decision: DropDecision, destinationName: String) -> DropDescription? {
        switch decision.operation {
        case .move: DropDescription(operation: .move, destinationName: destinationName)
        case .copy: DropDescription(operation: .copy, destinationName: destinationName)
        case .alias: DropDescription(operation: .createAlias, destinationName: destinationName)
        case .moveToTrash, .deletePermanently: DropDescription(operation: .moveToTrash, destinationName: destinationName)
        case .addTag, .none: nil
        }
    }

    /// Updates the HUD while a drag hovers a target.
    func updateHUD(for decision: DropDecision, destinationName: String) {
        let shows = app.settings[AppSettings.Keys.filesDragShowDropDescription]
        dependencies.dropDescription.isEnabled = shows
        let description = description(for: decision, destinationName: destinationName)
        dependencies.dropDescription.update(description, at: dependencies.events.mouseLocation)
        // The status bar shows the same text (OPS-024).
        dependencies.dropStatus.set(shows ? description?.text : nil, windowID: window?.id)
    }

    /// Hides the HUD.
    func hideHUD() {
        dependencies.dropDescription.hide()
        dependencies.dropStatus.set(nil, windowID: nil)
    }

    // MARK: Performing

    /// Performs a drop whose contents were read inside `performDragOperation` (file promises can
    /// only be received there, OPS-007) with the operation decided at the moment of the drop. A
    /// drop menu (secondary-button drag, `keyboard.alwaysAskOnDrop`) asks first; write-only
    /// destinations show the drop-box warning (NAV-G022). Returns whether a job started.
    @discardableResult
    func performDrop(_ content: DropContent, itemCount: Int, onto target: DropTarget, decision: DropDecision, dropPoint: NSPoint,
                     in view: NSView) async -> Bool {
        var operation = decision.operation
        if decision.showsMenu {
            guard let chosen = await askDropMenu(decision: decision, at: dropPoint, in: view) else { return false }
            operation = chosen
        }
        return await perform(content, itemCount: itemCount, operation: operation, onto: target)
    }

    /// Runs a decided drop: the drop-box warning first for write-only folders (NAV-G022).
    private func perform(_ content: DropContent, itemCount: Int, operation: DropOperation, onto target: DropTarget) async -> Bool {
        guard operation != .none else { return false }
        let origin = OperationOrigin(windowID: window?.id, tabID: window?.activeTab?.id, selectsResults: false, renamesResult: false)
        switch target {
        case .folder(let folder, _, _, _):
            guard await app.destinationPreflight.confirm(destination: folder, itemCount: max(itemCount, 1), windowID: window?.id) else { return false }
            return await app.dragPasteboard.perform(content, operation: operation, into: folder, origin: origin) != nil
        case .trash, .tag:
            let anyFolder = URL(filePath: "/", directoryHint: .isDirectory)
            return await app.dragPasteboard.perform(content, operation: operation, into: anyFolder, origin: origin) != nil
        case .refusing:
            return false
        }
    }

    /// The drop that runs after `performDragOperation` returned (tests await it).
    private(set) var pendingDrop: Task<Bool, Never>?

    /// The answer to AppKit's `performDragOperation`: the drop's contents are read now, inside
    /// the drag callback (AppKit raises when file promises are received after the drag ended,
    /// OPS-007), the drop starts and `true` is returned. A drop into a drop box (a write-only
    /// folder, NAV-G022) is reported as failed at once — the drag image slides back — while the
    /// warning asks; OK then puts the dragged items in.
    func acceptDrop(_ info: any NSDraggingInfo, onto target: DropTarget, decision: DropDecision, in view: NSView) -> Bool {
        let pasteboard = info.draggingPasteboard
        guard !Self.isTabDrag(pasteboard), !decision.isRefused else { return false }
        // The target folder goes with the read: promised files are received into a staging
        // folder on its volume, so the final move into the folder is a rename (OPS-007).
        let content = app.dragPasteboard.content(of: pasteboardAccess(pasteboard), destination: Self.destinationFolder(of: target))
        let count = Self.fileURLs(in: pasteboard).count
        if decision.needsDropBoxWarning, !decision.showsMenu, case .folder = target {
            let operation = decision.operation
            pendingDrop = Task { await self.perform(content, itemCount: count, operation: operation, onto: target) }
            return false
        }
        let dropPoint = info.draggingLocation
        pendingDrop = Task { await self.performDrop(content, itemCount: count, onto: target, decision: decision, dropPoint: dropPoint, in: view) }
        return true
    }

    /// The folder a drop target puts the dropped items into (`nil` for the Trash and tags,
    /// whose items stay or go where the Model decides).
    static func destinationFolder(of target: DropTarget) -> URL? {
        if case .folder(let folder, _, _, _) = target { return folder }
        return nil
    }

    /// ``acceptDrop(_:onto:decision:in:)`` for a location.
    func acceptDrop(_ info: any NSDraggingInfo, onto location: Location, decision: DropDecision, in view: NSView) -> Bool {
        acceptDrop(info, onto: dropTarget(for: location), decision: decision, in: view)
    }

    private func askDropMenu(decision: DropDecision, at point: NSPoint, in view: NSView) async -> DropOperation? {
        let defaultChoice: DropMenu.Choice = switch decision.operation {
        case .move: .move
        case .alias: .createAlias
        default: .copy
        }
        let local = view.convert(point, from: nil)
        return await withCheckedContinuation { continuation in
            DropMenu.present(at: local, in: view, defaultChoice: defaultChoice, includesExtractHere: false, popper: dependencies.menuPopper) { choice in
                switch choice {
                case .copy: continuation.resume(returning: .copy)
                case .move: continuation.resume(returning: .move)
                case .createAlias: continuation.resume(returning: .alias)
                case .extractHere, .cancel: continuation.resume(returning: nil)
                }
            }
        }
    }
}
