// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftMD
import SwiftMDTestSupport
import Testing

@testable import SwiftMDTypst

private func write(
    _ markdown: String, artifacts: ArtifactStore = .empty, macros: [String: String] = [:],
    preamble: String? = nil, math: TypstWriter.MathRenderer?
) throws -> WriterOutput<TypstDocument> {
    try TypstWriter(math: math, macros: macros, preamble: preamble)
        .write(try SemanticDocument(markdown: markdown), artifacts: artifacts)
}

private struct RendererFailure: LocalizedError {
    var errorDescription: String? { "Undefined control sequence \\foo" }
}

/// The rules of Swift-Math-Engine's `TypstFontPreset.computerModern`, whose fonts Typst has built in.
private let computerModern = """
    #set text(font: "New Computer Modern")
    #show heading: set text(font: "New Computer Modern")
    #show raw: set text(font: "DejaVu Sans Mono")
    #show math.equation: set text(font: "New Computer Modern Math")
    """

@Test func theConverterAPIWritesWhatItDidBefore() throws {
    let converter: TypstWriter.MathConverter = { tex, display in display ? "sum \(tex)" : tex }
    let markdown = "$a$\n\n$$\nb\n$$\n"
    let old = try TypstWriter(mathConverter: converter).write(try SemanticDocument(markdown: markdown))
    #expect(old.value.body == "$a$\n\n$ sum b $\n")
    #expect(old.value.preamble.isEmpty)
    #expect(old.value.source == TypstDocument.prelude + "\n" + old.value.body)
    #expect(old.diagnostics.isEmpty)
}

@Test func aDisplayTagBecomesTheEquationNumber() throws {
    let output = try write("$$\nx = 1 \\tag{3}\n$$\n\n$$\ny\n$$\n") { request in
        TypstMath(body: request.tex.hasPrefix("x") ? "x = 1" : "y", tag: request.tex.hasPrefix("x") ? "(3)" : nil)
    }
    #expect(output.value.body == "#math.equation(block: true, numbering: _ => \"(3)\", $ x = 1 $)\n\n$ y $\n")
    #expect(output.diagnostics.isEmpty)

    let escaped = try write("$$\nx\n$$\n") { _ in TypstMath(body: "x", tag: #"(a"b\c#d)"#) }
    #expect(escaped.value.body.contains(#"numbering: _ => "(a\"b\\c#d)", $ x $)"#))
}

@Test func anInlineTagIsLeftOutAndReported() throws {
    let output = try write("Text $x \\tag{1}$.\n") { _ in TypstMath(body: "x", tag: "(1)") }
    #expect(output.value.body == "Text $x$.\n")
    #expect(output.diagnostics.map(\.code) == [.mathApproximated])
    #expect(output.diagnostics.first?.message.contains("(1)") == true)
    #expect(output.diagnostics.first?.byteRange != nil)
}

@Test func anApproximationIsReportedWithItsNotes() throws {
    let markdown = "# Title\n\n$$\n\\mathbb{x}\n$$\n"
    let output = try write(markdown) { _ in
        TypstMath(body: "bb(x)", isExact: false, notes: ["\\mathbb is drawn with Typst's bb()"])
    }
    #expect(output.value.body.contains("$ bb(x) $"))
    let diagnostic = try #require(output.diagnostics.first)
    #expect(output.diagnostics.count == 1)
    #expect(diagnostic.code == .mathApproximated)
    #expect(diagnostic.message.contains("\\mathbb is drawn with Typst's bb()"))
    let range = try #require(diagnostic.byteRange)
    #expect(range.lowerBound == 9)
}

@Test func aFailingRendererFallsBackAndReportsWhy() throws {
    var artifacts = ArtifactStore()
    artifacts.add(
        Artifact(data: TestSupport.svg, format: .svg, size: ArtifactSize(width: 20, height: 10)),
        for: .math(tex: "\\foo", display: true))
    let output = try write("$$\n\\foo\n$$\n\n$\\bar$\n", artifacts: artifacts) { _ in throw RendererFailure() }
    #expect(
        output.value.body.contains(
            "#figure(kind: \"md-math\", supplement: none, numbering: none, outlined: false, md-image(\"assets/image-0001.svg\", 20.00pt, \"math\"))"
        ))
    #expect(output.value.body.contains("#raw(\"$\\\\bar$\")"))
    #expect(output.diagnostics.map(\.code) == [.mathConversionFailed, .mathConversionFailed, .fallback])
    #expect(output.diagnostics.compactMap(\.fallback) == [.mathAsSource])
    #expect(output.diagnostics[0].message.contains("Undefined control sequence \\foo"))
}

@Test func macrosFollowTheFormulasInDocumentOrder() throws {
    let markdown = """
        First $a$, a note[^n] and then $c$.

        $$
        d
        $$

        [^n]: Inside $b$.
        """
    // Each formula sees the macros so far and defines one named after its TeX.
    let output = try write(markdown, macros: ["start": "1"]) { request in
        var macros = request.macros
        macros[request.tex] = "1"
        return TypstMath(body: ([request.tex] + request.macros.keys.sorted()).joined(separator: " "), macros: macros)
    }
    let body = output.value.body
    #expect(body.contains("$a start$"))
    #expect(body.contains("#footnote[Inside $b a start$.]"))
    #expect(body.contains("$c a b start$"))
    #expect(body.contains("$ d a b c start $"))

    // nil keeps the macros, a throw leaves them unchanged.
    let kept = try write("$a$ $b$ $c$\n") { request in
        switch request.tex {
        case "a": return TypstMath(body: "a", macros: ["m": "1"])
        case "b": throw RendererFailure()
        default: return TypstMath(body: request.macros.keys.sorted().joined())
        }
    }
    #expect(kept.value.body.contains("$m$"))
}

@Test func thePreambleComesBeforeThePrelude() throws {
    let output = try write("Text\n", preamble: computerModern, math: nil)
    #expect(output.value.preamble == computerModern)
    #expect(output.value.source == computerModern + "\n" + TypstDocument.prelude + "\nText\n")
}

@Test func numberedEquationsCompileWithAPreamble() throws {
    let markdown = "Inline $x^2$ and a display:\n\n$$\n\\sum_{i=1}^n i \\tag{3}\n$$\n"
    let output = try write(markdown, preamble: computerModern) { request in
        request.display ? TypstMath(body: "sum_(i=1)^n i", tag: "(3)") : TypstMath(body: "x^2")
    }
    #expect(output.diagnostics.isEmpty)
    guard let text = try TestSupport.typstText(output.value.source, files: output.value.files) else { return }
    #expect(text.contains("(3)"), "Typst text lacks the equation number: \(text)")
    #expect(text.contains("Inline"))
}
