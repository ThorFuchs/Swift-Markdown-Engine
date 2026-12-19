// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftGFM

/// A process-local, exact source and parser-profile key. Swift String's
/// canonical Unicode equality is deliberately NOT used for source identity.
/// Equality is byte-exact (linear worst case), not a hash-only comparison.
public struct MarkdownSourceRequest: Sendable, Equatable {
    public let source: String
    public let configuration: MarkdownConfiguration
    public let utf8Count: Int
    public let mathRecognition: MarkdownMathRecognition

    public init(_ source: String, configuration: MarkdownConfiguration = .gfm,
                mathRecognition: MarkdownMathRecognition = .disabled) {
        self.source = source
        self.configuration = configuration
        self.mathRecognition = mathRecognition
        self.utf8Count = source.utf8.count
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.configuration == rhs.configuration &&
        lhs.mathRecognition == rhs.mathRecognition &&
        lhs.utf8Count == rhs.utf8Count &&
        lhs.source.utf8.elementsEqual(rhs.source.utf8)
    }
}

/// L1: prepared semantic document; L2: native-independent display projection.
/// Both are produced once from the same whole-document parser context.
public struct PreparedDisplayDocument: Sendable {
    public let document: PreparedMarkdownDocument
    package let blocks: [BlockDisplayProjection]

    public init(_ document: PreparedMarkdownDocument) {
        self.document = document
        self.blocks = document.blocks.map {
            BlockDisplayProjection($0, configuration: document.configuration)
        }
    }

    public var revision: UUID { document.revision }
}

/// Explicit admission budget, not a measurement of resident heap memory.
/// NR01's per-document input/node/depth bounds also apply.
public struct MarkdownPreparationCacheLimits: Sendable, Equatable {
    public let maximumEntries: Int
    public let maximumSourceBytes: Int

    public init?(maximumEntries: Int, maximumSourceBytes: Int) {
        guard (0...8).contains(maximumEntries),
              (0...(16 * 1024 * 1024)).contains(maximumSourceBytes) else { return nil }
        self.maximumEntries = maximumEntries
        self.maximumSourceBytes = maximumSourceBytes
    }

    public static let standard = Self(maximumEntries: 4, maximumSourceBytes: 4 * 1024 * 1024)!
}

public struct MarkdownPreparationStatistics: Sendable, Equatable {
    public let hits: Int
    public let misses: Int
    public let parseAttempts: Int
    public let displayProjections: Int
    public let evictions: Int
    public let entries: Int
    public let retainedSourceBytes: Int
}

/// Bounded per-session or host-shared LRU. Actor isolation serializes
/// identical concurrent requests and moves the synchronous parser/projection
/// work off the UI actor. There is no detached task or process-global cache.
/// cmark cannot be interrupted mid-call; cancellation is cooperative at
/// stage boundaries, not a hard execution deadline.
public actor MarkdownPreparationCache {
    private struct Entry: Sendable {
        let request: MarkdownSourceRequest
        let value: PreparedDisplayDocument
    }

    public let limits: MarkdownPreparationCacheLimits
    private var entries: [Entry] = [] // least recent first
    private var retainedBytes = 0
    private var hits = 0
    private var misses = 0
    private var parseAttempts = 0
    private var displayProjections = 0
    private var evictions = 0

    public init(limits: MarkdownPreparationCacheLimits = .standard) {
        self.limits = limits
    }

    public func prepare(_ request: MarkdownSourceRequest) throws -> PreparedDisplayDocument {
        try Task.checkCancellation()
        if let index = entries.firstIndex(where: { $0.request == request }) {
            let entry = entries.remove(at: index)
            entries.append(entry)
            hits += 1
            return entry.value
        }

        misses += 1
        // Reject before invoking the parser (including cache-disabled use).
        guard request.utf8Count <= MarkdownPreparer.maximumInputBytes else {
            throw MarkdownPreparationError.inputLimit
        }
        parseAttempts += 1
        let document = try MarkdownPreparer().prepare(request.source, configuration: request.configuration,
                                                      mathRecognition: request.mathRecognition)
        try Task.checkCancellation()
        let display = PreparedDisplayDocument(document)
        displayProjections += 1
        try Task.checkCancellation()

        if limits.maximumEntries > 0, request.utf8Count <= limits.maximumSourceBytes {
            while !entries.isEmpty &&
                (entries.count >= limits.maximumEntries ||
                 retainedBytes + request.utf8Count > limits.maximumSourceBytes) {
                retainedBytes -= entries.removeFirst().request.utf8Count
                evictions += 1
            }
            entries.append(.init(request: request, value: display))
            retainedBytes += request.utf8Count
        }
        return display
    }

    /// No invalidation of values already held by consumers. A new request
    /// after eviction/release parses again; the revision is content-derived
    /// (NR10.5 R2a), so identical input yields the identical revision.
    public func removeAll() {
        entries.removeAll()
        retainedBytes = 0
    }

    public func statistics() -> MarkdownPreparationStatistics {
        .init(hits: hits, misses: misses, parseAttempts: parseAttempts,
              displayProjections: displayProjections, evictions: evictions,
              entries: entries.count, retainedSourceBytes: retainedBytes)
    }
}
