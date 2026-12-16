import ExplorerCore
import Foundation
import Synchronization

/// The one thumbnail memory cache of the app (VIEWS-G282): item views, Gallery, the details
/// pane and the preview pane share it, and folder-preview composites count toward it.
///
/// - The limit is in bytes (clamp(physical memory × 3 %, 128 MB, 768 MB)); the cost of an
///   entry is `bytesPerRow × height`. There is no count limit.
/// - One size is kept per item: when a thumbnail of another size is stored for the same item
///   (a zoom change), the other sizes are retired and dropped after the retirement delay (2 s).
/// - Least recently used entries are evicted first; memory pressure trims explicitly.
/// - There is no disk tier (plan §4.8); Quick Look keeps its own disk cache.
///
/// The cache is thread-safe and can be read synchronously from the main thread (cell reuse).
public final class ThumbnailCache: Sendable {
    /// The current use of the cache (Settings ▸ Advanced ▸ Maintenance).
    public struct Usage: Sendable, Hashable {
        /// The total cost of the stored thumbnails in bytes (never above ``limit``).
        public var bytes: Int
        public var limit: Int
        /// The number of stored thumbnails.
        public var count: Int
    }

    private struct State {
        var entries: ByteLimitedCache<ThumbnailKey, ThumbnailImage>
        /// Every stored key of an item.
        var keysByItem: [ItemID: Set<ThumbnailKey>] = [:]
        /// Keys of other sizes waiting to be dropped, with the time they were retired.
        var retired: [ThumbnailKey: ContinuousClock.Instant] = [:]
    }

    private let state: Mutex<State>
    /// How long other sizes of an item survive after a new size was stored.
    public let retirementDelay: Duration
    private let clock = ContinuousClock()

    public init(limit: Int, retirementDelay: Duration = .seconds(2)) {
        state = Mutex(State(entries: ByteLimitedCache(limit: limit)))
        self.retirementDelay = retirementDelay
    }

    /// The current use.
    public var usage: Usage {
        state.withLock { Usage(bytes: $0.entries.totalCost, limit: $0.entries.limit, count: $0.entries.count) }
    }

    /// The thumbnail for a key, marked as recently used.
    public func image(for key: ThumbnailKey) -> ThumbnailImage? {
        state.withLock { $0.entries.value(for: key) }
    }

    /// Any stored thumbnail of an item, preferring the largest (for placeholders while a new size
    /// is generated and for transition images).
    public func anyImage(for itemID: ItemID) -> ThumbnailImage? {
        state.withLock { state in
            guard let keys = state.keysByItem[itemID] else { return nil }
            for key in keys.sorted(by: { $0.pixelSize > $1.pixelSize }) {
                if let image = state.entries.peek(key) { return image }
            }
            return nil
        }
    }

    /// Whether a key is stored.
    public func contains(_ key: ThumbnailKey) -> Bool {
        state.withLock { $0.entries.contains(key) }
    }

    /// The stored keys of an item.
    public func keys(for itemID: ItemID) -> Set<ThumbnailKey> {
        state.withLock { $0.keysByItem[itemID] ?? [] }
    }

    /// Stores a thumbnail. Other sizes of the same item are retired; entries of the same size
    /// but an older modification date or file size are replaced at once.
    public func insert(_ image: ThumbnailImage, for key: ThumbnailKey) {
        let now = clock.now
        state.withLock { state in
            for other in state.keysByItem[key.itemID] ?? [] where other != key {
                if other.pixelSize == key.pixelSize && other.style == key.style {
                    Self.remove(other, from: &state)
                } else if state.retired[other] == nil {
                    state.retired[other] = now
                }
            }
            state.retired[key] = nil
            let evicted = state.entries.insert(image, for: key, cost: image.cost)
            if state.entries.contains(key) { state.keysByItem[key.itemID, default: []].insert(key) }
            for evictedKey in evicted { Self.forget(evictedKey, in: &state) }
        }
    }

    /// Drops retired sizes whose delay has elapsed. Returns the number of dropped entries.
    @discardableResult
    public func purgeRetiredSizes() -> Int {
        let now = clock.now
        let delay = retirementDelay
        return state.withLock { state in
            let due = state.retired.filter { now - $0.value >= delay }.map(\.key)
            for key in due { Self.remove(key, from: &state) }
            return due.count
        }
    }

    /// Whether retired sizes are waiting to be dropped.
    public var hasRetiredSizes: Bool { state.withLock { !$0.retired.isEmpty } }

    /// Removes every thumbnail of an item (the file changed or was deleted).
    public func removeItem(_ itemID: ItemID) {
        state.withLock { state in
            for key in state.keysByItem[itemID] ?? [] { Self.remove(key, from: &state) }
        }
    }

    /// Removes the thumbnails of every item whose path starts with `folder`'s path (Refresh,
    /// VIEW-087; unmount).
    public func removeItems(under folder: URL) {
        let prefix = folder.standardizedFileURL.path.hasSuffix("/") ? folder.standardizedFileURL.path : folder.standardizedFileURL.path + "/"
        state.withLock { state in
            let items = state.keysByItem.keys.filter { $0.rawValue.hasPrefix(prefix) || $0.rawValue + "/" == prefix }
            for item in items {
                for key in state.keysByItem[item] ?? [] { Self.remove(key, from: &state) }
            }
        }
    }

    /// Empties the cache ([Clear Thumbnail Cache], VIEW-157).
    public func removeAll() {
        state.withLock { state in
            state.entries.removeAll()
            state.keysByItem.removeAll()
            state.retired.removeAll()
        }
    }

    /// Trims the stored cost to a fraction of the limit (memory pressure warning: 0.5, VIEWS-G284).
    public func trim(toFraction fraction: Double) {
        state.withLock { state in
            let target = Int(Double(state.entries.limit) * min(max(fraction, 0), 1))
            let evicted = state.entries.evict(toFit: target)
            for key in evicted { Self.forget(key, in: &state) }
        }
    }

    /// Keeps only the thumbnails of the given items (memory pressure critical: visible items only).
    public func retainOnly(_ itemIDs: Set<ItemID>) {
        state.withLock { state in
            let drop = state.keysByItem.keys.filter { !itemIDs.contains($0) }
            for item in drop {
                for key in state.keysByItem[item] ?? [] { Self.remove(key, from: &state) }
            }
        }
    }

    /// Changes the byte limit (for example after the memory budget changed).
    public func setLimit(_ limit: Int) {
        state.withLock { state in
            for key in state.entries.setLimit(limit) { Self.forget(key, in: &state) }
        }
    }

    private static func remove(_ key: ThumbnailKey, from state: inout State) {
        state.entries.removeValue(for: key)
        forget(key, in: &state)
    }

    private static func forget(_ key: ThumbnailKey, in state: inout State) {
        state.retired[key] = nil
        state.keysByItem[key.itemID]?.remove(key)
        if state.keysByItem[key.itemID]?.isEmpty == true { state.keysByItem[key.itemID] = nil }
    }
}
