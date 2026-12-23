import ExplorerCore
import ExplorerFileSystem
import Foundation

/// The parsed trees of browsed archives, shared by the archive locations and the navigation
/// tree (DEV-078). A tree is listed once per archive version (size and modification date) and
/// kept for the 16 most recently used archives; concurrent requests share one listing.
public final class ArchiveTreeCache {
    private struct Entry {
        var signature: String
        var tree: ArchiveTree
        var lastUse: Int
    }

    /// The number of archives kept.
    public static let capacity = 16

    private let listing: (any ArchiveListing)?
    private let fileSystem: any FileSystemAccess
    private var entries: [String: Entry] = [:]
    private var inFlight: [String: Task<ArchiveTree, any Error>] = [:]
    private var clock = 0

    /// A cache over an archive listing (`nil`: archives cannot be browsed).
    public init(listing: (any ArchiveListing)?, fileSystem: any FileSystemAccess) {
        self.listing = listing
        self.fileSystem = fileSystem
    }

    /// Whether archives can be browsed at all.
    public var isAvailable: Bool { listing != nil }

    /// The tree of an archive (listed when the archive changed since the last listing). An archive
    /// that is only in the cloud is not listed, which would download it (DEV-067): navigation-pane
    /// probes and restored tabs ask too. Opening one downloads it first (`OpenIntentResolver`).
    public func tree(of archive: URL) async throws -> ArchiveTree {
        guard let listing else { throw ExplorerError(.unsupported, url: archive) }
        let key = archive.modelPath
        let stat = try await fileSystem.item(at: archive)
        let signature = "\(stat.size ?? -1)|\(stat.dateModified?.timeIntervalSinceReferenceDate ?? 0)"
        clock += 1
        if let entry = entries[key], entry.signature == signature {
            entries[key]?.lastUse = clock
            return entry.tree
        }
        if let running = inFlight[key] { return try await running.value }
        if stat.flags.contains(.dataless) { throw ExplorerError(.notDownloaded, url: archive, itemName: stat.displayName) }
        let task = Task { () async throws -> ArchiveTree in
            let contents = try await listing.contents(of: archive, password: nil)
            return ArchiveTree(contents: contents)
        }
        inFlight[key] = task
        defer { inFlight[key] = nil }
        let tree = try await task.value
        entries[key] = Entry(signature: signature, tree: tree, lastUse: clock)
        evict()
        return tree
    }

    /// Drops the tree of an archive (it changed).
    public func invalidate(_ archive: URL) {
        entries[archive.modelPath] = nil
    }

    private func evict() {
        guard entries.count > Self.capacity else { return }
        let oldest = entries.sorted { $0.value.lastUse < $1.value.lastUse }.prefix(entries.count - Self.capacity)
        for (key, _) in oldest { entries[key] = nil }
    }
}

/// The provider of `Location.archive(archiveURL:innerPath:)` (DEV-078, DEV-079, DEV-091): the
/// entries of one folder inside an archive as `archiveEntry`/`archiveFolder` items (the Details
/// columns Compressed size, Password protected, Ratio and Method come from the entries), macOS
/// metadata (`__MACOSX`, `._*`) hidden while `files.archives.hideMacMetadata` is on, live
/// re-listing when the archive file changes, and failures for missing inner folders or
/// unreadable archives.
///
/// Archive locations are read-only for the generic operations: pastes, new items and renames
/// inside ZIP archives go through ExplorerOperations' `ZipUpdateJob` (DEV-082, ExplorerCommands).
public final class ArchiveLocationProvider: LocationProvider {
    public let identifier = "archive"
    /// The shared tree cache.
    public let trees: ArchiveTreeCache
    private let watcher: any FolderWatching
    private let scheduler: any ModelScheduling
    /// The current settings (`files.archives.hideMacMetadata`).
    public var settings: () -> AppSettings

    /// A provider.
    public init(trees: ArchiveTreeCache, watcher: any FolderWatching, scheduler: any ModelScheduling, settings: @escaping () -> AppSettings) {
        self.trees = trees
        self.watcher = watcher
        self.scheduler = scheduler
        self.settings = settings
    }

    public func handles(_ location: Location) -> Bool {
        if case .archive = location { return true }
        return false
    }

    public func capabilities(for location: Location) -> LocationCapabilities {
        LocationCapabilities(
            canCreateItems: false, canPaste: false, canRenameItems: false, canMoveItemsToTrash: false, canDeleteItems: false, canCutItems: false,
            dropBehavior: .refuse, pasteDestination: nil, isSpringTarget: true, supportsSearch: true, supportsFilters: true,
            supportsHiddenItems: true, isLive: true, hasSections: false, viewTemplate: .archive, itemsComeFromSeveralFolders: false
        )
    }

    public func makeSession(for location: Location, configuration: LocationLoadConfiguration) -> any LocationSession {
        guard case .archive(let archive, let innerPath) = location else { return EmptyLocationSession() }
        let trees = trees
        let watcher = watcher
        let settings = settings
        return ComputedLocationSession(scheduler: scheduler, observe: { changed in
            [Self.watchArchive(archive, watcher: watcher) {
                trees.invalidate(archive)
                changed()
            }]
        }, compute: {
            await Self.snapshot(of: archive, innerPath: innerPath, trees: trees, hidesMacMetadata: settings()[AppSettings.Keys.filesArchivesHideMacMetadata])
        })
    }

    /// The items of one folder inside an archive.
    static func snapshot(of archive: URL, innerPath: String, trees: ArchiveTreeCache, hidesMacMetadata: Bool) async -> LocationSnapshot {
        do {
            let tree = try await trees.tree(of: archive)
            guard let items = tree.items(in: innerPath, hidesMacMetadata: hidesMacMetadata) else {
                let error = ExplorerError(.notFound, url: archive, itemName: innerPath.split(separator: "/").last.map(String.init))
                return .failed(LocationFailure(kind: .unavailable(remountURL: nil), error: error))
            }
            return LocationSnapshot(items: items)
        } catch {
            let explorerError = error.asExplorerError
            let kind: LocationFailure.Kind
            switch explorerError.kind {
            case .notFound: kind = .unavailable(remountURL: nil)
            case .accessDenied: kind = .accessDenied
            case .privacyDenied: kind = .privacyDenied
            case .unsupported: kind = .unsupported
            default: kind = .other
            }
            return .failed(LocationFailure(kind: kind, error: explorerError))
        }
    }

    /// Watches the folder of an archive and calls `changed` when the archive file changes.
    static func watchArchive(_ archive: URL, watcher: any FolderWatching, changed: @escaping @MainActor () -> Void) -> ObserverToken {
        let path = archive.modelPath
        return .watchingContents(of: archive.deletingLastPathComponent(), watcher: watcher) { changes in
            let touched = (changes.added + changes.modified + changes.removed).contains { $0.modelPath == path }
            if touched || changes.requiresRescan { changed() }
        }
    }
}
