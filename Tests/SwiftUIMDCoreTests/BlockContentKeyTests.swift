// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftGFM
import SwiftUIMDCore
import Testing

// 0.2.0 (P0-3): per-block identity across revisions.

private func prepare(_ source: String, configuration: MarkdownConfiguration = .gfm,
    math: MarkdownMathRecognition = .enabled) throws -> PreparedMarkdownDocument {
    try MarkdownPreparer().prepare(source, configuration: configuration, mathRecognition: math)
}

@Test func v020EditingOneBlockKeepsEveryOtherBlockKey() throws {
    let before = try prepare("# Title\n\nFirst $x^2$ paragraph.\n\nSecond paragraph.\n\n- a\n- b\n")
    let after = try prepare("# Title\n\nFirst $x^2$ paragraph.\n\nSecond paragraph, edited.\n\n- a\n- b\n")
    #expect(before.revision != after.revision)
    #expect(before.blocks.count == 4 && after.blocks.count == 4)
    let unchanged = [0, 1, 3]
    for index in unchanged {
        #expect(before.blocks[index].contentKey == after.blocks[index].contentKey)
        // Node identities stay revision-scoped.
        #expect(before.blocks[index].id != after.blocks[index].id)
    }
    #expect(before.blocks[2].contentKey != after.blocks[2].contentKey)
}

@Test func v020InsertingABlockKeepsTheKeysOfMovedBlocks() throws {
    let before = try prepare("Alpha.\n\nBeta `code`.\n")
    let after = try prepare("New.\n\nAlpha.\n\nBeta `code`.\n")
    #expect(after.blocks[1].contentKey == before.blocks[0].contentKey)
    #expect(after.blocks[2].contentKey == before.blocks[1].contentKey)
    #expect(after.block(withContentKey: before.blocks[1].contentKey)?.id == after.blocks[2].id)
    // Identical blocks in one document share a key.
    let twice = try prepare("Same.\n\nSame.\n")
    #expect(twice.blocks[0].contentKey == twice.blocks[1].contentKey)
}

@Test func v020ExactBytesAndResolvedReferencesAreKeyed() throws {
    let base = try prepare("See [the site][ref] now.\n\nPlain.\n\n[ref]: https://a.example\n")
    let moved = try prepare("See [the site][ref] now.\n\nPlain.\n\n[ref]: https://b.example\n")
    // A changed reference definition changes the block that uses it only.
    #expect(base.blocks[0].contentKey != moved.blocks[0].contentKey)
    #expect(base.blocks[1].contentKey == moved.blocks[1].contentKey)
    // Exact bytes: a trailing space inside the block changes its key even
    // though the prepared text is the same.
    let spaced = try prepare("See [the site][ref] now. \n\nPlain.\n\n[ref]: https://a.example\n")
    #expect(base.blocks[0].contentKey != spaced.blocks[0].contentKey)
    // Configuration and math profile are part of every key.
    let noMath = try prepare("See [the site][ref] now.\n\nPlain.\n\n[ref]: https://a.example\n", math: .disabled)
    #expect(base.blocks[1].contentKey != noMath.blocks[1].contentKey)
    let hard = try prepare("See [the site][ref] now.\n\nPlain.\n\n[ref]: https://a.example\n",
        configuration: .init(options: [.hardBreaks]))
    #expect(base.blocks[1].contentKey != hard.blocks[1].contentKey)
    // A whole-document fact (the document's first table) keys no other block.
    let plain = try prepare("Plain.\n\nOther.\n")
    let table = try prepare("Plain.\n\n| x |\n|---|\n| 1 |\n")
    #expect(plain.revision != table.revision)
    #expect(plain.blocks[0].contentKey == table.blocks[0].contentKey)
}

@Test func v020EndnoteNumbersAndBacklinksAreKeyed() throws {
    let configuration = MarkdownConfiguration(options: [.footnotes])
    let one = try prepare("Intro.\n\nText[^a].\n\n[^a]: Note A.\n", configuration: configuration)
    // Another reference earlier shifts nothing for block 1 but adds a
    // backlink to the definition.
    let two = try prepare("Intro[^a].\n\nText[^a].\n\n[^a]: Note A.\n", configuration: configuration)
    #expect(one.blocks[1].contentKey == two.blocks[1].contentKey)
    #expect(one.blocks.last?.contentKey != two.blocks.last?.contentKey)
    // A new first endnote renumbers the following reference.
    let renumbered = try prepare("Intro[^b].\n\nText[^a].\n\n[^a]: Note A.\n\n[^b]: Note B.\n",
        configuration: configuration)
    #expect(one.blocks[1].contentKey != renumbered.blocks[1].contentKey)
}

