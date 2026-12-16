import AppKit
import ExplorerCore
import ExplorerModel
import Foundation

/// The app-wide cache of tab views (VIEWS-G283): the view hierarchies of every window's active
/// tab plus the 7 most recently used background tabs stay alive; older background tabs keep only
/// their tab model. Activating a released tab builds its view again, and the tab restores its
/// selection and scroll anchor (the released view stored the anchor in the tab).
///
/// Memory pressure (VIEWS-G284) lowers the limit: at most 2 background views at warning, none at
/// critical (only the windows' visible tabs keep their views). The cache follows the app
/// model's pressure events by itself; back at normal the limit returns without rebuilding
/// anything (released tabs build their views again when they are activated).
///
/// Every release of a background tab's views emits the `TabViewReleased` signpost event
/// (VIEWS-G285) with the tab and the limit that applied, so Instruments shows it next to
/// `MemoryPressure`.
@MainActor
public final class BrowserViewCache {
    /// The background tabs kept besides the active ones.
    public static let backgroundLimit = 7

    /// The background tabs kept at a memory pressure level (VIEWS-G284).
    public static func backgroundLimit(for level: MemoryPressureLevel) -> Int {
        switch level {
        case .normal: backgroundLimit
        case .warning: 2
        case .critical: 0
        }
    }

    private var controllers: [UUID: BrowserViewController] = [:]
    /// The tabs by recency of use, most recent first.
    private var recency: [UUID] = []
    /// The number of views built (tests).
    public private(set) var buildCount = 0
    /// The number of views released (tests).
    public private(set) var releaseCount = 0
    /// The memory pressure level the limit follows.
    public private(set) var memoryLevel: MemoryPressureLevel = .normal
    /// The app models whose pressure events the cache follows.
    private var appObservers: [ObjectIdentifier: ObserverToken] = [:]

    /// An empty cache.
    public init() {}

    /// The background tabs kept now.
    public var currentBackgroundLimit: Int { Self.backgroundLimit(for: memoryLevel) }

    /// Applies a memory pressure level (the cache also receives the app model's pressure
    /// events itself): background views beyond the level's limit are released at once.
    public func handleMemoryPressure(_ level: MemoryPressureLevel) {
        guard level != memoryLevel else { return }
        memoryLevel = level
        enforceLimit(keeping: nil)
    }

    /// Follows the memory pressure events of a tab's app model (once per app model).
    private func follow(_ app: AppModel) {
        let key = ObjectIdentifier(app)
        guard appObservers[key] == nil else { return }
        appObservers[key] = app.addObserver { [weak self] event in
            guard case .memoryPressure(let level) = event else { return }
            self?.handleMemoryPressure(level)
        }
        if app.resources.memoryLevel != memoryLevel { handleMemoryPressure(app.resources.memoryLevel) }
    }

    /// The tabs whose views are alive.
    public var liveTabIDs: Set<UUID> { Set(controllers.keys) }

    /// The view of a tab: the cached one, or a new one (the tab becomes the most recent).
    public func controller(for tab: TabModel, environment: BrowserEnvironment) -> BrowserViewController {
        noteUsed(tab.id)
        if let existing = controllers[tab.id] { return existing }
        follow(tab.app)
        let controller = BrowserViewController(tab: tab, environment: environment)
        controllers[tab.id] = controller
        buildCount += 1
        enforceLimit(keeping: tab.id)
        return controller
    }

    /// The cached view of a tab, if alive.
    public func cachedController(for tabID: UUID) -> BrowserViewController? { controllers[tabID] }

    /// A tab became active in its window.
    public func activate(_ tab: TabModel) {
        noteUsed(tab.id)
        enforceLimit(keeping: tab.id)
    }

    /// A tab closed: its view is dropped at once.
    public func tabClosed(_ tabID: UUID) {
        recency.removeAll { $0 == tabID }
        guard let controller = controllers.removeValue(forKey: tabID) else { return }
        controller.releaseViews()
        releaseCount += 1
    }

    private func noteUsed(_ id: UUID) {
        recency.removeAll { $0 == id }
        recency.insert(id, at: 0)
    }

    /// Releases the views of background tabs beyond the limit (active tabs always stay).
    private func enforceLimit(keeping current: UUID?) {
        let limit = currentBackgroundLimit
        var background = 0
        for id in recency {
            guard let controller = controllers[id] else { continue }
            if id == current || controller.tab.isActiveInWindow { continue }
            background += 1
            guard background > limit else { continue }
            controllers.removeValue(forKey: id)
            controller.releaseViews()
            releaseCount += 1
            ModelSignposts.emit(.tabViewReleased, "\(id.uuidString) limit \(limit) memory \(memoryLevel)")
        }
        recency.removeAll { controllers[$0] == nil }
    }
}
