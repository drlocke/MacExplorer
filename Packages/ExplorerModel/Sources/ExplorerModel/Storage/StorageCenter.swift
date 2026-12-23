import ExplorerCore
import ExplorerFileSystem
import ExplorerOperations
import ExplorerSystem
import Foundation
import Observation

/// The disk space analyses and duplicate searches of the app (DEV-206 … DEV-209).
///
/// Nothing here starts on its own: an analysis runs after Analyze Disk Space or a button of its
/// page, a search for duplicates after its list was opened. Both stop when no tab shows them any
/// more, and a restored tab waits until the user starts the analysis again. Finished results stay
/// for Back and Forward; only the last few are kept.
///
/// After MacExplorer's own operations (and their undo) the folders they changed are read again,
/// so the sizes follow without a new analysis.
@Observable
public final class StorageCenter {
    @ObservationIgnored private unowned let app: AppModel
    @ObservationIgnored private var analyses: [String: StorageAnalysis] = [:]
    @ObservationIgnored private var searches: [String: DuplicateSearch] = [:]
    @ObservationIgnored private var cleanup: ScheduledWork?
    @ObservationIgnored private var appToken: ObserverToken?

    /// The results kept although no tab shows them.
    static let keptResults = 2
    /// How long work goes on without a tab that shows it (moving inside the analysis).
    static let cleanupDelay: TimeInterval = 1

    init(app: AppModel) {
        self.app = app
    }

    func start() {
        appToken = app.addObserver { [weak self] event in
            // A running analysis must not keep a drive from being ejected.
            guard case .volume(.willUnmount(let volume)) = event else { return }
            self?.close(below: volume.mountPoint.modelPath)
        }
    }

    func stop() {
        cleanup?.cancel()
        appToken = nil
        for analysis in analyses.values { analysis.close() }
        for search in searches.values { search.stop() }
        analyses = [:]
        searches = [:]
    }

    // MARK: Reading

    /// The analysis of a folder or drive; idle until it is started.
    public func analysis(of root: URL) -> StorageAnalysis {
        let analysis = analyses[root.modelPath] ?? StorageAnalysis(root: root, analyzer: app.services.storageAnalyzer)
        analyses[root.modelPath] = analysis
        analysis.lastUse = app.scheduler.now
        return analysis
    }

    /// The search for duplicates in a folder; idle until it is started.
    public func duplicates(in folder: URL) -> DuplicateSearch {
        let search = searches[folder.modelPath]
            ?? DuplicateSearch(folder: folder, finder: app.services.duplicateFinder, options: .standard(home: app.homeDirectory))
        searches[folder.modelPath] = search
        search.lastUse = app.scheduler.now
        return search
    }

    // MARK: Starting

    /// Starts what a list of the analysis needs, if it was not started yet.
    public func prepare(_ view: StorageView) {
        switch view.mode {
        case .folders, .largestFiles:
            let analysis = analysis(of: view.root)
            if !analysis.hasSizes { analysis.start() }
        case .duplicates:
            let search = duplicates(in: view.folder)
            if search.state == .idle { search.start() }
        }
    }

    /// Runs again what a list shows.
    public func restart(_ view: StorageView) {
        switch view.mode {
        case .folders, .largestFiles: analysis(of: view.root).start()
        case .duplicates: duplicates(in: view.folder).start()
        }
    }

    /// Stops what a list shows.
    public func cancel(_ view: StorageView) {
        switch view.mode {
        case .folders, .largestFiles: analysis(of: view.root).stop()
        case .duplicates: duplicates(in: view.folder).stop()
        }
    }

    // MARK: Cleaning up

    /// A list appeared or went away: work nobody looks at ends shortly after.
    func shownListsDidChange() {
        cleanup?.cancel()
        cleanup = app.scheduler.schedule(after: Self.cleanupDelay) { [weak self] in self?.cleanUp() }
    }

