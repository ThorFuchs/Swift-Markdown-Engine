// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftUIMDCore
import Testing

private let linkSource = """
See [the **guide**](https://example.com/guide "Guide") and [mail](mailto:a@example.com).

# Heading [anchor](#section)

> - Item [bad](<a b>) and [rel](docs/page.md)

| H |
| - |
| [cell](https://example.com/cell) |
"""

@Test func nr09cPlanCollectsTypedLinkOccurrencesWithStrictURLs() throws {
    let display = PreparedDisplayDocument(try MarkdownPreparer().prepare(linkSource))
    let plan = try #require(SemanticCompoundCompositionPlan.prepare(display,
        selection: try .canonicalDefault(mode: .light)))
    let links = plan.linkOccurrences
    try #require(links.count == 6)
    #expect(links.map(\.destination) == ["https://example.com/guide", "mailto:a@example.com", "#section",
                                         "a b", "docs/page.md", "https://example.com/cell"])
    #expect(links.map(\.text) == ["the guide", "mail", "anchor", "bad", "rel", "cell"])
    // A styled link spans several runs but is one occurrence.
    #expect(links[0].text == "the guide" && links[0].runIDs.count == 2 && links[0].id == links[0].runIDs[0])
    #expect(links[0].title == "Guide" && links[1].title.isEmpty)
    #expect(links[0].url?.absoluteString == "https://example.com/guide")
    #expect(links[2].url?.absoluteString == "#section")
    // Invalid destinations are refused, never percent-repaired.
    let bad = try #require(links.first { $0.text == "bad" })
    #expect(bad.destination == "a b" && bad.url == nil)
    #expect(links.first { $0.text == "rel" }?.url?.absoluteString == "docs/page.md")
    #expect(links.allSatisfy { $0.id.revision == display.revision && $0.blockID.revision == display.revision })
    #expect(Set(links.flatMap(\.runIDs)).count == links.flatMap(\.runIDs).count)
}
