// SPDX-License-Identifier: Apache-2.0
import MarkdownSemantics
import SwiftGFM
import SwiftMD
import SwiftUIMDCore
import Testing

/// Parity gate for hosts that move from per-path parsing to one snapshot
/// per revision: what each path parsed itself before, compared with what it
/// reads from the snapshot afterwards.
@Suite struct ReaderPathParityTests {
    /// Swift-MD's `SemanticDocument.Options()` defaults as engine options.
    static let swiftMDOptions = SemanticOptions(mathLanguages: ["math"], diagramLanguages: ["mermaid"])

    static let corpus: [(String, String)] = [
        ("pilot", String(decoding: Pilot.bytes, as: UTF8.self)),
        (
            "tables-and-math",
            "| a | b |\n|---|---|\n| $x^2$ | `$y$` |\n\nInline $\\frac{1}{2}$ and display:\n\n$$\nE = mc^2\n$$\n"
        ),
        ("footnotes", "Text with a note.[^1]\n\n[^1]: The note, with *emphasis*.\n"),
        ("raw-html", "<div class=\"x\">block</div>\n\nA <span>span</span> and <script>x</script>.\n"),
        ("fences", "```mermaid\ngraph TD; A-->B\n```\n\n```plantuml\nA -> B\n```\n\n```math\na+b\n```\n"),
        ("crlf", "# Title\r\n\r\n- one\r\n- two $z$\r\n"),
        ("references", "See [the site][s] and ![img](a.png \"t\").\n\n[s]: https://example.com\n"),
    ]

    @Test(arguments: corpus.map(\.0))
    func continuousAndExportReadTheSnapshotUnchanged(_ name: String) throws {
        let text = try #require(Self.corpus.first { $0.0 == name }?.1)
        let snapshot = try DocumentSnapshot.read(
            SourceText(text), revision: DocumentRevision(1), profile: .viewMarkdownV1, options: Self.swiftMDOptions)
        // The snapshot parses LF text (BOM and CRLF are normalized and mapped
        // back through SourceText), so its parser offsets equal those of a
        // path that parsed the normalized text itself.
        let before = try SemanticDocument(markdown: snapshot.source.parserText)
        #expect(snapshot.semantic == before)
        if text.contains("\r\n") {
            #expect(try SemanticDocument(markdown: text) != snapshot.semantic, "CRLF ranges move to parser offsets")
        } else {
            #expect(try SemanticDocument(markdown: text) == snapshot.semantic)
        }
    }

    @Test(arguments: corpus.map(\.0))
    func nativePreparationReadsTheSnapshot(_ name: String) throws {
        let text = try #require(Self.corpus.first { $0.0 == name }?.1)
        let before = try MarkdownPreparer().prepare(text, mathRecognition: .enabledIncludingTableCells)
        let snapshot = try DocumentSnapshot.read(
            SourceText(text), revision: DocumentRevision(1), profile: .viewMarkdownV1, options: Self.swiftMDOptions)
        let after = try MarkdownPreparer().prepare(parsed: snapshot.parse)
        // Content keys name the parse configuration, so they differ by
        // design; compare what each block displays instead.
        let keysBefore = before.blocks.map { BlockDisplayProjection.preview($0, before.configuration) }
        let keysAfter = after.blocks.map { BlockDisplayProjection.preview($0, after.configuration) }
        // The one intended difference: the snapshot profile parses footnotes,
        // which the native path's GFM configuration showed as literal text.
        let differing = zip(keysBefore, keysAfter).enumerated().filter { $0.element.0 != $0.element.1 }.map(\.offset)
        #expect(keysBefore.count == keysAfter.count)
        for index in differing {
            #expect(keysBefore[index].contains("[^"), "\(name) block \(index): \(keysBefore[index])")
            #expect(keysAfter[index].contains("Footnote"), "\(name) block \(index): \(keysAfter[index])")
        }
        #expect(after.mathRecognition == before.mathRecognition)
    }
}
