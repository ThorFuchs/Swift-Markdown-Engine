// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftGFM
import SwiftUIMDCore
import Testing

private typealias DC = SemanticStyleContract

private let canonicalSource = """
# Title

Body with **strong**, *emphasis*, `code` and a [link](https://example.com).

- one
- [x] done

> Quoted.

```swift
let value = 1
```

---

| A | B |
| - | - |
| 1 | 2 |
"""

@Test func nr09b7EmbeddedCanonicalDefaultIsAdmittedMarkdownV2() throws {
    let snapshot = try SemanticStyleSnapshot.canonicalDefault()
    #expect(SemanticStyleSnapshot.canonicalDefaultDonorRevision == "814c00c56b3421c07452d524c970527357b70158")
    #expect(snapshot.purpose == .saved)
    #expect(snapshot.theme.profile == .markdownV2)
    #expect(snapshot.theme.identity.id == UUID(uuidString: "00000000-0000-4000-8000-000000000108"))
    #expect(snapshot.theme.identity.revision == 1)
    #expect(snapshot.theme.identity.name == "View Markdown Default · Coverage v2")
    // Donor-resolved values, not hand-written defaults (Editorial Classic palette).
    #expect(snapshot.mode(.light).paper.hex == "#FAF8F3")
    #expect(snapshot.mode(.dark).paper.hex == "#292824")
    for mode in [DC.ResolvedThemeColorMode.light, .dark] {
        let resolved = snapshot.mode(mode)
        #expect(resolved.styles.map(\.role) == DC.ThemeRoleProfile.markdownV2.roles)
        let body = try #require(resolved.style(for: .body))
        #expect(body.font == .georgia && body.size?.value == 17 && body.size?.unit == .px)
        #expect(resolved.style(for: .code)?.font == .menlo)
        #expect(resolved.style(for: .thematicBreak)?.layout.before?.value == 16)
    }
    // The donor's own projection diagnostic is conserved, not hidden.
    #expect(snapshot.theme.diagnostics.map(\.role) == [.tableHeader])
    #expect(snapshot.theme.diagnostics.map(\.mode) == [.dark])
    // Repeated access yields the identical admitted value.
    #expect(try SemanticStyleSnapshot.canonicalDefault() == snapshot)
}

@Test func nr09b7CanonicalDefaultComposesEveryBlockInBothModes() throws {
    let configuration = MarkdownConfiguration(extensions: .gfm, options: [])
    let display = PreparedDisplayDocument(try MarkdownPreparer().prepare(canonicalSource, configuration: configuration))
    for mode in [DC.ResolvedThemeColorMode.light, .dark] {
        let selection = try SemanticStyleSelection.canonicalDefault(mode: mode)
        #expect(selection.mode == mode)
        #expect(selection.adjustments == .init())
        let plan = try #require(SemanticCompoundCompositionPlan.prepare(display, selection: selection))
        for block in display.blocks {
            let path = try #require(plan.context.rolePath(for: block.id))
            #expect(SemanticTypographyProjection.resolve(selection: selection, rolePath: path) != nil)
        }
        let heading = try #require(display.blocks.first)
        let path = try #require(plan.context.rolePath(for: heading.id))
        let title = try #require(SemanticTypographyProjection.resolve(selection: selection, rolePath: path))
        #expect(title.font == .helveticaNeue && title.logicalFontPixels == 34 && title.weight == 700)
    }
}
