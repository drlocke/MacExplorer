import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerPreview
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// Handlers for the commands of the command bar, the status bar and the panes with the
/// validation rules of ExplorerCommands that the chrome depends on; every invocation is logged.
@MainActor
extension ChromeFixture {
    /// The commands the pane handlers implement.
    static let paneCommands: [CommandID] = [
        .fileNewMenu, .fileNewFolder, .editCut, .editCopy, .editPaste, .fileRename, .shareShare, .fileMoveToTrash, .fileDeletePermanently,
        .sortMenu, .groupMenu, .sortByName, .sortByDateModified, .sortByType, .sortBySize, .viewLayoutMenu, .viewFilterMenu, .viewSeeMore,
        .viewDetailsPane, .viewPreviewPane, .viewNavigationPane, .viewStatusBar, .viewCommandBar, .viewClearFilters,
        .viewLayoutDetails, .viewLayoutLargeIcons, .viewLayoutMediumIcons, .viewLayoutList, .viewCustomizeCommandBar,
        .trashEmpty, .trashRestore, .trashRestoreAll, .imageSetDesktopPicture, .imageRotateLeft, .imageRotateRight,
        .searchOptionsMenu, .searchSave, .searchClose, .windowFileOperations, .editUndo, .selectAll, .selectNone, .selectInvert,
        .appSettings, .editCopyAsPath, .archiveCompressToZip, .networkMapNetworkDrive, .networkDisconnectNetworkDrive,
        .networkAddNetworkLocation, .networkConnectToServer, .driveEject, .fileOpen, .fileQuickLook, .viewStatusBarFreeSpace,
        .viewStatusBarZoomSlider, .archiveExtractAll, .driveMount, .cloudDownloadNow, .fileOpenFileLocation, .navShowHome,
    ]

    /// Registers the pane handlers (after ``installHandlers()``; they replace the shared ones).
    func installPaneHandlers() {
        let log = log
        let app = app
        let handler = BlockCommandHandler(Self.paneCommands, state: { command, context in
            if let state = log.states[command] { return state }
            let hasItems = !context.items.isEmpty
            let fixedPage: Bool = switch context.tab?.location {
            case .home?, .gallery?: true
            default: false
            }
            switch command {
            case .editCut, .editCopy, .fileRename, .fileMoveToTrash, .shareShare, .editCopyAsPath:
                return hasItems ? .enabled : .disabled
            case .editPaste:
                return app.clipboard.canPaste && context.capabilities.pasteDestination != nil ? .enabled : .disabled
            case .fileNewMenu, .fileNewFolder:
                switch context.tab?.location {
                case .home?, .thisMac?, .network?, .trash?, .search?: return .disabled
                default: return .enabled
                }
            case .viewDetailsPane: return .toggle(app.settings[AppSettings.Keys.uiRightPane] == .details)
            case .viewPreviewPane: return .toggle(app.settings[AppSettings.Keys.uiRightPane] == .preview)
            case .viewClearFilters: return (context.tab?.contents.settings.isFiltered ?? false) ? .enabled : .disabled
            case .viewLayoutDetails, .viewLayoutLargeIcons, .viewLayoutMediumIcons, .viewLayoutList:
                guard let tab = context.tab, !fixedPage else { return .disabled }
                let layout: ViewLayout = switch command {
                case .viewLayoutDetails: .details
                case .viewLayoutLargeIcons: .largeIcons
                case .viewLayoutMediumIcons: .mediumIcons
                default: .list
                }
                return .toggle(tab.viewSettings.checkedLayout == layout)
            case .sortByName:
                return .toggle(context.tab?.contents.settings.sort.first?.key == .name)
            case .trashRestore:
                return CommandState(title: .selection(.variant(.restoreSelected)))
            case .editUndo:
                return app.undo.canUndo ? .enabled : .disabled
            default:
                return .enabled
            }
        }, perform: { command, context in
            log.record(command, context: context)
            switch command {
            case .viewDetailsPane, .viewPreviewPane:
                let pane: AppSettings.RightPane = command == .viewDetailsPane ? .details : .preview
                let shown = app.settings[AppSettings.Keys.uiRightPane] != pane
                _ = app.stores.settings.set(shown ? pane : .none, for: AppSettings.Keys.uiRightPane)
            case .viewLayoutDetails: context.tab?.updateView { $0.setLayout(.details) }
            case .viewLayoutLargeIcons: context.tab?.updateView { $0.setLayout(.largeIcons) }
            case .viewClearFilters: context.tab?.clearFilters()
            case .viewNavigationPane:
                _ = app.stores.settings.set(!app.settings[AppSettings.Keys.uiNavigationPaneVisible], for: AppSettings.Keys.uiNavigationPaneVisible)
            default: break
            }
            return .performed
        })
        app.commands.register(handler)
        installTreeHandlers()
    }

