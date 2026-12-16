import ExplorerCore
import ExplorerSystem
import Foundation

/// What changed in the app model (the model-to-model notifications of the location models and
/// the navigation tree; AppKit views use Observation instead).
public enum AppModelEvent {
    /// Settings changed; the set holds the changed keys (empty: possibly every key).
    case settingsChanged(Set<String>)
    /// ``AppModel/volumes`` changed (mount, unmount, rename, capacity).
    case volumesChanged
    /// A volume event arrived (before ``volumesChanged`` for the same change).
    case volume(VolumeEvent)
    /// ``AppModel/cloudRoots`` changed (a File Provider domain was added or removed).
    case cloudRootsChanged
    /// The app became active (Full Disk Access, Finder preferences and tag facts are re-read).
    case didBecomeActive
    /// ``AppModel/fullDiskAccess`` changed.
    case fullDiskAccessChanged
    /// The memory pressure level changed (VIEWS-G284): view caches trim to
    /// ``ResourcePolicy/backgroundViewLimit`` at warning and critical.
    case memoryPressure(MemoryPressureLevel)
    /// Clear MacExplorer History ran (``AppModel/clearHistory()``, from Tools or Settings ▸
    /// Privacy): the app clears the Dock's recent folders too.
    case historyCleared
}

extension AppModel {
    /// Observes the app model's events until the token is cancelled or released.
    public func addObserver(_ handler: @escaping (AppModelEvent) -> Void) -> ObserverToken {
        modelEvents.add(handler)
    }

    /// Observes the settings with any of `keys` (every change when `keys` is empty).
    public func observeSettings(_ keys: [String], _ handler: @escaping () -> Void) -> ObserverToken {
        let watched = Set(keys)
        return addObserver { event in
            guard case .settingsChanged(let changed) = event else { return }
            if watched.isEmpty || changed.isEmpty || !changed.isDisjoint(with: watched) { handler() }
        }
    }
}
