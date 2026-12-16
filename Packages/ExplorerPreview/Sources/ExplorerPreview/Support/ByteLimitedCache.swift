import Foundation

/// A least-recently-used cache limited by the total cost of its values in bytes.
///
/// `NSCache` does not report its total cost and evicts at undocumented times, so the budgets of
/// VIEWS-G282 ("the reported cache cost stays at or below the limit") use this deterministic
/// cache instead. Every operation is O(1) amortized (hash map + doubly linked list over array
/// slots). The type is a value type without locking; owners guard it with a `Mutex`.
struct ByteLimitedCache<Key: Hashable, Value> {
    private struct Node {
        var key: Key
        var value: Value
        var cost: Int
        var previous: Int?
        var next: Int?
    }

    private var nodes: [Node?] = []
    private var freeSlots: [Int] = []
    private var index: [Key: Int] = [:]
    /// The most recently used slot.
    private var head: Int?
    /// The least recently used slot.
    private var tail: Int?

    /// The byte limit; inserting beyond it evicts least recently used entries.
    private(set) var limit: Int
    /// The total cost of the stored values.
    private(set) var totalCost = 0

    init(limit: Int) {
        self.limit = max(0, limit)
    }

    /// The number of stored values.
    var count: Int { index.count }

    /// The stored keys, most recently used first.
    var keysByRecency: [Key] {
        var keys: [Key] = []
        var cursor = head
        while let slot = cursor, let node = nodes[slot] {
            keys.append(node.key)
            cursor = node.next
        }
        return keys
    }

    /// Returns the value and marks it as most recently used.
    mutating func value(for key: Key) -> Value? {
        guard let slot = index[key], let node = nodes[slot] else { return nil }
        moveToFront(slot)
        return node.value
    }

    /// Returns the value without changing its recency.
    func peek(_ key: Key) -> Value? {
        guard let slot = index[key] else { return nil }
        return nodes[slot]?.value
    }

    func contains(_ key: Key) -> Bool { index[key] != nil }

    /// Stores a value; a value larger than the whole limit is not stored. Returns the keys that
    /// were evicted to make room.
    @discardableResult
    mutating func insert(_ value: Value, for key: Key, cost: Int) -> [Key] {
        removeValue(for: key)
        let cost = max(0, cost)
        guard cost <= limit else { return [] }
        let node = Node(key: key, value: value, cost: cost, previous: nil, next: head)
        let slot: Int
        if let free = freeSlots.popLast() {
            nodes[free] = node
            slot = free
        } else {
            nodes.append(node)
            slot = nodes.count - 1
        }
        if let head { nodes[head]?.previous = slot }
        head = slot
        if tail == nil { tail = slot }
        index[key] = slot
        totalCost += cost
        return evict(toFit: limit)
    }

    /// Removes a value; returns it when it was stored.
    @discardableResult
    mutating func removeValue(for key: Key) -> Value? {
        guard let slot = index.removeValue(forKey: key), let node = nodes[slot] else { return nil }
        unlink(slot)
        nodes[slot] = nil
        freeSlots.append(slot)
        totalCost -= node.cost
        return node.value
    }

    /// Removes every value for which `predicate` returns `true`.
    mutating func removeAll(where predicate: (Key, Value) -> Bool) {
        let keys = index.compactMap { key, slot -> Key? in
            guard let node = nodes[slot], predicate(key, node.value) else { return nil }
            return key
        }
        for key in keys { removeValue(for: key) }
    }

    mutating func removeAll() {
        nodes.removeAll(keepingCapacity: false)
        freeSlots.removeAll()
        index.removeAll()
        head = nil
        tail = nil
        totalCost = 0
    }

    /// Changes the limit and evicts until the stored cost fits. Returns the evicted keys.
    @discardableResult
    mutating func setLimit(_ newLimit: Int) -> [Key] {
        limit = max(0, newLimit)
        return evict(toFit: limit)
    }

    /// Evicts least recently used values until the total cost is at most `bytes`.
    @discardableResult
    mutating func evict(toFit bytes: Int) -> [Key] {
        var evicted: [Key] = []
        while totalCost > bytes, let slot = tail, let node = nodes[slot] {
            evicted.append(node.key)
            removeValue(for: node.key)
        }
        return evicted
    }

    private mutating func moveToFront(_ slot: Int) {
        guard head != slot else { return }
        unlink(slot)
        nodes[slot]?.previous = nil
        nodes[slot]?.next = head
        if let head { nodes[head]?.previous = slot }
        head = slot
        if tail == nil { tail = slot }
    }

    private mutating func unlink(_ slot: Int) {
        guard let node = nodes[slot] else { return }
        if let previous = node.previous { nodes[previous]?.next = node.next } else if head == slot { head = node.next }
        if let next = node.next { nodes[next]?.previous = node.previous } else if tail == slot { tail = node.previous }
        nodes[slot]?.previous = nil
        nodes[slot]?.next = nil
    }
}
