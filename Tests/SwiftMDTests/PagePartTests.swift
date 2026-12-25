// SPDX-License-Identifier: Apache-2.0
import SwiftMD
import Testing

private func parts(_ markdown: String) throws -> [String] {
    try SemanticDocument(markdown: markdown).pageParts.map { "\($0.kind.rawValue) \($0.blocks)" }
}

private func marks(_ markdown: String) throws -> [String] {
    try SemanticDocument(markdown: markdown).diagnostics.filter { $0.code == .pageMark }.map(\.message)
}

@Test func commentsMarkParts() throws {
    let markdown = "A\n\n<!-- page: landscape -->\nB\n\nC\n<!-- Page:  End -->\n\nD\n\n<!--page:index-->\n\nE\n\n<!-- page: end -->\n"
    #expect(try parts(markdown) == ["landscape 2..<4", "index 7..<8"])
    #expect(try marks(markdown).isEmpty)
    #expect(try parts("<!-- page: end --><!-- page: index -->\n\nA\n\n<!-- page: end -->") == ["index 1..<2"])
    #expect(try parts("<!-- page: landscape -->\n\n<!-- page: end -->\n").isEmpty)
    #expect(try parts("```\n<!-- page: landscape -->\n```\n").isEmpty)
}

@Test func marksThatDoNotWorkAreReported() throws {
    for comment in ["page: lanscape", "pgae: landscape", "page landscape", "pages: index", "page = end", "page: index start"] {
        #expect(try marks("A\n\n<!-- \(comment) -->\n\nB\n").count == 1, "\(comment)")
        #expect(try parts("A\n\n<!-- \(comment) -->\n\nB\n").isEmpty)
    }
    // Without an end, or an end without a start.
    #expect(try marks("<!-- page: landscape -->\n\nA\n").count == 1)
    #expect(try marks("<!-- page: landscape -->\n\nA\n\n<!-- page: index -->\n\nB\n\n<!-- page: end -->\n").count == 1)
    #expect(try marks("A\n\n<!-- page: end -->\n").count == 1)
    // Not on a line of its own at the top level.
    for markdown in ["- A\n\n  <!-- page: end -->\n", "> <!-- page: index -->\n", "A <!-- page: index --> B\n"] {
        #expect(try marks(markdown).count == 1, "\(markdown)")
        #expect(try parts(markdown).isEmpty)
    }
}

@Test func otherCommentsAreNoMarks() throws {
    for comment in [
        "page: 12", "page 12", "page: 3-4", "TODO: end", "the page ends", "cage: open the door", "landscape", "toc", "",
        "age: 12", "age: old", "page: ",
    ] {
        #expect(try marks("<!-- \(comment) -->\n").isEmpty, "\(comment)")
    }
    #expect(try marks("<!-- page: index --> text\n").isEmpty)
}

@Test func hostsCanTellMarksFromOtherComments() {
    #expect(PagePart.isMark("<!-- page: landscape -->\n") && PagePart.isMark("<!-- pgae: index -->"))
    #expect(!PagePart.isMark("<!-- a note -->") && !PagePart.isMark("<b>page: index</b>"))
}
