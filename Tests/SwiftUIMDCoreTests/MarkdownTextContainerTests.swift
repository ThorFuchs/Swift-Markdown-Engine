// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftGFM
import SwiftUIMDCore
import Testing

private func prepared(_ source: String, footnotes: Bool = false,
                      math: MarkdownMathRecognition = .disabled) throws -> PreparedMarkdownDocument {
    try MarkdownPreparer().prepare(source,
        configuration: .init(extensions: .gfm, options: footnotes ? [.footnotes] : []), mathRecognition: math)
}

@Test func textContainersFollowReadingOrderThroughNestedBlocks() throws {
    let document = try prepared("""
    # A *styled* title

    Plain **bold** text.

    > Quoted
    >
    > - item one
    >   1. nested

    | H1 | H2 |
    | --- | --- |
    | a `b` | |

    ```swift
    let x = 1
    ```

    ---

    <div>raw</div>
    """)
    let containers = document.textContainers()
    #expect(containers.map(\.text) == ["A styled title", "Plain bold text.", "Quoted", "item one", "nested",
        "H1", "H2", "a b", "let x = 1", "<div>raw</div>"])
    #expect(containers.map(\.kind) == [.heading(level: 1), .paragraph, .paragraph, .paragraph, .paragraph,
        .tableCell, .tableCell, .tableCell, .code, .rawHTML])
    #expect(Set(containers.map(\.id)).count == containers.count)
    #expect(containers.allSatisfy { $0.id.revision == document.revision })
    let table = try #require(document.blocks.first { if case .table = $0.content { true } else { false } })
    #expect(containers.filter { $0.kind == .tableCell }.allSatisfy { $0.blockID == table.id })
    #expect(containers.filter { $0.kind != .tableCell }.allSatisfy { $0.blockID == $0.id })
}

@Test func textContainersShowEndnoteNumbersAndPutNotesLast() throws {
    let document = try prepared("First[^b], second[^a].\n\n[^a]: Note *A*.\n[^b]: Note B.\n", footnotes: true)
    #expect(document.textContainers().map(\.text) == ["First1, second2.", "Note B.", "Note A."])
}

@Test func textContainersNameTheRangesOfFormulasAndImages() throws {
    let document = try prepared("Ä $x^2$ and ![pic](/p.png)\n\n$$\ny\n$$\n", math: .enabled)
    let containers = document.textContainers()
    try #require(containers.count == 2)
    let inline = containers[0]
    let slices = inline.artworkRanges.map { String(decoding: Array(inline.text.utf8)[$0], as: UTF8.self) }
    #expect(slices == ["$x^2$", "[Image: pic]"])
    #expect(containers[1].kind == .formula)
    #expect(containers[1].artworkRanges == [0..<containers[1].text.utf8.count])
}

@Test func codeDisplayTextDropsExactlyOneLineTerminator() {
    #expect(codeDisplayText("a\n\n") == "a\n")
    #expect(codeDisplayText("a\r\n") == "a")
    #expect(codeDisplayText("a\r") == "a")
    #expect(codeDisplayText("a") == "a")
    #expect(codeDisplayText("") == "")
}

@Test func aMarkCanSpanFormattedRunsAndCountsUTF8Bytes() throws {
    let document = try prepared("Über **fette** Wörter")
    let container = try #require(document.textContainers().first)
    let hit = try #require(container.text.range(of: "fette Wör"))
    let mark = MarkdownTextMark(hit, in: container, role: .current)
    #expect(String(decoding: Array(container.text.utf8)[mark.utf8Range], as: UTF8.self) == "fette Wör")
    #expect(mark.utf8Range.lowerBound == 6)
}

@Test func marksOfAnotherRevisionAndEmptyRangesAreDropped() throws {
    let old = try prepared("one"), new = try prepared("one two")
    let stale = try #require(old.textContainers().first).id
    let id = try #require(new.textContainers().first).id
    #expect(MarkdownTextMarks(revision: new.revision, [
        .init(containerID: stale, utf8Range: 0..<3), .init(containerID: id, utf8Range: 1..<1),
    ]).isEmpty)
    #expect(!MarkdownTextMarks(revision: new.revision, [.init(containerID: id, utf8Range: 0..<3)]).isEmpty)
}

