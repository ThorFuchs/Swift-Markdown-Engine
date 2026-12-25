// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftMD
import SwiftMDTestSupport
import Testing

@testable import SwiftMDTypst

private func write(
    _ markdown: String, artifacts: ArtifactStore = .empty,
    math: TypstWriter.MathConverter? = nil
) throws -> WriterOutput<TypstDocument> {
    try TypstWriter(mathConverter: math).write(try SemanticDocument(markdown: markdown), artifacts: artifacts)
}

/// The compiled text of a document, or nil when Typst is not installed.
private func compiled(_ output: WriterOutput<TypstDocument>) throws -> String? {
    try TestSupport.typstText(output.value.source, files: output.value.files)
}

@Test func markdownTextNeverBecomesTypstSyntax() throws {
    let tricky =
        #"Use #let x = 1, $y$ is \not math, a*b*c_d_ `x` <tag> @ref ~ 'q' "dq" -- --- -5 ... https://x.org // no comment /* nor this"#
    // Escape every ASCII punctuation character, so Markdown reads all of it as text.
    let escaped = tricky.map { $0.isASCII && ($0.isPunctuation || $0.isSymbol) ? "\\\($0)" : String($0) }.joined()
    let markdown = "# Escape\n\n\(escaped)\n\n1\\. not a list\n\n\\- not a list either\n\n\\= nor a heading\n"
    let output = try write(markdown)
    let body = output.value.body
    #expect(body.contains("= Escape <escape>"))
    #expect(body.contains(##"\#let x \= 1, \$y\$ is \\not math"##))
    #expect(body.contains(#"https\:\//x.org \/\/ no comment \/\* nor this"#))
    #expect(output.diagnostics.isEmpty)
    guard let text = try compiled(output) else { return }
    let words = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    #expect(
        words.contains(
            #"Use #let x = 1, $y$ is \not math, a*b*c_d_ `x` <tag> @ref ~ 'q' "dq" -- --- -5 ... https://x.org // no comment /* nor this"#
        ))
    #expect(words.contains("1. not a list - not a list either = nor a heading"))
}

@Test func structureCompiles() throws {
    let markdown = """
        # Bericht

        Text with **strong**, *emphasis*, ~~strike~~, `code` and [a link](https://example.org/one?q=1).\\
        After a break[^n] and again[^n] [up](#bericht) [off](#nowhere) [file](notes.md).

        > [!WARNING]
        > Careful.

        > Quoted
        > - nested

        3) three
        4) four

        - [x] done
        - [ ] open

        | Name | Wert | Flag |
        | :--- | ---: | :---: |
        | Äpfel | 42 | 1. |

        ```swift
        let s = "#set page(fill: red)"
        ```

        ---

        ## Größe 2

        [^n]: The *note*.
        """
    let output = try write(markdown)
    let body = output.value.body
    #expect(body.contains("#heading(level: 2)[Größe 2] #label(\"größe-2\")"))
    #expect(body.contains("#footnote[The #emph[note];.]<md:footnote-1>"))
    #expect(body.contains("#footnote(<md:footnote-1>)"))
    #expect(body.contains("#link(label(\"bericht\"))[up]"))
    #expect(body.contains("#md-alert(\"warning\", \"Warning\")[\nCareful.\n]"))
    #expect(body.contains("#enum(start: 3, numbering: \"1)\", tight: true,"))
    #expect(body.contains("[#md-task(true) done]") && body.contains("[#md-task(false) open]"))
    #expect(body.contains("align: (left, right, center),"))
    #expect(body.contains("table.header([Name], [Wert], [Flag]),"))
    #expect(body.contains("#raw(\"let s = \\\"#set page(fill: red)\\\"\", block: true, lang: \"swift\")"))
    #expect(output.value.headings.map(\.anchor) == ["bericht", "größe-2"])
    #expect(output.diagnostics.compactMap(\.fallback) == [.linkAsText, .linkAsText])
    guard let text = try compiled(output) else { return }
    for expected in [
        "Bericht", "Warning", "Careful.", "Äpfel", "Größe 2", "The note.", "off (#nowhere)", "file (notes.md)",
    ] {
        #expect(text.contains(expected), "Typst text lacks \(expected): \(text)")
    }
}

/// The theme module of DocumentStyles hands over its values in a state. A block or two boxes this tall need a second
/// page, so the number of pages tells whether the prelude used them.
@Test(arguments: [
    ("> [!NOTE]\n> Text", "alert-note: (block: (height: 900pt), text: (size: 9pt), title: (fill: red))"),
    ("- [x] a\n- [ ] b\n- [ ] c", "task-unchecked: (size: 400pt, paint: red, fill: blue)"),
])
func alertsAndTasksTakeTheValuesOfATheme(markdown: String, entry: String) throws {
    func pages(_ preamble: String?) throws -> Int? {
        let output = try TypstWriter(math: nil, preamble: preamble).write(
            try SemanticDocument(markdown: markdown))
        return try compiled(output)?.filter { $0 == "\u{0C}" }.count
    }
    guard let plain = try pages(nil) else { return }
    #expect(plain == 1)
    #expect(try pages("#state(\"document-styles\", (:)).update((other: 1))") == 1)
    #expect(try #require(try pages("#state(\"document-styles\", (:)).update((\(entry),))")) > 1)
}

