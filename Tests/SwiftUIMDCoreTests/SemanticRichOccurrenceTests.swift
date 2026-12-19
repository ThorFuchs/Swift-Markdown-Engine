// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftGFM
import SwiftUIMDCore
import Testing

private let richSource = """
Alpha $a$ text.[^n]

$$
b
$$

```mermaid
graph LR
A --> B
```

```swift
let c = 1
```

> Quote $d$.

- Item $e$

[^n]: Note $g$.
"""

@Test func nr09b7PlanCollectsRichOccurrencesInDocumentOrder() throws {
    let configuration = MarkdownConfiguration(extensions: .gfm, options: [.footnotes])
    let display = PreparedDisplayDocument(try MarkdownPreparer().prepare(richSource,
        configuration: configuration, mathRecognition: .enabled))
    let plan = try #require(SemanticCompoundCompositionPlan.prepare(display,
        selection: try .canonicalDefault(mode: .light)))
    let occurrences = plan.richOccurrences
    #expect(occurrences.map(\.placement) == [.inline, .block, .block, .inline, .inline, .inline])
    #expect(occurrences.map(\.source.kind) == [.mathInline, .mathDisplay, .mermaid,
        .mathInline, .mathInline, .mathInline])
    #expect(occurrences.map(\.source.source) == ["a", "b\n", "graph LR\nA --> B\n", "d", "e", "g"])
    #expect(occurrences.map(\.fallback) == ["$a$", "$$\nb\n$$", "graph LR\nA --> B\n", "$d$", "$e$", "$g$"])
    #expect(occurrences.allSatisfy { $0.id.revision == display.revision })
    #expect(Set(occurrences.map(\.id)).count == occurrences.count)
    // Disabled recognition: only the explicitly named fence remains.
    let plain = PreparedDisplayDocument(try MarkdownPreparer().prepare(richSource, configuration: configuration))
    let plainPlan = try #require(SemanticCompoundCompositionPlan.prepare(plain,
        selection: try .canonicalDefault(mode: .light)))
    #expect(plainPlan.richOccurrences.map(\.source.kind) == [.mermaid])
}
