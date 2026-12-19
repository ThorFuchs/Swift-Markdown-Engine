// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftGFM
import SwiftUIMDCore
import Testing

@Test func nr09bZoomSequencesKeepEachCompoundAtomicAtItsParentLevel() throws {
    let source = "# Root\n\n> Intro\n>\n> 8. first\n>    - nested\n> 9. second\n>\n> > inner\n\n| A | B |\n| --- | --- |\n| x | y |\n"
    let doc = PreparedDisplayDocument(try MarkdownPreparer().prepare(source))
    let index = try #require(SemanticBlockSequenceIndex.prepare(doc))
    let root = try #require(index.sequence(index.root))
    #expect(index.revision == doc.revision && index.root == .document(doc.revision))
    #expect(root.parent == nil && root.containerBlockID == nil)
    #expect(root.blocks.map(\.id) == doc.blocks.map(\.id))
    let quoteBlock = try #require(doc.blocks.first { if case .quote = $0.content { true } else { false } })
    guard case .quote(let children) = quoteBlock.content else { Issue.record("Expected quote"); return }
    let quoteID = SemanticBlockSequenceID.quote(quoteBlock.id)
    #expect(index.childSequences(for: quoteBlock.id) == [quoteID])
    let quote = try #require(index.sequence(quoteID))
    #expect(quote.parent == index.root && quote.containerBlockID == quoteBlock.id)
    #expect(quote.blocks.map(\.id) == children.map(\.id))
    let listBlock = try #require(children.first { if case .list = $0.content { true } else { false } })
    guard case .list(let list) = listBlock.content else { Issue.record("Expected list"); return }
    let items = list.items.map { SemanticBlockSequenceID.listItem($0.id) }
    #expect(index.childSequences(for: listBlock.id) == items)
    #expect(index.containingSequence(for: listBlock.id) == quoteID)
    let first = try #require(list.items.first)
    let firstID = SemanticBlockSequenceID.listItem(first.id)
    let item = try #require(index.sequence(firstID))
    #expect(item.parent == quoteID && item.containerBlockID == listBlock.id)
    #expect(item.blocks.map(\.id) == first.blocks.map(\.id))
    #expect(index.breadcrumbs(to: firstID) == [index.root, quoteID, firstID])
    let nestedBlock = try #require(first.blocks.first { if case .list = $0.content { true } else { false } })
    guard case .list(let nested) = nestedBlock.content else { Issue.record("Expected nested list"); return }
    let nestedItem = try #require(nested.items.first)
    let nestedID = SemanticBlockSequenceID.listItem(nestedItem.id)
    #expect(index.breadcrumbs(to: nestedID) == [index.root, quoteID, firstID, nestedID])
    #expect(index.containingSequence(for: nestedBlock.id) == firstID)
    let table = try #require(doc.blocks.last)
    #expect(index.childSequences(for: table.id).isEmpty)
    #expect(index.containingSequence(for: table.id) == index.root)
    #expect(!root.blocks.map(\.id).contains(nestedBlock.id))
    #expect(Array(doc.document.source.utf8) == Array(source.utf8))
}

@Test func nr09bZoomSequencesRefuseForeignRevisionAndExposeActualFootnoteChildren() throws {
    let source = "First[^b].\n\n[^b]: Note.\n\n    > Nested quote.\n"
    let configuration = MarkdownConfiguration(extensions: .gfm, options: [.footnotes])
    let doc = PreparedDisplayDocument(try MarkdownPreparer().prepare(source, configuration: configuration))
    let index = try #require(SemanticBlockSequenceIndex.prepare(doc))
    let raw = try #require(doc.document.blocks.last)
    guard case .footnoteDefinition(_, let children) = raw.content else { Issue.record("Expected note"); return }
    let noteID = SemanticBlockSequenceID.footnote(raw.id)
    let note = try #require(index.sequence(noteID))
    #expect(note.blocks.map(\.id) == children.map(\.id))
    #expect(note.parent == index.root && note.containerBlockID == raw.id)
    #expect(index.childSequences(for: raw.id) == [noteID])
    #expect(index.breadcrumbs(to: noteID) == [index.root, noteID])
    // NR10.5 R2a: a foreign revision needs genuinely different input bytes.
    let other = PreparedDisplayDocument(try MarkdownPreparer().prepare(source + "\n", configuration: configuration))
    let foreign = try #require(other.blocks.last)
    #expect(index.sequence(.document(other.revision)) == nil)
    #expect(index.sequence(.footnote(foreign.id)) == nil)
    #expect(index.breadcrumbs(to: .footnote(foreign.id)) == nil)
    #expect(index.containingSequence(for: foreign.id) == nil)
    #expect(index.childSequences(for: foreign.id).isEmpty)
}
