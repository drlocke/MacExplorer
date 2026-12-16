import AppKit
import ExplorerCore
import Foundation

/// Spotlight index facts for the planner, the non-indexed notice and Settings ▸ Search ▸ Index
/// (SRCH-022, SRCH-100, SRCH-103).
///
/// - Volume state: `/usr/bin/mdutil -s <mount point>` through the injected `ProcessRunning`,
///   cached per volume and invalidated on mount and unmount; a volume with
///   `.metadata_never_index` at its root counts as not indexed.
/// - Folder state: a one-shot Spotlight query for the folder's name in its parent
///   (`kMDItemFSName == "<name>"`; the index cannot compare `kMDItemPath`, see
///   ``SpotlightQueryCompiler``) whose results include the folder; not found → not indexed
///   (cached).
/// - "Spotlight may still be indexing": a probe file created in MacExplorer's own probe folder
///   must appear in a Spotlight query within the probe timeout (30 s).
/// - Turn On Indexing and Rebuild: the `mdutil` requests that ExplorerOperations'
///   `PrivilegedExecutor` runs after the user confirms (plan §4.10).
public actor IndexStatusService {
    /// The outcome of the indexing probe (SRCH-100).
    public enum ProbeResult: Sendable, Hashable {
        /// The probe file appeared in Spotlight: the index is current.
        case upToDate
        /// The probe file did not appear in time: "Spotlight may still be indexing".
        case mayStillBeIndexing
        /// The probe could not run (the probe folder is not writable).
        case unavailable
    }

    let runner: any ProcessRunning
    let spotlight: any SpotlightQuerying
    let probeDirectory: URL
    let probeTimeout: Duration
    /// How long the one-shot folder query of ``isFolderIndexed(_:homeDirectory:)`` may take.
    let folderProbeTimeout: Duration
    let fileManager = FileManager.default
    private var volumeCache: [String: IndexStatus] = [:]
    private var folderCache: [String: Bool] = [:]
    private var mountObservers: [any NSObjectProtocol] = []

    /// - Parameters:
    ///   - runner: runs `mdutil` (tests inject fixture outputs).
    ///   - spotlight: runs the folder and probe queries.
    ///   - probeDirectory: MacExplorer's own probe folder (never a user folder).
    ///   - probeTimeout: how long the probe file may take to appear.
    ///   - folderProbeTimeout: how long the one-shot query of a folder's index state may take.
    public init(
        runner: any ProcessRunning = ProcessRunner(), spotlight: any SpotlightQuerying = MetadataQueryRunner(),
        probeDirectory: URL = IndexStatusService.defaultProbeDirectory, probeTimeout: Duration = .seconds(30),
        folderProbeTimeout: Duration = .seconds(10)
    ) {
        self.runner = runner
        self.spotlight = spotlight
        self.probeDirectory = probeDirectory
        self.probeTimeout = probeTimeout
        self.folderProbeTimeout = folderProbeTimeout
    }

    /// `~/Library/Caches/de.macexplorer.MacExplorer/IndexProbe/`.
    public static var defaultProbeDirectory: URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appending(path: "Library/Caches", directoryHint: .isDirectory)
        return caches.appending(path: "de.macexplorer.MacExplorer/IndexProbe", directoryHint: .isDirectory)
    }

    // MARK: - Volumes

    /// The Spotlight state of the volume mounted at `mountPoint` (cached).
    public func status(ofVolumeAt mountPoint: URL, isLocal: Bool = true) async -> IndexStatus {
        let path = SearchPaths.path(of: mountPoint)
        if let cached = volumeCache[path] { return cached }
        let status: IndexStatus
        if fileManager.fileExists(atPath: mountPoint.appending(path: ".metadata_never_index").path(percentEncoded: false)) {
            status = .disabled
        } else {
            status = await queryMdutil(path)
        }
        volumeCache[path] = status
        return status
    }

    func queryMdutil(_ path: String) async -> IndexStatus {
        let request = ProcessRequest(executable: URL(fileURLWithPath: "/usr/bin/mdutil"), arguments: ["-s", path], timeout: .seconds(10))
        do {
            let result = try await runner.run(request)
            return Self.parseMdutilStatus(result.standardOutputText + "\n" + result.standardErrorText)
        } catch {
            Log.search.error("mdutil -s failed for \(path, privacy: .private): \(ExplorerError.logDescription(of: error), privacy: .public)")
            return .unknown
        }
    }

    /// Parses the output of `mdutil -s` ("Indexing enabled.", "Indexing disabled.", "Indexing and
    /// searching disabled.", "No index.", "Server search enabled." …).
    public static func parseMdutilStatus(_ output: String) -> IndexStatus {
        let text = output.lowercased()
        if text.contains("server search enabled") { return .serverSearch }
        if text.contains("indexing enabled") { return .enabled }
        if text.contains("indexing disabled") || text.contains("indexing and searching disabled") || text.contains("no index")
            || text.contains("server search disabled") || text.contains("indexing unavailable") {
            return .disabled
        }
        return .unknown
    }

    /// Forgets the cached state of one volume (after mount, unmount or an index change).
    public func invalidate(volumeAt mountPoint: URL) {
        let path = SearchPaths.path(of: mountPoint)
        volumeCache.removeValue(forKey: path)
        folderCache = folderCache.filter { !SearchPaths.isPath($0.key, inside: path) }
    }

    /// Forgets every cached state.
    public func invalidateAll() {
        volumeCache.removeAll()
        folderCache.removeAll()
    }

    /// Invalidates the caches whenever a volume is mounted or unmounted (`NSWorkspace`).
    public func observeMountChanges(notificationCenter: NotificationCenter = NSWorkspace.shared.notificationCenter) {
        guard mountObservers.isEmpty else { return }
        let names: [Notification.Name] = [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification, NSWorkspace.didRenameVolumeNotification]
        for name in names {
            let observer = notificationCenter.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
                guard let self else { return }
                Task { await self.invalidateAll() }
            }
            mountObservers.append(observer)
        }
    }

    // MARK: - Folders

    /// Whether Spotlight indexes a folder of an indexed volume: `~/Library`, `*.noindex` folders,
    /// the temporary folders and folders the one-shot query does not find count as not indexed
    /// (SRCH-022). The query is bounded by ``folderProbeTimeout``; a probe that runs out of time
    /// counts as not indexed (the search crawls) and is not cached, so a later probe asks again.
    public func isFolderIndexed(_ folder: URL, homeDirectory: URL = URL(fileURLWithPath: NSHomeDirectory())) async -> Bool {
        let path = SearchPaths.canonicalPath(folder.path(percentEncoded: false))
        if let cached = folderCache[path] { return cached }
        let homeLibrary = SearchPaths.path(of: homeDirectory) + "/Library"
        if SearchPaths.isPath(path, inside: homeLibrary) || SearchPaths.isTemporary(path)
            || SearchPaths.components(path).contains(where: { $0.lowercased().hasSuffix(".noindex") }) {
            folderCache[path] = false
            return false
        }
        guard path != "/" else { return true }
        let request = Self.folderProbeRequest(for: path)
        let spotlight = spotlight
        let found = await AsyncTimeout.run(folderProbeTimeout) { () -> Bool in
            var found = false
            do {
                for try await event in spotlight.run(request, control: nil) {
                    // Same-named items deeper in the parent's subtree do not count.
                    if case .results(let results) = event, results.contains(where: { SearchPaths.path(of: $0.url) == path }) { found = true }
                }
            } catch {
                Log.search.error("Folder index probe failed: \(ExplorerError.logDescription(of: error), privacy: .public)")
            }
            return found
        }
        guard let found else {
            Log.search.notice("Folder index probe timed out; the folder counts as not indexed")
            return false
        }
        folderCache[path] = found
        return found
    }

    /// The one-shot query of ``isFolderIndexed(_:homeDirectory:)``: the folder's name in its
    /// parent (exact, POSIX form).
    nonisolated static func folderProbeRequest(for path: String) -> SpotlightQueryRequest {
        let parent = URL(fileURLWithPath: (path as NSString).deletingLastPathComponent, isDirectory: true)
        let name = (path as NSString).lastPathComponent
        return SpotlightQueryRequest(
            predicate: .queryString("kMDItemFSName == \"\(SpotlightQueryCompiler.escape(name))\""), scopes: [.folder(parent)], attributes: [NSMetadataItemPathKey]
        )
    }

    // MARK: - Indexing probe

    /// Creates a probe file in the probe folder and waits for Spotlight to report it (SRCH-100).
    public func probeIndexing() async -> ProbeResult {
        let name = "probe-\(UUID().uuidString).txt"
        let file = probeDirectory.appending(path: name)
        do {
            try fileManager.createDirectory(at: probeDirectory, withIntermediateDirectories: true)
            try Data("MacExplorer index probe".utf8).write(to: file)
        } catch {
            return .unavailable
        }
        defer { try? fileManager.removeItem(at: file) }
        let request = SpotlightQueryRequest(
            predicate: .queryString("kMDItemFSName == \"\(SpotlightQueryCompiler.escape(name))\""), scopes: [.folder(probeDirectory)],
            attributes: [NSMetadataItemPathKey], isLive: true
        )
        let spotlight = spotlight
        let found = await AsyncTimeout.run(probeTimeout) { () -> Bool in
            do {
                for try await event in spotlight.run(request, control: nil) {
                    switch event {
                    case .results(let results) where !results.isEmpty: return true
                    case .changes(let added, _, _) where !added.isEmpty: return true
                    default: continue
                    }
                }
            } catch {
                return false
            }
            return false
        }
        return found == true ? .upToDate : .mayStillBeIndexing
    }

    // MARK: - Index management (PrivilegedExecutor)

    /// `mdutil -i on <volume>`: Turn On Indexing for This Volume… (SRCH-022, SRCH-102).
    public nonisolated static func turnOnIndexingRequest(for mountPoint: URL) -> ProcessRequest {
        ProcessRequest(executable: URL(fileURLWithPath: "/usr/bin/mdutil"), arguments: ["-i", "on", SearchPaths.path(of: mountPoint)], timeout: .seconds(120))
    }

    /// `mdutil -E <volume>`: Rebuild Spotlight Index for Volume… (SRCH-103).
    public nonisolated static func rebuildIndexRequest(for mountPoint: URL) -> ProcessRequest {
        ProcessRequest(executable: URL(fileURLWithPath: "/usr/bin/mdutil"), arguments: ["-E", SearchPaths.path(of: mountPoint)], timeout: .seconds(120))
    }

    /// The confirmation shown before rebuilding a volume's index (SRCH-103).
    public struct RebuildConfirmation: Sendable, Hashable {
        /// The alert title.
        public var title: String
        /// The alert message.
        public var message: String
        /// The confirming button (Rebuild).
        public var confirmTitle: String
        /// The cancel button.
        public var cancelTitle: String
    }

    /// The localized texts of the rebuild confirmation for a volume.
    public nonisolated static func rebuildConfirmation(volumeName: String) -> RebuildConfirmation {
        RebuildConfirmation(
            title: loc("search.ui.index.rebuild.title \(volumeName)"), message: loc("search.ui.index.rebuild.message"),
            confirmTitle: loc("search.ui.index.rebuild.confirm"), cancelTitle: loc("search.ui.index.rebuild.cancel")
        )
    }

    /// "Spotlight may still be indexing; results can be incomplete." (SRCH-100).
    public nonisolated static var mayStillBeIndexingHint: String { loc("search.ui.index.mayStillBeIndexing") }

    /// The explanation of the Spotlight indexing model in the Index section (SRCH-101).
    public nonisolated static var indexingModelExplanation: String { loc("search.ui.index.explanation") }
}
