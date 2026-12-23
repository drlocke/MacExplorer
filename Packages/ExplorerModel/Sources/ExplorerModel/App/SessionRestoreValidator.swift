import ExplorerCore
import ExplorerStores
import ExplorerSystem
import Foundation

/// Lazy session restore (TABS-G14, TAB-070):
///
/// - The active tab of every restored window is resolved before the windows appear (a moved
///   folder follows its bookmark, a deleted one falls back to its nearest existing ancestor, a
///   tab on an unmounted volume waits as "Not connected").
/// - Background tabs appear at once with their cached title and icon and are validated
///   afterwards in the background at utility priority, at most ``lanesPerVolume`` resolutions per
///   local volume at a time.
/// - Background tabs on network volumes, and on volumes whose mount state is not known yet, cause
///   no file-system call at launch: they are validated when they are first shown. Tabs on
///   unmounted volumes become "Not connected" from their bookmark data alone.
/// - A background tab shown before its validation ran is validated first (at user-initiated
///   priority) and then loads.
///
/// Every bookmark resolution runs on a private queue, never on the main actor or the
/// cooperative pool.
final class SessionRestoreValidator {
    /// Resolutions per local volume running at the same time.
    static let lanesPerVolume = 4

    private unowned let app: AppModel
    /// Background tabs waiting for validation, by tab identity.
    private var pending: [UUID: TabState] = [:]
    /// The order background tabs are validated in.
    private var queue: [UUID] = []
    private var lanes: [Task<Void, Never>] = []
    private var isStopped = false

    init(app: AppModel) {
        self.app = app
    }

    /// The background tabs that still wait for validation (tests and diagnostics).
    var pendingCount: Int { pending.count }

    // MARK: Active tabs

    /// Resolves the tabs shown at launch, at most ``lanesPerVolume`` per volume at a time.
    func resolveShownTabs(_ tabs: [TabState]) async -> [UUID: RestoredTab?] {
        var results: [UUID: RestoredTab?] = [:]
        let resolver = app.bookmarks
        let home = app.services.homeDirectory
        let groups = Dictionary(grouping: tabs) { volumeKey(of: $0) }
        await withTaskGroup(of: [(UUID, RestoredTab?)].self) { group in
            for list in groups.values {
                for lane in 0..<Self.lanesPerVolume {
                    let share = list.enumerated().filter { $0.offset % Self.lanesPerVolume == lane }.map(\.element)
                    guard !share.isEmpty else { continue }
                    group.addTask {
                        var done: [(UUID, RestoredTab?)] = []
                        for state in share {
                            done.append((state.id, await Self.resolve(state, resolver: resolver, home: home, qos: .userInitiated)))
                        }
                        return done
                    }
                }
            }
            for await done in group {
                for (id, result) in done { results[id] = .some(result) }
            }
        }
        return results
    }

    // MARK: Background tabs

    /// Queues the background tabs of restored windows and starts validating them.
    func queue(_ tabs: [TabModel]) {
        guard !isStopped else { return }
        for tab in tabs {
            let state = tab.makeState()
            if let notConnected = Self.notConnectedState(of: state, volumes: app.volumes, isVolumeListKnown: app.isVolumeListKnown) {
                // Known to be unmounted: no file-system call, the bookmark data names the volume.
                tab.start(notConnected: notConnected)
                continue
            }
            guard state.location.folderURL != nil || isArchive(state.location) else { continue }
            pending[tab.id] = state
            queue.append(tab.id)
        }
        startLanes()
    }

    /// A queued tab is shown before it was validated: it is validated now and then starts.
    /// Returns `false` when the tab is not waiting for validation.
    func validateNow(_ tab: TabModel) -> Bool {
        guard let state = pending.removeValue(forKey: tab.id) else { return false }
        queue.removeAll { $0 == tab.id }
        let resolver = app.bookmarks
        let home = app.services.homeDirectory
        Task { [weak self, weak tab] in
            let result = await Self.resolve(state, resolver: resolver, home: home, qos: .userInitiated)
            guard let self, let tab, !self.isStopped, tab.closeReason == nil, !tab.hasStarted else { return }
            self.apply(result, original: state, to: tab, starting: true)
        }
        return true
    }

    /// Stops every validation (the app tears down).
    func stop() {
        isStopped = true
        for lane in lanes { lane.cancel() }
        lanes.removeAll()
        pending.removeAll()
        queue.removeAll()
    }

    /// Starts the lanes: ``lanesPerVolume`` per volume with queued tabs (lanes take any tab whose
    /// volume has a free lane, so no volume ever runs more than that).
    private func startLanes() {
        lanes.removeAll { $0.isCancelled }
        guard !queue.isEmpty else { return }
        let volumes = Set(queue.compactMap { pending[$0] }.map(volumeKey(of:)))
        let wanted = min(Self.maximumLanes, volumes.count * Self.lanesPerVolume)
        guard lanes.count < wanted else { return }
        for _ in lanes.count..<wanted {
            let lane = Task(priority: .utility) { [weak self] in
                guard let self else { return }
                await self.runLane()
            }
            lanes.append(lane)
        }
    }

    /// The most lanes running app-wide.
    static let maximumLanes = 16

    /// One lane: validates the next tab whose volume has a free lane until nothing is left.
    private func runLane() async {
        // Which tabs are on network volumes is known only from the volume list.
        await app.waitForVolumeList()
        while !isStopped, !Task.isCancelled {
            guard let next = nextTab() else { return }
            let key = volumeKey(of: next)
            busy[key, default: 0] += 1
            let result = await Self.resolve(next, resolver: app.bookmarks, home: app.services.homeDirectory, qos: .utility)
            busy[key, default: 1] -= 1
            guard pending.removeValue(forKey: next.id) != nil, let tab = app.tab(withID: next.id), tab.closeReason == nil, !tab.hasStarted else { continue }
            apply(result, original: next, to: tab, starting: false)
        }
    }

