// SPDX-License-Identifier: Apache-2.0
import Foundation
import MarkdownCompiler
import MarkdownSemantics
import MarkdownSession
import Testing

/// Switching one session from a confirmed document to a new streamed input.
///
/// Three states must never be confused: the old confirmed revision N, the
/// provisional preview of the new input, and an export of N that was frozen
/// before the switch. Only a successful ``MarkdownSession/finish()``
/// confirms the new input.
@Suite struct StreamTransitionTests {
    /// "€" is E2 82 AC: the first byte alone is an incomplete scalar.
    static let euroLead: [UInt8] = [0xE2]
    static let euroTail: [UInt8] = [0x82, 0xAC]

    private func opened(_ text: String, providers: [any ArtifactProvider] = [], counters: EngineCounters = EngineCounters())
        async throws -> MarkdownSession
    {
        let session = MarkdownSession(providers: providers, counters: counters)
        try await session.open(SourceText(text))
        return session
    }

    @Test func theOldRevisionIsNeverPassedOffAsTheNewInput() async throws {
        let math = MathDouble()
        let counters = EngineCounters()
        let session = try await opened("old $x$", providers: [math], counters: counters)
        let confirmed = try #require(await session.freeze())
        #expect(!confirmed.isProvisional)
        let oldFormula = try #require(confirmed.occurrences.first { $0.kind == .inlineMath })
        let oldTicket = try #require(await session.requestRender(oldFormula.id))
        let oldResult = await session.run(oldTicket, providers: [math])

        // An export of N, frozen before the switch.
        let exportN = await Compiler.build(
            confirmed, request: CompilationRequest(source: confirmed.source, providers: [math], policy: .strict))

        // Immediately after beginStream: no preview of the new input exists.
        let cancelled = await session.beginStream()
        #expect(cancelled == [oldTicket])
        #expect(await session.isStreaming)
        #expect(await session.freeze()?.revision == nil)
        #expect(await session.snapshot?.revision == nil)
        #expect(await session.blockPlan(visible: 0..<1, prefetch: 1)?.revision == nil)
        #expect(await session.requestRender(oldFormula.id) == nil)
        #expect(await session.confirmed?.revision == confirmed.revision)

        // After the first byte of a scalar: still no preview, no parse.
        let parses = counters.count(.parse)
        #expect(try await session.append(Self.euroLead) == nil)
        #expect(await session.freeze()?.revision == nil)
        #expect(await session.blockPlan(visible: 0..<1, prefetch: 1)?.revision == nil)
        #expect(await session.requestRender(oldFormula.id) == nil)
        #expect(counters.count(.parse) == parses)

        // The late result for N is refused: it belongs to the old input.
        if case .accepted = await session.deliver(oldResult, for: oldTicket) {
            Issue.record("a result for the old input was bound during the stream")
        }

        // The completed prefix is a provisional preview at a new revision.
        let delta = try #require(try await session.append(Self.euroTail + Array(" new $y$".utf8)))
        let preview = try #require(await session.freeze())
        #expect(preview.isProvisional)
        #expect(preview.revision > confirmed.revision)
        #expect(delta.revision == preview.revision)
        #expect(preview.source.bytes == Array("€ new $y$".utf8))
        #expect(await session.confirmed?.revision == confirmed.revision)
        #expect(await session.requestRender(oldFormula.id) == nil)
        let newFormula = try #require(preview.occurrences.first { $0.kind == .inlineMath })
        let previewTicket = try #require(await session.requestRender(newFormula.id))
        let strictPreview = await Compiler.build(
            preview, request: CompilationRequest(source: preview.source, providers: [math], policy: .strict))
        #expect(strictPreview.inputProblems.map(\.code) == ["provisional-source"])

        // The export frozen before the switch is still N, complete and valid.
        #expect(exportN.inputProblems.isEmpty)
        #expect(exportN.snapshot.revision == confirmed.revision)
        let html = String(decoding: try exportN.write(.html).files[0].data, as: UTF8.self)
        #expect(html.contains("old") && html.contains("<mtext>x</mtext>"))
        #expect(!html.contains("new"))

        // Only a successful finish confirms the new input.
        let finished = try await session.finish()
        let final = try #require(await session.freeze())
        #expect(!final.isProvisional)
        #expect(finished.revision == final.revision)
        #expect(await session.confirmed?.revision == final.revision)
        #expect(final.source.bytes == Array("€ new $y$".utf8))
        let fresh = try DocumentSnapshot.read(final.source, revision: final.revision, profile: .viewMarkdownV1)
        #expect(SemanticTrace.render(final, detail: [.spans, .source]) == SemanticTrace.render(fresh, detail: [.spans, .source]))
        // The preview's ticket still names the same formula with the same key.
        let outcome = await session.deliver(await session.run(previewTicket, providers: [math]), for: previewTicket)
        #expect(outcome == .accepted([try #require(final.occurrences.first { $0.kind == .inlineMath }).id]))
    }

    // MARK: The semantics, case by case