    /// The tree, pin, tag and label commands the chrome leaves to ExplorerCommands, with its
    /// contract: the `nav.*` tree commands name their row by `.string(<node id>)` (the chrome
    /// must send it), `nav.renameTag` takes the new name as `.string`, `view.commandBarLabels`
    /// the mode's raw value. Every invocation is logged.
    func installTreeHandlers() {
        let log = log
        let app = app
        let commands: [CommandID] = [.navExpand, .navCollapse, .navExpandAll, .navCollapseAll, .navMovePinUp, .navMovePinDown, .navRenameTag,
                                     .navMoveSectionUp, .navMoveSectionDown, .navResetSectionOrder, .viewCommandBarLabels]
        func node(_ context: CommandContext) -> (NavigationTreeModel, NavigationNode)? {
            guard let tree = context.window?.navigationTree, case .string(let id)? = context.payload, let node = tree.node(id) else { return nil }
            return (tree, node)
        }
        func pinID(_ context: CommandContext) -> UUID? {
            guard let (_, node) = node(context), let pinID = node.pinID, app.stores.quickAccess.index(of: pinID) != nil else { return nil }
            return pinID
        }
        func section(_ context: CommandContext) -> (NavigationTreeModel, NavigationSection)? {
            guard let (tree, node) = node(context), case .heading(let section) = node.kind else { return nil }
            return (tree, section)
        }
        let handler = BlockCommandHandler(commands, state: { command, context in
            if let state = log.states[command] { return state }
            switch command {
            case .navMoveSectionUp, .navMoveSectionDown:
                guard let (tree, section) = section(context) else { return .hidden }
                return tree.canMoveSection(section, by: command == .navMoveSectionUp ? -1 : 1) ? .enabled : .disabled
            case .navResetSectionOrder:
                return app.navigationSectionOrder.isStandard ? .disabled : .enabled
            case .navExpand, .navCollapse, .navExpandAll, .navCollapseAll:
                guard let (tree, node) = node(context) else { return .disabled }
                let expanded = tree.isExpanded(node.id)
                switch command {
                case .navExpand: return node.isExpandable && !expanded ? .enabled : .disabled
                case .navCollapse, .navCollapseAll: return expanded ? .enabled : .disabled
                default: return node.isExpandable ? .enabled : .disabled
                }
            case .navMovePinUp, .navMovePinDown:
                guard let pin = pinID(context) else { return .hidden }
                let store = app.stores.quickAccess
                return (command == .navMovePinUp ? store.canMoveUp(pin) : store.canMoveDown(pin)) ? .enabled : .disabled
            case .navRenameTag:
                guard case .tag? = context.clickedLocation else { return .disabled }
                return .enabled
            default:
                return .enabled
            }
        }, perform: { command, context in
            log.record(command, context: context)
            switch command {
            case .navMoveSectionUp, .navMoveSectionDown:
                if let (tree, section) = section(context) { _ = tree.moveSection(section, by: command == .navMoveSectionUp ? -1 : 1) }
            case .navResetSectionOrder: app.stores.settings.reset(AppSettings.Keys.navigationPaneSectionOrder)
            case .navExpand: if let (tree, node) = node(context) { tree.expand(node.id) }
            case .navCollapse: if let (tree, node) = node(context) { tree.collapse(node.id) }
            case .navCollapseAll: if let (tree, node) = node(context) { tree.collapseAll(below: node.id) }
            case .navExpandAll: if let (tree, node) = node(context) { _ = await tree.expandRecursively(node.id) }
            case .navMovePinUp, .navMovePinDown:
                if let pin = pinID(context) {
                    _ = command == .navMovePinUp ? app.stores.quickAccess.moveUp(pin) : app.stores.quickAccess.moveDown(pin)
                }
            case .navRenameTag:
                if case .tag(let old)? = context.clickedLocation, case .string(let name)? = context.payload {
                    _ = app.stores.tags.rename(old.name, to: name)
                }
            case .viewCommandBarLabels:
                if case .string(let raw)? = context.payload, let mode = CommandBarLayout.LabelMode(rawValue: raw) {
                    CommandBarLabelPreference.set(mode, in: app)
                }
            default: break
            }
            return .performed
        })
        app.commands.register(handler)
    }

