// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftMD
import SwiftMDTestSupport
import Testing

@testable import SwiftMDText

private let sample = """
    # Bericht & Plan

    Text mit **fett**, *kursiv*, ~~weg~~, `co_de`, $e^{i\\pi} + 1 = 0$ und [Link](https://example.org/a_b?x=1#frag)
    sowie 100% {Klammern} [eckig] \\Backslash -- ~Tilde~ ^Hut "Zitat".\\
    Neue Zeile[^n] und wieder[^n] [hoch](#bericht--plan) [Datei](notes.md).

    > [!WARNING]
    > Vorsicht.

    3. drei
    4. vier
       - [x] erledigt
       - [ ] offen

    | Name | Wert |
    | :--- | ---: |
    | Äpfel | 42 |

    $$
    \\begin{aligned} a &= b \\\\ c &= d \\end{aligned}
    $$

    $$
    \\input{/etc/passwd}
    $$

    ```swift
    let x = "\\\\end{verbatim}"
    ```

    ---

    [^n]: Die Fußnote mit `code`.
    """

@Test func latexEscapesTextAndKeepsSafeMath() throws {
    let output = try LaTeXWriter().write(try SemanticDocument(markdown: sample))
    let body = output.value.body
    #expect(body.contains("\\phantomsection\\label{md-heading-1}\n\\section*{Bericht \\& Plan}"))
    #expect(body.contains("\\textbf{fett}, \\emph{kursiv}, \\sout{weg}, \\texttt{co\\_de}, \\(e^{i\\pi} + 1 = 0\\)"))
    #expect(body.contains("\\href{https://example.org/a_b?x=1\\#frag}{Link}"))
    #expect(
        body.contains(
            "100\\% \\{Klammern\\} {[}eckig{]} \\textbackslash{}Backslash -{}- \\sout{Tilde} \\textasciicircum{}Hut \\textquotedbl{}Zitat\\textquotedbl{}.\\\\"
        ))
    #expect(body.contains("\\footnote{\\label{md-footnote-1}Die Fußnote mit \\texttt{code}.}"))
    #expect(body.contains("\\textsuperscript{\\ref{md-footnote-1}}"))
    #expect(body.contains("\\hyperref[md-heading-1]{hoch}") && body.contains("Datei (notes.md)"))
    #expect(body.contains("\\begin{quote}\n\\textbf{Warning}\\par\nVorsicht.\n\\end{quote}"))
    #expect(body.contains("\\begin{enumerate}\\setcounter{enumi}{2}\n\\item drei"))
    #expect(body.contains("\\item[$\\boxtimes$] erledigt") && body.contains("\\item[$\\square$] offen"))
    #expect(
        body.contains(
            "\\begin{longtable}{lr}\n\\toprule\nName & Wert \\\\\n\\midrule\n\\endhead\nÄpfel & 42 \\\\\n\\bottomrule\n\\end{longtable}"
        ))
    #expect(body.contains("\\[\n\\begin{aligned} a &= b \\\\ c &= d \\end{aligned}\n\\]"))
    #expect(body.contains("\\begin{verbatim}\n\\input{/etc/passwd}\n\\end{verbatim}"))
    // `\end{verbatim}` in code cannot be verbatim.
    #expect(
        body.contains(
            "{\\ttfamily\\raggedright \\texttt{let\\ x\\ =\\ \\textquotedbl{}\\textbackslash{}\\textbackslash{}end\\{verbatim\\}\\textquotedbl{}}\\par}"
        ))
    #expect(output.diagnostics.compactMap(\.fallback) == [.linkAsText, .mathAsSource])
    let article = output.value.article(title: "Bericht & Plan")
    guard let text = try TestSupport.latexText(article, files: output.value.files) else { return }
    for expected in ["Bericht & Plan", "Vorsicht.", "Äpfel", "Die Fußnote mit code.", "erledigt"] {
        #expect(text.contains(expected), "PDF text lacks \(expected): \(text)")
    }
}

