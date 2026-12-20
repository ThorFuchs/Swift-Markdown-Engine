// SPDX-License-Identifier: Apache-2.0
import Synchronization

/// Counts the expensive steps of a compilation or session, so tests and the
/// CLI can prove how often the source was parsed and artwork was rendered.
public final class EngineCounters: Sendable {
    /// A counted step.
    public enum Event: String, Sendable, Hashable, CaseIterable, Comparable {
        /// One SwiftGFM parse of a whole source.
        case parse
        /// One projection of a parse into the semantic model.
        case projection
        /// One provider call that produced or failed to produce an artifact.
        case render
        /// A render result rejected because its request was stale.
        case staleResultRejected
        /// A render request answered from the cache.
        case renderCacheHit
        /// A block digest taken from the previous reading because the
        /// block's bytes are provably unchanged (no parse is reused).
        case blockDigestReused

        public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    private let storage = Mutex<[Event: Int]>([:])

    /// Creates counters at zero.
    public init() {}

    /// Adds one to a counter.
    public func record(_ event: Event, count: Int = 1) {
        storage.withLock { $0[event, default: 0] += count }
    }

    /// The current value of a counter.
    public func count(_ event: Event) -> Int { storage.withLock { $0[event, default: 0] } }

    /// Every non-zero counter.
    public var snapshot: [Event: Int] { storage.withLock { $0 } }

    /// `parse=1 projection=1 render=3`, in a stable order.
    public var summary: String {
        let values = snapshot
        return Event.allCases.compactMap { event in values[event].map { "\(event.rawValue)=\($0)" } }
            .joined(separator: " ")
    }
}
