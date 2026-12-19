// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftGFM
import SwiftUIMDCore
import Testing

private let imageSource = """
![Alpha](img-a)

Text ![Beta](img-b) and [![Gamma](img-c)](https://example.com).

# Heading ![Delta](img-d)

> ![Epsilon](img-e)

| H |
| - |
| ![Zeta](img-f) |
"""

@Test func nr09b7PlanCollectsImageOccurrencesWithStandaloneEligibility() throws {
    let display = PreparedDisplayDocument(try MarkdownPreparer().prepare(imageSource))
    let plan = try #require(SemanticCompoundCompositionPlan.prepare(display,
        selection: try .canonicalDefault(mode: .light)))
    let images = plan.imageOccurrences
    try #require(images.count == 6)
    #expect(images.map(\.reference.destination) == ["img-a", "img-b", "img-c", "img-d", "img-e", "img-f"])
    #expect(images.map(\.reference.accessibilityLabel) == ["Alpha", "Beta", "Gamma", "Delta", "Epsilon", "Zeta"])
    // Sole unlinked paragraph images only; quote paragraphs included.
    #expect(images.map(\.standalone) == [true, false, false, false, true, false])
    #expect(images.allSatisfy { $0.id.revision == display.revision && $0.blockID.revision == display.revision })
    #expect(images[1].blockID == images[2].blockID)
    #expect(images[0].blockID == display.blocks[0].id)
    #expect(Set(images.map(\.id)).count == images.count)
}
