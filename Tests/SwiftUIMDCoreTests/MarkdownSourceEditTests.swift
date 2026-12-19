// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftUIMDCore
import Testing

// Performance review P1-3: windowed re-preparation must be identical to
// preparing the edited source from scratch.

private let corpus = """
# Title

Intro paragraph with $a+b$ and *emphasis*.

- one
- two with `code`
- three

> quote line
> second line

```swift
let x = 1
let y = 2
```

| A | B |
|---|---|
| 1 | $c$ |

$$
x^2
$$

<div>html</div>

Middle paragraph with $d$.

1. first
2. second

---

Final paragraph.
"""

private func edit(_ source: String, _ target: String, _ replacement: String,
                  replacingOnly part: String? = nil) -> MarkdownSourceEdit {
    let bytes = Array(source.utf8)
    let needle = Array(target.utf8)
    var offset = 0
    while Array(bytes[offset..<(offset + needle.count)]) != needle { offset += 1 }
    if let part {
        let inner = Array(part.utf8)
        var shift = 0
        while Array(needle[shift..<(shift + inner.count)]) != inner { shift += 1 }
        return MarkdownSourceEdit(utf8Range: (offset + shift)..<(offset + shift + inner.count),
                                  replacement: replacement)
    }
    return MarkdownSourceEdit(utf8Range: offset..<(offset + needle.count), replacement: replacement)
}

private func dumped(_ document: PreparedMarkdownDocument) -> String {
    var text = ""
    dump(document, to: &text)
    return text
}

private func check(_ source: String, _ edit: MarkdownSourceEdit,
                   recognition: MarkdownMathRecognition = .enabled, windowed: Bool? = nil) throws {
    let preparer = MarkdownPreparer()
    let before = try preparer.prepare(source, mathRecognition: recognition)
    let edited = try #require(edit.applied(to: source))
    let expected = try preparer.prepare(edited, mathRecognition: recognition)
    let actual = try preparer.prepare(edit, applyingTo: before)
    #expect(actual.revision == expected.revision)
    #expect(dumped(actual) == dumped(expected))
    if let windowed {
        #expect((preparer.windowed(edit, source: edited, document: before) != nil) == windowed)
    }
}

@Test func typingInAParagraphReparsesOnlyItsWindow() throws {
    try check(corpus, edit(corpus, "Middle paragraph", "Middle  paragraph"), windowed: true)
    try check(corpus, edit(corpus, "Final paragraph.", "Final paragraph!"), windowed: true)
    try check(corpus, edit(corpus, "# Title", "# Titles"), windowed: true)
}

@Test func editsInsideContainersAndLeavesMatchAFullParse() throws {
    try check(corpus, edit(corpus, "- two with", "- two and"), windowed: true)
    try check(corpus, edit(corpus, "let x = 1", "let x = 10"), windowed: true)
    try check(corpus, edit(corpus, "| 1 |", "| 12 |"), windowed: true)
    try check(corpus, edit(corpus, "> quote line", "> quoted line"), windowed: true)
    try check(corpus, edit(corpus, "<div>html</div>", "<div>HTML</div>"), windowed: true)
}

@Test func formulaIndicesAndBytesAfterTheEditMove() throws {
    // Adds a formula before others: later indices and byte ranges shift.
    try check(corpus, edit(corpus, "Intro paragraph", "Intro $z$ paragraph"), windowed: true)
    try check(corpus, edit(corpus, "Intro paragraph with $a+b$ and", "Intro and"), windowed: true)
    try check(corpus, edit(corpus, "x^2", "x^3 + y"), windowed: true)
    try check(corpus, edit(corpus, "Middle", "M"), recognition: .disabled, windowed: true)
}

@Test func editsThatReachAcrossBlocksFallBackToAFullParse() throws {
    // A fence opener swallows the rest of the document.
    try check(corpus, edit(corpus, "Middle paragraph", "```"))
    // A new line changes every later line.
    try check(corpus, edit(corpus, "Middle paragraph", "Middle\nparagraph"), windowed: false)
    // Removing a blank line joins blocks.
    try check(corpus, edit(corpus, "---\n\nFinal", "", replacingOnly: "\n"), windowed: false)
    // Text typed into a blank line between blocks.
    try check(corpus, edit(corpus, "$$\n\n<div>", "\nx\n", replacingOnly: "\n\n"))
    // Turning a paragraph into a list item next to a list.
    try check(corpus, edit(corpus, "Middle paragraph", "- Middle"))
    // Edits at the edges of the document.
    try check(corpus, edit(corpus, "# Title", "## Title"), windowed: true)
    try check(corpus, edit(corpus, "Final paragraph.", "Final paragraph.  "))
}

@Test func documentWideConstructsAlwaysParseEverything() throws {
    let links = corpus + "\n\n[ref]: https://example.com\n"
    try check(links, edit(links, "Middle paragraph", "Middle [ref] paragraph"), windowed: false)
    let notes = corpus + "\n\nNote[^1].\n\n[^1]: The note.\n"
    try check(notes, edit(notes, "Middle paragraph", "Middle  paragraph"), windowed: false)
}

@Test func invalidEditsAreRefused() throws {
    let document = try MarkdownPreparer().prepare("é")
    #expect(throws: MarkdownPreparationError.invalidEdit) {
        try MarkdownPreparer().prepare(MarkdownSourceEdit(utf8Range: 1..<2, replacement: ""), applyingTo: document)
    }
    #expect(throws: MarkdownPreparationError.invalidEdit) {
        try MarkdownPreparer().prepare(MarkdownSourceEdit(utf8Range: 0..<9, replacement: ""), applyingTo: document)
    }
}