    private func cleanUp() {
        let views = app.allTabs.compactMap { tab -> StorageView? in
            if case .storage(let view) = tab.location { view } else { nil }
        }
        let roots = Set(views.map(\.rootPath))
        let unshown = analyses.values.filter { !roots.contains($0.root.modelPath) }
        for analysis in unshown { analysis.stop() }
        for analysis in unshown.sorted(by: { $0.lastUse > $1.lastUse }).dropFirst(Self.keptResults) {
            analysis.close()
            analyses[analysis.root.modelPath] = nil
        }
        // A search goes on while its analysis is shown, also with another list.
        let unusedSearches = searches.values.filter { search in
            !views.contains { $0.folderPath == search.folder.modelPath || Location.path(search.folder.modelPath, isInside: $0.rootPath) || $0.rootPath == search.folder.modelPath }
        }
        for search in unusedSearches { search.stop() }
        for search in unusedSearches.sorted(by: { $0.lastUse > $1.lastUse }).dropFirst(Self.keptResults) { searches[search.folder.modelPath] = nil }
    }

    private func close(below path: String) {
        for analysis in analyses.values where analysis.root.modelPath == path || Location.path(analysis.root.modelPath, isInside: path) { analysis.close() }
        for search in searches.values where search.folder.modelPath == path || Location.path(search.folder.modelPath, isInside: path) { search.stop() }
    }

    // MARK: Following operations

    /// One of MacExplorer's operations finished: the folders it changed are read again.
    func operationFinished(_ outcome: OperationOutcome, destination: URL?, kind: FileOperationKind) {
        guard !analyses.isEmpty || !searches.isEmpty else { return }
        let folders = changedFolders(of: outcome, destination: destination, kind: kind)
        for analysis in analyses.values { analysis.foldersDidChange(folders) }
        for search in searches.values { Task { await search.foldersDidChange(folders) } }
    }

    private func changedFolders(of outcome: OperationOutcome, destination: URL?, kind: FileOperationKind) -> Set<String> {
        func parent(_ path: String) -> String { (path as NSString).deletingLastPathComponent }
        var folders = Set((outcome.createdItems + outcome.affectedItems).map { parent($0.modelPath) })
        if let destination { folders.insert(destination.modelPath) }
        for item in outcome.undo?.items ?? [] {
            for state in [item.before.state, item.after.state] {
                if let state { folders.insert(parent(state.path)) }
            }
        }
        if kind == .emptyTrash { folders.insert(app.homeDirectory.modelPath + "/.Trash") }
        return folders
    }

    // MARK: Removing duplicates (DEV-209)

    /// Moves the marked files to the Trash, after checking that every file and the one that stays
    /// still have the contents that were compared. Files that changed stay where they are, and a
    /// drive without a Trash is left alone: nothing is ever deleted from here.
    @discardableResult
    public func trashMarkedFiles(of search: DuplicateSearch, origin: OperationOrigin = .none) async -> UUID? {
        let (files, skipped) = await search.filesToTrash()
        if skipped > 0 {
            app.feedback.report(loc("storage.duplicates.changed \(skipped)"), category: .operation, windowID: origin.windowID)
        }
        guard !files.isEmpty else { return nil }
        return await app.operations.moveToTrash(files, origin: origin, neverDeletes: true)
    }
}

extension TabModel {
    /// The disk space analysis the tab shows (DEV-206).
    public var storageView: StorageView? {
        if case .storage(let view) = location { return view }
        return nil
    }

    /// Analyze Disk Space: starts the analysis of a folder or drive and shows its page.
    public func analyzeDiskSpace(of folder: URL) async {
        app.storage.analysis(of: folder).start()
        await navigate(to: .storage(StorageView(root: folder)))
    }

    /// Folders | Largest Files | Duplicates: shows another list of the same folder, and starts what
    /// it needs.
    public func showStorageList(_ mode: StorageView.Mode) async {
        guard let view = storageView, view.mode != mode else { return }
        app.storage.prepare(view.listing(mode))
        await navigate(to: .storage(view.listing(mode)))
    }

    /// Goes deeper into the analysis, or back up to a folder of it.
    public func showStorageFolder(_ folder: URL) async {
        guard let view = storageView, view.folderPath != folder.modelPath else { return }
        await navigate(to: .storage(view.showing(folder)))
    }
}

extension ArrangementSettings {
    /// A disk space analysis (DEV-206) lists everything that takes space: hidden and system items
    /// too, and folders and files together, so the largest item is on top.
    mutating func adapt(to location: Location) {
        guard case .storage = location else { return }
        showsHiddenItems = true
        hidesProtectedSystemFiles = false
        keepsFoldersOnTop = false
    }
}
