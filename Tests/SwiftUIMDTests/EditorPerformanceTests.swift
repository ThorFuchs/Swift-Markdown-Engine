// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftUI
import Testing
@testable import SwiftUIMD
import SwiftUIMDCore

// Block-editor performance review (2026-12-13): P0-1, P0-3, P1-1.

#if os(macOS)
import AppKit

private func rowInputs(_ request: SemanticMarkdownRequest, width: Double = 480)
    -> NativeSemanticPresentationInputs {
    .init(request: request, mode: .light, width: width, imageCatalog: nil, highlightProvider: nil,
        codeTheme: nil, richProvider: nil, mathPointSize: 0)
}

// P0-1: a host stack keyed by the model's stable rows keeps one session per
// row across an edit; only the edited row lays out again.
@Test @MainActor func modelRowsKeepEveryUnchangedPresentation() throws {
    _ = NSApplication.shared
    let style = try SemanticStyleSnapshot.canonicalDefault()
    let store = SemanticPlanStore()
    var model = MarkdownDocumentModel(try MarkdownPreparer().prepare(
        "# Title\n\nFirst paragraph.\n\nSecond paragraph.\n\n- a\n- b\n"))
    var sessions: [MarkdownBlockID: NativeSemanticDocumentSession] = [:]
    var preparations: [MarkdownBlockID: Int] = [:]
    for row in model.rows {
        let session = NativeSemanticDocumentSession(plans: store, engines: MarkdownEngineHost())
        session.present(rowInputs(.init(document: model.document, block: row.block.id, style: style)),
            resources: nil, highlighting: nil, richProvider: nil)
        sessions[row.id] = session
        preparations[row.id] = session.statistics().nativePreparations
    }
    let edited = model.rows[2].id
    let change = model.update(to: try MarkdownPreparer().prepare(
        "# Title\n\nFirst paragraph.\n\nSecond paragraph, edited.\n\n- a\n- b\n"))
    #expect(change.changed == [edited] && change.inserted.isEmpty && change.removed.isEmpty)
    for row in model.rows {
        let session = try #require(sessions[row.id])
        let inputs = rowInputs(.init(document: model.document, block: row.block.id, style: style))
        session.present(inputs, resources: nil, highlighting: nil, richProvider: nil)
        guard case .ready = session.phase(for: inputs) else {
            Issue.record("Row \(row.id) is not ready")
            continue
        }
        if row.id == edited {
            #expect(session.statistics().keptPresentations == 0)
            #expect(session.statistics().nativePreparations == (preparations[row.id] ?? 0) + 1)
        } else {
            #expect(session.statistics().keptPresentations == 1)
            #expect(session.statistics().nativePreparations == preparations[row.id])
        }
    }
}

// P0-3: equal inputs compare without the source text; another revision or
// block is unequal.
@Test func preparedRequestsCompareByRevisionAndBlock() throws {
    let style = try SemanticStyleSnapshot.canonicalDefault()
    let a = try MarkdownPreparer().prepare("Alpha.\n\nBeta.\n")
    let same = try MarkdownPreparer().prepare("Alpha.\n\nBeta.\n")
    let other = try MarkdownPreparer().prepare("Alpha.\n\nGamma.\n")
    #expect(SemanticMarkdownRequest(document: a, style: style) == SemanticMarkdownRequest(document: same, style: style))
    #expect(SemanticMarkdownRequest(document: a, style: style) != SemanticMarkdownRequest(document: other, style: style))
    #expect(SemanticMarkdownRequest(document: a, block: a.blocks[0].id, style: style)
        != SemanticMarkdownRequest(document: a, block: a.blocks[1].id, style: style))
    #expect(SemanticMarkdownRequest(document: a, style: style)
        != SemanticMarkdownRequest(source: .init(a.source), style: style))
    #expect(try SemanticStyleSnapshot.canonicalDefault() == style)
}

// P1-1: prewarming builds the shared plan and display off the main actor;
// a view of the revision then builds neither.
@Test @MainActor func prewarmedRevisionNeedsNoPlanOnTheMainActor() async throws {
    _ = NSApplication.shared
    let style = try SemanticStyleSnapshot.canonicalDefault()
    let marker = UUID().uuidString
    let document = try MarkdownPreparer().prepare("# Prewarm \(marker)\n\nBody $x$ text.\n\n- one\n- two\n",
        mathRecognition: .enabled)
    await MarkdownView.prewarm(document, style: style, colorScheme: .light)
    let displays = SemanticPlanStore.shared.displayBuilds
    let session = NativeSemanticDocumentSession(plans: .shared, engines: MarkdownEngineHost())
    let inputs = rowInputs(.init(document: document, block: document.blocks[1].id, style: style))
    session.present(inputs, resources: nil, highlighting: nil, richProvider: nil)
    guard case .ready = session.phase(for: inputs) else {
        Issue.record("Expected a ready presentation")
        return
    }
    #expect(session.statistics().planBuilds == 0)
    #expect(SemanticPlanStore.shared.displayBuilds == displays)
}

#endif
