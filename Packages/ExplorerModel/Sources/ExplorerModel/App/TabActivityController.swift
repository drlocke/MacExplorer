import ExplorerCore
import Foundation
import Observation

/// The activity tiers of all tabs (TABS-G10 … TABS-G12).
///
/// - Foreground: the active tab of a visible window (visible occlusion state, not minimized,
///   app not hidden, displays awake, session active).
/// - Warm: the active tab of an invisible window, and the ``backgroundViewLimit`` most recently
///   used background tabs app-wide (VIEWS-G283; fewer under memory pressure, TABS-G15).
/// - Cold: every other tab.
///
/// Demotion happens ``demotionDelay`` after a window became invisible (no churn from Mission
/// Control or quick app switches); promotion is immediate. Directory models run at the highest
/// tier of their tabs.
@Observable
public final class TabActivityController {
    /// The number of background tabs whose views stay cached app-wide (VIEWS-G283).
    public static let backgroundViewLimit = 7
    /// The delay before an invisible window's tabs are demoted.
    public static let demotionDelay: TimeInterval = 2

    /// Whether the app is hidden.
    public private(set) var isApplicationHidden = false
    /// Whether the displays sleep.
    public private(set) var areScreensAsleep = false
    /// Whether the user session is inactive (fast user switching).
    public private(set) var isSessionInactive = false

    @ObservationIgnored private unowned let app: AppModel
    @ObservationIgnored private var recentTabs: [UUID] = []
    @ObservationIgnored private var effectiveVisibility: [UUID: Bool] = [:]
    @ObservationIgnored private var pendingDemotions: [UUID: ScheduledWork] = [:]
    @ObservationIgnored private var appDemotion: ScheduledWork?
    @ObservationIgnored private var appVisible = true

    init(app: AppModel) {
        self.app = app
    }

    // MARK: Signals

    /// A window's occlusion or minimized state changed.
    public func windowVisibilityChanged(_ window: WindowModel) {
        let visible = window.isVisible && !window.isMiniaturized
        if visible {
            pendingDemotions.removeValue(forKey: window.id)?.cancel()
            effectiveVisibility[window.id] = true
            recompute()
        } else if pendingDemotions[window.id] == nil, effectiveVisibility[window.id] != false {
            // The window counts as visible until the delay passed (no churn from Mission Control).
            effectiveVisibility[window.id] = true
            pendingDemotions[window.id] = app.scheduler.schedule(after: Self.demotionDelay) { [weak self, weak window] in
                guard let self, let window else { return }
                self.pendingDemotions[window.id] = nil
                guard !(window.isVisible && !window.isMiniaturized) else { return }
                self.effectiveVisibility[window.id] = false
                self.recompute()
            }
        }
    }

    /// The app was hidden or unhidden.
    public func applicationHiddenChanged(_ hidden: Bool) {
        isApplicationHidden = hidden
        appStateChanged()
    }

    /// The displays went to sleep or woke.
    public func screensAsleepChanged(_ asleep: Bool) {
        areScreensAsleep = asleep
        appStateChanged()
    }

    /// The user session resigned or became active.
    public func sessionActiveChanged(_ active: Bool) {
        isSessionInactive = !active
        appStateChanged()
    }

    private func appStateChanged() {
        let visible = !isApplicationHidden && !areScreensAsleep && !isSessionInactive
        if visible {
            appDemotion?.cancel()
            appDemotion = nil
            appVisible = true
            recompute()
        } else if appDemotion == nil, appVisible {
            appDemotion = app.scheduler.schedule(after: Self.demotionDelay) { [weak self] in
                guard let self else { return }
                self.appDemotion = nil
                self.appVisible = false
                self.recompute()
            }
        }
    }

    /// A tab became active (the most recently used order of the view cache).
    public func tabActivated(_ tab: TabModel) {
        let ids = tab.sides.map(\.id)
        recentTabs.removeAll { ids.contains($0) }
        recentTabs.insert(contentsOf: ids, at: 0)
        if recentTabs.count > 64 { recentTabs.removeLast(recentTabs.count - 64) }
        recompute()
    }

    // MARK: Tiers

    /// Whether a window counts as visible now.
    public func isEffectivelyVisible(_ window: WindowModel) -> Bool {
        appVisible && (effectiveVisibility[window.id] ?? (window.isVisible && !window.isMiniaturized))
    }

    /// The tier of a tab.
    public func tier(of tab: TabModel) -> TabActivityTier {
        tier(of: tab, warmBackgroundTabs: warmBackgroundTabIDs())
    }

