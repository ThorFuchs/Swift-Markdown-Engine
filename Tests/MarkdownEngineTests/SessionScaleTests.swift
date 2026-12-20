// SPDX-License-Identifier: Apache-2.0
import Foundation
import MarkdownSemantics
import MarkdownSession
import Testing

// Scale of the interactive session with the book-like 2 MB document of the
// editor's scale test (SwiftUIMDEditorCoreTests). The session parses the
// whole source on every revision (AS-BUILT, boundary 4); these numbers
// decide whether a windowed parse is needed. Timings are printed for the
// record; bounds are generous so that debug builds on shared runners pass.

/// The same generator as the editor core's `syntheticDocument(bytes:)`.
private func book(bytes: Int) -> String {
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

@Suite struct SessionScaleTests {
    @Test func editsInATwoMegabyteBookKeepIdentitiesAtScale() async throws {
        let text = book(bytes: 2_000_000)
        let clock = ContinuousClock()
        let session = MarkdownSession()
        let open = try await clock.measure { try await session.open(SourceText(text)) }
        let first = try #require(await session.snapshot)
        #expect(first.blocks.count > 4_000)

        // A text edit in the middle, as the editor commits a draft.
        let middle = first.blocks[first.blocks.count / 2]
        var delta: BlockDelta!
        let edit = try await clock.measure {
            delta = try await session.apply(
                SourceEdit(base: first.revision, range: middle.span.upperBound..<middle.span.upperBound,
                    replacement: " Edited."))
        }
        #expect(delta.changed == [middle.id] && delta.inserted.isEmpty && delta.removed.isEmpty)
        #expect(delta.unchanged.count == first.blocks.count - 1)

        // A section move near the start, the worst case for prefix and suffix.
        let second = try #require(await session.snapshot)
        let headings = second.blocks.filter { $0.headingLevel == 2 }
        let section = second.blocks[headings[1].index..<headings[2].index].map(\.id)
        let move = try await clock.measure {
            delta = try await session.apply(.move(section, before: headings[0].id), base: second.revision)
        }
        let third = try #require(await session.snapshot)
        #expect(Array(third.blocks.prefix(section.count).map(\.id)) == section)
        #expect(delta.changed.isEmpty && delta.inserted.isEmpty && delta.removed.isEmpty)
        #expect(delta.moved.count == section.count)

        // Native preparation of the moved revision reuses every block.
        _ = try await session.nativePreparation()
        let undo = try await session.apply(.move(section, before: headings[2].id), base: third.revision)
        var reused = 0
        let prepare = try await clock.measure { reused = try #require(try await session.nativePreparation()).reusedBlocks }
        #expect(undo.moved.count == section.count)

        print("session scale: \(text.utf8.count) bytes, \(first.blocks.count) blocks; open \(milliseconds(open)) ms, "
            + "text edit \(milliseconds(edit)) ms, section move \(milliseconds(move)) ms, "
            + "native preparation \(milliseconds(prepare)) ms reusing \(reused) blocks")
        #expect(milliseconds(edit) < 10_000)
    }
}
