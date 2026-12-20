// SPDX-License-Identifier: Apache-2.0
import Foundation
import MarkdownCompiler
import MarkdownSemantics
import MarkdownSession
import Testing

/// A neutral host with one session per open document window. Each window
/// hands its confirmed revision, snapshot and all, to every consumer at
/// once: a reader plan, a page layout, narration anchors and an export. It
/// stands in for an app window; it owns no file, undo stack or UI.
@Suite struct DocumentHostTests {
    /// One open document window.
    struct Window {
        let name: String
        let counters = EngineCounters()
        let session: MarkdownSession

        init(_ name: String, providers: [any ArtifactProvider]) {
            self.name = name
            session = MarkdownSession(providers: providers, counters: counters)
        }

        /// What every consumer received for one revision.
        struct Consumers {
            let revision: DocumentRevision
            let readerBlocks: Int
            let pageBlocks: [BlockID]
            let narrationAnchors: [String]
            let export: FrozenBuild
        }

        /// Reader, pages, narration and export start together on the
        /// confirmed revision, from one frozen snapshot.
        func consume(providers: [any ArtifactProvider]) async throws -> Consumers {
            let snapshot = try #require(await session.freeze())
            async let reader = session.blockPlan(visible: 0..<3, prefetch: 2)
            async let pages = Task { snapshot.blocks.map(\.id) }.value
            async let narration = Task { snapshot.semantic.headings.map(\.anchor) }.value
            async let export = Compiler.build(
                snapshot, request: CompilationRequest(source: snapshot.source, providers: providers),
                counters: counters)
            let plan = try #require(await reader)
            #expect(plan.revision == snapshot.revision)
            return Consumers(
                revision: snapshot.revision, readerBlocks: plan.blocks.count, pageBlocks: await pages,
                narrationAnchors: await narration, export: await export)
        }
    }

    static let text = "# Über Licht\r\n\r\nFirst $x^2$ and\tsecond $x^2$.\r\n\r\n## Notes\r\n\r\nLast.\r\n"

    @Test func everyConsumerOfAWindowTakesTheConfirmedRevisionWithoutParsing() async throws {
        let math = MathDouble()
        let bytes = [0xEF, 0xBB, 0xBF] + Array(Self.text.utf8)
        let a = Window("A", providers: [math])

        // Open, insert a block before the formula: revision 2.
        try await a.session.open(SourceText(bytes: bytes))
        let opened = try #require(await a.session.freeze())
        let formulaBlock = try #require(opened.blocks[1].span)
        try await a.session.apply(
            SourceEdit(base: opened.revision, range: formulaBlock.lowerBound..<formulaBlock.lowerBound, replacement: "Inserted.\r\n\r\n"))
        #expect(a.counters.count(.parse) == 2)
        let n = try await a.consume(providers: [math])
        #expect(a.counters.count(.parse) == 2 && a.counters.count(.projection) == 2, "consumers add no parse")
        #expect(n.revision == DocumentRevision(2))
        #expect(n.export.snapshot.revision == n.revision && n.export.inputProblems.isEmpty)
        #expect(n.narrationAnchors == ["über-licht", "notes"])
        #expect(Array(n.pageBlocks.prefix(1)) == [opened.blocks[0].id])
        #expect(Array(n.pageBlocks.dropFirst(2)) == Array(opened.blocks.map(\.id).dropFirst()))

        // Undo restores the bytes and the identities of the opened revision.
        let inserted = try #require(await a.session.freeze()?.blocks[1].span)
        try await a.session.apply(
            SourceEdit(base: n.revision, range: inserted.lowerBound..<(inserted.upperBound + 4), replacement: ""))
        let undone = try #require(await a.session.freeze())
        #expect(undone.source == opened.source && undone.blocks.map(\.id) == opened.blocks.map(\.id))

        // An external change of the file arrives as new bytes: unchanged
        // blocks keep their identity, the changed one is reported.
        let external = Array(Self.text.replacingOccurrences(of: "Last.", with: "Last, changed outside.").utf8)
        let delta = try await a.session.open(SourceText(bytes: [0xEF, 0xBB, 0xBF] + external))
        #expect(delta.changed.count == 1 && delta.inserted.isEmpty && delta.removed.isEmpty)

        // A second window with the same bytes and another history keeps its
        // own identities and counters; nothing is shared through the bytes.
        let b = Window("B", providers: [math])
        try await b.session.open(SourceText("Draft.\n"))
        let draft = try #require(await b.session.freeze())
        try await b.session.apply(
            SourceEdit(
                base: draft.revision, range: 0..<draft.source.bytes.count,
                replacement: String(decoding: [0xEF, 0xBB, 0xBF] + external, as: UTF8.self)))
        let inA = try #require(await a.session.freeze())
        let inB = try #require(await b.session.freeze())
        #expect(inA.source == inB.source)
        #expect(SemanticTrace.render(inA, detail: [.spans, .source]) == SemanticTrace.render(inB, detail: [.spans, .source]))
        let consumersB = try await b.consume(providers: [math])
        #expect(consumersB.revision == inB.revision)
        #expect(b.counters.count(.parse) == 2, "window B: open and one edit")
        print("DocumentHost counters A: \(a.counters.summary) · B: \(b.counters.summary)")
    }
}
