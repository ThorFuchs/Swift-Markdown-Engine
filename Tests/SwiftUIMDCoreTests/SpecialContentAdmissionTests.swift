// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftGFM
import SwiftUIMDCore
import Testing

// NR10.5 R1: open special-content kinds and one explicit admission table.

private let mixed = """
Alpha $a$ text.

$$
b
$$

```math
c
```

```mermaid
graph LR
A --> B
```

```vega
{"mark": "bar"}
```

```swift
let d = 1
```
"""

private func plan(_ admission: SpecialContentAdmission) throws -> SemanticCompoundCompositionPlan {
    let display = PreparedDisplayDocument(try MarkdownPreparer().prepare(mixed,
        configuration: MarkdownConfiguration(extensions: .gfm), mathRecognition: .enabled))
    return try #require(SemanticCompoundCompositionPlan.prepare(display,
        selection: try .canonicalDefault(mode: .light), admission: admission))
}

private func codes(_ markdown: String) throws -> [PreparedCode] {
    try MarkdownPreparer().prepare(markdown).blocks.compactMap { block -> PreparedCode? in
        if case .code(let code) = block.content { return code }
        return nil
    }
}

@Test func nr105KindsAreOpenValidatedIdentifiers() throws {
    #expect(SpecialContentKind.mathInline.id == "math.inline")
    #expect(SpecialContentKind.mathDisplay.id == "math.display")
    #expect(SpecialContentKind.mermaid.id == "diagram.mermaid")
    #expect(SpecialContentKind.mathInline.placement == .inline)
    #expect(SpecialContentKind.mathDisplay.placement == .block)
    #expect(SpecialContentKind.mermaid.utf8Limit == 32768)
    #expect(SpecialContentKind.mathDisplay.utf8Limit == 16384)
    let vega = try #require(SpecialContentKind(id: "diagram.vega", placement: .block, utf8Limit: 4096))
    #expect(vega != .mermaid)
    // Lower-case ASCII, digits, '.', '-'; bounded name and limit.
    #expect(SpecialContentKind(id: "", placement: .block, utf8Limit: 1) == nil)
    #expect(SpecialContentKind(id: "Diagram.Vega", placement: .block, utf8Limit: 1) == nil)
    #expect(SpecialContentKind(id: "diagram vega", placement: .block, utf8Limit: 1) == nil)
    #expect(SpecialContentKind(id: String(repeating: "a", count: 65), placement: .block, utf8Limit: 1) == nil)
    #expect(SpecialContentKind(id: "diagram.vega", placement: .block, utf8Limit: 0) == nil)
    #expect(SpecialContentKind(id: "diagram.vega", placement: .block, utf8Limit: 1_048_577) == nil)
    #expect(SpecialContentKind(id: "diagram.vega", placement: [], utf8Limit: 1) == nil)
}

@Test func nr105StandardAdmissionKeepsTheExistingExactFences() throws {
    let all = try codes("""
    ```math
    x
    ```

    ```mermaid
    g
    ```

    ```math extra
    y
    ```

    ```Mermaid
    z
    ```

        indented math

    ```vega
    v
    ```
    """)
    #expect(all.count == 6)
    let kinds = all.map { SpecialContentAdmission.standard.kind(for: $0) }
    #expect(kinds == [.mathDisplay, .mermaid, nil, nil, nil, nil])
    #expect(SpecialContentAdmission.standard.kind(for: .typedInlineFormula) == .mathInline)
    #expect(SpecialContentAdmission.standard.kind(for: .typedDisplayFormula) == .mathDisplay)
    #expect(SpecialContentAdmission.none.kind(for: all[0]) == nil)
    #expect(SpecialContentAdmission.none.kind(for: .typedInlineFormula) == nil)
    let source = try #require(RichArtifactSource(code: all[0], admission: .standard))
    #expect(source == RichArtifactSource(kind: .mathDisplay, source: "x\n"))
}

@Test func nr105AdmissionTableRefusesAmbiguousOrMisplacedClaims() throws {
    let vega = try #require(SpecialContentKind(id: "diagram.vega", placement: .block, utf8Limit: 4096))
    #expect(throws: SpecialContentAdmissionError.duplicateSource(.fence("vega"))) {
        try SpecialContentAdmission([(.fence("vega"), vega), (.fence("vega"), .mermaid)])
    }
    #expect(throws: SpecialContentAdmissionError.invalidFence("vega lite")) {
        try SpecialContentAdmission([(.fence("vega lite"), vega)])
    }
    #expect(throws: SpecialContentAdmissionError.invalidFence("")) {
        try SpecialContentAdmission([(.fence(""), vega)])
    }
    #expect(throws: SpecialContentAdmissionError.placementMismatch(.typedInlineFormula, vega)) {
        try SpecialContentAdmission([(.typedInlineFormula, vega)])
    }
    #expect(throws: SpecialContentAdmissionError.placementMismatch(.fence("math"), .mathInline)) {
        try SpecialContentAdmission([(.fence("math"), .mathInline)])
    }
    let extended = try SpecialContentAdmission.standard.adding(.fence("vega"), vega)
    #expect(extended != .standard)
    #expect(throws: SpecialContentAdmissionError.duplicateSource(.fence("mermaid"))) {
        try SpecialContentAdmission.standard.adding(.fence("mermaid"), vega)
    }
}

@Test func nr105PlanOccurrencesAndRolesFollowTheAdmission() throws {
    let standard = try plan(.standard)
    #expect(standard.richOccurrences.map(\.source.kind) == [.mathInline, .mathDisplay, .mathDisplay, .mermaid])

    let vega = try #require(SpecialContentKind(id: "diagram.vega", placement: .block, utf8Limit: 4096))
    let extended = try plan(try SpecialContentAdmission.standard.adding(.fence("vega"), vega))
    #expect(extended.richOccurrences.map(\.source.kind) == [.mathInline, .mathDisplay, .mathDisplay, .mermaid, vega])
    #expect(extended.richOccurrences.last?.source.source == "{\"mark\": \"bar\"}\n")
    #expect(extended.richOccurrences.last?.fallback == "{\"mark\": \"bar\"}\n")

    // No admission: nothing is special; every fence stays an ordinary code block.
    let none = try plan(.none)
    #expect(none.richOccurrences.isEmpty)
    let display = PreparedDisplayDocument(try MarkdownPreparer().prepare(mixed,
        configuration: MarkdownConfiguration(extensions: .gfm), mathRecognition: .enabled))
    let fenceIDs = display.blocks.compactMap { block -> PreparedNodeID? in
        if case .code = block.content { return block.id }
        return nil
    }
    #expect(fenceIDs.count == 4)
    let noneRoles = SemanticRoleContextIndex(display, admission: .none)
    #expect(fenceIDs.allSatisfy { noneRoles.rolePath(for: $0)?.last == .code })
    let standardRoles = SemanticRoleContextIndex(display, admission: .standard)
    #expect(fenceIDs.map { standardRoles.rolePath(for: $0)?.last } == [.displayMath, .diagram, .code, .code])
    #expect(standard.admission == .standard && none.admission == .none)
}

@Test func nr105RequestLimitIsTheKindsDeclaredLimit() throws {
    let small = try #require(SpecialContentKind(id: "diagram.small", placement: .block, utf8Limit: 4))
    #expect(RichArtifactRequest(content: .init(kind: small, source: "abcd")) != nil)
    #expect(RichArtifactRequest(content: .init(kind: small, source: "abcde")) == nil)
}
