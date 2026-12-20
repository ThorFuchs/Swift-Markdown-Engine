// SPDX-License-Identifier: Apache-2.0
import Foundation
import MarkdownCompiler
import MarkdownSemantics
import MarkdownSession
import Testing

/// Same bytes, same profile, same semantic options: the headless read the
/// CLI uses, the compiler, a session that opens the document, a session that
/// streams it byte by byte and a session that reached the bytes by editing
/// must agree on the AST, the trace with original spans, diagnostics,
/// anchors, occurrences, references, footnotes, block order and code
/// literals. Block identities are compared only within one history.
@Suite struct ProfileParityTests {
    /// Swift-MD's projection defaults: math fences and Mermaid only.
    static let mathAndMermaid = SemanticOptions(mathLanguages: ["math"], diagramLanguages: ["mermaid"])

    static let optionSets: [(String, SemanticOptions)] = [
        ("math+mermaid", mathAndMermaid), ("standard", .standard), ("publication", .publication),
    ]

    static let yamlHead = "---\ntitle: Über Licht\nlang: de\n---\n\n"

    static var corpus: [(String, [UInt8])] {
        Pilot.variants.map { ("pilot \($0.name)", $0.bytes) } + [
            (
                "unicode, tabs, equal paragraphs",
                Array(
                    ("# Größe 🧪 und Maß\n\n\tcode\twith tab\n\nSame paragraph $x^2$.\n\nSame paragraph $x^2$.\n\n"
                        + "- item\twith tab\n- „ä“ $\\alpha$ 👩‍🔬\n\n> Same paragraph $x^2$.\n").utf8)
            ),
            ("YAML head + pilot", Array(yamlHead.utf8) + Pilot.bytes),
        ]
    }

    struct Reading {
        let path: String
        let snapshot: DocumentSnapshot
    }

    /// Every path over the same bytes and options.
    static func readings(_ bytes: [UInt8], options: SemanticOptions) async throws -> [Reading] {
        let source = try SourceText(bytes: bytes)
        let headless = try DocumentSnapshot.read(
            source, revision: DocumentRevision(1), profile: .viewMarkdownV1, options: options)
        let compiled = try await Compiler.build(CompilationRequest(source: source, options: options)).snapshot

        let opened = MarkdownSession(options: options)
        try await opened.open(source)

        let streamed = MarkdownSession(options: options)
        await streamed.beginStream()
        for byte in bytes { try await streamed.append([byte]) }
        try await streamed.finish()

        // Another history: open different bytes, then replace them.
        let edited = MarkdownSession(options: options)
        try await edited.open(SourceText("Draft\n\nSame paragraph $x^2$.\n"))
        let draft = try #require(await edited.freeze())
        try await edited.apply(
            SourceEdit(
                base: draft.revision, range: 0..<draft.source.bytes.count,
                replacement: String(decoding: bytes, as: UTF8.self)))

        return [
            Reading(path: "headless (CLI)", snapshot: headless),
            Reading(path: "compiler", snapshot: compiled),
            Reading(path: "session open", snapshot: try #require(await opened.freeze())),
            Reading(path: "session stream", snapshot: try #require(await streamed.freeze())),
            Reading(path: "session edit", snapshot: try #require(await edited.freeze())),
        ]
    }

    @Test(arguments: optionSets.map(\.0))
    func everyPathReadsTheSameMeaning(_ name: String) async throws {
        let options = try #require(Self.optionSets.first { $0.0 == name }?.1)
        for (input, bytes) in Self.corpus {
            let readings = try await Self.readings(bytes, options: options)
            let reference = readings[0].snapshot
            #expect(reference.options == options, "effective options \(reference.options.identity)")
            let trace = SemanticTrace.render(reference, detail: [.spans, .source])
            for reading in readings.dropFirst() {
                let other = reading.snapshot
                let context = "\(input) · \(name) · \(reading.path)"
                #expect(other.source.bytes == bytes, "\(context): bytes")
                #expect(other.parse == reference.parse, "\(context): AST")
                #expect(other.semantic == reference.semantic, "\(context): references, footnotes, headings")
                #expect(SemanticTrace.render(other, detail: [.spans, .source]) == trace, "\(context): trace")
                #expect(other.diagnostics == reference.diagnostics, "\(context): diagnostics")
                #expect(other.occurrences.map(\.span) == reference.occurrences.map(\.span), "\(context): spans")
                #expect(other.occurrences.map(\.payload) == reference.occurrences.map(\.payload), "\(context): literals")
                #expect(!other.isProvisional, "\(context): confirmed")
            }
            // Identities: a fresh read and a fresh open agree; another history
            // keeps its own unique identities and is not compared with them.
            #expect(readings[2].snapshot.blocks.map(\.id) == reference.blocks.map(\.id), "\(input): open IDs")
            let edited = readings[4].snapshot.blocks.map(\.id)
            #expect(Set(edited).count == edited.count, "\(input): edit history IDs unique")
        }
    }

    @Test(arguments: optionSets.map(\.0))
    func pilotFormulasKeepTheirOriginalSpans(_ name: String) async throws {
        let options = try #require(Self.optionSets.first { $0.0 == name }?.1)
        for reading in try await Self.readings(Pilot.bytes, options: options) {
            let inline = reading.snapshot.occurrences.filter { $0.kind == .inlineMath }
            #expect(inline.map(\.span) == [21..<26, 38..<43], "\(reading.path)")
            for span in inline.compactMap(\.span) {
                #expect(Array(Pilot.bytes[span]) == Array("$x^2$".utf8))
            }
            let literal = reading.snapshot.occurrences.first { $0.kind == .code(language: "text") }
            #expect(literal?.payload.contains("$x^2$ stays literal.") == true, "\(reading.path): code literal")
            let anchors = reading.snapshot.semantic.headings.map(\.anchor)
            #expect(anchors == ["über-licht", "notes"], "\(reading.path)")
        }
    }

    /// The intended differences between option sets, on the YAML head + pilot.
    @Test func optionSetsDifferOnlyWhereIntended() async throws {
        let bytes = Array(Self.yamlHead.utf8) + Pilot.bytes
        var summary: [String: (blocks: Int, plantUML: String, frontMatter: Bool)] = [:]
        for (name, options) in Self.optionSets {
            let snapshot = try DocumentSnapshot.read(
                SourceText(bytes: bytes), revision: DocumentRevision(1), profile: .viewMarkdownV1, options: options)
            let fence = try #require(
                snapshot.occurrences.first { $0.payload.contains("Alice -> Bob") })
            summary[name] = (snapshot.blocks.count, fence.kind.name, snapshot.frontMatter != nil)
            // Mermaid is a diagram under every set.
            #expect(snapshot.occurrences.contains { $0.kind == .diagram(language: "mermaid") }, "\(name)")
        }
        #expect(summary["publication"]! == (9, "diagram.plantuml", true))
        #expect(summary["standard"]! == (11, "diagram.plantuml", false))
        #expect(summary["math+mermaid"]! == (11, "code.plantuml", false))
    }
}