@Test func latexRejectsCommandsThatReachOutside() throws {
    let unsafe = [
        "\\write18{rm}", "\\immediate\\write", "^^5cinput", "\\csname input\\endcsname", "\\def\\x{1}",
        "\\begin{filecontents}", "\\catcode`\\@=11", "\\openin1=x",
    ]
    for tex in unsafe {
        let output = try LaTeXWriter().write(try SemanticDocument(markdown: "$$\n\(tex)\n$$\n"))
        #expect(!output.value.body.contains("\\["), "\(tex) was written as math")
        #expect(output.diagnostics.compactMap(\.fallback) == [.mathAsSource])
    }
    for tex in ["\\frac{a}{b}", "\\left(x\\right)", "\\begin{pmatrix}1\\end{pmatrix}", "\\text{write}", "a \\\\ b"] {
        let output = try LaTeXWriter().write(try SemanticDocument(markdown: "$$\n\(tex)\n$$\n"))
        #expect(output.value.body.contains("\\[\n\(tex)\n\\]"), "\(tex) was not written as math")
    }
}

@Test func latexIncludesPictures() throws {
    var artifacts = ArtifactStore()
    artifacts.add(Artifact(data: TestSupport.png, format: .png), for: .image(destination: "a.png"))
    artifacts.add(Artifact(data: TestSupport.svg, format: .svg), for: .diagram(language: "mermaid", source: "A\n"))
    let output = try LaTeXWriter().write(
        try SemanticDocument(markdown: "![a](a.png) ![b](b.png)\n\n```mermaid\nA\n```\n"),
        artifacts: artifacts)
    #expect(output.value.body.contains("\\includegraphics[width=48.00pt]{images/image-0001.png}"))
    #expect(output.value.body.contains("\\emph{{[}b{]}}"))
    #expect(output.value.files.map(\.path) == ["images/image-0001.png"])
    #expect(output.diagnostics.compactMap(\.fallback) == [.imageAsText, .diagramAsSource])
    _ = try TestSupport.latexText(output.value.article(title: "Bilder", paper: .letter), files: output.value.files)
}

@Test func plainTextIsReadable() throws {
    let output = try PlainTextWriter(width: 40, lineEndings: .lf).write(try SemanticDocument(markdown: sample))
    let text = output.value
    #expect(text.hasPrefix("Bericht & Plan\n==============\n\nText mit fett, kursiv, weg, co_de,\n"))
    #expect(text.contains("Link\n<https://example.org/a_b?x=1#frag>"))
    #expect(text.contains("Neue Zeile[1] und wieder[1] hoch Datei\n<notes.md>"))
    #expect(text.contains("Warning:\n  Vorsicht."))
    #expect(text.contains("3. drei\n4. vier\n   - [x] erledigt\n     - [ ] offen") == false)
    #expect(text.contains("3. drei\n4. vier\n   - [x] erledigt\n   - [ ] offen"))
    #expect(text.contains("Name  | Wert\n------+-----\nÄpfel |   42"))
    #expect(text.contains("    \\input{/etc/passwd}"))
    #expect(text.hasSuffix("---\n\n[1] Die Fußnote mit code.\n"))
    let crlf = try PlainTextWriter(lineEndings: .crlf).write(try SemanticDocument(markdown: "a\\\nb\n")).value
    #expect(crlf == "a\r\nb\r\n")
    #expect(LineEndings.lf.apply(to: "a\r\nb\rc") == "a\nb\nc")
}

