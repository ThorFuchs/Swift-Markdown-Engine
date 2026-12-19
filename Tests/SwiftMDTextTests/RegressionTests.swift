// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftMD
import SwiftMDTestSupport
import Testing

@testable import SwiftMDText

private func latex(_ markdown: String) throws -> WriterOutput<LaTeXDocument> {
    try LaTeXWriter().write(try SemanticDocument(markdown: markdown))
}

@Test func latexMathOutsideTheAllowlistIsSource() throws {
    let unsafe = [
        "a % comment", "\\input x", "\\begin{filecontents*}{x}", "\\begin{verbatim}", "{a", "a}", "\\\u{301}input",
        "\\in\u{301}put", "x # y", "\\makeatletter", "\\usepackage{x}", "\\let\\a\\b", "\\expandafter",
        "\\begin{matrix}\\end{pmatrix}x\\end{matrix}", "\\begin{matrix}", "{\\begin{matrix}}\\end{matrix}", "\u{7F}",
    ]
    for tex in unsafe {
        let output = try latex("$$\n\(tex)\n$$\n")
        #expect(!output.value.body.contains("\\["), "\(tex) was written as math")
    }
    for tex in ["\\mathbb{R}", "\\begin{cases} a & b \\end{cases}", "\\operatorname{f}(x)", "50\\%"] {
        let body = try latex("$$\n\(tex)\n$$\n").value.body
        #expect(body.contains("\\[\n\(tex)\n\\]"), "\(tex) was rejected")
    }
}

@Test func escapingIsByScalar() throws {
    let output = try latex("Text \\\u{301}input{x} and $\\\u{301}$\n\n```\n\\\u{301}end{verbatim}\n```\n")
    let body = output.value.body.replacingOccurrences(of: "\\\u{301}end{verbatim}\n\\end{verbatim}", with: "")
    let accentedBackslash = "\\\u{301}"
    #expect(!body.contains(accentedBackslash), "\(body)")
    let xml = try SemanticXMLWriter().write(try SemanticDocument(markdown: "a <\u{301}b> &\u{301}\n")).value
    let (accentedLess, accentedAmpersand) = ("<\u{301}", "&\u{301}")
    #expect(!xml.contains(accentedLess) && !xml.contains(accentedAmpersand))
    #expect(TestSupport.isWellFormedXML(Data(xml.utf8)))
}

@Test func deepListsQuotesTablesAndNotesCompile() throws {
    var markdown = ""
    for level in 0..<9 {
        let indent = String(repeating: "   ", count: level)
        markdown += level.isMultiple(of: 2) ? "\(indent)1. ordered \(level)\n" : "\(indent)-  bullet \(level)\n"
    }
    markdown += "\n" + String(repeating: "> ", count: 8) + "deep quote\n\n"
    markdown += "- item\n\n  | a | b |\n  | - | - |\n  | 1 | 2 |\n\n"
    markdown += "Notes[^a] and[^b] ![x](missing.png).\n\n[^a]: First[^b].\n\n[^b]: Second.\n"
    let output = try latex(markdown)
    #expect(!output.value.body.contains("\\begin{center}"))
    guard let text = try TestSupport.latexText(output.value.article(title: "Deep"), files: output.value.files)
    else { return }
    for expected in ["ordered 8", "deep quote", "Second."] {
        #expect(text.contains(expected), "PDF text lacks \(expected): \(text)")
    }
}

@Test func plainTextListsNotesReferencedOnlyFromNotes() throws {
    let text = try PlainTextWriter().write(
        try SemanticDocument(markdown: "Body[^a].\n\n[^a]: First[^b].\n\n[^b]: Second.\n")
    ).value
    #expect(text.contains("[1] First[2].\n\n[2] Second."))
}