@Test func overlappingMarksFlattenAndTheCurrentOneWins() throws {
    let id = try #require(try prepared("text").textContainers().first).id
    func mark(_ range: Range<Int>, _ role: MarkdownTextMark.Role = .match) -> MarkdownTextMark {
        .init(containerID: id, utf8Range: range, role: role)
    }
    #expect(MarkdownTextMarkSegment.flatten([mark(8..<10), mark(0..<6), mark(2..<4, .current), mark(5..<8)]) == [
        .init(utf8Range: 0..<2, role: .match), .init(utf8Range: 2..<4, role: .current),
        .init(utf8Range: 4..<10, role: .match),
    ])
    #expect(MarkdownTextMarkSegment.flatten([]).isEmpty)
}

@Test func marksFollowABlockThatKeptItsPresentation() throws {
    // Only the first block changed; the second one moved to a new position.
    let old = try prepared("Intro.\n\n> Quoted *text*.")
    let new = try prepared("Intro.\n\nInserted.\n\n> Quoted *text*.")
    let oldBlock = try #require(old.blocks.last), newBlock = try #require(new.blocks.last)
    #expect(oldBlock.contentKey == newBlock.contentKey)
    let oldContainer = try #require(old.textContainers().last)
    let newContainers = new.textContainers()
    let marks = MarkdownTextMarks(revision: new.revision, newContainers.map {
        .init(containerID: $0.id, utf8Range: 0..<3)
    })
    let kept = marks.segments(in: newBlock.id, presentedAs: oldBlock.id)
    #expect(kept == [oldContainer.id: [.init(utf8Range: 0..<3, role: .match)]])
    #expect(marks.segments(in: oldBlock.id, presentedAs: oldBlock.id).isEmpty)
    #expect(marks.segments(in: nil, presentedAs: nil).count == newContainers.count)
}

@Test func attributedTextSplitsAtUTF8OffsetsAndConservesItsRuns() throws {
    var text = AttributedString("Ü")
    var link = AttributedString("ber🎉")
    link.link = URL(string: "https://example.com")
    text.append(link)
    func parts(_ ranges: Range<Int>...) -> [String] {
        text.parts(at: ranges.map { .init(utf8Range: $0, role: .match) }).map {
            ($0.role == nil ? "" : "*") + String(text[$0.range].characters)
        }
    }
    #expect(parts(0..<3) == ["*Üb", "er🎉"])
    #expect(parts(2..<4, 5..<9) == ["Ü", "*be", "r", "*🎉"])
    // Inside a scalar, or beyond the text: ignored, never moved.
    #expect(parts(1..<3) == ["Über🎉"])
    #expect(parts(3..<99) == ["Über🎉"])
    let rebuilt = text.parts(at: [.init(utf8Range: 1 + 1..<4, role: .current)])
        .reduce(into: AttributedString()) { $0.append(AttributedString(text[$1.range])) }
    #expect(rebuilt == text)
}

@Test func segmentsClipToOnePieceOfText() {
    let segments = [MarkdownTextMarkSegment(utf8Range: 2..<6, role: .match), .init(utf8Range: 8..<9, role: .current)]
    #expect(segments.clipped(to: 4..<8) == [.init(utf8Range: 0..<2, role: .match)])
    #expect(segments.strongestRole == .current)
    #expect(segments.clipped(to: 0..<4).strongestRole == .match)
    #expect(segments.clipped(to: 20..<30).strongestRole == nil)
}

@Test func commentsThatMarkPagesAreNoText() throws {
    let document = try prepared("""
    Before.

    <!-- page: landscape -->

    Wide.

    <!-- page: end -->

    <!-- pgae: index -->

    <!-- a note -->

    - <!-- page: end -->
    """)
    #expect(document.blocks.map(\.isPageMark) == [false, true, false, true, false, false, false])
    // A misspelled or misplaced mark and other comments stay visible, so their author can find them.
    let texts = document.textContainers().map(\.text)
    #expect(texts.count == 5)
    #expect(!texts.contains { $0.contains("page: landscape") })
    #expect(texts.contains { $0.contains("pgae: index") })

    let context = SemanticRoleContextIndex(PreparedDisplayDocument(document))
    #expect(document.blocks.map { context.isPageMark($0.id) } == document.blocks.map(\.isPageMark))
    #expect(document.blocks.allSatisfy { context.rolePath(for: $0.id) != nil })
}