@Test func semanticXMLIsWellFormedAndComplete() throws {
    let output = try SemanticXMLWriter().write(try SemanticDocument(markdown: sample + "\n<b>x</b>\n"))
    let xml = output.value
    #expect(TestSupport.isWellFormedXML(Data(xml.utf8)))
    #expect(xml.contains("<document xmlns=\"urn:swift-md:semantic-document:2\">"))
    #expect(
        xml.contains(
            "<heading level=\"1\" anchor=\"bericht--plan\" source-start=\"0\" source-end=\"16\"><text>Bericht &amp; Plan</text></heading>"
        ))
    #expect(xml.contains("<alert kind=\"warning\""))
    #expect(xml.contains("<list type=\"ordered\" start=\"3\" delimiter=\".\" tight=\"true\" source-start=\"295\""))
    #expect(xml.contains("<item task=\"checked\">"))
    #expect(
        xml.contains("<column align=\"left\"/>") && xml.contains("<row header=\"true\"><cell><text>Name</text></cell>"))
    #expect(xml.contains("<math>e^{i\\pi} + 1 = 0</math>"))
    #expect(xml.contains("<footnote-reference number=\"1\"/>"))
    #expect(xml.contains("<footnote number=\"1\" label=\"n\">"))
    #expect(xml.contains("<html>&lt;b&gt;</html>"))
}

@Test func textWritersRefuseDeepNesting() throws {
    func quotes(_ depth: Int) -> SemanticBlock {
        depth == 0
            ? SemanticBlock(.paragraph([.text("x")])) : SemanticBlock(.quote([quotes(depth - 1)]))
    }
    func emphasis(_ depth: Int) -> SemanticInline { depth == 0 ? .text("x") : .emphasis([emphasis(depth - 1)]) }
    let shallow = SemanticDocument(source: "", blocks: [quotes(64)], footnotes: [], diagnostics: [])
    #expect(throws: Never.self) { try PlainTextWriter().write(shallow) }
    #expect(throws: Never.self) { try SemanticXMLWriter().write(shallow) }
    let deepBlocks = SemanticDocument(source: "", blocks: [quotes(65)], footnotes: [], diagnostics: [])
    let deepInlines = SemanticDocument(
        source: "", blocks: [SemanticBlock(.paragraph([emphasis(65)]))], footnotes: [], diagnostics: [])
    for document in [deepBlocks, deepInlines] {
        #expect(throws: PlainTextError.nestingTooDeep) { try PlainTextWriter().write(document) }
        #expect(throws: SemanticXMLError.nestingTooDeep) { try SemanticXMLWriter().write(document) }
        #expect(throws: LaTeXError.nestingTooDeep) { try LaTeXWriter().write(document) }
    }
}

@Test func partsStandOnTheirPages() throws {
    let table = "| a |\n|---|\n| b |"
    let markdown = "A <!-- page: end -->\n\n<!-- page: landscape -->\n\n# B\n\n\(table)\n\n<!-- page: end -->\n\n<!-- page: index -->\n\n[C]\n\n\(table)\n\n<!-- page: end -->\n"
    let document = try SemanticDocument(markdown: markdown)
    let plain = try LaTeXWriter().write(document).value
    #expect(plain.article(title: "T").contains("\\usepackage{pdflscape}\n"))
    #expect(plain.body.contains("\\begin{landscape}\n") && plain.body.contains("\\begin{longtable}"))
    // Columns can't hold a longtable.
    let index = plain.body.components(separatedBy: "\\twocolumn\\relax\n").last ?? ""
    #expect(index.contains("\\begin{tabular}") && !index.contains("longtable") && index.hasSuffix("\\onecolumn\n"))
    let styled = try LaTeXWriter(pageParts: .pageStyle(chapterLevel: 1)).write(document).value
    #expect(styled.partPackages.isEmpty)
    #expect(styled.body.contains("\\begin{pagestylelandscape}[chapter]\n"))
    #expect(styled.body.contains("\\begin{pagestyleindex}[]\n") && styled.body.contains("\\end{pagestyleindex}"))
    #expect(!styled.body.contains("<!--") && !plain.body.contains("page:"))
    #expect(try !PlainTextWriter().write(document).value.contains("<!--"))
    #expect(try LaTeXWriter().write(SemanticDocument(markdown: "A")).value.partPackages.isEmpty)
}
