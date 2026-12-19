// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftGFM
import SwiftUIMDCore
import Testing

private let navigationSource = """
Alpha[^a] and beta[^b].

> Quoted again[^a].

| H |
| - |
| cell[^b] |

[^b]: Second note.

[^a]: First note.
"""

@Test func nr09c3PlanDerivesEndnoteTargetsFromTheValidatedIndex() throws {
    let display = PreparedDisplayDocument(try MarkdownPreparer().prepare(navigationSource,
        configuration: MarkdownConfiguration(extensions: .gfm, options: [.footnotes])))
    let plan = try #require(SemanticCompoundCompositionPlan.prepare(display,
        selection: try .canonicalDefault(mode: .light)))
    let index = try #require(plan.context.endnotes)
    let targets = plan.endnoteTargets
    try #require(targets.count == 2)
    #expect(targets.map(\.number) == [1, 2])
    #expect(targets.map(\.definitionBlockID) == index.notes.map(\.id))
    for target in targets {
        let note = try #require(index.note(number: target.number))
        // Every actual reference run, in document order, with its block.
        #expect(target.references.map(\.runID) == note.referenceIDs)
        #expect(target.references.map(\.ordinal) == Array(1...note.referenceIDs.count))
        for site in target.references {
            #expect(index.reference(for: site.runID)?.number == target.number)
            #expect(site.blockID != target.definitionBlockID)
        }
    }
    // Note 1 is referenced in the paragraph and the quote; note 2 in the
    // paragraph and the table: four distinct sites in three blocks.
    let sites = targets.flatMap(\.references)
    #expect(sites.count == 4)
    #expect(Set(sites.map(\.blockID)).count == 3)
    #expect(sites.allSatisfy { $0.runID.revision == display.revision && $0.blockID.revision == display.revision })

    let plain = PreparedDisplayDocument(try MarkdownPreparer().prepare("No notes here."))
    let plainPlan = try #require(SemanticCompoundCompositionPlan.prepare(plain,
        selection: try .canonicalDefault(mode: .light)))
    #expect(plainPlan.endnoteTargets.isEmpty)
    #expect(SemanticAccessibilityText.backlink(number: 1, ordinal: 1, of: 1)
        == "Back to reference of footnote 1")
}
