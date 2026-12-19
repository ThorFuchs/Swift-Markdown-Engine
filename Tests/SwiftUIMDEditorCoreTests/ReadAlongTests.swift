// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import SwiftUIMDCore
import SwiftUIMDEditorCore

// Read-along marks the block under a spoken source range and scrolls to it,
// without touching focus, selection or the source.

private let source = "# Title\n\nFirst paragraph.\n\nSecond paragraph.\n"

@MainActor private func editor() throws -> MarkdownBlockEditorModel {
    MarkdownBlockEditorModel(document: try MarkdownPreparer().prepare(source, mathRecognition: .enabled))
}

@Test @MainActor func readAlongMarksTheOverlappingBlockAndRevealsIt() throws {
    let model = try editor()
    let ids = model.rows.map(\.id)
    let focus = model.focus
    model.highlightedSourceRange = 15..<20
    #expect(model.highlightedBlock == ids[1])
    #expect(model.revealRequest?.block == ids[1])
    #expect(model.focus == focus)
    #expect(model.mode == .block)
    model.highlightedSourceRange = 30..<31
    #expect(model.highlightedBlock == ids[2])
    model.highlightedSourceRange = 0..<44
    #expect(model.highlightedBlock == ids[0])
    model.highlightedSourceRange = 25..<27
    #expect(model.highlightedBlock == nil)
    model.highlightedSourceRange = 9..<9
    #expect(model.highlightedBlock == ids[1])
    model.highlightedSourceRange = nil
    #expect(model.highlightedBlock == nil)
    #expect(model.document.source == source)
}

@Test @MainActor func readAlongRevealsOnlyWhenTheBlockChanges() throws {
    let model = try editor()
    model.highlightedSourceRange = 9..<12
    let first = model.revealRequest
    model.highlightedSourceRange = 13..<16
    #expect(model.revealRequest == first)
}

@Test @MainActor func readAlongNeverMarksTheBlockBeingEdited() async throws {
    let model = try editor()
    let ids = model.rows.map(\.id)
    await model.activate(ids[1])
    model.highlightedSourceRange = 10..<12
    #expect(model.highlightedBlock == nil)
    #expect(model.draft == "First paragraph.")
    model.highlightedSourceRange = 28..<30
    #expect(model.highlightedBlock == ids[2])
    #expect(model.activeBlock == ids[1])
}

@Test @MainActor func readAlongFollowsEditsThatShiftTheSource() async throws {
    let model = try editor()
    let ids = model.rows.map(\.id)
    model.highlightedSourceRange = 27..<30
    #expect(model.highlightedBlock == ids[2])
    await model.activate(ids[0])
    model.draft = "# A much longer title"
    await model.commit()
    // The same bytes now fall inside the first paragraph.
    #expect(model.highlightedBlock == ids[1])
}
