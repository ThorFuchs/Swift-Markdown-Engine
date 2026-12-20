// SPDX-License-Identifier: Apache-2.0
import Foundation
import MarkdownEngineMath
import MarkdownSemantics
import MarkdownSession
import SwiftGFM
import Testing

// Incremental-versus-clean parity of the session (#11). After every change
// the session's snapshot is compared with a clean reading of the same bytes
// without a previous snapshot: source bytes, semantic model, block spans and
// digests, occurrences, diagnostics and effective render keys. Identities
// are checked separately against the edit history.

/// A small deterministic generator, so a failing sequence can be replayed.
private struct SplitMix64: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// A document with every construct the issue names: tabs, multi-byte text,
/// a broken fence, a table, references, footnotes and macro redefinitions.
private let mixedDocument = """
    # Überschrift mit Umlauten 😀

    \tIndented code with a tab.

    A paragraph with [a reference][ref], a note[^n] and $\\gdef\\a{1}$ then $\\a$.

    | Spalte | Formel |
    | --- | --- |
    | eins | $x^2$ |
    | zwei | `$y$` |

    $\\gdef\\a{2}$ and again $\\a$, with $x^2$ once more.

    ```mermaid
    graph TD; A-->B
    ```

    - item with ä
    \t- nested with tab

    [ref]: https://example.com "Titel"

    [^n]: The footnote with *emphasis*.

    ```swift
    let open = "this fence is never closed"

    """

/// Text the random edits insert: structure-changing as well as plain.
private let snippets = [
    "x", " word", "\n\n", "\n", "```", "~~~\n", "|", "| a | b |\n| - | - |\n", "[^n]", "[ref]", "[ref]: https://other.example\n",
    "$x^2$", "$$\n\\frac{1}{2}\n$$\n", "\t", "ä€😀", "\r\n", "# ", "---\n", "> ", "- ", "1. ", "*", "\\", "$\\gdef\\a{3}$",
    "<div>\n", "[^m]: another note\n",
]

enum LineEndingVariant: String, CaseIterable, Sendable {
    case lf, crlf, bomLF, bomCRLF

    func apply(_ text: String) -> String {
        let crlf = text.replacingOccurrences(of: "\n", with: "\r\n")
        switch self {
        case .lf: return text
        case .crlf: return crlf
        case .bomLF: return "\u{FEFF}" + text
        case .bomCRLF: return "\u{FEFF}" + crlf
        }
    }
}

private struct Harness {
    let session: MarkdownSession
    let math = SwiftMathMLProvider()
    let options: SemanticOptions
    let counters = EngineCounters()

    init(options: SemanticOptions) {
        self.options = options
        session = MarkdownSession(
            options: options, providers: [math, DiagramDouble()], mathContext: math, counters: counters)
    }

    /// Compares the session's current snapshot and plan with a clean reading.
    func expectParity(_ context: String, sourceLocation: SourceLocation = #_sourceLocation) async throws {
        let snapshot = try #require(await session.snapshot, sourceLocation: sourceLocation)
        let plan = try #require(await session.plan, sourceLocation: sourceLocation)
        let parameters = await session.parameters
        let clean = try DocumentSnapshot.read(
            snapshot.source, revision: snapshot.revision, profile: session.profile, options: options)
        let cleanPlan = ArtifactPlan.make(clean, providers: [math, DiagramDouble()], parameters: parameters, mathContext: math)

        #expect(snapshot.source.bytes == clean.source.bytes, "\(context): bytes", sourceLocation: sourceLocation)
        #expect(snapshot.semantic == clean.semantic, "\(context): semantic model", sourceLocation: sourceLocation)
        let detail: SemanticTrace.Detail = [.spans, .source]
        #expect(
            SemanticTrace.render(snapshot, detail: detail) == SemanticTrace.render(clean, detail: detail),
            "\(context): trace", sourceLocation: sourceLocation)
        #expect(
            snapshot.blocks.map(\.contentDigest) == clean.blocks.map(\.contentDigest), "\(context): digests",
            sourceLocation: sourceLocation)
        #expect(
            snapshot.blocks.map { "\($0.kind) \($0.span) \($0.lineCount) \($0.occurrenceCount)" }
                == clean.blocks.map { "\($0.kind) \($0.span) \($0.lineCount) \($0.occurrenceCount)" },
            "\(context): block descriptors", sourceLocation: sourceLocation)
        #expect(
            snapshot.diagnostics.map { "\($0.code) \(String(describing: $0.span))" }
                == clean.diagnostics.map { "\($0.code) \(String(describing: $0.span))" },
            "\(context): diagnostics", sourceLocation: sourceLocation)
        #expect(
            snapshot.occurrences.map { plan.keys[$0.id] } == clean.occurrences.map { cleanPlan.keys[$0.id] },
            "\(context): render keys", sourceLocation: sourceLocation)
        #expect(
            snapshot.frontMatter?.fields == clean.frontMatter?.fields, "\(context): front matter",
            sourceLocation: sourceLocation)
    }

    /// One random edit at scalar boundaries; deletions and insertions alike.
    func randomEdit(_ random: inout SplitMix64) async throws -> BlockDelta {
        let snapshot = try #require(await session.snapshot)
        let source = snapshot.source
        func boundary(_ offset: Int) -> Int {
            var offset = min(max(0, offset), source.bytes.count)
            while !source.isScalarBoundary(offset) { offset -= 1 }
            return offset
        }
        let lower = boundary(Int.random(in: 0...source.bytes.count, using: &random))
        let length = Int.random(in: 0...3, using: &random) == 0 ? Int.random(in: 0...40, using: &random) : 0
        let upper = max(lower, boundary(lower + length))
        let replacement = Int.random(in: 0...4, using: &random) == 0 ? "" : snippets.randomElement(using: &random)!
        return try await session.apply(
            SourceEdit(base: snapshot.revision, range: lower..<upper, replacement: replacement))
    }
}