    @Test func anEmptyStreamConfirmsAnEmptyDocument() async throws {
        let session = try await opened("old $x$")
        let old = try #require(await session.confirmed)
        await session.beginStream()
        #expect(try await session.append([]) == nil)
        #expect(await session.freeze()?.revision == nil)
        let delta = try await session.finish()
        let final = try #require(await session.freeze())
        #expect(final.source.bytes.isEmpty && final.blocks.isEmpty && !final.isProvisional)
        #expect(final.revision > old.revision)
        #expect(delta.removed == old.blocks.map(\.id))
        #expect(await !session.isStreaming)
    }

    @Test func anIncompleteScalarAtTheEndFailsAndRestoresTheConfirmedRevision() async throws {
        let session = try await opened("old $x$")
        let old = try #require(await session.confirmed)
        await session.beginStream()
        try await session.append(Array("new ".utf8) + Self.euroLead)
        #expect(await session.freeze()?.isProvisional == true)
        await #expect(throws: SessionError.invalidUTF8(offset: 4)) { try await session.finish() }
        // The stream is closed; the session shows N again, labelled as N.
        #expect(await !session.isStreaming)
        #expect(await session.freeze()?.revision == old.revision)
        #expect(await session.freeze()?.source == old.source)
        #expect(await session.freeze()?.isProvisional == false)
        await #expect(throws: SessionError.streamState("finish outside a stream")) { try await session.finish() }
        // Editing N works again against N.
        try await session.apply(SourceEdit(base: old.revision, range: 0..<3, replacement: "OLD"))
        #expect(await session.freeze()?.source.bytes == Array("OLD $x$".utf8))
    }

    @Test func aMalformedByteFailsTheStreamWithoutKeepingIt() async throws {
        let session = try await opened("old $x$")
        let old = try #require(await session.confirmed)
        await session.beginStream()
        try await session.append(Array("ab".utf8))
        // 0x41 0xFF: the second byte of this chunk can never start a scalar.
        await #expect(throws: SessionError.invalidUTF8(offset: 3)) { try await session.append([0x41, 0xFF]) }
        #expect(await !session.isStreaming)
        #expect(await session.freeze()?.revision == old.revision)
        await #expect(throws: SessionError.streamState("append outside a stream")) {
            try await session.append(Array("c".utf8))
        }
    }

    @Test func cancelAndRestartDiscardTheOpenStream() async throws {
        let session = try await opened("old $x$")
        let old = try #require(await session.confirmed)

        await session.beginStream()
        try await session.append(Array("first".utf8))
        let rollback = await session.cancelStream()
        #expect(rollback?.revision == old.revision)
        #expect(await !session.isStreaming)
        #expect(await session.freeze()?.revision == old.revision)
        #expect(await session.cancelStream() == nil)

        await session.beginStream()
        try await session.append(Array("second".utf8))
        // Restarting drops the bytes of the open stream.
        await session.beginStream()
        #expect(await session.freeze()?.revision == nil)
        try await session.append(Array("third".utf8))
        try await session.finish()
        #expect(await session.freeze()?.source.bytes == Array("third".utf8))
    }

    @Test func aStreamWithoutAnEarlierDocumentFallsBackToNone() async throws {
        let session = MarkdownSession()
        await session.beginStream()
        try await session.append(Array("draft".utf8))
        #expect(await session.confirmed?.revision == nil)
        await session.cancelStream()
        #expect(await session.freeze()?.revision == nil)
        #expect(await session.confirmed?.revision == nil)
    }

    @Test func aCancelledTaskNeitherAppendsNorFinishes() async throws {
        let counters = EngineCounters()
        let session = try await opened("old $x$", counters: counters)
        let old = try #require(await session.confirmed)
        await session.beginStream()
        let parses = counters.count(.parse)

        let appended = await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await Result(catching: { () async throws(SessionError) in try await session.append(Array("test".utf8)) })
        }.value
        #expect(throws: SessionError.cancelled) { try appended.get() }
        #expect(counters.count(.parse) == parses)
        #expect(await !session.isStreaming)
        #expect(await session.freeze()?.revision == old.revision)

        await session.beginStream()
        try await session.append(Array("test".utf8))
        let parsesBeforeFinish = counters.count(.parse)
        let finished = await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await Result(catching: { () async throws(SessionError) in try await session.finish() })
        }.value
        #expect(throws: SessionError.cancelled) { try finished.get() }
        #expect(counters.count(.parse) == parsesBeforeFinish)
        #expect(await session.freeze()?.revision == old.revision)
        #expect(await session.freeze()?.isProvisional == false)
    }

    @Test func editsAreRefusedWhileAStreamIsOpen() async throws {
        let session = try await opened("old $x$")
        let old = try #require(await session.confirmed)
        await session.beginStream()
        await #expect(throws: SessionError.streamState("edit while streaming")) {
            try await session.apply(SourceEdit(base: old.revision, range: 0..<3, replacement: "x"))
        }
    }
}

extension Result where Failure == SessionError {
    init(catching body: () async throws(SessionError) -> Success) async {
        do { self = .success(try await body()) } catch { self = .failure(error) }
    }
}