    /// Advances the manual clock in small steps until a condition holds (debounced work).
    func advance(until message: String, step: TimeInterval = 0.05, _ condition: @escaping () -> Bool) async throws {
        // Generous: every suite shares the main actor with the others running in parallel.
        try await eventuallyOnMain(timeout: .seconds(20), message) {
            if condition() { return true }
            self.scheduler.advance(by: step)
            return condition()
        }
    }

    /// A window with a controller that shows its panes (laid out off-screen).
    func paneWindow(at path: String = "Documents", tabs: [String] = [], size: NSSize = NSSize(width: 1_200, height: 800)) async throws
        -> (WindowModel, ExplorerWindowController) {
        folders([path] + tabs)
        let window = try await openWindow(at: path, tabs: tabs)
        let controller = makeController(window)
        controller.window?.setContentSize(size)
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        controller.layoutChrome()
        controller.panes.visibilityChanged()
        controller.bodySplitViewController.view.layoutSubtreeIfNeeded()
        return (window, controller)
    }

    /// Puts files into the fake file system.
    @discardableResult
    func files(_ names: [String], in folder: String = "Documents", size: Int64 = 1_024) -> [FileItem] {
        names.map { fileSystem.addFile(home + "/" + folder + "/" + $0, size: size) }
    }

    /// Serves a location with fixed items (a fake provider asked before the app's own).
    @discardableResult
    func serve(_ location: Location, items: [FileItem],
               capabilities: LocationCapabilities = LocationCapabilities(canCreateItems: false, canPaste: false, dropBehavior: .refuse, supportsHiddenItems: false,
                                                                         hasSections: false, itemsComeFromSeveralFolders: true)) -> FakeLocationProvider {
        let provider = FakeLocationProvider(identifier: "test." + location.identityKey, capabilities: capabilities) { $0.isSameLocation(as: location) }
        provider.itemsByLocation[location.identityKey] = items
        app.locationProviders.register(provider, priority: 50)
        return provider
    }

    /// Selects items of a tab by name.
    func select(_ names: [String], in tab: TabModel?) throws {
        let tab = try #require(tab)
        let ids = tab.contents.snapshot.visibleIDs.filter { id in names.contains(tab.contents.item(withID: id)?.name ?? "") }
        tab.selection.setSelection(ids, focus: ids.first, anchor: ids.first, cause: .programmatic)
    }
}

// MARK: - Navigation pane harness

@MainActor
extension ChromeFixture {
    /// A navigation pane for a new window at a folder, hosted off-screen and live.
    func navigationPane(at path: String = "Documents", size: NSSize = NSSize(width: 260, height: 800)) async throws -> (WindowModel, NavigationPaneViewController) {
        installPaneHandlers()
        folders([path])
        let window = try await openWindow(at: path)
        let pane = NavigationPaneViewController(windowModel: window, dependencies: dependencies)
        host(pane.view, size: size)
        pane.setActive(true)
        await pane.tree.waitUntilReady()
        try await eventuallyOnMain("rows") {
            let roots = pane.tree.rootNodes.map(\.id)
            return !roots.isEmpty && pane.visibleNodeIDs.filter { roots.contains($0) } == roots
        }
        return (window, pane)
    }

    /// Adds a mounted volume (a USB drive, or the startup volume) to the fake volume list and
    /// waits until the app lists it.
    func mountVolume(name: String, mountPoint: String, uuid: String, isStartup: Bool = false) async throws {
        let volume = isStartup ? FakeVolumeEvents.volume(name: name, mountPoint: mountPoint, uuid: uuid, kind: .startup)
            : FakeVolumeEvents.volume(name: name, mountPoint: mountPoint, uuid: uuid, kind: .usbDrive)
        let volumes = app.volumes.volumes + [volume]
        fakes.volumes.send(.volumesChanged(.init(volumes: volumes)))
        try await eventuallyOnMain("volume listed") { self.app.volumes.volumes.contains { $0.name == name } }
    }
}