@Suite struct IncrementalParityTests {
    @Test(arguments: LineEndingVariant.allCases)
    func randomEditsMatchACleanParse(_ variant: LineEndingVariant) async throws {
        for options in [SemanticOptions.standard, .publication] {
            let harness = Harness(options: options)
            let front = options.frontMatter ? "---\ntitle: Probe\nlang: de\n---\n" : ""
            try await harness.session.open(SourceText(variant.apply(front + mixedDocument)))
            try await harness.expectParity("\(variant) open")
            var random = SplitMix64(state: 0x11 &+ UInt64(LineEndingVariant.allCases.firstIndex(of: variant)!))
            var blocks = 0
            for step in 0..<60 {
                let delta = try await harness.randomEdit(&random)
                #expect(delta.fullParse)
                blocks += delta.inserted.count + delta.changed.count + delta.unchanged.count
                try await harness.expectParity("\(variant) \(options.identity) step \(step)")
            }
            let reused = harness.counters.count(.blockDigestReused)
            #expect(harness.counters.count(.parse) == 61, "every revision is still one full parse")
            #expect(reused > 0 && reused <= blocks)
            print("parity \(variant) \(options.identity): 60 edits, \(reused) of \(blocks) block digests reused")
        }
    }

    @Test func structuralEditsDuplicatesAndUndoMatchACleanParseAndKeepIdentities() async throws {
        let harness = Harness(options: .standard)
        let text = "## A\n\nSame paragraph.\n\n## B\n\nSame paragraph.\n\n## C\n\nOther $x^2$.\n"
        try await harness.session.open(SourceText(LineEndingVariant.crlf.apply(text)))
        let first = try #require(await harness.session.snapshot)
        let ids = first.blocks.map(\.id)

        // Section move with equal paragraphs, then its undo.
        try await harness.session.apply(.move([ids[2], ids[3]], before: ids[0]), base: first.revision)
        try await harness.expectParity("move")
        let moved = try #require(await harness.session.snapshot)
        #expect(moved.blocks.map(\.id) == [ids[2], ids[3], ids[0], ids[1], ids[4], ids[5]])
        try await harness.session.apply(.move([ids[2], ids[3]], before: ids[4]), base: moved.revision)
        try await harness.expectParity("undo move")
        #expect(try #require(await harness.session.snapshot).blocks.map(\.id) == ids)

        // Duplicate a paragraph, then undo it by deleting the copy.
        let before = try #require(await harness.session.snapshot)
        let delta = try await harness.session.apply(.duplicate([ids[1]]), base: before.revision)
        try await harness.expectParity("duplicate")
        #expect(delta.inserted.count == 1 && delta.changed.isEmpty)
        let duplicated = try #require(await harness.session.snapshot)
        try await harness.session.apply(.delete(delta.inserted), base: duplicated.revision)
        try await harness.expectParity("undo duplicate")
        #expect(try #require(await harness.session.snapshot).blocks.map(\.id) == ids)

        // A byte edit and its inverse bring back every identity.
        let current = try #require(await harness.session.snapshot)
        let span = current.blocks[5].span
        try await harness.session.apply(
            SourceEdit(base: current.revision, range: span.lowerBound..<span.lowerBound, replacement: "Changed "))
        try await harness.expectParity("text edit")
        let edited = try #require(await harness.session.snapshot)
        try await harness.session.apply(
            SourceEdit(
                base: edited.revision, range: span.lowerBound..<(span.lowerBound + 8), replacement: ""))
        try await harness.expectParity("undo text edit")
        let restored = try #require(await harness.session.snapshot)
        #expect(restored.blocks.map(\.id) == ids)
        #expect(restored.blocks.map(\.contentDigest) == first.blocks.map(\.contentDigest))
    }

