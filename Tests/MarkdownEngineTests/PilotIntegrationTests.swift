// SPDX-License-Identifier: Apache-2.0
import Foundation
import MarkdownCompiler
import MarkdownEngineMath
import MarkdownSemantics
import MarkdownSession
import SwiftUIMDCore
import SwiftGFM
import Testing

/// Examples/Pilot.md through both paths, against Examples/Pilot.expected.json.
@Suite struct PilotIntegrationTests {
    let expected = Pilot.expected

    func snapshot(_ bytes: [UInt8], counters: EngineCounters? = nil) throws -> DocumentSnapshot {
        try DocumentSnapshot.read(
            SourceText(bytes: bytes), revision: DocumentRevision(1), profile: .viewMarkdownV1, counters: counters)
    }

    @Test func pilotMatchesExpectedDigestRangesAndKinds() throws {
        #expect(expected.profile == "viewMarkdownV1")
        let counters = EngineCounters()
        let pilot = try snapshot(Pilot.bytes, counters: counters)
        #expect(counters.count(.parse) == 1)
        #expect(counters.count(.projection) == 1)
        #expect(pilot.source.sha256 == expected.sha256)
        #expect(pilot.profileIdentity == MarkdownParseProfile.viewMarkdownV1.identity)

        let inline = pilot.occurrences.filter { $0.kind == .inlineMath }
        #expect(inline.map { $0.span.map { [$0.lowerBound, $0.upperBound] } } == expected.inlineMath)
        #expect(inline.map(\.payload) == ["x^2", "x^2"])
        #expect(inline.allSatisfy { $0.precision == .exact })
        #expect(Set(inline.map(\.id)).count == 2, "two distinct occurrences")

        let display = pilot.occurrences.filter { $0.kind == .displayMath }
        #expect(display.map { $0.span.map { [$0.lowerBound, $0.upperBound] } } == expected.displayMath)
        #expect(display.first?.payload == "\\frac{1}{2}")

        // The math inside the text fence stays literal code.
        let literal = expected.literalInCode[0]..<expected.literalInCode[1]
        #expect(String(decoding: Pilot.bytes[literal], as: UTF8.self) == "$x^2$")
        let math = pilot.occurrences.filter { $0.kind == .inlineMath || $0.kind == .displayMath }
        #expect(math.allSatisfy { !($0.span!.overlaps(literal)) })
        let code = try #require(pilot.occurrences.first { $0.kind == .code(language: "text") })
        #expect(code.span!.contains(literal.lowerBound) && code.span!.upperBound >= literal.upperBound)
        #expect(code.payload.contains("$x^2$"))

        let diagrams = pilot.occurrences.compactMap { occurrence -> String? in
            if case .diagram(let language) = occurrence.kind { return language }
            return nil
        }
        #expect(diagrams == expected.diagrams)

        // Reference link, footnote and table.
        #expect(pilot.occurrences.contains { $0.kind == .link && $0.payload == "https://example.org/light" })
        #expect(pilot.occurrences.contains { $0.kind == .footnoteReference(number: 1) && $0.payload == "note" })
        #expect(pilot.semantic.footnotes.map(\.label) == ["note"])
        #expect(pilot.blocks.map(\.kind) == [
            .heading, .paragraph, .math, .table, .diagram, .diagram, .code, .heading, .footnoteDefinition,
        ])
        #expect(pilot.semantic.headings.map(\.anchor) == ["über-licht", "notes"])
    }

    @Test func headlessBuildAndSessionAgreeOnOneTrace() async throws {
        let source = try SourceText(bytes: Pilot.bytes)
        let buildCounters = EngineCounters()
        let build = try await Compiler.build(CompilationRequest(source: source), counters: buildCounters)
        let sessionCounters = EngineCounters()
        let session = MarkdownSession(counters: sessionCounters)
        try await session.open(source)
        let live = try #require(await session.snapshot)
        #expect(SemanticTrace.render(build.snapshot) == SemanticTrace.render(live))
        #expect(buildCounters.count(.parse) == 1)
        #expect(sessionCounters.count(.parse) == 1)
        // A frozen session snapshot compiles without parsing again.
        let frozen = await Compiler.build(live, request: CompilationRequest(source: source), counters: sessionCounters)
        #expect(sessionCounters.count(.parse) == 1)
        let html = try frozen.write(.html)
        #expect(html.files.map(\.path) == ["index.html"])
    }

    @Test(arguments: Pilot.variants)
    func streamingAcrossCutsMatchesAFreshParse(_ variant: Pilot.Variant) async throws {
        let cuts = expected.splitBeforeBytes.map(variant.map)
        let session = MarkdownSession()
        await session.beginStream()
        var start = 0
        var provisionalSeen = false
        for cut in cuts + [variant.bytes.count] {
            let delta = try await session.append(Array(variant.bytes[start..<cut]))
            if let delta, !delta.provisional.isEmpty { provisionalSeen = true }
            start = cut
        }
        #expect(provisionalSeen)
        let finished = try await session.finish()
        #expect(finished.provisional.isEmpty)
        let streamed = try #require(await session.snapshot)
        let fresh = try snapshot(variant.bytes)

        // Same meaning and same original spans as a fresh full parse.
        #expect(
            SemanticTrace.render(streamed, detail: [.spans, .source])
                == SemanticTrace.render(fresh, detail: [.spans, .source]))
        #expect(streamed.source.bytes == variant.bytes)
        #expect(streamed.source.hasByteOrderMark == variant.name.hasPrefix("BOM"))

        // Same meaning as the LF pilot, spans recomputed for the variant.
        let lf = try snapshot(Pilot.bytes)
        #expect(SemanticTrace.render(streamed, detail: []) == SemanticTrace.render(lf, detail: []))
        let inline = streamed.occurrences.filter { $0.kind == .inlineMath }.map(\.span)
        #expect(inline == expected.inlineMath.map { variant.map($0[0])..<variant.map($0[1]) })
        let display = streamed.occurrences.filter { $0.kind == .displayMath }.map(\.span)
        #expect(display == expected.displayMath.map { variant.map($0[0])..<variant.map($0[1]) })
        for occurrence in streamed.occurrences where occurrence.precision == .exact {
            let bytes = try #require(streamed.source.originalBytes(in: occurrence.span!))
            if occurrence.kind == .inlineMath { #expect(Array(bytes) == Array("$x^2$".utf8)) }
        }
    }

    @Test func streamBuffersAnIncompleteScalar() async throws {
        let session = MarkdownSession()
        await session.beginStream()
        // "# " and the first byte of "Ü".
        let first = try await session.append(Array(Pilot.bytes[0..<3]))
        #expect(first != nil)
        #expect(await session.snapshot?.source.bytes == Array("# ".utf8))
        let none = try await session.append([])
        #expect(none == nil)
        _ = try await session.append(Array(Pilot.bytes[3..<5]))
        #expect(await session.snapshot?.source.bytes == Array("# Üb".utf8))
    }

    @Test func editingTheSecondFormulaRejectsTheLateOldResult() async throws {
        let math = MathDouble()
        let session = MarkdownSession(providers: [math], mathContext: nil)
        let source = try SourceText(bytes: Pilot.bytes)
        try await session.open(source)
        let before = try #require(await session.snapshot)
        let beforeIDs = before.blocks.map(\.id)
        let second = before.occurrences.filter { $0.kind == .inlineMath }[1]
        let first = before.occurrences.filter { $0.kind == .inlineMath }[0]

        // A frozen build of revision 1, taken before the edit.
        let frozen = await Compiler.build(before, request: CompilationRequest(source: source, providers: [math]))

        // Delayed render of the second formula: requested, not yet delivered.
        let old = try #require(await session.requestRender(second.id))
        let oldResult = await session.run(old, providers: [math])

        let edit = SourceEdit(
            base: before.revision, range: expected.edit.range[0]..<expected.edit.range[1],
            replacement: expected.edit.replacement)
        let delta = try await session.apply(edit)
        let after = try #require(await session.snapshot)
        #expect(after.source.sha256 == expected.edit.resultSHA256)
        #expect(after.revision == DocumentRevision(2))

        // Only the paragraph changed; every block keeps its identity.
        #expect(after.blocks.map(\.id) == beforeIDs)
        #expect(delta.changed == [second.id.block])
        #expect(delta.unchanged.count == beforeIDs.count - 1)
        #expect(delta.inserted.isEmpty && delta.removed.isEmpty)
        #expect(delta.cancelledRequests.map(\.request) == [old.request])

        // Source spans and values of the new occurrences.
        let formulas = after.occurrences.filter { $0.kind == .inlineMath }
        #expect(formulas.map(\.payload) == ["x^2", "x^3"])
        #expect(formulas.map(\.span) == [first.span, second.span])
        #expect(formulas[1].id.block == second.id.block && formulas[1].id.ordinal == second.id.ordinal)
        #expect(formulas[1].id.revision == DocumentRevision(2))
        let plan = try #require(await session.plan)
        #expect(plan.keys[formulas[0].id] != plan.keys[formulas[1].id], "updated context and input")

        // Render the new formula, then deliver the old result last.
        let new = try #require(await session.requestRender(formulas[1].id))
        #expect(new.job.input == "x^3")
        let accepted = await session.deliver(await session.run(new, providers: [math]), for: new)
        #expect(accepted == .accepted([formulas[1].id]))
        let late = await session.deliver(oldResult, for: old)
        guard case .rejectedStale = late else {
            Issue.record("old result was not rejected: \(late)")
            return
        }
        let bound = try #require(await session.result(for: formulas[1].id)).get()
        #expect(String(decoding: bound.data, as: UTF8.self).contains("x^3"))
        #expect(session.counters.count(.staleResultRejected) == 1)

        // The frozen build of revision 1 still holds the original value.
        let html = String(decoding: try frozen.write(.html).files[0].data, as: UTF8.self)
        #expect(html.components(separatedBy: "<mtext>x^2</mtext>").count == 3)
        #expect(!html.contains("x^3"))
        #expect(frozen.snapshot.source.sha256 == expected.sha256)
    }

    @Test func editsAgainstAStaleBaseOrSplittingAScalarAreRefused() async throws {
        let session = MarkdownSession()
        try await session.open(try SourceText(bytes: Pilot.bytes))
        await #expect(throws: SessionError.invalidRange) {
            try await session.apply(SourceEdit(base: DocumentRevision(1), range: 3..<4, replacement: "U"))
        }
        try await session.apply(SourceEdit(base: DocumentRevision(1), range: 0..<1, replacement: "#"))
        await #expect(throws: SessionError.staleBase(expected: DocumentRevision(2), actual: DocumentRevision(1))) {
            try await session.apply(SourceEdit(base: DocumentRevision(1), range: 0..<1, replacement: "#"))
        }
        #expect(await session.snapshot?.revision == DocumentRevision(2))
    }
}

