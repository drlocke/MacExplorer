import ExplorerCore
import ExplorerSystem
import Foundation
import Observation

/// The Git columns of one tab (DEV-125): Git status, last commit message, author and date.
///
/// - Inside a repository shown per Settings ▸ Integrations (listed, or detected with
///   `integrations.git.detectRepositories`, while `integrations.git.showStatus` is on) the
///   repository's cached porcelain status gives every row its status (D-29: a folder shows the
///   highest-priority status of its contents; clean items are blank). Values are stored in the
///   directory model's side table for the visible rows, and for every row while the view sorts,
///   groups or filters by Git status.
/// - Last-commit columns are read only for the visible rows (``GitStatusProviding/lastCommits(for:in:)``
///   runs at most 4 git processes) and only while one of them is shown.
/// - Git runs only for a foreground tab (TABS-G12); a tab shown again reads the status again.
/// - The status is read again when git reports a change of the repository (HEAD, refs, index)
///   and shortly after the folder's items change (working-tree edits).
@Observable
public final class GitStatusScheduler {
    /// The pause between item changes in the folder and the status read they cause.
    public static let changeDelay: TimeInterval = 0.5
    /// The keys of the last-commit columns.
    public static let lastCommitKeys: Set<PropertyKey> = [.gitLastCommitMessage, .gitLastCommitAuthor, .gitLastCommitDate]
    /// Every Git key.
    public static let keys: Set<PropertyKey> = lastCommitKeys.union([.gitStatus])

    /// The repository of the tab's folder, `nil` outside one (or while Git status is off).
    public private(set) var repository: GitRepository?
    /// Why the status cannot be shown ("Git status unavailable (timeout)"), `nil` when it can.
    public private(set) var unavailableReason: GitUnavailableReason?
    /// Whether Git calls are suspended (the tab is not in the foreground, TABS-G12).
    public private(set) var isSuspended = true
    /// The status reads requested so far (diagnostics and tests).
    @ObservationIgnored public private(set) var statusReads = 0

    @ObservationIgnored private let app: AppModel
    @ObservationIgnored weak var tab: TabModel?
    @ObservationIgnored private var status: GitRepositoryStatus?
    @ObservationIgnored private var visible: [ItemID] = []
    @ObservationIgnored private var columns: Set<PropertyKey> = []
    @ObservationIgnored private var resolvedFolder: String?
    @ObservationIgnored private var repositoryTask: Task<Void, Never>?
    @ObservationIgnored private var statusTask: Task<Void, Never>?
    @ObservationIgnored private var commitTask: Task<Void, Never>?
    @ObservationIgnored private var statusGeneration = 0
    @ObservationIgnored private var storedStatusIDs: Set<ItemID> = []
    @ObservationIgnored private var loadedCommitIDs: Set<ItemID> = []
    @ObservationIgnored private var changeWork: ScheduledWork?

    init(app: AppModel) {
        self.app = app
    }

    // MARK: Reading

    /// Whether the tab's folder lies inside a repository whose Git data is shown: the header
    /// menu and Choose Details offer the Git columns there (C.1.17).
    public var isInsideRepository: Bool { repository != nil }

    /// The Git status of an item (column value, icon badge letter), `nil` when clean or unknown.
    public func fileStatus(of id: ItemID) -> GitFileStatus? {
        guard let status, let item = tab?.directory?.item(withID: id) else { return nil }
        return status.status(of: item.url, isDirectory: item.isFolderLike)
    }

    /// The Git settings of Appendix B (`integrations.git.*`).
    public nonisolated static func integrationSettings(_ settings: AppSettings) -> GitIntegrationSettings {
        GitIntegrationSettings(showsStatus: settings[AppSettings.Keys.integrationsGitShowStatus],
                               detectsRepositories: settings[AppSettings.Keys.integrationsGitDetectRepositories],
                               listedRepositories: settings[AppSettings.Keys.integrationsGitRepositories].map { URL(filePath: $0.path, directoryHint: .isDirectory) })
    }

    // MARK: Inputs

    /// The rows visible now (MetadataScheduler forwards the views' call).
    func update(visible ids: [ItemID]) {
        visible = ids
        storeStatusValues()
        loadLastCommits()
    }

    /// The visible columns.
    func setColumns(_ keys: Set<PropertyKey>) {
        guard keys != columns else { return }
        columns = keys
        loadLastCommits()
    }

    /// The tab's tier changed.
    func updateRunState() {
        let suspended = (tab?.activityTier ?? .cold) != .foreground
        guard suspended != isSuspended else { return }
        isSuspended = suspended
        if suspended {
            repositoryTask?.cancel()
            statusTask?.cancel()
            commitTask?.cancel()
            changeWork?.cancel()
            changeWork = nil
        } else {
            refresh()
        }
    }

    /// The tab shows another directory model (a navigation).
    func directoryChanged() {
        storedStatusIDs = []
        loadedCommitIDs = []
        refresh()
    }

    /// Items of the folder changed: their status may have changed in the working tree (the
    /// directory model dropped the side-table values of updated and removed items).
    func itemsChanged(_ ids: [ItemID]) {
        storedStatusIDs.subtract(ids)
        loadedCommitIDs.subtract(ids)
        guard let repository, !isSuspended else { return }
        changeWork?.cancel()
        changeWork = app.scheduler.schedule(after: Self.changeDelay, tolerance: 0.1) { [weak self] in
            guard let self else { return }
            self.changeWork = nil
            let git = self.app.services.git
            Task { await git?.invalidate(repositoryAt: repository.root) }
        }
    }

