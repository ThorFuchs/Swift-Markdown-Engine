// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftUIMDCore
import Testing

// Performance review P0-1: stable row identity across revisions.

private func prepare(_ source: String) throws -> PreparedMarkdownDocument {
    try MarkdownPreparer().prepare(source, mathRecognition: .enabled)
}

private func ids(_ model: MarkdownDocumentModel) -> [MarkdownBlockID] { model.rows.map(\.id) }

@Test func modelEditingOneBlockKeepsEveryRowIdentity() throws {
    var model = MarkdownDocumentModel(try prepare("# Title\n\nFirst.\n\nSecond.\n\n- a\n- b\n"))
    let before = ids(model)
    let change = model.update(to: try prepare("# Title\n\nFirst.\n\nSecond, edited.\n\n- a\n- b\n"))
    #expect(ids(model) == before)
    #expect(change.inserted.isEmpty && change.removed.isEmpty)
    #expect(change.changed == [before[2]])
    // Rows carry the blocks of the new revision.
    #expect(model.rows.map(\.block.id) == model.document.blocks.map(\.id))
    #expect(model.id(of: model.document.blocks[2].id) == before[2])
}

@Test func modelInsertAndDeleteKeepTheOtherRows() throws {
    var model = MarkdownDocumentModel(try prepare("Alpha.\n\nBeta.\n\nGamma.\n"))
    let before = ids(model)
    let inserted = model.update(to: try prepare("Alpha.\n\nNew.\n\nBeta.\n\nGamma.\n"))
    #expect(inserted.inserted.count == 1 && inserted.removed.isEmpty && inserted.changed.isEmpty)
    #expect(ids(model)[0] == before[0] && ids(model)[2] == before[1] && ids(model)[3] == before[2])
    #expect(!before.contains(ids(model)[1]))

    let removed = model.update(to: try prepare("Alpha.\n\nGamma.\n"))
    #expect(ids(model) == [before[0], before[2]])
    #expect(removed.removed.count == 2 && removed.inserted.isEmpty)
}

@Test func modelSplittingABlockKeepsTheEditedRow() throws {
    var model = MarkdownDocumentModel(try prepare("Alpha.\n\nOne two.\n\nOmega.\n"))
    let before = ids(model)
    let change = model.update(to: try prepare("Alpha.\n\nOne\n\ntwo.\n\nOmega.\n"))
    #expect(ids(model).count == 4)
    #expect(ids(model)[0] == before[0] && ids(model)[1] == before[1] && ids(model)[3] == before[2])
    #expect(change.changed == [before[1]] && change.inserted.count == 1)
}

@Test func modelMovedAndRepeatedBlocksKeepIdentityInOrder() throws {
    var model = MarkdownDocumentModel(try prepare("Same.\n\nA.\n\nSame.\n\nB.\n"))
    let before = ids(model)
    model.update(to: try prepare("A.\n\nSame.\n\nSame.\n\nB.\n"))
    let after = ids(model)
    #expect(Set(after).count == 4)
    // The moved block and the unchanged tail keep their rows; the repeated
    // block whose position no longer matches gets a new row.
    #expect(after[0] == before[1] && after[2] == before[2] && after[3] == before[3])
    #expect(!before.contains(after[1]))
}

@Test func modelIdenticalRevisionChangesNothing() throws {
    let source = "Alpha.\n\nBeta.\n"
    var model = MarkdownDocumentModel(try prepare(source))
    let before = ids(model)
    let change = model.update(to: try prepare(source))
    #expect(change.isEmpty && ids(model) == before)
    #expect(model.row(before[1])?.block.contentKey == model.document.blocks[1].contentKey)
}