@MainActor
extension NavigationPaneViewController {
    /// The first visible node of a kind (and title).
    func visibleNode(kind: NavigationNodeKind, title: String? = nil) throws -> NavigationNode {
        let all = visibleNodeIDs.compactMap { tree.node($0) }
        return try #require(all.first { $0.kind == kind && (title == nil || $0.title == title) })
    }

    /// The outline row of a node.
    func visibleRow(of node: NavigationNode) throws -> Int {
        let index = rowIndex(of: node.id)
        try #require(index >= 0)
        return index
    }

    /// The cell of a node's row.
    func cell(of node: NavigationNode) throws -> NavigationCellView {
        let index = try visibleRow(of: node)
        return try #require(outlineView.view(atColumn: 0, row: index, makeIfNecessary: true) as? NavigationCellView)
    }

    /// Sends a synthesized key to the pane; returns whether it handled it.
    func press(_ code: UInt16, characters: String = "", modifiers: NSEvent.ModifierFlags = []) -> Bool {
        handleKeyDown(Events.key(code, characters: characters, modifiers: modifiers, window: view.window))
    }

    /// Waits until a node of a kind is visible.
    func waitForVisibleNode(kind: NavigationNodeKind, title: String? = nil) async throws -> NavigationNode {
        try await eventuallyOnMain("\(kind) row") {
            self.visibleNodeIDs.contains { id in self.tree.node(id).map { $0.kind == kind && (title == nil || $0.title == title) } ?? false }
        }
        return try visibleNode(kind: kind, title: title)
    }
}

/// A folder-size provider with scripted results.
final class FakeFolderSizes: FolderSizeProviding {
    private var results: [String: FolderSizeProgress] = [:]

    /// The comparison key of a folder (standardized, without a trailing slash).
    static func key(_ url: URL) -> String { Location.normalizedPath(url.standardizedFileURL.path(percentEncoded: false)) }

    /// Scripts the size of a folder.
    func setResult(_ result: FolderSizeProgress, for url: URL) {
        results[Self.key(url)] = result
    }

    private(set) var requests: [URL] = []
    /// Holds the result back until ``release()`` (tests of "Calculating…").
    var holds = false
    private var held: [AsyncStream<FolderSizeProgress>.Continuation] = []
    private var heldResults: [FolderSizeProgress] = []

    func sizes(of folder: URL) -> AsyncStream<FolderSizeProgress> {
        requests.append(folder)
        let result = results[Self.key(folder)] ?? FolderSizeProgress(logicalSize: 0, fileCount: 0, folderCount: 0, isComplete: true)
        let (stream, continuation) = AsyncStream.makeStream(of: FolderSizeProgress.self)
        if holds {
            held.append(continuation)
            heldResults.append(result)
        } else {
            continuation.yield(result)
            continuation.finish()
        }
        return stream
    }

    func release() {
        holds = false
        for (continuation, result) in zip(held, heldResults) {
            continuation.yield(result)
            continuation.finish()
        }
        held.removeAll()
        heldResults.removeAll()
    }
}

/// A Git provider with a fixed answer.
final class FakeGitSummaries: GitSummaryProviding {
    var summary: GitSummary?
    private(set) var requests: [URL] = []

    func summary(for folder: URL) async -> GitSummary? {
        requests.append(folder)
        return summary
    }
}

/// A preview provider that records the items it renders; with `delay` it waits and records
/// cancellations (PANE-081: the running render is cancelled before the next one starts).
final class RecordingPreviewProvider: PreviewProvider, @unchecked Sendable {
    let id = PreviewProviderID("recording")
    let displayName = "Recording"
    private let lock = NSLock()
    private var storage: [URL] = []
    private var cancelledStorage: [URL] = []
    let delay: Duration

    init(delay: Duration = .zero) {
        self.delay = delay
    }

    var rendered: [URL] { lock.withLock { storage } }
    var cancelled: [URL] { lock.withLock { cancelledStorage } }

    func canPreview(_ item: PreviewItem) -> Bool { true }

    func prepare(_ item: PreviewItem, context: PreviewContext) async throws -> any PreviewContent {
        lock.withLock { storage.append(item.url) }
        if delay > .zero {
            do {
                try await Task.sleep(for: delay)
            } catch {
                lock.withLock { cancelledStorage.append(item.url) }
                throw error
            }
        }
        // No view: the pane shows its "No preview available." state.
        throw PreviewError.unsupported(.noRenderer)
    }
}
