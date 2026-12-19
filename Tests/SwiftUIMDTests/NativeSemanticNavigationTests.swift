// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftGFM
import SwiftUI
@testable import SwiftUIMD
import SwiftUIMDCore
import Testing
#if os(macOS)
import AppKit

private let navigationNativeSource = """
Alpha[^a] and beta[^b].

> Quoted again[^a].

[^b]: Second note.

[^a]: First note.
"""

private let notesConfiguration = MarkdownConfiguration(extensions: .gfm, options: [.footnotes])

/// Host fixture: records what it is asked to reveal.
@MainActor
private final class RecordingNavigator: NativeDocumentNavigator {
    private(set) var revealed: [NativeSemanticNavigationRequest] = []
    func reveal(_ request: NativeSemanticNavigationRequest) { revealed.append(request) }
}

private func navigationPlan(_ source: String = navigationNativeSource) throws -> SemanticCompoundCompositionPlan {
    let display = PreparedDisplayDocument(try MarkdownPreparer().prepare(source,
        configuration: notesConfiguration))
    return try #require(SemanticCompoundCompositionPlan.prepare(display,
        selection: try .canonicalDefault(mode: .light)))
}

@MainActor
private func firstParagraph(_ preparation: NativeSemanticDocumentPreparation) throws -> AttributedString {
    let root = try #require(preparation.sequence(preparation.root))
    guard case .paragraph(let paragraph) = try #require(root.blocks.first).content else {
        Issue.record("Expected semantic paragraph"); return AttributedString()
    }
    return paragraph.vertical.paint.text.attributedString
}

@MainActor
private func endnotes(_ preparation: NativeSemanticDocumentPreparation) throws -> [NativeSemanticEndnotePlacement] {
    try #require(preparation.sequence(preparation.root)).blocks.compactMap {
        if case .endnote(let note) = $0.content { return note } else { return nil }
    }
}

@Test @MainActor func nr09c3ReferencesStayInertWithoutNavigator() throws {
    _ = NSApplication.shared
    let plan = try navigationPlan()
    let notes = NativeSemanticNotes.prepare(navigator: nil, plan: plan)
    #expect(notes.revision == plan.revision)
    // The facts are kept; only activation needs a host navigator.
    #expect(notes.targets == plan.endnoteTargets && notes.targets.count == 2)
    #expect(notes.targets.flatMap(\.references).allSatisfy { notes.token(forRun: $0.runID) == nil })
    let preparation = try #require(try NativeSemanticSequenceRenderer.prepare(plan,
        availableWidth: 480, notes: notes))
    #expect(try firstParagraph(preparation).runs.allSatisfy { $0.link == nil })
    for note in try endnotes(preparation) {
        #expect(notes.backlinks(forNote: note.blockID).isEmpty)
        #expect(note.diagnostics.contains(.endnoteNavigationDeferred))
    }
}

@Test @MainActor func nr09c3ReferencesNavigateToTheirEndnoteThroughTheHost() throws {
    _ = NSApplication.shared
    let plan = try navigationPlan()
    let navigator = RecordingNavigator()
    let notes = NativeSemanticNotes.prepare(navigator: navigator, plan: plan)
    let first = try #require(notes.targets.first)
    let site = try #require(first.references.first)
    let token = try #require(notes.token(forRun: site.runID))
    #expect(token.scheme == NativeSemanticNotes.tokenScheme)
    #expect(notes.token(forRun: first.references[1].runID) != token)

    // The superscript number carries the token in the prepared text.
    let preparation = try #require(try NativeSemanticSequenceRenderer.prepare(plan,
        availableWidth: 480, notes: notes))
    let text = try firstParagraph(preparation)
    let linked = text.runs.compactMap { run in run.link.map { (String(text[run.range].characters), $0) } }
    #expect(linked.map(\.0) == ["1", "2"])
    #expect(linked.first?.1 == token)

    #expect(notes.route(token) != nil)
    #expect(navigator.revealed == [.endnote(number: 1,
        anchor: NativeSemanticAnchor(blockID: first.definitionBlockID))])
    // Foreign or external URLs are not note navigation.
    #expect(notes.route(URL(string: "https://example.com")!) == nil)
    let other = NativeSemanticNotes.prepare(navigator: navigator,
        plan: try navigationPlan(navigationNativeSource + "\nMore.\n"))
    let foreignSite = try #require(other.targets.first?.references.first)
    let foreign = try #require(other.token(forRun: foreignSite.runID))
    #expect(notes.route(foreign) == nil)
    #expect(navigator.revealed.count == 1)
    #expect(throws: NativeSemanticLinkError.foreignRevision) {
        _ = try NativeSemanticSequenceRenderer.prepare(plan, availableWidth: 480, notes: other)
    }
}

@Test @MainActor func nr09c3EndnotesOfferOneBacklinkPerActualReference() throws {
    _ = NSApplication.shared
    let plan = try navigationPlan()
    let navigator = RecordingNavigator()
    let notes = NativeSemanticNotes.prepare(navigator: navigator, plan: plan)
    let preparation = try #require(try NativeSemanticSequenceRenderer.prepare(plan,
        availableWidth: 480, notes: notes))
    let placed = try endnotes(preparation)
    try #require(placed.count == 2)
    for note in placed {
        #expect(!note.diagnostics.contains(.endnoteNavigationDeferred))
        let target = try #require(notes.targets.first { $0.definitionBlockID == note.blockID })
        let backlinks = notes.backlinks(forNote: note.blockID)
        #expect(backlinks == target.references.map {
            .reference(number: target.number, ordinal: $0.ordinal,
                anchor: NativeSemanticAnchor(blockID: $0.blockID))
        })
    }
    // Note 1 has two references: the paragraph and the quote.
    let first = try #require(notes.targets.first)
    let backlinks = notes.backlinks(forNote: first.definitionBlockID)
    #expect(backlinks.count == 2)
    #expect(notes.reveal(backlinks[1]))
    #expect(navigator.revealed == [backlinks[1]])
    // A request that is not one of this revision's own is refused.
    let forged = NativeSemanticNavigationRequest.reference(number: 1, ordinal: 9,
        anchor: NativeSemanticAnchor(blockID: first.definitionBlockID))
    #expect(!notes.reveal(forged))
    #expect(navigator.revealed.count == 1)

    #expect(SemanticAccessibilityText.backlink(number: 1, ordinal: 2, of: 2)
        == "Back to reference 2 of footnote 1")
    #expect(SemanticAccessibilityText.backlink(number: 2, ordinal: 1, of: 1)
        == "Back to reference of footnote 2")
}

@Test @MainActor func nr09c3SessionBindsNavigatorPerRevision() async throws {
    _ = NSApplication.shared
    let request = SemanticMarkdownRequest(source: .init(navigationNativeSource,
        configuration: notesConfiguration), style: try .canonicalDefault())
    let session = NativeSemanticDocumentSession()
    let navigator = RecordingNavigator()
    let key = NativeSemanticPresentationInputs(request: request, mode: .light, width: 480,
        imageCatalog: nil, highlightProvider: nil, codeTheme: nil, richProvider: nil,
        mathPointSize: 17, navigator: ObjectIdentifier(navigator))
    await session.load(key, resources: nil, highlighting: nil, richProvider: nil, navigator: navigator)
    guard case .ready(let value) = session.phase(for: key) else { Issue.record("Expected ready"); return }
    let notes = try #require(value.notes)
    #expect(notes.revision == value.display.revision)
    #expect(notes.targets.count == 2)
    #expect(try firstParagraph(value.preparation).runs.contains { $0.link != nil })
}
#endif
