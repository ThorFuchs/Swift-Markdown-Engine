// SPDX-License-Identifier: Apache-2.0
import MarkdownSemantics
import MarkdownSession
import Testing

/// Chunked input through a session: every cut position, byte by byte and
/// with batched previews, compared after finish with one fresh full parse.
/// Each preview is compared with a fresh parse of the same prefix.
///
/// Where Swift-GFM is involved: every preview and the final read go through
/// `DocumentSnapshot.read` → `MarkdownParseProfile.parse` →
/// `MarkdownEngine.parseRecognizingMath`, which hands one complete buffer to
/// a new parser (`swiftgfm_math_parse`). No test here feeds two chunks to
/// one parser instance; the engine never does.
@Suite struct ChunkedInputTests {
    /// Setext heading, table, list, fence, inline and display math, a
    /// footnote, multi-byte scalars and a link definition after its use.
    static let document = """
        Über Licht 🧪
        ===========

        First $x^2$ and [late][ref].[^n] Tab\there.

        | Größe | Wert |
        | --- | --- |
        | α | $\\beta$ |

        - one
        - zwei „ä“
          1. nested

        ```swift
        let x = "$y$"
        ```

        $$
        \\frac{1}{2}
        $$

        Setext two
        ----------

        [^n]: Note.
        [ref]: https://example.org/late

        """

    static var variants: [(String, [UInt8])] {
        let lf = Array(document.utf8)
        var crlf: [UInt8] = []
        for byte in lf {
            if byte == 0x0A { crlf.append(0x0D) }
            crlf.append(byte)
        }
        return [("LF", lf), ("CRLF", crlf), ("BOM+CRLF", [0xEF, 0xBB, 0xBF] + crlf)]
    }

    static func fresh(_ bytes: [UInt8], provisional: Bool = false) throws -> DocumentSnapshot {
        try DocumentSnapshot.read(
            SourceText(bytes: bytes), revision: DocumentRevision(1), profile: .viewMarkdownV1,
            provisional: provisional)
    }

    static func expectSame(_ streamed: DocumentSnapshot, _ fresh: DocumentSnapshot, _ context: String) {
        #expect(streamed.source.bytes == fresh.source.bytes, "\(context): bytes")
        #expect(streamed.parse == fresh.parse, "\(context): AST")
        #expect(
            SemanticTrace.render(streamed, detail: [.spans, .source])
                == SemanticTrace.render(fresh, detail: [.spans, .source]), "\(context): trace")
        #expect(streamed.diagnostics == fresh.diagnostics, "\(context): diagnostics")
        #expect(streamed.isProvisional == fresh.isProvisional, "\(context): provisional")
    }

    /// Streams `chunks` and returns the confirmed snapshot; checks every preview.
    static func stream(_ chunks: [[UInt8]], updates: StreamUpdates = .everyChunk, context: String) async throws
        -> DocumentSnapshot
    {
        let session = MarkdownSession(streamUpdates: updates)
        await session.beginStream()
        for chunk in chunks {
            guard try await session.append(chunk) != nil else { continue }
            let preview = try #require(await session.freeze())
            expectSame(preview, try fresh(preview.source.bytes, provisional: true), "\(context) preview")
        }
        try await session.finish()
        return try #require(await session.freeze())
    }

    @Test(arguments: variants.map(\.0))
    func everySingleCutMatchesAFreshParse(_ name: String) async throws {
        let bytes = try #require(Self.variants.first { $0.0 == name }?.1)
        let expected = try Self.fresh(bytes)
        for cut in 0...bytes.count {
            let streamed = try await Self.stream(
                [Array(bytes[..<cut]), Array(bytes[cut...])], context: "\(name) cut \(cut)")
            Self.expectSame(streamed, expected, "\(name) cut \(cut)")
        }
    }

    @Test(arguments: variants.map(\.0))
    func byteByByteAndBatchedMatchAFreshParse(_ name: String) async throws {
        let bytes = try #require(Self.variants.first { $0.0 == name }?.1)
        let expected = try Self.fresh(bytes)
        let bytewise = bytes.map { [$0] }
        Self.expectSame(try await Self.stream(bytewise, context: "\(name) bytes"), expected, "\(name) bytes")
        Self.expectSame(
            try await Self.stream(bytewise, updates: .batched(growth: 1), context: "\(name) batched"), expected,
            "\(name) batched")
    }

    @Test func batchedPreviewsBoundTheParsedBytes() async throws {
        let bytes = Array(syntheticBook(bytes: 64 * 1024).utf8)
        for (updates, limit) in [(StreamUpdates.everyChunk, Int.max), (.batched(growth: 1), 3 * bytes.count)] {
            let counters = EngineCounters()
            let session = MarkdownSession(counters: counters, streamUpdates: updates)
            await session.beginStream()
            var parsedBytes = 0
            var first: Int?
            for start in stride(from: 0, to: bytes.count, by: 1024) {
                let chunk = Array(bytes[start..<min(start + 1024, bytes.count)])
                if try await session.append(chunk) != nil {
                    parsedBytes += try #require(await session.freeze()).source.bytes.count
                    first = first ?? start
                }
            }
            try await session.finish()
            parsedBytes += bytes.count
            #expect(first == 0, "the first chunk gives a preview")
            #expect(parsedBytes <= limit)
            let chunks = (bytes.count + 1023) / 1024
            if updates == .everyChunk {
                #expect(counters.count(.parse) == chunks + 1)
            } else {
                // Previews at 1, 2, 4, … KiB, then finish.
                var expected = 1
                var read = 1024
                for end in stride(from: 2048, through: chunks * 1024, by: 1024)
                where min(end, bytes.count) - read >= read {
                    read = min(end, bytes.count)
                    expected += 1
                }
                #expect(counters.count(.parse) == expected + 1)
            }
            Self.expectSame(try #require(await session.freeze()), try Self.fresh(bytes), "\(updates)")
        }
    }

    @Test func emptyMalformedAndUnfinishedInputs() async throws {
        // Empty.
        Self.expectSame(try await Self.stream([], context: "empty"), try Self.fresh([]), "empty")

        // A byte that can never start a scalar fails at its offset.
        let malformed = MarkdownSession()
        await malformed.beginStream()
        await #expect(throws: SessionError.invalidUTF8(offset: 1)) { try await malformed.append([0x41, 0xFF]) }

        // A truncated scalar fails at finish, at its offset.
        let truncated = MarkdownSession()
        await truncated.beginStream()
        #expect(try await truncated.append([0xE2, 0x82]) == nil)
        await #expect(throws: SessionError.invalidUTF8(offset: 0)) { try await truncated.finish() }
    }

    @Test(arguments: [
        ("unclosed display", "Before\n\n$$\nx + 1\n"),
        ("open fence", "```\ncode $x$\n"),
        ("unclosed inline", "Price $5 and $x$ and $y\n"),
    ])
    func recoveryAfterFinishMatchesAFreshParse(_ name: String, _ text: String) async throws {
        let bytes = Array(text.utf8)
        let expected = try Self.fresh(bytes)
        for cut in 0...bytes.count {
            let streamed = try await Self.stream(
                [Array(bytes[..<cut]), Array(bytes[cut...])], context: "\(name) cut \(cut)")
            Self.expectSame(streamed, expected, "\(name) cut \(cut)")
        }
        if name == "unclosed display" {
            #expect(expected.diagnostics.contains { $0.code.contains("unclosed") }, "\(expected.diagnostics)")
        }
    }
}
