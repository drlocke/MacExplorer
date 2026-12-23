import AppKit
import ExplorerChromeUI
import ExplorerCommands
import ExplorerCore
import ExplorerFileSystem
import ExplorerModel
import ExplorerSystem
import Foundation

// The adapters between the chrome's service contracts (command bar, panes, status bar) and the
// service packages; the composition root injects them into `ChromeDependencies`.

// MARK: - Folder sizes (PANE-077, PANE-102, D-48)

/// ChromeUI's `FolderSizeProviding` over ExplorerFileSystem's `FolderSizeCalculator`: logical
/// sizes (D-03) with hard links counted once, reported every 100 ms while the walk runs, packages
/// inside the folder counted as files; ending the iteration cancels the walk.
final class FolderSizeService: FolderSizeProviding {
    /// The calculator (one per app; it caches finished sizes until the folder changes).
    let calculator: FolderSizeCalculator

    /// A service over a calculator.
    init(calculator: FolderSizeCalculator = FolderSizeCalculator()) {
        self.calculator = calculator
    }

    func sizes(of folder: URL) -> AsyncStream<FolderSizeProgress> {
        let snapshots = calculator.sizes(of: folder)
        return AsyncStream { continuation in
            let task = Task {
                for await snapshot in snapshots {
                    continuation.yield(Self.progress(of: snapshot))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// The chrome's progress value of a calculator snapshot.
    nonisolated static func progress(of snapshot: FolderSizeSnapshot) -> FolderSizeProgress {
        FolderSizeProgress(logicalSize: snapshot.logicalSize, fileCount: snapshot.fileCount, folderCount: snapshot.folderCount,
                           isComplete: snapshot.isComplete, hasUnreadableItems: snapshot.hasUnreadableItems)
    }
}

// MARK: - Git (DEV-124, DEV-126, DEV-127)

/// ChromeUI's `GitSummaryProviding` over ExplorerSystem's `GitStatusService`: only for folders
/// inside listed repositories, or detected ones with `integrations.git.detectRepositories`, and
/// only while `integrations.git.showStatus` is on; a status call over 2 s reports the timeout.
final class GitSummaryService: GitSummaryProviding {
    private let service: GitStatusService
    private let settings: () -> AppSettings

    /// A service over ExplorerSystem's status service and the app's settings.
    init(service: GitStatusService = GitStatusService(), settings: @escaping () -> AppSettings) {
        self.service = service
        self.settings = settings
    }

    func summary(for folder: URL) async -> GitSummary? {
        let options = Self.integrationSettings(settings())
        guard options.showsStatus, let repository = await LiveGitStatus(service: service).repository(for: folder, settings: options) else { return nil }
        switch await service.repositoryInfo(of: repository) {
        case .success(let info):
            return Self.summary(of: info, folder: folder)
        case .failure(.timeout):
            return .timedOut
        case .failure(let reason):
            Log.app.info("Git status unavailable: \(reason.rawValue, privacy: .public)")
            return nil
        }
    }

    /// Yields whenever the repository that contains `folder` changes (DEV-127): ExplorerSystem's
    /// `GitStatusService.changes()` (the FSEvents watchers of the repositories' metadata and every
    /// invalidation) filtered to the folder's repository, while `integrations.git.showStatus` is
    /// on. The repository is looked up once, off the main actor; outside repositories the stream
    /// ends at once (nothing is watched). Ending the iteration ends the subscription.
    func changes(for folder: URL) -> AsyncStream<Void> {
        let service = service
        let settings = settings
        return AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let task = Task {
                let options = Self.integrationSettings(settings())
                let repository = await LiveGitStatus(service: service).repository(for: folder, settings: options)
                guard let repository, !Task.isCancelled else {
                    continuation.finish()
                    return
                }
                let rootPath = Self.comparablePath(of: repository.root)
                for await root in await service.changes() {
                    guard Self.integrationSettings(settings()).showsStatus, Self.comparablePath(of: root) == rootPath else { continue }
                    continuation.yield()
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// A folder path for comparisons without touching the disk: standardized, without a trailing
    /// slash and without the `/private` prefix of `/var`, `/tmp` and `/etc`.
    nonisolated static func comparablePath(of url: URL) -> String {
        var path = url.standardizedFileURL.path(percentEncoded: false).trimmingSuffix("/")
        for prefix in ["/private/var", "/private/tmp", "/private/etc"] where path == prefix || path.hasPrefix(prefix + "/") {
            path = String(path.dropFirst("/private".count))
        }
        return path
    }

    /// The Git settings of Appendix B (`integrations.git.*`).
    nonisolated static func integrationSettings(_ settings: AppSettings) -> GitIntegrationSettings {
        GitIntegrationSettings(showsStatus: settings[AppSettings.Keys.integrationsGitShowStatus],
                               detectsRepositories: settings[AppSettings.Keys.integrationsGitDetectRepositories],
                               listedRepositories: settings[AppSettings.Keys.integrationsGitRepositories].map { URL(fileURLWithPath: $0.path, isDirectory: true) })
    }

    /// The chrome's summary of a repository for one folder: branch, upstream, ahead/behind, the
    /// index and working-tree counts, the last commit and the changed items directly inside the
    /// folder.
    nonisolated static func summary(of info: GitRepositoryInfo, folder: URL) -> GitSummary {
        let status = info.status
        let branch = status.branch
        let folderPath = folder.standardizedFileURL.path(percentEncoded: false).trimmingSuffix("/")
        let rootPath = status.root.standardizedFileURL.path(percentEncoded: false).trimmingSuffix("/")
        var changed: [URL] = []
        var seen = Set<String>()
        for entry in status.entries where entry.kind != .ignored {
            let relative = entry.path.trimmingSuffix("/")
            let path = relative.isEmpty ? rootPath : rootPath + "/" + relative
            let parent = (path as NSString).deletingLastPathComponent
            guard parent == folderPath, seen.insert(path).inserted else { continue }
            changed.append(URL(fileURLWithPath: path, isDirectory: entry.path.hasSuffix("/")))
        }
        return GitSummary(
            branch: branch.head, upstream: branch.upstream, ahead: branch.ahead, behind: branch.behind,
            index: GitSummary.Changes(added: status.indexChanges.added, modified: status.indexChanges.modified, deleted: status.indexChanges.deleted),
            workingTree: GitSummary.Changes(added: status.worktreeChanges.added, modified: status.worktreeChanges.modified,
                                            deleted: status.worktreeChanges.deleted),
            lastCommitMessage: info.lastCommit?.message, lastCommitAuthor: info.lastCommit?.author, lastCommitDate: info.lastCommit?.date,
            changedItems: changed
        )
    }
}

private extension String {
    /// The text without one trailing `suffix` (the root "/" stays).
    nonisolated func trimmingSuffix(_ suffix: String) -> String {
        guard count > suffix.count, hasSuffix(suffix) else { return self }
        return String(dropLast(suffix.count))
    }
}

// MARK: - Network sharing (PANE-016, PANE-074)

/// ChromeUI's `NetworkSharingProviding` over ExplorerSystem's `FileSharingService`: the folders
/// this Mac shares over SMB (`sharing -l`, cached by the service for 30 s; read-only, no
/// administrator path). The navigation pane badges them and the details pane names their share.
final class NetworkSharingService: NetworkSharingProviding {
    private let service: FileSharingService

    /// A provider over a sharing service (tests pass one with a scripted process runner).
    init(service: FileSharingService = FileSharingService(runner: ProcessRunner(), administrator: nil)) {
        self.service = service
    }

    func sharedFolders() async -> [NetworkSharedFolder] {
        Self.sharedFolders(of: await service.sharePoints())
    }

    /// The SMB share points as the chrome's shared folders (AFP-only and unshared points are
    /// left out).
    nonisolated static func sharedFolders(of points: [SharePoint]) -> [NetworkSharedFolder] {
        points.filter(\.isSharedOverSMB).map { NetworkSharedFolder(path: $0.path, name: $0.name) }
    }
}

// MARK: - Command-bar menus

/// ExplorerCommands' dynamic menu entries as the chrome's pull-down entries (New ▸ templates,
/// Sort ▾ columns, Filter ▾ kinds …).
enum ChromeMenuEntries {
    /// The provider over the command handlers' lists.
    static func provider(_ menus: DynamicCommandMenus) -> ChromeMenuEntryProvider {
        { source, parent, context in
            guard DynamicCommandMenus.supportedSources.contains(source) else { return [] }
            return await menus.entries(for: source, parent: parent, in: context).map(entry)
        }
    }

    /// One entry.
    static func entry(_ entry: CommandMenuEntry) -> ChromeMenuEntry {
        switch entry.kind {
        case .separator:
            return .separator
        case .header:
            return .header(entry.title)
        case .item:
            return ChromeMenuEntry(command: entry.command, title: entry.title, payload: entry.payload, check: entry.check, isEnabled: entry.isEnabled,
                                   isDefault: entry.isDefault, toolTip: entry.toolTip, symbolName: entry.symbolName,
                                   tagColor: entry.tagColorIndex.flatMap(TagColor.init(rawValue:)))
        }
    }
}

/// ExplorerCommands' dynamic menu entries as entries of Find Command or Folder… (PAL-004): the
/// templates of New ▸, the apps of Open With ▸, the columns of Sort By ▸ …
enum CommandFinderMenuItems {
    /// The provider over the command handlers' lists; disabled items stay out.
    static func provider(_ menus: DynamicCommandMenus) -> (CommandFinderCatalog.DynamicList, CommandContext) async -> [CommandFinderMenuItem] {
        { list, context in
            guard DynamicCommandMenus.supportedSources.contains(list.source) else { return [] }
            return await menus.entries(for: list.source, parent: list.command, in: context).compactMap(item)
        }
    }

    /// One entry.
    static func item(_ entry: CommandMenuEntry) -> CommandFinderMenuItem? {
        guard entry.kind == .item, entry.isEnabled, let command = entry.command else { return nil }
        let icon: CommandFinderEntry.Icon? = entry.iconURL.map { .file($0) } ?? entry.symbolName.map { .symbol($0) }
        return CommandFinderMenuItem(command: command, payload: entry.payload, title: entry.title, icon: icon)
    }
}

// MARK: - Application actions

/// The app's `ApplicationActionPerforming`: ExplorerCommands' AppKit actions, with the window
/// snapshot rendered through the layer tree (``WindowSnapshot``, which includes layer-hosted
/// content that `cacheDisplay` misses) and the relaunch of Reset All Settings through
/// ``Relauncher`` (the new instance does not reset again).
final class AppApplicationActions: ApplicationActionPerforming {
    private let base = AppKitApplicationActions()
    /// The `NSWindow` of a window model (the window factory's registry).
    private let windowLookup: (UUID) -> NSWindow?
    /// The identities of the open browser windows.
    private let windowIDs: () -> [UUID]

    /// Actions over the app's browser windows.
    init(windowIDs: @escaping () -> [UUID] = { [] }, windowLookup: @escaping (UUID) -> NSWindow?) {
        self.windowIDs = windowIDs
        self.windowLookup = windowLookup
    }

    func activate() { base.activate() }
    func hide() { base.hide() }
    func hideOthers() { base.hideOthers() }
    func unhideAll() { base.unhideAll() }
    func terminate() { base.terminate() }
    func minimize(windowID: UUID) { base.minimize(windowID: windowID) }
    func minimizeAll() { base.minimizeAll() }
    func zoom(windowID: UUID) { base.zoom(windowID: windowID) }
    func toggleFullScreen(windowID: UUID) { base.toggleFullScreen(windowID: windowID) }
    func isFullScreen(windowID: UUID) -> Bool { base.isFullScreen(windowID: windowID) }
    func moveToMainDisplay(windowID: UUID) { base.moveToMainDisplay(windowID: windowID) }
    func gatherWindows() { base.gatherWindows() }
    func bringAllToFront() { base.bringAllToFront() }
    func bringToFront(windowID: UUID) { base.bringToFront(windowID: windowID) }
    func relaunch() { Relauncher.relaunch() }

    func snapshotPNG(windowID: UUID) -> Data? {
        windowLookup(windowID).flatMap(WindowSnapshot.pngData(of:))
    }

    /// The browser windows in AppKit's window order, through the window factory's registry
    /// (Merge All Windows, TAB-081).
    func frontToBackWindowIDs() -> [UUID] {
        AppKitApplicationActions.frontToBackWindowIDs(of: windowIDs(), window: windowLookup)
    }

    /// Cascades a moved tab's new window 20 pt from its source window (Move Tab to New Window,
    /// TAB-081); `false` while one of the windows is not assembled yet.
    func cascade(windowID: UUID, from sourceID: UUID) -> Bool {
        guard let moved = windowLookup(windowID), let source = windowLookup(sourceID) else { return false }
        AppKitApplicationActions.cascade(moved, from: source)
        return true
    }
}
