// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftMD
import SwiftMDTestSupport
import Testing

@testable import SwiftMDTypst

private func typst(_ markdown: String) throws -> WriterOutput<TypstDocument> {
    try TypstWriter().write(try SemanticDocument(markdown: markdown))
}

@Test func textAfterAnInlineExpressionStaysText() throws {
    let output = try typst("**b**(1) *e*[2] `c`.len() [l](https://e.org).x ~~s~~(3)\n")
    #expect(output.value.source.contains("#strong[b];(1)"))
    guard let text = try TestSupport.typstText(output.value.source) else { return }
    for expected in ["b(1)", "e[2]", "c.len()", "l.x", "s(3)"] {
        #expect(text.contains(expected), "Typst text lacks \(expected): \(text)")
    }
}

@Test func footnotesInsideFootnotesAreAppended() throws {
    let markdown = "Body[^a] and[^b].\n\n[^a]: First[^b] and[^a].\n\n[^b]: Second.\n"
    let output = try typst(markdown)
    #expect(output.value.source.contains("#footnote[First#super[2]; and#super[1];.\n\n#super[2]; Second.]"))
    #expect(output.value.source.contains("and#footnote(<md:footnote-1>);") == false)
    guard let text = try TestSupport.typstText(output.value.source) else { return }
    #expect(text.contains("Second."))
}