/// The portable native preparation consumes the session's parse.
@Suite struct NativePreparationTests {
    @Test func nativePreparationReusesTheSessionParse() async throws {
        let counters = EngineCounters()
        let session = MarkdownSession(counters: counters)
        try await session.open(try SourceText(bytes: Pilot.bytes))
        let snapshot = try #require(await session.snapshot)
        let prepared = try MarkdownPreparer().prepare(parsed: snapshot.parse)
        #expect(counters.count(.parse) == 1)
        #expect(prepared.source == snapshot.source.parserText)
        // Prepared blocks are derived views of the same top-level blocks.
        let ranges = prepared.blocks.compactMap { $0.utf8Range.map { $0.lowerBound..<$0.upperBound } }
        let snapshotRanges = snapshot.blocks.filter { $0.kind != .footnoteDefinition }.map(\.span)
        #expect(ranges.prefix(snapshotRanges.count).elementsEqual(snapshotRanges))
    }

    @Test func anEditPreparesOnlyTheChangedBlockFromTheSessionSnapshot() async throws {
        let counters = EngineCounters()
        let session = MarkdownSession(counters: counters)
        try await session.open(try SourceText(bytes: Pilot.bytes))
        let first = try #require(try await session.nativePreparation())
        #expect(first.reusedBlocks == 0)
        #expect(first.blocks.allSatisfy { $0.blockID != nil }, "every prepared block maps to a session block")
        let again = try #require(try await session.nativePreparation())
        #expect(again.document.revision == first.document.revision, "one revision is prepared once")

        let edited = try #require(await session.snapshot?.blocks.first)
        try await session.apply(
            SourceEdit(base: DocumentRevision(1), range: edited.span.upperBound..<edited.span.upperBound, replacement: " v2"))
        let second = try #require(try await session.nativePreparation())
        #expect(counters.count(.parse) == 2, "preparation reads the session parse")
        #expect(second.blocks.count == first.blocks.count)
        #expect(second.reusedBlocks == first.blocks.count - 1)
        #expect(second.blocks[0].id != first.blocks[0].id)
        #expect(second.blocks[0].document.revision == second.document.revision)
        for (old, new) in zip(first.blocks.dropFirst(), second.blocks.dropFirst()) {
            #expect(old.id == new.id && old.blockID == new.blockID)
        }
    }

    @Test func aChangedReferenceDefinitionIsNotCarriedOverInItsUses() async throws {
        let session = MarkdownSession()
        let text = "See [x].\n\nPlain.\n\n[x]: https://a.example\n"
        try await session.open(SourceText(text))
        let first = try #require(try await session.nativePreparation())
        let at = text.utf8.count - 2
        try await session.apply(SourceEdit(base: DocumentRevision(1), range: at..<at, replacement: "x"))
        let second = try #require(try await session.nativePreparation())
        #expect(second.blocks.first?.id != first.blocks.first?.id, "the link's target changed")
        #expect(second.blocks.dropFirst().first?.id == first.blocks.dropFirst().first?.id)
    }
}