@Test func mathUsesTheConverterThenArtifactsThenSource() throws {
    var artifacts = ArtifactStore()
    artifacts.add(
        Artifact(data: TestSupport.svg, format: .svg, size: ArtifactSize(width: 20, height: 10), baseline: 3),
        for: .math(tex: "b", display: false))
    let markdown = "$a$ $b$ $c$\n\n$$\nd\n$$\n"
    let converter: TypstWriter.MathConverter = { tex, display in
        guard tex != "b", tex != "c" else { throw CancellationError() }
        return display ? "sum_(i=1)^n \(tex)" : tex
    }
    let output = try write(markdown, artifacts: artifacts, math: converter)
    let body = output.value.body
    #expect(body.contains("$a$"))
    #expect(body.contains("#box(baseline: 3.00pt, md-image(\"assets/image-0001.svg\", 20.00pt, \"b\"))"))
    #expect(body.contains("#raw(\"$c$\")"))
    #expect(body.contains("$ sum_(i=1)^n d $"))
    #expect(output.value.files.map(\.path) == ["assets/image-0001.svg"])
    #expect(output.diagnostics.compactMap(\.fallback) == [.mathAsSource])
    _ = try compiled(output)
}

@Test func picturesAreFilesAndMissingOnesAreReported() throws {
    var artifacts = ArtifactStore()
    artifacts.add(Artifact(data: TestSupport.png, format: .png), for: .image(destination: "a.png"))
    artifacts.add(Artifact(data: TestSupport.jpeg, format: .jpeg), for: .image(destination: "b.jpg"))
    artifacts.add(
        Artifact(data: TestSupport.svg, format: .svg), for: .diagram(language: "mermaid", source: "graph TD\n"))
    let markdown =
        "![A](a.png) ![B](b.jpg) ![A again](a.png) ![Missing](c.png)\n\n```mermaid\ngraph TD\n```\n\n```mermaid\nA\n```\n\n<div>raw</div>\n"
    let output = try write(markdown, artifacts: artifacts)
    let body = output.value.body
    #expect(
        output.value.files.map(\.path) == ["assets/image-0001.png", "assets/image-0002.jpg", "assets/image-0003.svg"])
    #expect(body.contains("#box(md-image(\"assets/image-0001.png\", 48.00pt, \"A\"))"))
    #expect(body.contains("#box(md-image(\"assets/image-0001.png\", 48.00pt, \"A again\"))"))
    #expect(
        body.contains(
            "#figure(kind: \"md-diagram\", supplement: none, numbering: none, outlined: false, md-image(\"assets/image-0003.svg\", auto, \"mermaid\"))"
        ))
    #expect(body.contains("#emph[\\[Missing\\]]"))
    #expect(body.contains("#raw(\"A\", block: true)"))
    #expect(body.contains("#raw(\"<div>raw</div>\", block: true)"))
    #expect(output.diagnostics.compactMap(\.fallback) == [.imageAsText, .diagramAsSource, .htmlAsText])
    _ = try compiled(output)
}

@Test func controlCharactersAreReplacedAndNestingIsBounded() throws {
    let output = try write("Bell \u{7} here.\n")
    #expect(output.value.body == "Bell \u{FFFD} here.\n")
    #expect(output.diagnostics.map(\.code) == [.invalidCharacter])
    let deep = String(repeating: "> ", count: 100) + "x\n"
    #expect(throws: (any Error).self) { try write(deep) }
}

@Test func blockMarksSurroundTopLevelBlocksAndNotes() throws {
    var writer = TypstWriter(math: nil)
    writer.marksBlocks = true
    let markdown = "# Title\n\nText.[^1]\n\n> Quote\n> more\n\n[^1]: The note.\n"
    let body = try writer.write(try SemanticDocument(markdown: markdown)).value.body
    for index in 0..<3 {
        #expect(body.contains(#"#metadata((block: \#(index), edge: "start"))<md-block>"#))
        #expect(body.contains(#"#metadata((block: \#(index), edge: "end"))<md-block>"#))
    }
    #expect(!body.contains("block: 3,"))
    #expect(body.contains(#"#metadata((footnote: 1, edge: "start"))<md-footnote>"#))
    // A heading still starts its line.
    #expect(body.contains("<md-block>\n\n= Title"))
    // Off by default.
    let plain = try TypstWriter(math: nil).write(try SemanticDocument(markdown: markdown)).value.body
    #expect(!plain.contains("metadata"))
}

@Test func partsStandOnTheirPages() throws {
    let markdown = "A\n\n<!-- page: landscape -->\n\n# B\n\n<!-- page: end -->\n\n<!-- page: index -->\n\nC\n\n<!-- page: end -->\n"
    let document = try SemanticDocument(markdown: markdown)
    var writer = TypstWriter()
    #expect(
        try writer.write(document).value.body
            == "A\n\n#page(flipped: true)[\n= B <b>\n]\n\n#page(columns: 2)[\nC\n]\n")
    writer.pageParts = .pageStyle(chapterLevel: 1)
    writer.marksBlocks = true
    let body = try writer.write(document).value.body
    #expect(body.contains("#page-landscape(chapter: true)[\n#metadata((block: 2, edge: \"start\"))"))
    #expect(body.contains("#page-index[\n#metadata((block: 5, edge: \"start\"))"))
    // A mark of its own would fill a page.
    #expect(!body.contains("block: 1,") && !body.contains("block: 3,"))
}
