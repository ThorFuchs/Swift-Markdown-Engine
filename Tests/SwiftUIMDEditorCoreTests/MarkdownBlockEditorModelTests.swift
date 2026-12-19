// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import SwiftUIMDCore
import SwiftUIMDEditorCore

// The editor model: commands are synchronous, edits are applied in the
// background and in order, and a draft is never lost.

private let source = "# Title\n\nFirst paragraph.\n\nSecond paragraph.\n"

@MainActor private func editor(_ text: String = source,
                               policy: BlockNavigationPolicy = .semantic) throws -> MarkdownBlockEditorModel {
    MarkdownBlockEditorModel(document: try MarkdownPreparer().prepare(text, mathRecognition: .enabled), policy: policy)
}

@Test @MainActor func leavingABlockAppliesItsDraftAndKeepsEveryRow() async throws {
    let model = try editor()
    let ids = model.rows.map(\.id)
    await model.activate(ids[1])
    #expect(model.activeBlock == ids[1])
    #expect(model.draft == "First paragraph.")
    model.draft = "First paragraph, edited with $x$."
    await model.commit()
    #expect(model.activeBlock == nil)
    #expect(model.mode == .block)
    #expect(model.focus == ids[1])
    #expect(model.document.source == "# Title\n\nFirst paragraph, edited with $x$.\n\nSecond paragraph.\n")
    #expect(model.rows.map(\.id) == ids)
    let expected = try MarkdownPreparer().prepare(model.document.source, mathRecognition: .enabled)
    #expect(model.document.revision == expected.revision)
}

@Test @MainActor func leavingWithoutChangesParsesNothing() async throws {
    let model = try editor()
    let revision = model.document.revision
    await model.activate(model.rows[2].id)
    #expect(!model.hasChanges)
    await model.commit()
    #expect(model.activeBlock == nil)
    #expect(model.document.revision == revision)
}

@Test @MainActor func leavingDoesNotWaitAndShowsTheDraftUntilApplied() async throws {
    let model = try editor()
    let ids = model.rows.map(\.id)
    model.perform(.activate(ids[0], .end))
    #expect(model.caretRequest?.placement == .end)
    model.draft = "# New title"
    // Down across the last line: commit, focus the next block, no binding.
    #expect(model.perform(.crossEdge(.bottom, column: 3)))
    #expect(model.mode == .block)
    #expect(model.focus == ids[1])
    #expect(model.source(of: ids[0]) == "# New title")
    #expect(model.revealRequest?.block == ids[1])
    // Navigation goes on while the edit is applied.
    #expect(model.handle(.down))
    #expect(model.focus == ids[2])
    await model.settle()
    #expect(!model.isApplying)
    #expect(model.document.source.hasPrefix("# New title\n\n"))
    #expect(model.source(of: ids[0]) == "# New title")
}

@Test @MainActor func continuousCaretEditsTheNeighbourDirectly() async throws {
    let model = try editor(policy: .continuousCaret)
    let ids = model.rows.map(\.id)
    model.perform(.activate(ids[1], .start))
    model.draft = "First paragraph!"
    model.perform(.crossEdge(.bottom, column: 5))
    #expect(model.activeBlock == ids[2])
    #expect(model.draft == "Second paragraph.")
    #expect(model.caretRequest?.block == ids[2])
    #expect(model.caretRequest?.placement == .firstLine(column: 5))
    model.draft = "Second paragraph!"
    await model.commit()
    #expect(model.document.source == "# Title\n\nFirst paragraph!\n\nSecond paragraph!\n")
}

@Test @MainActor func editsOfTheSameBlockAreAppliedInOrder() async throws {
    let model = try editor()
    let id = model.rows[1].id
    for text in ["One.", "One. Two.", "One. Two. Three."] {
        model.perform(.activate(id, .end))
        #expect(model.draft == model.source(of: id))
        model.draft = text
        model.perform(.leaveContent)
    }
    await model.settle()
    #expect(model.document.source == "# Title\n\nOne. Two. Three.\n\nSecond paragraph.\n")
}

@Test @MainActor func aDraftThatSplitsKeepsItsRowForTheFirstBlock() async throws {
    let model = try editor()
    let ids = model.rows.map(\.id)
    await model.activate(ids[1])
    model.draft = "First half.\n\nSecond half."
    await model.commit()
    #expect(model.rows.count == 4)
    #expect(model.rows[1].id == ids[1])
    #expect(model.rows[3].id == ids[2])
    #expect(model.focus == ids[1])
}

@Test @MainActor func aFailedCommitKeepsTheDraftInTheEditor() async throws {
    let model = try editor()
    let id = model.rows[2].id
    await model.activate(id)
    let huge = String(repeating: "x", count: MarkdownPreparer.maximumInputBytes)
    model.draft = huge
    await model.commit()
    #expect(model.activeBlock == id)
    #expect(model.draft == huge)
    guard case .commitFailed(let block, let draft, _) = model.lastError else {
        Issue.record("expected a failed commit")
        return
    }
    #expect(block == id)
    #expect(draft == huge)
    #expect(model.document.source == source)
}

@Test @MainActor func cancelDropsTheDraft() async throws {
    let model = try editor()
    let revision = model.document.revision
    await model.activate(model.rows[1].id)
    model.draft = "Something else."
    model.cancel()
    #expect(model.activeBlock == nil)
    await model.settle()
    #expect(model.document.revision == revision)
}

@Test @MainActor func replacingTheDocumentDropsPendingEdits() async throws {
    let model = try editor()
    let ids = model.rows.map(\.id)
    model.perform(.activate(ids[1], .start))
    model.draft = "Changed."
    model.perform(.leaveContent)
    let other = try MarkdownPreparer().prepare("# Title\n\nFirst paragraph.\n\nThird.\n", mathRecognition: .enabled)
    model.replace(with: other)
    await model.settle()
    #expect(model.document.source == other.source)
    #expect(model.rows.prefix(2).map(\.id) == Array(ids.prefix(2)))
}
