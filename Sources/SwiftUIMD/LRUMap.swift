// SPDX-License-Identifier: Apache-2.0

/// Performance review P1-5: a least-recently-used map with O(1) lookup,
/// insertion, refresh and eviction (a hash map threaded by a doubly linked
/// recency list). Replaces the arrays with linear search that the engine
/// caches used on the main actor.
struct LRUMap<Key: Hashable, Value> {
    private struct Node {
        var value: Value
        var older: Key?
        var newer: Key?
    }

    private var nodes: [Key: Node] = [:]
    private var oldest: Key?
    private var newest: Key?

    var count: Int { nodes.count }
    var isEmpty: Bool { nodes.isEmpty }

    func contains(_ key: Key) -> Bool { nodes[key] != nil }

    /// The value for `key`, marked as most recently used.
    mutating func value(for key: Key) -> Value? {
        guard let node = nodes[key] else { return nil }
        moveToNewest(key)
        return node.value
    }

    /// Inserts or replaces `value` as the most recently used entry.
    mutating func set(_ value: Value, for key: Key) {
        if nodes[key] != nil {
            nodes[key]?.value = value
            moveToNewest(key)
            return
        }
        nodes[key] = Node(value: value, older: newest, newer: nil)
        if let newest { nodes[newest]?.newer = key }
        newest = key
        if oldest == nil { oldest = key }
    }

    @discardableResult
    mutating func remove(_ key: Key) -> Value? {
        guard let node = nodes.removeValue(forKey: key) else { return nil }
        if let older = node.older { nodes[older]?.newer = node.newer } else { oldest = node.newer }
        if let newer = node.newer { nodes[newer]?.older = node.older } else { newest = node.older }
        return node.value
    }

    @discardableResult
    mutating func removeOldest() -> (key: Key, value: Value)? {
        guard let key = oldest, let value = remove(key) else { return nil }
        return (key, value)
    }

    private mutating func moveToNewest(_ key: Key) {
        guard newest != key, let value = remove(key) else { return }
        set(value, for: key)
    }
}
