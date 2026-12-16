import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerSearch
import Foundation

/// The entry point of every request from outside MacExplorer (TAB-034, DEV-191, DEV-193,
/// DEV-194, DEV-195, MAC-G062): Apple Events, the `macexplorer://` URL scheme and the Services
/// menu. Requests that arrive before the app model exists (the open-documents event of a launch)
/// are queued and performed in order once ``connect(_:)`` is called.
final class ExternalRequests {
    private(set) var app: AppModel?
    /// The spare window that requests for a new window show (VIEWS-G221; `nil` = always a new
    /// window).
    weak var spareWindows: SpareWindowController?
    private var pending: [(AppModel) async -> Void] = []
    private var queue: Task<Void, Never>?

    /// Called with every request performed (tests await them).
    var onRequest: ((String) -> Void)?

    /// A router without a model yet.
    init() {}

    /// Connects the app model and performs the queued requests.
    func connect(_ app: AppModel) {
        self.app = app
        let work = pending
        pending.removeAll()
        for item in work { enqueue(item) }
    }

    /// Runs `work` after every earlier request (queued until the model exists).
    @discardableResult
    func enqueue(_ work: @escaping (AppModel) async -> Void) -> Task<Void, Never>? {
        guard let app else {
            pending.append(work)
            return nil
        }
        let previous = queue
        let task = Task {
            await previous?.value
            await work(app)
        }
        queue = task
        return task
    }

    /// A new window for a request: the spare window when one is ready (VIEWS-G221).
    func openWindow(in app: AppModel, at location: Location?, selecting: [ItemID] = [], origin: NavigationOrigin) async -> WindowModel {
        if let window = await spareWindows?.takeSpare(at: location, selecting: selecting, origin: origin) { return window }
        return await app.openWindow(at: location, selecting: selecting, origin: origin)
    }

    /// Waits until every request enqueued so far was performed.
    func waitUntilIdle() async {
        await queue?.value
    }

    // MARK: Requests

    /// An open-documents request (`odoc`, `application(_:open:)`, drops on the Dock icon,
    /// Services): folders and volumes open
    /// (DEV-191, TAB-034; OPS-030: dropped folders open in new tabs), saved searches and Finder
    /// smart folders run their search (SRCH-090), other files and packages are revealed in their
    /// folder with the files selected (MAC-G062; files with the same parent share one tab).
    @discardableResult
    func open(_ urls: [URL]) -> Task<Void, Never>? {
        guard !urls.isEmpty else { return nil }
        onRequest?("open")
        return enqueue { app in
            let savedSearches = urls.filter(SavedSearchProvider.isSavedSearch)
            let (folders, files) = await Self.classify(urls.filter { !SavedSearchProvider.isSavedSearch($0) }, app: app)
            if !folders.isEmpty { _ = await app.openRouter.route(.folders(folders)) }
            for url in savedSearches { await Self.openSavedSearch(url, app: app) }
            if !files.isEmpty { _ = await app.openRouter.route(.reveal(files)) }
        }
    }

    /// Opens a `.savedSearch` file as its search (re-run with current results) in the frontmost
    /// window per the external routing; an unreadable file is reported and revealed instead.
    static func openSavedSearch(_ url: URL, app: AppModel) async {
        do {
            let opening = try await app.savedSearches.opening(ofSavedSearchAt: url)
            _ = await app.openRouter.route(.locations([opening.location]))
        } catch {
            let window = app.openRouter.frontmostWindowOnActiveSpace() ?? app.windows.first
            app.feedback.report(error.asExplorerError.message, category: .feedback, kind: .error, windowID: window?.id, beep: true)
            _ = await app.openRouter.route(.reveal([url]))
        }
    }

    /// A reveal request (`misc/mvis`, `macexplorer://reveal`, Reveal in MacExplorer): the items'
    /// folders open with the items selected.
    @discardableResult
    func reveal(_ urls: [URL]) -> Task<Void, Never>? {
        guard !urls.isEmpty else { return nil }
        onRequest?("reveal")
        return enqueue { app in _ = await app.openRouter.route(.reveal(urls)) }
    }

    /// New MacExplorer Tab Here (DEV-194): a new tab of the frontmost window for each folder, a
    /// new window when none is open.
    @discardableResult
    func openInNewTabs(_ urls: [URL]) -> Task<Void, Never>? {
        guard !urls.isEmpty else { return nil }
        onRequest?("newTab")
        return enqueue { app in
            let (folders, files) = await Self.classify(urls, app: app)
            let locations = folders.map(Location.appFolder) + Set(files.map { $0.deletingLastPathComponent() }).sorted { $0.path < $1.path }.map(Location.appFolder)
            guard let first = locations.first else { return }
            if let window = app.openRouter.frontmostWindowOnActiveSpace() ?? app.windows.first {
                for location in locations { window.openTab(at: location, activate: true, origin: .external) }
                app.onWindowActivationRequested?(window)
            } else {
                let window = await app.openWindow(at: first, origin: .external)
                for location in locations.dropFirst() { window.openTab(at: location, activate: true, origin: .external) }
                app.onWindowActivationRequested?(window)
            }
        }
    }

    /// Search in MacExplorer (SRCH-093): the text as a query in a new tab of the frontmost window
    /// (a new window when none is open), with the default scope of that tab's location.
    @discardableResult
    func search(_ text: String) -> Task<Void, Never>? {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return nil }
        onRequest?("search")
        return enqueue { app in
            let window = app.openRouter.frontmostWindowOnActiveSpace() ?? app.windows.first
            let location = Self.searchLocation(for: query, from: window?.activeTab, app: app)
            if let window {
                window.openTab(at: location, activate: true, origin: .external)
                app.onWindowActivationRequested?(window)
            } else {
                let window = await app.openWindow(at: location, origin: .external)
                app.onWindowActivationRequested?(window)
            }
        }
    }

    /// A reopen request (`rapp`): with `aapd = false` (`selectFile(nil, inFileViewerRootedAtPath:)`)
    /// a new window at the start location, otherwise the Dock-click rule (TAB-059) of `reopen`.
    @discardableResult
    func reopen(opensNewWindow: Bool, reopen: @escaping (AppModel) async -> Void) -> Task<Void, Never>? {
        onRequest?("reopen")
        return enqueue { app in
            if opensNewWindow {
                let window = await app.openWindow(origin: .external)
                app.onWindowActivationRequested?(window)
            } else {
                await reopen(app)
            }
        }
    }

    // MARK: Helpers

    /// Splits URLs into folders (volumes included) and files (packages included).
    static func classify(_ urls: [URL], app: AppModel) async -> (folders: [URL], files: [URL]) {
        var folders: [URL] = []
        var files: [URL] = []
        for url in urls {
            if let item = try? await app.services.fileSystem.item(at: url), item.isFolderLike, item.kind != .package {
                folders.append(url)
            } else {
                files.append(url)
            }
        }
        return (folders, files)
    }

    /// The search location of a query in the default scope of a tab's location (SEARCH-G001).
    static func searchLocation(for query: String, from tab: TabModel?, app: AppModel) -> Location {
        let context = app.addressContext(for: tab)
        let base: Location = if case .search(let request)? = tab?.location { request.scope } else { tab?.location ?? .home }
        let scope = context.defaultSearchScope ?? SearchScope(location: base, includesSubfolders: true)
        return SearchURLCodec.Decoded(query: query).location(defaultScope: scope, options: SearchOptions(snapshotOf: app.settings))
    }
}
