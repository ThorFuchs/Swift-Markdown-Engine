// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftGFM
import SwiftUIMDCore
import Testing

@Test func exactPreparationCacheReusesRevisionAndDisplayProjection() async throws {
    let cache = MarkdownPreparationCache()
    let request = MarkdownSourceRequest("# Title\n\nHello **world**.")
    let a = try await cache.prepare(request)
    let b = try await cache.prepare(request)
    #expect(a.revision == b.revision)
    #expect(a.blocks.map(\.id) == b.blocks.map(\.id))
    let s = await cache.statistics()
    #expect(s.parseAttempts == 1)
    #expect(s.displayProjections == 1)
    #expect(s.hits == 1)
    #expect(s.entries == 1)
    #expect(s.retainedSourceBytes == request.utf8Count)
}

@Test func canonicallyEquivalentUnicodeIsNotTheSameSourceKey() async throws {
    let composed = "caf\u{00e9}"
    let decomposed = "cafe\u{0301}"
    #expect(composed == decomposed)
    let a = MarkdownSourceRequest(composed)
    let b = MarkdownSourceRequest(decomposed)
    #expect(a != b)
    let cache = MarkdownPreparationCache()
    let first = try await cache.prepare(a)
    let second = try await cache.prepare(b)
    #expect(first.revision != second.revision)
    #expect(Array(first.document.source.utf8) == Array(composed.utf8))
    #expect(Array(second.document.source.utf8) == Array(decomposed.utf8))
    let s = await cache.statistics()
    #expect(s.parseAttempts == 2)
    #expect(s.displayProjections == 2)
}

@Test func profileAndWholeDocumentReferenceChangesInvalidate() async throws {
    let cache = MarkdownPreparationCache()
    let source = "[read][ref]\nnext\n\n[ref]: /a\n"
    let a = try await cache.prepare(.init(source))
    let b = try await cache.prepare(.init(source, configuration: .init(options: [.hardBreaks])))
    let c = try await cache.prepare(.init(source.replacingOccurrences(of: "/a", with: "/b")))
    #expect(Set([a.revision, b.revision, c.revision]).count == 3)
    guard case .paragraph(let p) = try #require(a.blocks.first).content,
          case .paragraph(let q) = try #require(b.blocks.first).content,
          case .paragraph(let r) = try #require(c.blocks.first).content else {
        Issue.record("Expected paragraph"); return
    }
    #expect(p.plainText == "read next")
    #expect(q.plainText == "read\nnext")
    #expect(p.runs.first?.link?.destination == "/a")
    #expect(r.runs.first?.link?.destination == "/b")
    let s = await cache.statistics()
    #expect(s.parseAttempts == 3)
    #expect(s.displayProjections == 3)
}

@Test func cacheAdmissionUsesBothCountAndByteBudgetAndLRU() async throws {
    let limits = try #require(MarkdownPreparationCacheLimits(maximumEntries: 2, maximumSourceBytes: 8))
    let cache = MarkdownPreparationCache(limits: limits)
    let a = try await cache.prepare(.init("aaa"))
    let b = try await cache.prepare(.init("bbb"))
    let hit = try await cache.prepare(.init("aaa"))
    #expect(a.revision == hit.revision)
    _ = try await cache.prepare(.init("cccc"))
    let afterEviction = await cache.statistics()
    #expect(afterEviction.entries == 2)
    #expect(afterEviction.retainedSourceBytes == 7)
    #expect(afterEviction.evictions == 1)
    let b2 = try await cache.prepare(.init("bbb"))
    // NR10.5 R2a: eviction costs a parse, not the identity.
    #expect(b.revision == b2.revision)
    _ = try await cache.prepare(.init("123456789"))
    let final = await cache.statistics()
    #expect(final.entries == 2)
    #expect(final.retainedSourceBytes <= 8)
    #expect(final.parseAttempts == 5)
    await cache.removeAll()
    let cleared = await cache.statistics()
    #expect(cleared.entries == 0)
    #expect(cleared.retainedSourceBytes == 0)
    #expect(cleared.parseAttempts == 5)
    #expect(MarkdownPreparationCacheLimits(maximumEntries: -1, maximumSourceBytes: 8) == nil)
}

@Test func invalidAndCancelledPreparationNeverPoisonCache() async throws {
    let cache = MarkdownPreparationCache()
    let oversize = String(repeating: "x", count: MarkdownPreparer.maximumInputBytes + 1)
    await #expect(throws: MarkdownPreparationError.inputLimit) {
        try await cache.prepare(.init(oversize))
    }
    let strict = MarkdownConfiguration(limits: .init(maximumInputUTF8Bytes: 1))
    await #expect(throws: MarkdownEngineError.self) {
        try await cache.prepare(.init("too long", configuration: strict))
    }
    let task = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return try await cache.prepare(.init("cancelled"))
    }
    await #expect(throws: CancellationError.self) { try await task.value }
    let stats = await cache.statistics()
    #expect(stats.entries == 0)
    #expect(stats.displayProjections == 0)
    #expect(stats.parseAttempts == 1)
    let good = try await cache.prepare(.init("good"))
    #expect(good.blocks.count == 1)
}

@Test func concurrentIdenticalRequestsHaveOneParseAndProjection() async throws {
    let cache = MarkdownPreparationCache()
    let request = MarkdownSourceRequest("# Shared\n\n- A\n- B")
    let ids = try await withThrowingTaskGroup(of: UUID.self, returning: Set<UUID>.self) { group in
        for _ in 0..<24 {
            group.addTask { try await cache.prepare(request).revision }
        }
        var result = Set<UUID>()
        for try await id in group { result.insert(id) }
        return result
    }
    #expect(ids.count == 1)
    let s = await cache.statistics()
    #expect(s.parseAttempts == 1)
    #expect(s.displayProjections == 1)
    #expect(s.hits == 23)
}

@Test func largeDocumentColdAndWarmPreparationEvidence() async throws {
    let source = (0..<1500).map { i in
        "## Section \(i)\n\nA **prepared** paragraph with `code` and a [link][ref].\n\n"
    }.joined() + "[ref]: /manual\n"
    let request = MarkdownSourceRequest(source)
    let cache = MarkdownPreparationCache()
    let clock = ContinuousClock()
    let coldStart = clock.now
    let first = try await cache.prepare(request)
    let cold = coldStart.duration(to: clock.now)
    #expect(first.blocks.count == 3000)
    let warmStart = clock.now
    for _ in 0..<32 {
        let value = try await cache.prepare(request)
        #expect(value.revision == first.revision)
    }
    let warm = warmStart.duration(to: clock.now)
    let s = await cache.statistics()
    #expect(s.parseAttempts == 1)
    #expect(s.displayProjections == 1)
    #expect(s.hits == 32)
    print("NR05_PERF sourceBytes=\(request.utf8Count) blocks=\(first.blocks.count) cold=\(cold) warm32=\(warm) parses=\(s.parseAttempts) projections=\(s.displayProjections) hits=\(s.hits)")
}
