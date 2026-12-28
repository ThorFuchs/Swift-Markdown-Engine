// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import SwiftUIMDCore
import SwiftUIMDEditorCore

// Structural commands (D03), insertion slots, the launcher and the slash
// palette. Every result is compared with a whole-document parse.

private let source = "# Title\n\nFirst.\n\nSecond.\n\nThird.\n"

@MainActor private func editor(_ text: String = source) throws -> MarkdownBlockEditorModel {
    MarkdownBlockEditorModel(document: try MarkdownPreparer().prepare(text, mathRecognition: .enabled))
}

@MainActor private func expectConsistent(_ model: MarkdownBlockEditorModel) throws {
    let expected = try MarkdownPreparer().prepare(model.document.source, mathRecognition: .enabled)
    #expect(model.document.revision == expected.revision)
}

@Test @MainActor func deleteRemovesTheBlockAndOneSeparator() async throws {
    let model = try editor()
    let ids = model.rows.map(\.id)
    model.perform(.focus(ids[2]))
    #expect(model.handle(.delete))
    await model.settle()
    #expect(model.document.source == "# Title\n\nFirst.\n\nThird.\n")
    #expect(model.focus == ids[3])
    try expectConsistent(model)

    // The first block takes the separator after it.
    model.perform(.focusFirst)
    model.perform(.deleteBlocks)
    await model.settle()
    #expect(model.document.source == "First.\n\nThird.\n")
}

@Test @MainActor func deleteARange() async throws {
    let model = try editor()
    let ids = model.rows.map(\.id)
    model.perform(.focus(ids[1]))
    model.perform(.extendNext)
    model.perform(.deleteBlocks)
    await model.settle()
    #expect(model.document.source == "# Title\n\nThird.\n")
    #expect(model.mode == .block)
    #expect(model.focus == ids[3])
}

@Test @MainActor func moveKeepsTheSelectionOnTheMovedBlocks() async throws {
    let model = try editor()
    let ids = model.rows.map(\.id)
    model.perform(.focus(ids[1]))
    #expect(model.handle(.down, modifiers: .option))
    await model.settle()
    #expect(model.document.source == "# Title\n\nSecond.\n\nFirst.\n\nThird.\n")
    #expect(model.source(of: model.focus!) == "First.")
    model.perform(.extendPrevious)
    model.perform(.moveBlocks(up: true))
    await model.settle()
    #expect(model.document.source == "Second.\n\nFirst.\n\n# Title\n\nThird.\n")
    #expect(model.mode == .select)
    #expect(model.selectedSource() == "Second.\n\nFirst.")
    try expectConsistent(model)
}

@Test @MainActor func duplicateSelectsTheCopy() async throws {
    let model = try editor()
    let ids = model.rows.map(\.id)
    model.perform(.focus(ids[1]))
    #expect(model.handle(.character("d"), modifiers: .command))
    await model.settle()
    #expect(model.document.source == "# Title\n\nFirst.\n\nFirst.\n\nSecond.\n\nThird.\n")
    #expect(model.focus != ids[1])
    #expect(model.source(of: model.focus!) == "First.")
    try expectConsistent(model)
}

@Test @MainActor func anEmptySlotDisappearsWithoutAnEdit() async throws {
    let model = try editor()
    let revision = model.document.revision
    model.perform(.focus(model.rows[1].id))
    #expect(model.handle(.return, modifiers: .command))
    let slot = try #require(model.activeBlock)
    #expect(slot.isProvisional)
    #expect(model.palette != nil)
    #expect(model.slots(after: model.rows[1].id).map(\.id) == [slot])
    // Escape closes the launcher, a second Escape leaves the slot.
    model.perform(.leaveContent)
    #expect(model.palette == nil)
    #expect(model.mode == .content)
    model.perform(.leaveContent)
    await model.settle()
    #expect(model.slots.isEmpty)
    #expect(model.document.revision == revision)
    #expect(model.mode == .block)
}

