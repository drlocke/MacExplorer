import ExplorerCore
import ExplorerFileSystem
import Foundation
import Observation

/// Where a disk space analysis or a search for duplicates stands.
public nonisolated enum StorageWorkState: Hashable, Sendable {
    /// Nothing was asked for yet (also after a restart of the app: nothing starts on its own).
    case idle
    /// The work runs.
    case running
    /// The work is complete.
    case finished(Date)
    /// The user stopped it; what was found until then stays.
    case stopped
}

/// A segment of the disk space chart, for the views (they do not import the file system package).
public typealias StorageChart = StorageChartNode
/// The totals of an analysed folder, for the views.
public typealias StorageTotals = StorageSummary

/// What the page of a disk space analysis shows about one folder.
public struct StorageReport: Hashable, Sendable {
    /// The totals of the folder.
    public var summary: StorageSummary
    /// The rings of the chart.
    public var chart: StorageChartNode
}

/// The disk space analysis of one folder or drive (DEV-206). Every page inside the analysed folder
/// shares it. It runs only after ``start()``; ``StorageCenter`` stops it when no tab shows it.
@Observable
public final class StorageAnalysis {
    /// The analysed folder or drive.
    public let root: URL
    /// Where the analysis stands.
    public private(set) var state: StorageWorkState = .idle
    /// The progress of the running analysis.
    public private(set) var progress = StorageProgress()
    /// Increases when the measured sizes change.
    public private(set) var revision = 0
    /// The measured folders; `nil` before the first start.
    @ObservationIgnored public private(set) var tree: StorageTree?
    /// Tells the shown lists that the sizes changed.
    @ObservationIgnored let changes = ObserverList<Void>()
    /// When the analysis was last started or shown (the oldest is dropped first).
    @ObservationIgnored var lastUse: TimeInterval = 0

    private var reports: [String: (revision: Int, report: StorageReport?)] = [:]
    @ObservationIgnored private var loadingReports: Set<String> = []
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    /// The changed folders that still have to be read again.
    @ObservationIgnored private var changedFolders: Set<String> = []
    @ObservationIgnored private let analyzer: StorageAnalyzer

    /// More changed folders than this are not followed one by one: the analysis says it is old.
    static let refreshLimit = 200
    private static let reportLimit = 12

    init(root: URL, analyzer: StorageAnalyzer) {
        self.root = root
        self.analyzer = analyzer
    }

    /// Whether the analysis runs.
    public var isRunning: Bool { state == .running }
    /// Whether there are sizes to show (perhaps not all of them yet).
    public var hasSizes: Bool { state != .idle }
    /// Whether so much changed since the analysis that it should run again.
    public private(set) var isOutdated = false

    // MARK: Running

    /// Measures the folder (again).
    public func start() {
        guard !isRunning else { return }
        refreshTask?.cancel()
        refreshTask = nil
        changedFolders = []
        isOutdated = false
        progress = StorageProgress()
        state = .running
        let run = analyzer.analyze(root)
        tree = run.tree
        sizesDidChange()
        task = Task { [weak self] in
            for await progress in run.progress {
                guard let self, !Task.isCancelled else { return }
                self.progress = progress
                self.sizesDidChange()
            }
            guard let self, !Task.isCancelled else { return }
            self.task = nil
            self.state = .finished(Date())
            self.sizesDidChange()
            self.refreshChangedFolders()
        }
    }

    /// Stops the running analysis; the sizes measured so far stay.
    public func stop() {
        guard isRunning else { return }
        task?.cancel()
        task = nil
        state = .stopped
        sizesDidChange()
    }

    /// Ends all work (the app quits, the drive goes away).
    func close() {
        stop()
        refreshTask?.cancel()
        refreshTask = nil
    }

    private func sizesDidChange() {
        revision += 1
        changes.send(())
    }

    // MARK: Following changes

    /// Reads folders again whose contents changed; the rest keeps its sizes.
    func foldersDidChange(_ paths: some Sequence<String>) {
        guard state != .idle else { return }
        let inside = paths.filter { $0 == root.modelPath || Location.path($0, isInside: root.modelPath) }
        guard !inside.isEmpty else { return }
        changedFolders.formUnion(inside)
        if changedFolders.count > Self.refreshLimit {
            changedFolders = []
            isOutdated = true
        }
        refreshChangedFolders()
    }

    private func refreshChangedFolders() {
        guard refreshTask == nil, !isRunning, !changedFolders.isEmpty, let tree else { return }
        // Outer folders first: they add new subfolders and drop vanished ones.
        let folders = changedFolders.sorted()
        changedFolders = []
        let analyzer = analyzer
        refreshTask = Task { [weak self] in
            for path in folders {
                await analyzer.refresh(URL(filePath: path, directoryHint: .isDirectory), in: tree)
                guard !Task.isCancelled else { return }
            }
            guard let self else { return }
            self.refreshTask = nil
            self.sizesDidChange()
            self.refreshChangedFolders()
        }
    }

    /// Waits until every change was read (tests).
    func waitForRefresh() async {
        while let refreshTask { await refreshTask.value }
    }

    // MARK: Reading

    /// Reads the tree off the main actor; `nil` before the first start.
    func read<Value: Sendable>(_ body: @escaping @Sendable (StorageTree) -> Value) async -> Value? {
        guard let tree else { return nil }
        return await Task.detached(priority: .userInitiated) { body(tree) }.value
    }

    /// The totals and the chart of a folder, as last computed; newer ones follow (observable).
    /// `nil` while nothing is known about the folder.
    public func report(of folder: URL) -> StorageReport? {
        let path = folder.modelPath
        let known = reports[path]
        if hasSizes, known?.revision != revision { loadReport(of: path) }
        return known?.report
    }

    private func loadReport(of path: String) {
        guard loadingReports.insert(path).inserted else { return }
        let current = revision
        Task { [weak self] in
            let report = await self?.read { tree -> StorageReport? in
                guard let summary = tree.summary(of: path), let chart = tree.chart(of: path) else { return nil }
                return StorageReport(summary: summary, chart: chart)
            }
            guard let self else { return }
            self.loadingReports.remove(path)
            if self.reports.count >= Self.reportLimit, self.reports[path] == nil { self.reports = [:] }
            self.reports[path] = (current, report ?? nil)
        }
    }
}
