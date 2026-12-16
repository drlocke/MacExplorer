import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// What a drop at the current pointer position would do.
struct DropProposal {
    /// What the view highlights (VIEW-145).
    enum Highlight: Equatable {
        /// A folder or application item.
        case item(ItemID)
        /// The whole view (the tab's folder receives the drop).
        case background
        /// Nothing (a refused drop).
        case none
    }

    /// What the drop does.
    enum Action {
        /// Copy, move or alias into a folder (the decided operation, or the drop menu).
        case transfer(decision: DropDecision, destination: URL, destinationName: String)
        /// Move to the Trash or delete (a Trash location background).
        case trash(decision: DropDecision)
        /// Add a tag (tag views).
        case tag(decision: DropDecision)
        /// Open the dragged files with an application (OPS-031).
        case openWith(application: URL, name: String)
        /// Add the dragged files to a ZIP archive as top-level entries (OPS-032).
        case addToArchive(archive: URL, name: String)
        /// Nothing.
        case refused
    }

    /// The highlight.
    var highlight: Highlight
    /// The operation the destination reports (the cursor badge).
    var operation: NSDragOperation
    /// The drop description of the HUD (OPS-024), `nil` for none.
    var description: DropDescription?
    /// The action.
    var action: Action
    /// The dragged file URLs.
    var urls: [URL]
    /// Why a refused drop is refused, when the user can do something about it ("Items can only be
    /// added to ZIP archives.", DEV-079); `nil` for the others.
    var refusalReason: String?

    /// A refused proposal.
    static let refused = DropProposal(highlight: .none, operation: [], description: nil, action: .refused, urls: [])

    /// A refused proposal that says why (DEV-079).
    static func refused(because reason: String?) -> DropProposal {
        var proposal = refused
        proposal.refusalReason = reason
        return proposal
    }

    /// The hint of drops the HUD's ``DropDescription`` does not describe: "Add Tag “Red”" while
    /// files hover over a tag view's background or a tag (SEARCH-G009, MAC-G021), "Delete
    /// Permanently" for ⌥ on the Trash and the reason of a refused drop onto an archive that only
    /// ZIP archives accept items (DEV-079); `nil` for the others.
    var hoverHint: String? {
        switch action {
        case .tag(let decision), .trash(let decision): decision.operation.hoverHint
        case .refused: refusalReason
        case .transfer, .openWith, .addToArchive: nil
        }
    }

    /// The folder the drop puts its items into: file promises are received on its volume
    /// (OPS-007); `nil` for drops that put nothing into a folder.
    var receivingFolder: URL? {
        switch action {
        case .transfer(_, let destination, _): destination
        case .addToArchive(let archive, _): archive.deletingLastPathComponent()
        case .trash, .tag, .openWith, .refused: nil
        }
    }
}

/// Drops onto the item views (OPS-026, OPS-031, OPS-032, VIEW-145, NAV-G022, OPS-024, OPS-025).
///
/// - A drop on a folder item (also an alias or symbolic link to a folder, a volume) goes into
///   that folder and highlights it; a drop on a tag of All Tags tags the dropped files
///   (MAC-G021); a drop on a file or empty space goes into the tab's folder (the whole view is
///   highlighted); applications open the dragged files when they can
///   (⌥⌘ forces it); scripts are files; a ZIP archive takes the dropped files as top-level
///   entries (always a copy) and every other archive format refuses the drop (OPS-032).
/// - The operation is the Model's ``DropOperationResolver`` decision, the same value the HUD
///   caption shows (A11Y-G111). A folder reference (the address bar's location icon or a
///   breadcrumb segment, NAV-011) creates an alias, ⌥ a copy, and is never moved; a dragged tab
///   is refused (TAB-082).
/// - The drop menu appears for secondary-button drags, ⌃⌥ at the drop and with
///   `keyboard.alwaysAskOnDrop` (``DropMenu``); write-only destinations ask the drop-box warning
///   first (``DestinationPreflight``).
@MainActor
final class DropTargetController {
    private unowned let context: BrowserContext
    /// The last proposal (the HUD and the view's highlight follow it).
    private(set) var currentProposal: DropProposal?
    /// The drops performed (tests).
    private(set) var performedDrops = 0

