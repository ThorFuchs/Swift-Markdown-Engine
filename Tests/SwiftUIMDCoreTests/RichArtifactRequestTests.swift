// SPDX-License-Identifier: Apache-2.0
import SwiftUIMDCore
import Testing

@Test func richFenceAdmissionUsesTypedASTNotSourceScanning() throws {
    let markdown = """
    A dollar formula $x$ and `math` are ordinary inline text.

    ```math
    x^2
    ```

    ```mermaid
    graph LR
      A --> B
    ```

    ```math extra
    y
    ```

        indented math

    ```swift
    let a = 1
    ```
    """
    let doc = try MarkdownPreparer().prepare(markdown)
    let codes = doc.blocks.compactMap { block -> PreparedCode? in
        if case .code(let code) = block.content { return code }
        return nil
    }
    #expect(codes.count == 5)
    let admitted = codes.compactMap { RichArtifactSource(code: $0, admission: .standard) }
    #expect(admitted.map(\.kind) == [.mathDisplay, .mermaid])
    #expect(admitted.first?.source == "x^2\n")
}

@Test func richArtifactKeysAreByteExactAndContextSensitive() throws {
    let a = RichArtifactSource(kind: .mathInline, source: "é")
    let b = RichArtifactSource(kind: .mathInline, source: "e\u{0301}")
    #expect(a.source == b.source)
    #expect(a != b)
    let base = try #require(RichArtifactRequest(content: a))
    #expect(base != RichArtifactRequest(content: b))
    #expect(base != RichArtifactRequest(content: a, appearance: .dark))
    #expect(base != RichArtifactRequest(content: a, mathPointSize: 20))
    #expect(base != RichArtifactRequest(content: .init(kind: .mathDisplay, source: a.source)))
    #expect(Set([a, b]).count == 2)
}

@Test func richRequestsAreBoundedAndRejectInvalidSize() {
    let a = RichArtifactSource(kind: .mathInline, source: "x")
    #expect(RichArtifactRequest(content: a, mathPointSize: .nan) == nil)
    #expect(RichArtifactRequest(content: a, mathPointSize: 0) == nil)
    #expect(RichArtifactRequest(content: .init(kind: .mathDisplay, source: "")) == nil)
    #expect(RichArtifactRequest(content: .init(kind: .mathDisplay, source: String(repeating: "x", count: 16385))) == nil)
    #expect(RichArtifactRequest(content: .init(kind: .mermaid, source: String(repeating: "x", count: 32769))) == nil)
}

// 0.2.0 (P0-7): ink and size travel with the style, not the appearance.
@Test func v020ArtworkRequestsCarryTheRoleInk() throws {
    let a = RichArtifactSource(kind: .mathInline, source: "x")
    let red = try #require(SemanticStyleContract.ResolvedThemeColor(hex: "#CC0000"))
    let plain = try #require(RichArtifactRequest(content: a))
    let inked = try #require(RichArtifactRequest(content: a, foreground: red))
    #expect(plain.foreground == nil && plain.inkHex == "#000000")
    #expect(RichArtifactRequest(content: a, appearance: .dark)?.inkHex == "#FFFFFF")
    #expect(inked.inkHex == "#CC0000")
    #expect(plain != inked)
    #expect(Set([plain, inked, RichArtifactRequest(content: a, foreground: red)!]).count == 2)
}

@Test func v020ArtworkStyleFollowsTheOccurrenceRole() throws {
    let source = "# Head $h$\n\nBody $x$.\n\n$$\ny\n$$\n"
    let display = PreparedDisplayDocument(try MarkdownPreparer().prepare(source, mathRecognition: .enabled))
    for mode in [SemanticStyleContract.ResolvedThemeColorMode.light, .dark] {
        let selection = try SemanticStyleSelection.canonicalDefault(mode: mode)
        let plan = try #require(SemanticCompoundCompositionPlan.prepare(display, selection: selection))
        let occurrences = plan.richOccurrences
        #expect(occurrences.count == 3)
        let styles = occurrences.map { plan.artworkStyle(for: $0.id) }
        // The heading's formula is set at the heading size, larger than body.
        #expect(styles[0].pointSize > styles[1].pointSize)
        for (occurrence, style) in zip(occurrences, styles) {
            let path = try #require(plan.context.rolePath(for: occurrence.id))
            #expect(style.ink == SemanticPaintProjection.foreground(selection: selection, rolePath: path)?.color)
            #expect(style.ink != nil)
            #expect((1...128).contains(style.pointSize))
        }
    }
    let light = try #require(SemanticCompoundCompositionPlan.prepare(display,
        selection: try SemanticStyleSelection.canonicalDefault(mode: .light)))
    let dark = try #require(SemanticCompoundCompositionPlan.prepare(display,
        selection: try SemanticStyleSelection.canonicalDefault(mode: .dark)))
    let id = light.richOccurrences[1].id
    #expect(light.artworkStyle(for: id).ink != dark.artworkStyle(for: id).ink)
}

@Test func mathDefinitionsReachOnlyLaterFormulas() throws {
    let markdown = #"""
    First $a$.

    > $\gdef\R{\mathbb{R}}$ then $\R$

    ```math
    \global\let\v\vec
    ```

    `\gdef\no{x}` and $\def\local{y}\local$

    $$
    \v{x} \in \R
    $$
    """#
    let document = try MarkdownPreparer().prepare(markdown, mathRecognition: .enabled)
    let definitions = MathDefinitions(document)
    let plan = try #require(SemanticCompoundCompositionPlan.prepare(PreparedDisplayDocument(document),
        selection: SemanticStyleSelection(snapshot: .canonicalDefault(), mode: .light, adjustments: .init())))
    let first = #"\gdef\R{\mathbb{R}}"#, second = "\\global\\let\\v\\vec\n"
    #expect(plan.richOccurrences.map { definitions.sources(before: $0.id) } ==
        [[], [], [first], [first], [first, second], [first, second]])
    #expect(MathDefinitions(try MarkdownPreparer().prepare("$x$", mathRecognition: .enabled)).isEmpty)

    let source = RichArtifactSource(kind: .mathInline, source: #"\R"#)
    #expect(RichArtifactRequest(content: source) != RichArtifactRequest(content: source, mathDefinitions: [first]))
    // The definitions of a document never split the artwork of its diagrams.
    let diagram = RichArtifactSource(kind: .mermaid, source: "graph LR")
    #expect(RichArtifactRequest(content: diagram) == RichArtifactRequest(content: diagram, mathDefinitions: [first]))
}
