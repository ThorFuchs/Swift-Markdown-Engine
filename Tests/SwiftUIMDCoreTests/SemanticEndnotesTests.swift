// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftGFM
import SwiftUIMDCore
import Testing

private func endnoteDocument(_ source: String, enabled: Bool = true) throws -> PreparedDisplayDocument {
    PreparedDisplayDocument(try MarkdownPreparer().prepare(source,
        configuration: .init(extensions: .gfm, options: enabled ? [.footnotes] : [])))
}

@Test func nr09bEndnotesFollowProducerNumbersRatherThanDefinitionLabelOrSourceOrder() throws {
    let source = "First[^b] and repeated[^b], second[^a].\n\n[^a]: A body.\n[^b]: B body.\n\n    A second block.\n"
    let doc = try endnoteDocument(source)
    let index = try #require(SemanticEndnoteIndex.prepare(doc))
    #expect(index.revision == doc.revision)
    #expect(index.notes.map(\.number) == [1, 2])
    #expect(index.notes.map(\.label) == ["b", "a"])
    #expect(index.bodyBlockIDs == Array(doc.blocks.dropLast(2)).map(\.id))
    guard case .paragraph(let runs) = try #require(doc.blocks.first).content else { Issue.record("Expected paragraph"); return }
    let refs = runs.runs.filter { $0.role == .footnoteFallback }
    try #require(refs.count == 3 && index.notes.count == 2)
    let resolved = try refs.map { run in try #require(index.reference(for: run.id)) }
    #expect(resolved.map(\.number) == [1, 1, 2])
    #expect(resolved.map(\.definitionID) == [index.notes[0].id, index.notes[0].id, index.notes[1].id])
    #expect(index.notes[0].referenceIDs == [refs[0].id, refs[1].id])
    #expect(index.notes[1].referenceIDs == [refs[2].id])
    let definition = try #require(doc.document.blocks.first { $0.id == index.notes[0].id })
    guard case .footnoteDefinition(let label, let blocks) = definition.content else { Issue.record("Expected definition"); return }
    #expect(label == "b")
    #expect(index.notes[0].blocks.map(\.id) == blocks.map(\.id))
    #expect(index.notes[0].blocks.count == 2)
    #expect(index.note(number: 0) == nil && index.note(number: 3) == nil)
    #expect(Array(doc.document.source.utf8) == Array(source.utf8))
}

@Test func nr09bEndnotesConserveTableAndQuoteReferenceOccurrencesAndDisabledProfile() throws {
    let source = "> Quoted[^n].\n\n| H |\n| --- |\n| Value[^n] |\n\nMissing[^unknown].\n\n[^n]: Note.\n"
    let doc = try endnoteDocument(source)
    let index = try #require(SemanticEndnoteIndex.prepare(doc))
    try #require(index.notes.count == 1)
    guard case .quote(let children) = try #require(doc.blocks.first).content,
          case .paragraph(let quoted) = try #require(children.first).content else { Issue.record("Expected quote"); return }
    let tableBlock = try #require(doc.blocks.first { if case .table = $0.content { true } else { false } })
    guard case .table(let table) = tableBlock.content else { Issue.record("Expected table"); return }
    let bodyRow = try #require(table.rows.last)
    let cell = try #require(bodyRow.cells.first)
    let first = try #require(quoted.runs.first { $0.role == .footnoteFallback })
    let second = try #require(cell.content.runs.first { $0.role == .footnoteFallback })
    #expect(index.notes[0].referenceIDs == [first.id, second.id])
    #expect(index.reference(for: first.id)?.number == 1)
    #expect(index.reference(for: second.id)?.definitionID == index.notes[0].id)
    let missing = try #require(doc.blocks.first { block in
        if case .paragraph(let p) = block.content { p.plainText.contains("Missing") } else { false }
    })
    guard case .paragraph(let literal) = missing.content else { Issue.record("Expected literal"); return }
    #expect(literal.runs.allSatisfy { index.reference(for: $0.id) == nil })
    let ordinary = try endnoteDocument(source, enabled: false)
    let disabled = try #require(SemanticEndnoteIndex.prepare(ordinary))
    #expect(disabled.notes.isEmpty && disabled.bodyBlockIDs == ordinary.blocks.map(\.id))
    #expect(disabled.reference(for: first.id) == nil)
}