    init(context: BrowserContext) {
        self.context = context
    }

    private var tab: TabModel { context.tab }
    private var app: AppModel { context.app }

    // MARK: Sources

    /// The dragged file URLs of a session.
    static func fileURLs(of pasteboard: NSPasteboard) -> [URL] {
        (pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
    }

    /// The volume identity used by the drop rule (OPS-022): the Model's key, shared by every drop
    /// target of the app (the mount point of the containing listed volume, else the
    /// `/Volumes/<name>` prefix, else the startup volume; firmlinked paths of the startup disk's
    /// System and Data volumes are one volume).
    func volumeID(of url: URL) -> String {
        app.dragPasteboard.volumeKey(for: url)
    }

    /// Whether a URL lies on a read-only volume.
    private func isOnReadOnlyVolume(_ url: URL) -> Bool {
        app.volumes.volume(containing: url)?.isReadOnly ?? false
    }

    /// The drop sources of a drag: the own drag's items, else the pasteboard's file URLs.
    func sources(of info: any NSDraggingInfo) -> (sources: [DropSource], urls: [URL]) {
        if let own = OwnDragRegistry.drag(sequenceNumber: info.draggingSequenceNumber) {
            let urls = own.items.map(\.url)
            let sources = own.items.map { item in
                DropSource(url: item.url, isFolder: item.isFolderLike && item.kind != .package, volumeID: volumeID(of: item.url),
                           isOnReadOnlyVolume: isOnReadOnlyVolume(item.url))
            }
            return (sources, urls)
        }
        let urls = Self.fileURLs(of: info.draggingPasteboard)
        let sources = urls.map { DropSource(url: $0, isFolder: $0.hasDirectoryPath, volumeID: volumeID(of: $0), isOnReadOnlyVolume: isOnReadOnlyVolume($0)) }
        return (sources, urls)
    }

    // MARK: Proposals

    /// The proposal for a drag over `item` (`nil` = empty space) with the current modifiers.
    func proposal(for info: any NSDraggingInfo, over item: FileItem?, modifierFlags: NSEvent.ModifierFlags = NSEvent.modifierFlags) -> DropProposal {
        // A dragged tab is a folder reference for other apps only: MacExplorer's own targets
        // never perform a file operation for it (TAB-082).
        if Self.isTabDrag(info) { return .refused }
        let (sources, urls) = sources(of: info)
        let hasContent = !urls.isEmpty || app.dragPasteboard.hasDroppableContent(SystemPasteboard(info.draggingPasteboard))
        guard hasContent else { return .refused }
        let own = OwnDragRegistry.drag(sequenceNumber: info.draggingSequenceNumber)
        let flags = modifierFlags.intersection(.deviceIndependentFlagsMask)
        if let item {
            if own?.items.contains(where: { $0.id == item.id }) ?? false, ItemFacts.isDropFolder(item) || ItemFacts.isApplication(item) {
                // Dropping onto an item that is itself dragged is refused (OPS-026).
                return .refused
            }
            if ItemFacts.isApplication(item), !urls.isEmpty {
                let forced = flags.contains(.option) && flags.contains(.command)
                if forced || context.environment.applicationDropValidator.canOpen(urls, with: item.url) {
                    let name = context.nameFormatter.displayName(for: item)
                    return DropProposal(highlight: .item(item.id), operation: .generic,
                                        description: DropDescription(operation: .openWith(applicationName: name)),
                                        action: .openWith(application: item.url, name: name), urls: urls)
                }
                return proposalForBackground(info: info, sources: sources, urls: urls, flags: flags, own: own)
            }
            if case .location(.tag(let tag))? = VirtualItems.target(of: item) {
                // A tag of All Tags tags the dropped files without moving them, like a tag in
                // the navigation pane (MAC-G021).
                return tagProposal(for: info, tag: tag, highlight: .item(item.id), modifierFlags: flags)
            }
            if ItemFacts.isArchive(item) {
                return archiveProposal(for: item, info: info, sources: sources, urls: urls)
            }
            // Folders, volumes, and aliases and symbolic links to folders: a link drops into its
            // resolved folder, so a folder dragged onto a link to its own subfolder is refused
            // while it hovers (OPS-039).
            if let target = app.dragPasteboard.dropTarget(forItem: item), case .folder(let folder, _, _, _) = target {
                let name = context.nameFormatter.displayName(for: item)
                return transferProposal(target: target, destination: folder, name: name, highlight: .item(item.id), info: info,
                                        sources: sources, urls: urls, flags: flags, own: own)
            }
        }
        return proposalForBackground(info: info, sources: sources, urls: urls, flags: flags, own: own)
    }

    /// A drop onto an archive item (OPS-032): ZIP archives copy the dragged files in as
    /// top-level entries ("Copy to “a.zip”", conflicts ask in the job); other formats, read-only
    /// archives and a drag that contains the archive refuse. Formats MacExplorer only reads say
    /// why: "Items can only be added to ZIP archives." (DEV-079).
    private func archiveProposal(for item: FileItem, info: any NSDraggingInfo, sources: [DropSource], urls: [URL]) -> DropProposal {
        guard !urls.isEmpty else { return .refused }
        if let reason = DropPolicy.archiveDropRefusal(for: item.url) { return .refused(because: reason) }
        let decision = DropPolicy.decideArchiveDrop(sources: sources, archive: item.url, isReadOnly: item.flags.contains(.readOnly) || isOnReadOnlyVolume(item.url),
                                                    sourceMask: info.draggingSourceOperationMask)
        guard !decision.isRefused else { return .refused }
        let name = context.nameFormatter.displayName(for: item)
        return DropProposal(highlight: .item(item.id), operation: .copy, description: DropDescription(operation: .copy, destinationName: name),
                            action: .addToArchive(archive: item.url, name: name), urls: urls)
    }

    /// The proposal for a drop that tags the dragged items without moving them (a Home tag
    /// chip, MAC-G025), highlighting `highlight`.
    func tagProposal(for info: any NSDraggingInfo, tag: TagRef, highlight: DropProposal.Highlight,
                     modifierFlags: NSEvent.ModifierFlags = NSEvent.modifierFlags) -> DropProposal {
        if Self.isTabDrag(info) { return .refused }
        let (sources, urls) = sources(of: info)
        guard !urls.isEmpty else { return .refused }
        let own = OwnDragRegistry.drag(sequenceNumber: info.draggingSequenceNumber)
        let decision = decide(sources: sources, target: .tag(tag), info: info, flags: modifierFlags.intersection(.deviceIndependentFlagsMask), own: own)
        guard !decision.isRefused else { return .refused }
        return DropProposal(highlight: highlight, operation: decision.operation.dragOperation, description: nil, action: .tag(decision: decision), urls: urls)
    }

    private func proposalForBackground(info: any NSDraggingInfo, sources: [DropSource], urls: [URL], flags: NSEvent.ModifierFlags, own: OwnDrag?) -> DropProposal {
        let capabilities = tab.capabilities
        switch capabilities.dropBehavior {
        case .refuse:
            // Inside an archive MacExplorer only reads, the drop says why it is refused (DEV-079).
            if case .archive(let archive, _) = tab.location { return .refused(because: DropPolicy.archiveDropRefusal(for: archive)) }
            return .refused
        case .moveToTrash:
            let decision = decide(sources: sources, target: .trash, info: info, flags: flags, own: own)
            guard !decision.isRefused else { return .refused }
            let description: DropDescription? = decision.operation == .moveToTrash ? DropDescription(operation: .moveToTrash) : nil
            return DropProposal(highlight: .background, operation: decision.operation.dragOperation, description: description,
                                action: .trash(decision: decision), urls: urls)
        case .addTag(let tag):
            let decision = decide(sources: sources, target: .tag(tag), info: info, flags: flags, own: own)
            guard !decision.isRefused else { return .refused }
            return DropProposal(highlight: .background, operation: decision.operation.dragOperation, description: nil,
                                action: .tag(decision: decision), urls: urls)
        case .transfer:
            guard let destination = capabilities.pasteDestination else { return .refused }
            let target = DropTarget.folder(destination, volumeID: volumeID(of: destination), isReadOnly: !capabilities.canPaste,
                                           accessClass: tab.directory?.accessClass)
            let name = app.displayName(ofFolder: destination)
            return transferProposal(target: target, destination: destination, name: name, highlight: .background, info: info,
                                    sources: sources, urls: urls, flags: flags, own: own)
        }
    }

    private func transferProposal(target: DropTarget, destination: URL, name: String, highlight: DropProposal.Highlight, info: any NSDraggingInfo,
                                  sources: [DropSource], urls: [URL], flags: NSEvent.ModifierFlags, own: OwnDrag?) -> DropProposal {
        // Promises, web links and text have no file sources: they always copy into the folder
        // (a source outside every volume makes the rule choose copy). Other apps' file URLs
        // have no trailing slash: a URL that contains the target counts as a folder (OPS-039).
        let fileSources = own == nil && !urls.isEmpty ? app.dragPasteboard.dropSources(for: urls, target: target) : sources
        let effectiveSources = fileSources.isEmpty ? [DropSource(url: Self.contentSourceURL, isFolder: false, volumeID: nil)] : fileSources
        let decision = decide(sources: effectiveSources, target: target, info: info, flags: flags, own: own)
        guard !decision.isRefused else { return .refused }
        let operation = decision.operation == .none ? NSDragOperation.copy : decision.operation.dragOperation
        return DropProposal(highlight: highlight, operation: operation, description: Self.description(of: decision.operation, destinationName: name),
                            action: .transfer(decision: decision, destination: destination, destinationName: name), urls: urls)
    }

    private func decide(sources: [DropSource], target: DropTarget, info: any NSDraggingInfo, flags: NSEvent.ModifierFlags, own: OwnDrag?) -> DropDecision {
        // The address bar's location icon and breadcrumb segments drag a folder reference: a
        // plain drop creates an alias, ⌥ copies, nothing moves the folder (NAV-011), as on the
        // chrome's targets (DragPasteboard.decision).
        DropOperationResolver.decide(sources: sources, target: target, sourceMask: info.draggingSourceOperationMask, modifierFlags: flags,
                                     isSecondaryButton: own?.isSecondaryButton ?? false, settings: context.settings,
                                     isFolderReference: DragPasteboard.isFolderReference(SystemPasteboard(info.draggingPasteboard)))
    }

    /// Whether a drag carries a MacExplorer tab (TAB-082).
    static func isTabDrag(_ info: any NSDraggingInfo) -> Bool {
        DragPasteboard.isTabDrag(SystemPasteboard(info.draggingPasteboard))
    }

    /// The stand-in source of drops without file URLs (promises, links, text).
    static let contentSourceURL = URL(filePath: "/dev/null/dropped-content")

    /// The HUD description of an operation.
    static func description(of operation: DropOperation, destinationName: String) -> DropDescription? {
        switch operation {
        case .move: DropDescription(operation: .move, destinationName: destinationName)
        case .copy: DropDescription(operation: .copy, destinationName: destinationName)
        case .alias: DropDescription(operation: .createAlias, destinationName: destinationName)
        case .moveToTrash: DropDescription(operation: .moveToTrash)
        case .none, .deletePermanently, .addTag: nil
        }
    }

    /// Updates the HUD and remembers the proposal (`draggingUpdated`).
    func update(_ proposal: DropProposal) {
        currentProposal = proposal
        let hud = context.environment.dropDescription
        let shows = context.setting(AppSettings.Keys.filesDragShowDropDescription)
        hud.isEnabled = shows
        hud.update(proposal.description)
        // The status bar shows the same text (OPS-024); drops the HUD does not describe report
        // their hint there ("Add Tag “Red”" over a tag view, SEARCH-G009).
        reportStatus((shows ? proposal.description?.text : nil) ?? proposal.hoverHint)
    }

    /// The drag left the view or ended (`draggingExited`, `draggingEnded`, `concludeDragOperation`).
    func dragExited() {
        currentProposal = nil
        context.environment.dropDescription.hide()
        reportStatus(nil)
    }

    /// The text the window's status bar shows for the drag (``BrowserEnvironment/dropStatusChanged``).
    private(set) var reportedStatus: String?

    private func reportStatus(_ text: String?) {
        guard text != reportedStatus else { return }
        reportedStatus = text
        context.environment.dropStatusChanged?(text, text == nil ? nil : tab.window?.id)
    }

    // MARK: Performing

    /// Performs a drop (`performDragOperation`); returns whether the drop was accepted. The drop
    /// menu, the drop-box warning and the job run after the drag session ended.
    @discardableResult
    func perform(_ proposal: DropProposal, info: any NSDraggingInfo, at point: NSPoint, in view: NSView) -> Bool {
        dragExited()
        let own = OwnDragRegistry.drag(sequenceNumber: info.draggingSequenceNumber)
        let pasteboard = SystemPasteboard(info.draggingPasteboard)
        // Promised files are received into a staging folder on the destination's volume, so the
        // move into the destination is a rename (OPS-007).
        let content = app.dragPasteboard.content(of: pasteboard, destination: proposal.receivingFolder)
        let origin = OperationOrigin(windowID: tab.window?.id, tabID: tab.id, selectsResults: true)
        let asks = DropMenu.shouldAsk(isSecondaryButtonDrag: own?.isSecondaryButton ?? false, modifierFlags: NSEvent.modifierFlags,
                                      alwaysAskOnDrop: context.setting(AppSettings.Keys.keyboardAlwaysAskOnDrop))
        switch proposal.action {
        case .refused:
            return false
        case .openWith(let application, _):
            performedDrops += 1
            let urls = proposal.urls
            let window = tab.window
            Task { await self.app.openIntents.open(urls, withApplication: application, window: window) }
        case .addToArchive(let archive, _):
            performedDrops += 1
            let dragPasteboard = app.dragPasteboard
            Task { _ = await dragPasteboard.performArchiveDrop(content, onto: archive, origin: origin) }
        case .trash(let decision), .tag(let decision):
            performedDrops += 1
            let destination = tab.pasteDestination ?? app.homeDirectory
            Task { _ = await self.app.dragPasteboard.perform(content, operation: decision.operation, into: destination, origin: origin) }
        case .transfer(let decision, let destination, _):
            performedDrops += 1
            if asks || decision.showsMenu, case .files = content {
                let defaultChoice = decision.operation == .none ? DropMenu.Choice.copy : Self.choice(for: decision.operation)
                let includesExtract = proposal.urls.contains { ArchiveFormat(fileName: $0.lastPathComponent) != nil }
                DropMenu.present(at: point, in: view, defaultChoice: defaultChoice, includesExtractHere: includesExtract) { [weak self] choice in
                    self?.performMenuChoice(choice, content: content, urls: proposal.urls, destination: destination, origin: origin)
                }
            } else {
                let operation = decision.operation == .none ? DropOperation.copy : decision.operation
                transfer(content, operation: operation, destination: destination, itemCount: max(1, proposal.urls.count), origin: origin)
            }
        }
        tab.window?.spring.dragEnded(acceptedIn: tab)
        return true
    }

    private static func choice(for operation: DropOperation) -> DropMenu.Choice {
        switch operation {
        case .move: .move
        case .alias: .createAlias
        default: .copy
        }
    }

    private func performMenuChoice(_ choice: DropMenu.Choice, content: DropContent, urls: [URL], destination: URL, origin: OperationOrigin) {
        switch choice {
        case .cancel:
            return
        case .copy:
            transfer(content, operation: .copy, destination: destination, itemCount: urls.count, origin: origin)
        case .move:
            transfer(content, operation: .move, destination: destination, itemCount: urls.count, origin: origin)
        case .createAlias:
            transfer(content, operation: .alias, destination: destination, itemCount: urls.count, origin: origin)
        case .extractHere:
            let archives = urls.filter { ArchiveFormat(fileName: $0.lastPathComponent) != nil }
            let app = self.app
            Task {
                for archive in archives {
                    _ = await app.operations.submit(.extract(archive: archive, destination: .here(destination), entries: nil, innerFolder: "",
                                                         showsFilesWhenComplete: false), origin: origin, checksDestination: true)
                }
            }
        }
    }

    private func transfer(_ content: DropContent, operation: DropOperation, destination: URL, itemCount: Int, origin: OperationOrigin) {
        let app = self.app
        let windowID = tab.window?.id
        Task {
            // The drop-box warning of write-only destinations (NAV-G022), once per operation.
            guard await app.destinationPreflight.confirm(destination: destination, itemCount: itemCount, windowID: windowID) else { return }
            _ = await app.dragPasteboard.perform(content, operation: operation, into: destination, origin: origin)
        }
    }
}