    /// The tier of a tab, with the warm background tabs computed once for a whole pass (a pass
    /// over every tab stays linear in the number of tabs: a warm tab switch with 200 tabs,
    /// TABS-G16).
    private func tier(of tab: TabModel, warmBackgroundTabs: Set<UUID>) -> TabActivityTier {
        guard let window = tab.window else { return .cold }
        // A spare window is not shown yet: its tab stays current (warm) without foreground work.
        if window.isSpare { return tab.isActiveInWindow ? .warm : .cold }
        if tab.isActiveInWindow {
            return isEffectivelyVisible(window) ? .foreground : .warm
        }
        return warmBackgroundTabs.contains(tab.id) ? .warm : .cold
    }

    /// The most recently used background tabs that stay warm (at most
    /// `ResourcePolicy.warmTabLimit`).
    private func warmBackgroundTabIDs() -> Set<UUID> {
        var tabs: [UUID: TabModel] = [:]
        for window in app.windows {
            for tab in window.allTabs { tabs[tab.id] = tab }
        }
        let background = recentTabs.filter { id in tabs[id].map { !$0.isActiveInWindow } ?? false }
        return Set(background.prefix(app.resources.warmTabLimit))
    }

    /// The tabs whose views stay cached (the active tab of every window plus the most recently
    /// used background tabs, VIEWS-G283).
    public var cachedViewTabIDs: Set<UUID> {
        var ids = Set(app.windows.flatMap { $0.activeStripTab?.sides ?? [] }.map(\.id))
        let background = recentTabs.filter { !ids.contains($0) }
        ids.formUnion(background.prefix(app.resources.backgroundViewLimit))
        return ids
    }

    /// Recomputes every tab's tier.
    public func recompute() {
        let warm = warmBackgroundTabIDs()
        // The highest tier of the tabs of each directory model, gathered in the same pass.
        var modelTiers: [ObjectIdentifier: (tier: TabActivityTier, inKeyWindow: Bool)] = [:]
        func note(_ tab: TabModel, tier: TabActivityTier, in window: WindowModel) {
            guard let model = tab.directory else { return }
            let key = ObjectIdentifier(model)
            let previous = modelTiers[key] ?? (.cold, false)
            modelTiers[key] = (max(previous.tier, tier), previous.inKeyWindow || (tier == .foreground && window.id == app.keyWindowID))
        }
        for window in app.windows {
            let visible = isEffectivelyVisible(window)
            window.effectiveVisibilityChanged(visible)
            for tab in window.allTabs {
                let tier = tier(of: tab, warmBackgroundTabs: warm)
                tab.setActivity(tier)
                tab.updateBackgroundWork()
                tab.updateDormantIdentityWatch(windowIsVisible: visible)
                note(tab, tier: tier, in: window)
            }
        }
        for window in app.spareWindows {
            for tab in window.allTabs {
                tab.setActivity(tier(of: tab, warmBackgroundTabs: warm))
                tab.updateBackgroundWork()
                // A spare window's folder applies changes as they happen, so it is current the
                // moment it is shown (VIEWS-G221); its tab does no foreground work (sizes,
                // metadata) and never polls.
                note(tab, tier: tab.isActiveInWindow ? .foreground : tier(of: tab, warmBackgroundTabs: warm), in: window)
            }
        }
        app.foreignProgress.visibleFoldersChanged()
        let pollInterval = app.resources.networkPollInterval
        for model in app.directoryModels.models {
            let gathered = modelTiers[ObjectIdentifier(model)] ?? (.cold, false)
            model.setActivity(LocationActivity(tier: gathered.tier, isInKeyWindow: gathered.inKeyWindow, pollInterval: pollInterval))
        }
        app.updateSpotlightUpdates()
        app.updateVisibleVolumes()
    }

    /// The activity of a directory model: the highest tier of its tabs.
    public func locationActivity(forModel model: DirectoryModel) -> LocationActivity {
        var tier = TabActivityTier.cold
        var inKeyWindow = false
        let warm = warmBackgroundTabIDs()
        for window in app.windows + app.spareWindows {
            for tab in window.allTabs where tab.directory === model {
                // A spare window's folder applies changes as they happen, so it is current the
                // moment it is shown (VIEWS-G221); its tab does no foreground work (sizes,
                // metadata) and never polls.
                let tabTier = window.isSpare && tab.isActiveInWindow ? .foreground : self.tier(of: tab, warmBackgroundTabs: warm)
                tier = max(tier, tabTier)
                if tabTier == .foreground, window.id == app.keyWindowID { inKeyWindow = true }
            }
        }
        return LocationActivity(tier: tier, isInKeyWindow: inKeyWindow, pollInterval: app.resources.networkPollInterval)
    }
}