    @Test func distantReferenceChangeReachesTheSemanticModel() async throws {
        let harness = Harness(options: .standard)
        let filler = (1...40).map { "Paragraph \($0)." }.joined(separator: "\n\n")
        let text = "See [the site][s].\n\n\(filler)\n\n[s]: https://one.example\n"
        try await harness.session.open(SourceText(text))
        let before = try #require(await harness.session.snapshot)
        let at = try #require(text.range(of: "one"))
        let offset = text.utf8.distance(from: text.utf8.startIndex, to: at.lowerBound)
        let delta = try await harness.session.apply(
            SourceEdit(base: before.revision, range: offset..<(offset + 3), replacement: "two"))
        try await harness.expectParity("reference")
        let after = try #require(await harness.session.snapshot)
        // The definition belongs to no block. The first paragraph keeps its
        // bytes, digest and identity, but its link resolves elsewhere now.
        #expect(delta.changed == [before.blocks[0].id])
        #expect(delta.unchanged.count == before.blocks.count - 1)
        #expect(after.blocks[0].contentDigest == before.blocks[0].contentDigest)
        #expect(after.semantic != before.semantic)
    }

    @Test func distantMacroRedefinitionChangesTheBlockThatUsesIt() async throws {
        let harness = Harness(options: .standard)
        let text = "Define $\\gdef\\a{1}$.\n\nPlain text.\n\nUse $\\a$.\n"
        try await harness.session.open(SourceText(text))
        let before = try #require(await harness.session.snapshot)
        let offset = text.utf8.distance(from: text.utf8.startIndex, to: try #require(text.range(of: "{1}")).lowerBound)
        let delta = try await harness.session.apply(
            SourceEdit(base: before.revision, range: (offset + 1)..<(offset + 2), replacement: "5"))
        try await harness.expectParity("macro")
        #expect(delta.changed == [before.blocks[0].id, before.blocks[2].id])
        #expect(delta.unchanged == [before.blocks[1].id])
    }

    @Test func widthChangeCancellationStaleDeliveryAndFrozenBuildsStayTruthful() async throws {
        let harness = Harness(options: .standard)
        let text = "First $a$.\n\n```mermaid\ngraph TD; A-->B\n```\n\nLast $b$.\n"
        try await harness.session.open(SourceText(text))
        let first = try #require(await harness.session.snapshot)
        let frozen = try #require(await harness.session.freeze())
        let parses = harness.counters.count(.parse)

        // Width only: no grammar work, no digest work, only width-dependent artwork.
        let redraw = await harness.session.setParameters(RenderParameters(width: 300))
        #expect(harness.counters.count(.parse) == parses)
        #expect(redraw.count == 1)
        try await harness.expectParity("width")

        // Tickets: one for the block that changes, one for a block that stays.
        let edited = try #require(first.occurrences.first { $0.payload == "a" })
        let kept = try #require(first.occurrences.first { $0.payload == "b" })
        let cancelledTicket = try #require(await harness.session.requestRender(edited.id))
        let keptTicket = try #require(await harness.session.requestRender(kept.id))
        let span = first.blocks[0].span
        let delta = try await harness.session.apply(
            SourceEdit(base: first.revision, range: (span.lowerBound + 7)..<(span.lowerBound + 8), replacement: "c"))
        try await harness.expectParity("edit with tickets")
        #expect(delta.cancelledRequests.map(\.request) == [cancelledTicket.request])
        #expect(harness.counters.count(.blockDigestReused) == 2)

        // The cancelled ticket's late result is refused; the carried one is accepted.
        let late = await harness.session.run(cancelledTicket, providers: [harness.math])
        if case .accepted = await harness.session.deliver(late, for: cancelledTicket) {
            Issue.record("a cancelled ticket was accepted")
        }
        let carried = await harness.session.run(keptTicket, providers: [harness.math])
        guard case .accepted = await harness.session.deliver(carried, for: keptTicket) else {
            Issue.record("the carried ticket was refused")
            return
        }

        // The frozen revision still reads exactly as a clean parse of its bytes.
        let clean = try DocumentSnapshot.read(frozen.source, revision: frozen.revision, profile: harness.session.profile)
        #expect(frozen.blocks.map(\.contentDigest) == clean.blocks.map(\.contentDigest))
        #expect(frozen.semantic == clean.semantic)
        #expect(frozen.source.sha256 == ContentDigest.sha256Hex(Array(text.utf8)))
    }
}