@Test @MainActor func theLauncherInsertsATemplate() async throws {
    let model = try editor()
    let ids = model.rows.map(\.id)
    model.perform(.focus(ids[1]))
    model.perform(.insert(before: false))
    // A mnemonic selects its template; Return chooses it.
    model.draft = "t"
    #expect(model.palette?.selected?.id == "table")
    model.draft = "t\n"
    #expect(model.palette == nil)
    #expect(model.draft == "| Column | Column |\n| --- | --- |\n|  |  |")
    #expect(model.caretRequest?.placement == .offset(2))
    model.draft = "| A | B |\n| --- | --- |\n| 1 | 2 |"
    model.perform(.leaveContent)
    await model.settle()
    #expect(model.document.source == "# Title\n\nFirst.\n\n| A | B |\n| --- | --- |\n| 1 | 2 |\n\nSecond.\n\nThird.\n")
    #expect(model.rows.count == 5)
    #expect(model.focus == model.rows[2].id)
    #expect(model.rows.map(\.id).filter { ids.contains($0) } == ids)
    try expectConsistent(model)
}

@Test @MainActor func typingProseClosesTheLauncher() async throws {
    let model = try editor()
    model.perform(.focus(model.rows[0].id))
    model.perform(.insert(before: true))
    model.draft = "Th"
    model.draft = "The "
    #expect(model.palette == nil)
    model.draft = "The new first block."
    model.perform(.crossEdge(.bottom, column: 0))
    await model.settle()
    #expect(model.document.source == "The new first block.\n\n# Title\n\nFirst.\n\nSecond.\n\nThird.\n")
    #expect(model.mode == .block)
    #expect(model.focus == model.rows[1].id)
}

@Test @MainActor func theSlashPaletteFiltersAndMovesWithTheArrows() async throws {
    let model = try editor()
    model.perform(.focus(model.rows[3].id))
    model.perform(.insert(before: false))
    model.draft = "x"
    #expect(model.palette == nil)
    model.draft = ""
    model.draft = "/"
    #expect(model.palette?.isSlash == true)
    model.draft = "/li"
    #expect(model.palette?.selected?.id == "list")
    model.perform(.crossEdge(.bottom, column: 3))
    #expect(model.mode == .content)
    let second = try #require(model.palette?.selected)
    model.draft = "/li\n"
    #expect(model.draft == second.source)
    model.draft = second.source + "item"
    await model.commit()
    #expect(model.document.source.hasSuffix("Third.\n\n" + second.source + "item\n"))
    try expectConsistent(model)
}

@Test @MainActor func pastingInsertsBlocksAfterTheFocus() async throws {
    let model = try editor()
    model.perform(.focus(model.rows[0].id))
    #expect(model.insert("One.\n\nTwo."))
    await model.settle()
    #expect(model.document.source == "# Title\n\nOne.\n\nTwo.\n\nFirst.\n\nSecond.\n\nThird.\n")
    #expect(model.mode == .select)
    #expect(model.selectedSource() == "One.\n\nTwo.")
    try expectConsistent(model)
}

@Test @MainActor func insertingIntoAnEmptyDocument() async throws {
    let model = try editor("")
    #expect(model.rows.isEmpty)
    model.perform(.insert(before: false))
    model.draft = "Hello."
    await model.commit()
    #expect(model.document.source == "Hello.\n")
    #expect(model.rows.count == 1)
}

@Test func paletteMatchesMnemonicsThenPrefixesThenContents() {
    var palette = BlockPalette(isSlash: true)
    #expect(palette.matches.count == BlockTemplate.standard.count)
    palette.update(query: "c")
    #expect(palette.selected?.id == "code")
    palette.update(query: "head")
    #expect(palette.matches.map(\.id).prefix(3) == ["heading", "heading1", "heading3"])
    palette.update(query: "chart")
    // Not the Mermaid block, whose "flowchart" contains the word.
    #expect(palette.matches.map(\.id) == ["chart", "diagram"])
    palette.move(by: -1)
    #expect(palette.selection == palette.matches.count - 1)
    palette.update(query: "zzz")
    #expect(palette.matches.isEmpty)
}