    /// Git reported a change of a repository (HEAD, refs, index or the working tree).
    func repositoryChanged(root: URL) {
        guard let repository, repository.root.modelPath == root.modelPath || repository.root.standardizedFileURL == root.standardizedFileURL else { return }
        loadedCommitIDs = []
        refresh()
    }

    /// The Git settings changed: the repository is looked up again.
    func settingsChanged() {
        resolvedFolder = nil
        refresh()
    }

    /// Stops everything (the tab closed).
    func tearDown() {
        repositoryTask?.cancel()
        statusTask?.cancel()
        commitTask?.cancel()
        changeWork?.cancel()
    }

    // MARK: Loading

    private func refresh() {
        guard !isSuspended, let tab else { return }
        let settings = Self.integrationSettings(app.settings)
        guard settings.showsStatus, app.services.git != nil, let folder = tab.folderURL, tab.directory != nil else {
            clear()
            return
        }
        let path = folder.modelPath
        if resolvedFolder != path {
            resolvedFolder = path
            resolveRepository(of: folder, settings: settings)
        } else if repository != nil {
            readStatus()
        }
    }

    private func resolveRepository(of folder: URL, settings: GitIntegrationSettings) {
        guard let git = app.services.git else { return }
        repositoryTask?.cancel()
        statusTask?.cancel()
        repositoryTask = Task { [weak self] in
            let found = await git.repository(for: folder, settings: settings)
            guard let self, !Task.isCancelled, self.resolvedFolder == folder.modelPath else { return }
            if self.repository != found { self.repository = found }
            if found == nil {
                self.clearValues()
                self.status = nil
            } else {
                self.readStatus()
            }
        }
    }

    private func readStatus() {
        guard let git = app.services.git, let repository else { return }
        statusTask?.cancel()
        statusGeneration += 1
        let generation = statusGeneration
        statusReads += 1
        statusTask = Task { [weak self] in
            let result = await git.status(of: repository)
            guard let self, !Task.isCancelled, generation == self.statusGeneration, self.repository == repository else { return }
            switch result {
            case .success(let status):
                self.unavailableReason = nil
                self.status = status
                self.storedStatusIDs = []
                self.storeStatusValues()
                self.loadLastCommits()
            case .failure(let reason):
                if self.unavailableReason != reason { self.unavailableReason = reason }
                self.status = nil
                self.clearValues()
            }
        }
    }

    /// Whether the view sorts, groups or filters by Git status (every row needs its value).
    private var readsStatusForArrangement: Bool {
        guard let settings = tab?.contents.settings else { return false }
        return settings.sort.contains { $0.key == .gitStatus } || settings.groupBy == .gitStatus
            || settings.activeColumnFilters.contains { $0.key == .gitStatus }
    }

    /// Stores the status column values of the rows that need them.
    private func storeStatusValues() {
        guard let status, let directory = tab?.directory else { return }
        let ids: [ItemID] = readsStatusForArrangement ? directory.table.ids : visible
        var values: [ItemID: [PropertyKey: PropertyValue]] = [:]
        for id in ids where !storedStatusIDs.contains(id) {
            guard let item = directory.item(withID: id) else { continue }
            let value = status.status(of: item.url, isDirectory: item.isFolderLike)?.propertyValue ?? PropertyValue.none
            values[id] = [.gitStatus: value]
            storedStatusIDs.insert(id)
        }
        guard !values.isEmpty else { return }
        directory.storeExtendedValues(values)
        if readsStatusForArrangement { tab?.contents.refreshArrangement() }
    }

    /// Reads the last commits of the visible rows while a last-commit column is shown.
    private func loadLastCommits() {
        guard !isSuspended, let git = app.services.git, let repository, status != nil, !columns.isDisjoint(with: Self.lastCommitKeys),
              let directory = tab?.directory else { return }
        let items = visible.filter { !loadedCommitIDs.contains($0) }.compactMap { directory.item(withID: $0) }
        guard !items.isEmpty else { return }
        for item in items { loadedCommitIDs.insert(item.id) }
        let previous = commitTask
        commitTask = Task { [weak self, weak directory] in
            await previous?.value
            let commits = await git.lastCommits(for: items.map(\.url), in: repository)
            guard let self, !Task.isCancelled, let directory, self.repository == repository else { return }
            var values: [ItemID: [PropertyKey: PropertyValue]] = [:]
            for item in items where directory.item(withID: item.id) != nil {
                let commit = commits[item.url]
                values[item.id] = [
                    .gitLastCommitMessage: commit.map { .string($0.message) } ?? PropertyValue.none,
                    .gitLastCommitAuthor: commit.map { .string($0.author) } ?? PropertyValue.none,
                    .gitLastCommitDate: commit?.date.map(PropertyValue.date) ?? PropertyValue.none,
                ]
            }
            directory.storeExtendedValues(values)
        }
    }

    private func clear() {
        repositoryTask?.cancel()
        statusTask?.cancel()
        resolvedFolder = nil
        if repository != nil { repository = nil }
        status = nil
        clearValues()
    }

    /// Removes the Git values the tab stored (left the repository, Git status off).
    private func clearValues() {
        guard let directory = tab?.directory else {
            storedStatusIDs = []
            loadedCommitIDs = []
            return
        }
        let ids = Array(storedStatusIDs.union(loadedCommitIDs))
        storedStatusIDs = []
        loadedCommitIDs = []
        directory.removeExtendedValues(for: ids, keys: Self.keys)
    }
}
