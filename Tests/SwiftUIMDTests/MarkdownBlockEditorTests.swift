// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import SwiftUIMD
import SwiftUIMDCore
import SwiftUIMDEditor

// Block editor: the active block is source only; leaving it applies the edit.

#if os(macOS)
private let source = "# Title\n\nFirst paragraph.\n\nSecond paragraph.\n"

@MainActor private func editor() throws -> MarkdownBlockEditorModel {
    MarkdownBlockEditorModel(document: try MarkdownPreparer().prepare(source, mathRecognition: .enabled))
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

@Test @MainActor func activatingAnotherBlockLeavesTheActiveOneFirst() async throws {
    let model = try editor()
    let ids = model.rows.map(\.id)
    await model.activate(ids[0])
    model.draft = "# New title"
    await model.activate(ids[2])
    #expect(model.document.source.hasPrefix("# New title\n\n"))
    #expect(model.activeBlock == ids[2])
    #expect(model.draft == "Second paragraph.")
}

@Test @MainActor func cancelDropsTheDraft() async throws {
    let model = try editor()
    let revision = model.document.revision
    await model.activate(model.rows[1].id)
    model.draft = "Something else."
    model.cancel()
    #expect(model.activeBlock == nil)
    #expect(model.document.revision == revision)
}
#endif
