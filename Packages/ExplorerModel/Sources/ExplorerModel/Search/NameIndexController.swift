import ExplorerCore
import ExplorerSearch
import Foundation

/// Keeps MacExplorer's name index (SRCH-106) in step with its settings: while
/// `search.nameIndex.enabled` is on the index is opened (it catches up with the changes since
/// the last run) and its manual locations follow `search.nameIndex.locations`; turning the
/// setting off deletes the database. The search engine answers the ready locations from it.
///
/// With `search.nameIndex.addFrequentLocations` on, a folder the user opened on 5 different
/// days within 30 days on a volume Spotlight does not index is added automatically (SRCH-104);
/// one the user removed is never added again.
public final class NameIndexController {
    /// The index (``AppServices/nameIndex``); `nil` = no name index (tests without one).
    public let index: NameIndex?
    /// Whether the index is open.
    public private(set) var isOpen = false
    /// The locations applied last.
    public private(set) var appliedLocations: [URL] = []

    /// The number of distinct days within 30 days on which a folder was opened (the recent
    /// items store; tests inject their own history).
    public var visitDays: (URL) -> Int
    private weak var app: AppModel?
    private var token: ObserverToken?
    private var work: Task<Void, Never>?
    private var generation = 0

    init(app: AppModel, index: NameIndex?) {
        self.app = app
        self.index = index
        visitDays = { [weak app] folder in app?.stores.recentItems.distinctVisitDays(for: folder) ?? 0 }
    }

    // MARK: Locations (Settings ▸ Search ▸ Locations)

    /// The indexed locations with their state; automatic ones carry "Added automatically" /
    /// „Automatisch hinzugefügt“ (``NameIndex/Location/automaticLabel``).
    public func locations() -> [NameIndex.Location] { index?.locations() ?? [] }

    /// Removes an automatically added location (−); it is never added automatically again.
    /// Manual locations are removed through `search.nameIndex.locations`.
    public func removeAutomaticLocation(_ url: URL) async {
        guard let index, index.locations().contains(where: { $0.isAutomatic && $0.url.modelPath == url.modelPath }) else { return }
        do {
            try await index.removeLocation(url)
        } catch {
            ModelLog.resources.error("An automatic name-index location could not be removed: \(ExplorerError.logDescription(of: error), privacy: .public)")
        }
    }

    // MARK: Automatic locations (SRCH-104)

    /// The folder was opened by the user (a counted frequent-folder visit): it joins the index
    /// when it qualifies.
    func folderVisited(_ folder: URL) {
        guard let index, let app, isOpen, app.settings[AppSettings.Keys.searchNameIndexEnabled],
              app.settings[AppSettings.Keys.searchNameIndexAddFrequentLocations] else { return }
        let days = visitDays(folder)
        guard days >= Self.automaticVisitDays else { return }
        let volume = app.volumes.volume(containing: folder)
        let mountPoint = volume?.mountPoint ?? URL(filePath: "/", directoryHint: .isDirectory)
        let isLocal = !(volume?.volumeClass.usesNetworkPolicy ?? false)
        let indexState = app.services.locations.indexState
        let previous = work
        work = Task {
            await previous?.value
            // Unknown index states count as indexed: the name index only covers what Spotlight
            // misses.
            let indexed = await indexState?.isIndexed(volumeAt: mountPoint, isLocal: isLocal) ?? true
            // The distinct visit days of the recent items store, one date per day (the rule
            // counts distinct days within the window).
            let now = Date()
            let calendar = Calendar.current
            let dates = (0..<days).compactMap { calendar.date(byAdding: .day, value: -$0, to: now) }
            do {
                try await index.considerAutomaticAddition(of: folder, visitDates: dates, now: now, isIndexedBySpotlight: indexed, calendar: calendar)
            } catch {
                ModelLog.resources.error("A folder could not be added to the name index: \(ExplorerError.logDescription(of: error), privacy: .public)")
            }
        }
    }

    /// Opened on this many different days within 30 days (SRCH-104).
    static let automaticVisitDays = 5

    /// Starts following the settings and applies them once (the app model calls it at launch).
    func start() {
        guard index != nil, token == nil, let app else { return }
        token = app.observeSettings([AppSettings.Keys.searchNameIndexEnabled.name, AppSettings.Keys.searchNameIndexLocations.name]) { [weak self] in
            self?.apply()
        }
        apply()
    }

    /// Stops following the settings (tear-down); the index stays as it is.
    func stop() {
        token?.cancel()
        token = nil
        work?.cancel()
        work = nil
    }

    /// Waits until the settings applied last are in effect (tests, diagnostics).
    public func waitUntilApplied() async {
        await work?.value
    }

    private func apply() {
        guard let index, let app else { return }
        let enabled = app.settings[AppSettings.Keys.searchNameIndexEnabled]
        let locations = app.settings[AppSettings.Keys.searchNameIndexLocations].map { URL(filePath: $0.path, directoryHint: .isDirectory) }
        generation += 1
        let current = generation
        let previous = work
        // One change after the other: the database work of a toggle finishes before the next.
        work = Task { [weak self] in
            await previous?.value
            let wasOpen = self?.isOpen ?? false
            do {
                if enabled {
                    if !wasOpen { try await index.open() }
                    try await index.setLocations(locations)
                } else if wasOpen {
                    try await index.deleteDatabase()
                }
                guard let self else { return }
                self.isOpen = enabled
                if self.generation == current { self.appliedLocations = enabled ? locations : [] }
            } catch {
                ModelLog.resources.error("The name index could not be updated: \(ExplorerError.logDescription(of: error), privacy: .public)")
                self?.isOpen = enabled && wasOpen
            }
        }
    }
}
