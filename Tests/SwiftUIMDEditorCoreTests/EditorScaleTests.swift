// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import SwiftUIMDCore
import SwiftUIMDEditorCore

// Scale: a document near the 2 MB input limit. Structural commands must not
// depend on the document's size; a commit parses only a window and never
// blocks the main actor. Timings are printed for the record; the bounds are
// generous so that debug builds on shared runners pass.

/// A book-like document of about `bytes` UTF-8 bytes: mostly prose, every
/// tenth section with a list, a quotation, code, a table and math. (Dense
/// rich Markdown reaches ``MarkdownPreparer/maximumNodes`` before 2 MB.)
func syntheticDocument(bytes: Int) -> String {
    let sentence = "The quick brown fox jumps over the lazy dog while the editor keeps every block in place. "
    let prose = String(repeating: sentence, count: 6) + "\n\n"
    var text = ""
    text.reserveCapacity(bytes + 4096)
    var section = 0
    while text.utf8.count < bytes {
        section += 1
        text += "## Section \(section)\n\n"
        for _ in 0..<6 { text += prose }
        guard section.isMultiple(of: 10) else { continue }
        text += "A paragraph with *emphasis*, `code` and a [link](https://example.com) in section \(section). "
        text += "It is long enough to wrap over more than one line in a typical window.\n\n"
        text += "- first item\n- second item\n  - nested item\n\n"
        text += "> A quotation in section \(section).\n\n"
        text += "```swift\nlet value = \(section)\nprint(value)\n```\n\n"
        text += "| A | B |\n| --- | --- |\n| \(section) | $x^2$ |\n\n"
        text += "Closing paragraph \(section) with $a + b$ inline math.\n\n"
    }
    return text
}

private func milliseconds(_ duration: Duration) -> Double {
    Double(duration.components.seconds) * 1000 + Double(duration.components.attoseconds) / 1e15
}

@Test @MainActor func structuralCommandsDoNotDependOnDocumentSize() async throws {
    let text = syntheticDocument(bytes: 2_000_000)
    let clock = ContinuousClock()
    var document: PreparedMarkdownDocument!
    let prepare = try clock.measure {
        document = try MarkdownPreparer().prepare(text, mathRecognition: .enabled)
    }
    var model: MarkdownBlockEditorModel!
    let initialize = clock.measure { model = MarkdownBlockEditorModel(document: document) }
    let count = model.rows.count
    #expect(count > 4_000)

    // Walk down 3,000 blocks, extend a range over 1,000, collapse, jump.
    let steps = 3_000
    let walk = clock.measure {
        for _ in 0..<steps { model.handle(.down) }
        for _ in 0..<1_000 { model.handle(.down, modifiers: .shift) }
        model.handle(.escape)
        model.handle(.end)
        model.handle(.home)
    }
    #expect(model.focus == model.rows[0].id)
    let perCommand = milliseconds(walk) / Double(steps + 1_003)
    print("scale: \(text.utf8.count) bytes, \(count) blocks; prepare \(milliseconds(prepare)) ms, "
          + "model \(milliseconds(initialize)) ms, \(perCommand) ms per structural command")
    #expect(perCommand < 1)
}

@Test @MainActor func editingInALargeDocumentKeepsTheMainActorFree() async throws {
    let text = syntheticDocument(bytes: 2_000_000)
    let document = try MarkdownPreparer().prepare(text, mathRecognition: .enabled)
    let model = MarkdownBlockEditorModel(document: document)
    let clock = ContinuousClock()
    let middle = model.rows[model.rows.count / 2].id

    // Enter, type 200 keystrokes into the draft, leave: all on the main actor.
    let enter = clock.measure { model.perform(.activate(middle, .end)) }
    let original = model.draft
    let typing = clock.measure {
        for index in 0..<200 { model.draft += index.isMultiple(of: 10) ? " " : "x" }
    }
    let leave = clock.measure { model.perform(.leaveContent) }
    let apply = await clock.measure { await model.settle() }

    #expect(model.source(of: middle).hasPrefix(original))
    #expect(model.document.source.utf8.count == text.utf8.count + 200)
    let expected = try MarkdownPreparer().prepare(model.document.source, mathRecognition: .enabled)
    #expect(model.document.revision == expected.revision)
    print("scale edit: enter \(milliseconds(enter)) ms, 200 keystrokes \(milliseconds(typing)) ms, "
          + "leave \(milliseconds(leave)) ms, background apply \(milliseconds(apply)) ms")
    #expect(milliseconds(enter) < 8)
    #expect(milliseconds(leave) < 8)
    #expect(milliseconds(typing) / 200 < 1)
}

