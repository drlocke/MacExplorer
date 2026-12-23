import AppKit
import ExplorerCore
import ExplorerFileSystem
import ExplorerModel
import ExplorerOperations
import ExplorerPreview
import ExplorerSearch
import ExplorerSystem
import Foundation
import UniformTypeIdentifiers

// Services for the environments that must not reach the user's data through the system's
// indexes: the snapshot mode and the hosted tests (their fixture homes live in temporary folders).

// MARK: - Crawler-only search

/// A Spotlight that answers nothing: file queries finish empty, value lists are empty.
nonisolated struct NoSpotlight: SpotlightQuerying {
    func run(_ request: SpotlightQueryRequest, control: SpotlightQueryControl?) -> AsyncThrowingStream<SpotlightEvent, any Error> {
        AsyncThrowingStream { continuation in
            if request.valueListAttributes.isEmpty {
                continuation.yield(.finishedGathering(valueLists: [:]))
            } else {
                continuation.yield(.finishedGathering(valueLists: Dictionary(uniqueKeysWithValues: request.valueListAttributes.map { ($0, []) })))
            }
            continuation.finish()
        }
    }
}

/// The mounted volumes with every volume reported as not indexed, so the search planner crawls
/// instead of asking Spotlight (SRCH-022's fallback path).
nonisolated struct UnindexedVolumeProvider: SearchVolumeProviding {
    /// The volumes that are reported.
    let base: any SearchVolumeProviding

    func volumes() async -> [SearchVolume] {
        await base.volumes().map { volume in
            var unindexed = volume
            unindexed.indexStatus = .disabled
            return unindexed
        }
    }
}

extension AppServices {
    /// Replaces the search engine by one that never queries Spotlight: searches, tag views and
    /// the Gallery crawl the folders themselves (snapshots and hosted tests, whose fixtures are
    /// in temporary folders that Spotlight does not index, and whose queries must never search
    /// the user's Mac).
    mutating func useCrawlerSearch() {
        guard let engine = search as? SearchEngine else { return }
        var dependencies = engine.dependencies
        dependencies.spotlight = NoSpotlight()
        dependencies.volumes = UnindexedVolumeProvider(base: dependencies.volumes)
        search = SearchEngine(dependencies: dependencies)
    }
}

// MARK: - Snapshot servers

/// The answers of the sample servers (``SnapshotFixture/servers``); no connection is opened.
nonisolated struct SnapshotServerChecker: ServerChecking {
    func status(of way: ServerWay, host: String, ignoringCache: Bool) async -> ServerWayStatus {
        switch host {
        case "backup.example.com": .noAnswer
        case "office-pc.local" where way.kind == .smb: .refused
        default: way.sshAlias == nil ? .answers : .notCheckable
        }
    }
}

// MARK: - Snapshot volumes

/// The volumes of the snapshot mode: the startup volume is rooted at the fixture's root, so the
/// fixture home `<root>/Users/alex` has the breadcrumb of a real home folder ("This Mac ›
/// Macintosh HD › Users › alex") instead of the temporary folder's path. Other volumes are left
/// out; no events are delivered.
nonisolated struct SnapshotVolumeSource: VolumeEventSource {
    /// The live source whose startup volume is moved.
    let base: (any VolumeEventSource)?
    /// The fixture root.
    let root: URL

    func start() async -> VolumeList {
        let live = await base?.start() ?? VolumeList()
        guard var startup = live.startupVolume else { return VolumeList() }
        startup.mountPoint = root
        return VolumeList(volumes: [startup])
    }

    func events() -> AsyncStream<VolumeEvent> {
        AsyncStream { $0.finish() }
    }
}

/// The system icons, with the startup disk's icon for the fixture volume's root folder (its
/// This Mac tile and sidebar row look like a real Macintosh HD).
nonisolated struct SnapshotIconSource: IconSource {
    /// The fixture root that stands in for the startup volume.
    let volumeRoot: URL
    private let system = WorkspaceIconSource()

    func typeIcon(for type: UTType) -> NSImage { system.typeIcon(for: type) }

    func fileIcon(forPath path: String) -> NSImage {
        let standardized = URL(fileURLWithPath: path).standardizedFileURL.path
        return system.fileIcon(forPath: standardized == volumeRoot.standardizedFileURL.path ? "/" : path)
    }

    func defaultApplication(for type: UTType) -> URL? { system.defaultApplication(for: type) }
}

// MARK: - A Trash in a folder

/// Replaced items of extractions go to the same folder Trash.
nonisolated struct FolderReplacedItemTrash: ReplacedItemTrash {
    let trash: FolderTrash

    func moveToTrash(_ url: URL) async throws -> URL {
        try trash.moveToTrash(url)
    }
}

extension AppServices {
    /// Replaces the engine's Trash by a folder (hosted tests: Move to Trash, Empty Trash, Restore
    /// and the replaced items of extractions never reach the user's Trash), and lists that folder
    /// as the Trash location. The engine, the job factory and the undo executor are rebuilt over
    /// the same ledger, journals and writer restorer; the administrator path is left out.
    mutating func useFolderTrash(_ folder: URL, settings: @escaping @Sendable () -> AppSettings) {
        guard let liveUndo = undo as? LiveUndoExecutor, let liveJobs = jobs as? LiveJobFactory else { return }
        var operationServices = liveUndo.executor.services
        let trash = FolderTrash(folder: folder)
        operationServices.trash = trash
        operations = FileOperationEngine(services: operationServices, interaction: dialogBridge.interaction(privileged: nil), settings: settings)
        jobs = LiveJobFactory(services: operationServices, archiveReader: liveJobs.archiveReader, processRunner: liveJobs.processRunner,
                              passwords: liveJobs.passwords, replacedItemTrash: FolderReplacedItemTrash(trash: trash))
        undo = LiveUndoExecutor(services: operationServices)
        let ledger = operationServices.ledger
        let startup = URL(filePath: "/", directoryHint: .isDirectory)
        let startupName = (try? startup.resourceValues(forKeys: [.volumeNameKey]))?.volumeName ?? startup.path
        let root = TrashRoot(url: folder.standardizedFileURL, kind: .home, volumeRoot: startup, volumeName: startupName, volumeUUID: nil)
        locations.trash = TrashInventory(locator: FixedTrashRootLocator(ownRoots: [root]), ledger: { await ledger.allRecords() })
    }
}