@Test func v020UTF8RangesSliceTheExactSource() throws {
    let source = "# Café\n\nA $x^2$ b.\n\n$$\ny\n$$\n\n> [!NOTE]\n> Careful.\n"
    let document = try prepare(source)
    #expect(document.blocks.map { document.source(of: $0).map(String.init) } == [
        "# Café", "A $x^2$ b.", "$$\ny\n$$", "> [!NOTE]\n> Careful.",
    ])
    guard case .paragraph(let runs) = document.blocks[1].content else {
        Issue.record("expected a paragraph")
        return
    }
    let formula = runs.compactMap { run -> PreparedFormula? in
        if case .mathInline(let value) = run.content { return value }
        return nil
    }.first
    let utf8 = Array(source.utf8)
    if let range = formula?.utf8Range {
        #expect(String(decoding: utf8[range.offsets], as: UTF8.self) == "$x^2$")
    } else {
        Issue.record("inline formula has no byte range")
    }
    #expect(runs.first { if case .mathInline = $0.content { true } else { false } }?.utf8Range != nil)
    guard case .mathDisplay(let display) = document.blocks[2].content, let range = display.utf8Range else {
        Issue.record("expected a display formula with a byte range")
        return
    }
    #expect(String(decoding: utf8[range.offsets], as: UTF8.self) == "$$\ny\n$$")
    #expect(document.blocks[3].alert == .note)
    #expect(document.blocks[0].alert == nil)
}

@Test func v020ContentKeysAreStableValues() throws {
    let a = try prepare("Stable.\n")
    let b = try prepare("Stable.\n")
    #expect(a.blocks[0].contentKey == b.blocks[0].contentKey)
    #expect(a.blocks[0].contentKey.description.count == 64)
    #expect(a.blocks[0].contentKey.description.allSatisfy { $0.isHexDigit })
}

// 0.2.0 (P0-5): the collapsed gap a host-owned stack places before a block.
@Test func v020GapBeforeIsTheCollapsedSiblingSpacing() throws {
    let document = try prepare("# Title\n\nBody.\n\n---\n\n- a\n\n> quote\n\n```swift\nx\n```\n")
    let style = try SemanticStyleSnapshot.canonicalDefault()
    let selection = try SemanticStyleSelection(snapshot: style, mode: .light, adjustments: .init())
    #expect(try document.gap(before: document.blocks[0], style: style, mode: .light) == 0)
    var nonZero = 0
    for index in document.blocks.indices.dropFirst() {
        let previous = PreparedMarkdownDocument.topLevelSpacing(document.blocks[index - 1], selection: selection)
        let current = PreparedMarkdownDocument.topLevelSpacing(document.blocks[index], selection: selection)
        let gap = try document.gap(before: document.blocks[index], style: style, mode: .light)
        #expect(gap == max(previous.after, current.before))
        if gap > 0 { nonZero += 1 }
    }
    #expect(nonZero == document.blocks.count - 1)
    // Nested or foreign blocks have no top-level gap.
    guard case .quote(let children) = document.blocks[4].content, let nested = children.first else {
        Issue.record("expected a quote")
        return
    }
    #expect(document.gap(before: nested.id, selection: selection) == nil)
    let other = try prepare("Other.\n")
    #expect(document.gap(before: other.blocks[0].id, selection: selection) == nil)
}

@Test func v020RebasedIDsFollowTheMovedBlock() throws {
    let before = try prepare("Lead.\n\nSee [a](https://a.example) and *b*.\n")
    let after = try prepare("New.\n\nLead.\n\nSee [a](https://a.example) and *b*.\n")
    let old = before.blocks[1], new = after.blocks[2]
    #expect(old.contentKey == new.contentKey)
    guard case .paragraph(let oldRuns) = old.content, case .paragraph(let newRuns) = new.content else {
        Issue.record("expected paragraphs")
        return
    }
    #expect(oldRuns.map { $0.id.rebased(from: old.id, to: new.id) } == newRuns.map(\.id))
    #expect(before.blocks[0].id.rebased(from: old.id, to: new.id) == nil)
    #expect(before.scoped(to: old).blocks.map(\.id) == [old.id])
    #expect(before.scoped(to: old).revision == before.revision)
}
