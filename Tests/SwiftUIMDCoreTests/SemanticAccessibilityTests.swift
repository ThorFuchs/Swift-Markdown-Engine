// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftUIMDCore
import Testing

private let accessibilitySource = """
# Title

### Third $x^2$ level

- [x] done
- [ ] open
- plain

> 1. one
> 2. two

| A | B |
| - | - |
| 1 | ![chart](c.png) |
| 3 | ![](blank.png) |

$$
a+b
$$
"""

@Test func nr09c2PlanDerivesBlockAndInlineAccessibilityFromTypedContent() throws {
    let display = PreparedDisplayDocument(try MarkdownPreparer().prepare(accessibilitySource,
        mathRecognition: .enabled))
    let plan = try #require(SemanticCompoundCompositionPlan.prepare(display,
        selection: try .canonicalDefault(mode: .light)))
    let blocks = plan.blockAccessibility
    let values = display.blocks.compactMap { blocks[$0.id] }
    // Document order over the root; the quoted list is nested.
    #expect(values == [.heading(level: 1), .heading(level: 3),
                       .list(ordered: false, items: 3, checkedTasks: 1, uncheckedTasks: 1),
                       .table(rows: 3, columns: 2, headerRows: 1),
                       .displayFormula(source: "a+b\n")])
    #expect(Set(blocks.values).contains(.list(ordered: true, items: 2, checkedTasks: 0, uncheckedTasks: 0)))
    #expect(blocks.count == 6)
    #expect(blocks.keys.allSatisfy { $0.revision == display.revision })

    let inline = plan.inlineAccessibility
    #expect(Set(inline.values) == [.formula(source: "x^2"), .image(alt: "chart"), .image(alt: "")])
    #expect(inline.count == 3)

    typealias T = SemanticAccessibilityText
    #expect(T.describe(.heading(level: 2)) == nil)
    #expect(T.describe(.list(ordered: false, items: 3, checkedTasks: 1, uncheckedTasks: 1))
        == "List, 3 items, 1 of 2 tasks done")
    #expect(T.describe(.list(ordered: true, items: 1, checkedTasks: 0, uncheckedTasks: 0))
        == "Numbered list, 1 item")
    #expect(T.describe(.table(rows: 3, columns: 2, headerRows: 1)) == "Table, 3 rows, 2 columns")
    #expect(T.describe(.table(rows: 1, columns: 1, headerRows: 1)) == "Table, 1 row, 1 column")
    // The exact literal is conserved; only the spoken text is trimmed.
    #expect(T.describe(.displayFormula(source: "a+b\n")) == "Formula, a+b")
    #expect(T.describe(.formula(source: "x^2")) == "Formula, x^2")
    #expect(T.describe(.image(alt: "chart")) == "Image, chart")
    #expect(T.describe(.image(alt: "")) == "Image")
    #expect(T.linkAction("guide") == "Open link, guide")
}