    /// Resolutions running per volume.
    private var busy: [String: Int] = [:]

    /// The next queued tab on a local volume with a free lane; tabs on network volumes stay
    /// queued until they are shown.
    private func nextTab() -> TabState? {
        for (index, id) in queue.enumerated() {
            guard let state = pending[id] else { continue }
            guard !needsActivation(state) else { continue }
            let key = volumeKey(of: state)
            guard busy[key, default: 0] < Self.lanesPerVolume else { continue }
            queue.remove(at: index)
            return state
        }
        return nil
    }

    /// Whether a tab may only be validated when it is shown (network volumes: no I/O at launch;
    /// a path under `/Volumes` whose volume is not mounted is not a local folder).
    private func needsActivation(_ state: TabState) -> Bool {
        guard let url = Self.fileURL(of: state.location) else { return false }
        return app.defersBackgroundAccess(to: url)
    }

    /// The first volume list arrived after the background tabs were queued (TABS-G14): tabs on
    /// volumes that are not mounted become "Not connected" from their bookmark data alone; the
    /// others stay queued (the lanes waited for the list and continue now).
    func volumeListArrived() {
        guard !isStopped, !pending.isEmpty else { return }
        for id in queue {
            guard let state = pending[id], let tab = app.tab(withID: id), tab.closeReason == nil, !tab.hasStarted,
                  let notConnected = Self.notConnectedState(of: state, volumes: app.volumes, isVolumeListKnown: app.isVolumeListKnown) else { continue }
            pending[id] = nil
            tab.start(notConnected: notConnected)
        }
        queue.removeAll { pending[$0] == nil }
    }

    private func apply(_ result: RestoredTab?, original: TabState, to tab: TabModel, starting: Bool) {
        guard let result else {
            // Nothing of the folder exists any more: the tab goes, unless it is the window's last.
            if let window = tab.window, let other = tab.otherSide {
                // One of two folders is gone: the tab keeps the other one.
                window.endSplit(of: tab.stripTab, keeping: other, reason: .system)
            } else if let window = tab.window, window.tabs.count > 1, !starting {
                window.closeTab(tab, reason: .system)
            } else if starting {
                tab.start()
            }
            return
        }
        switch result.state {
        case .ready, .fellBackToAncestor:
            if result.tab.history.current.location != original.history.current.location || result.tab.history.current.bookmark != original.history.current.bookmark {
                tab.adoptRestoredState(result.tab)
            }
            if starting { tab.start() }
        case .notConnected(let volumeName, let remountURL):
            tab.start(notConnected: (volumeName, remountURL))
        }
    }

    // MARK: Volumes

    /// The comparison key of a tab's volume: the mount point of the listed volume, else the
    /// `/Volumes/<name>` prefix, else the startup volume.
    private func volumeKey(of state: TabState) -> String {
        guard let url = Self.fileURL(of: state.location) else { return "/" }
        if let volume = app.volumes.volume(containing: url) { return volume.mountPoint.modelPath }
        return Self.volumesComponent(of: url).map { "/Volumes/" + $0 } ?? "/"
    }

    private func isArchive(_ location: Location) -> Bool {
        if case .archive = location { return true }
        return false
    }

    /// The file URL a location reads (a folder, or the archive file).
    nonisolated static func fileURL(of location: Location) -> URL? {
        switch location {
        case .folder(let url): url
        case .archive(let archiveURL, _): archiveURL
        default: nil
        }
    }

    /// The volume name of a `/Volumes/<name>/…` path.
    nonisolated static func volumesComponent(of url: URL) -> String? {
        let components = url.modelPath.split(separator: "/", omittingEmptySubsequences: true)
        guard components.count >= 2, components[0] == "Volumes" else { return nil }
        return String(components[1])
    }

    /// The "Not connected" state of a tab on a volume that is known to be unmounted, from the
    /// volume list and the bookmark's stored resource values only (no file-system call).
    static func notConnectedState(of state: TabState, volumes: VolumeList, isVolumeListKnown: Bool) -> (volumeName: String?, remountURL: URL?)? {
        guard isVolumeListKnown, let url = fileURL(of: state.location), let name = volumesComponent(of: url) else { return nil }
        guard volumes.volume(mountedAt: URL(filePath: "/Volumes/" + name, directoryHint: .isDirectory)) == nil else { return nil }
        var volumeName: String? = FileNameCodec.display(name)
        var remountURL: URL?
        if let data = state.history.current.bookmark,
           // Reads the values stored inside the bookmark data; nothing on disk is touched.
           let values = URL.resourceValues(forKeys: [.volumeNameKey, .volumeURLForRemountingKey], fromBookmarkData: data) { // lint:allow bookmark data only, no file-system call (TABS-G14)
            volumeName = values.volumeName ?? volumeName
            remountURL = values.volumeURLForRemounting
        }
        return (volumeName, remountURL)
    }

    // MARK: Resolution

    /// Resolves one tab on a private queue (bookmark resolution and the ancestor walk block).
    nonisolated static func resolve(_ state: TabState, resolver: any BookmarkResolving, home: URL, qos: DispatchQoS) async -> RestoredTab? {
        await withCheckedContinuation { continuation in
            DispatchQueue(label: "de.macexplorer.model.sessionRestore", qos: qos).async {
                continuation.resume(returning: SessionRestoreResolver.resolve(state, bookmarks: resolver, homeDirectory: home))
            }
        }
    }
}
