// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import SwiftUIMDCore
import SwiftUIMDEditorCore

// Semantic zoom: sections and outlines change what is shown and navigated,
// never the source; in the outline, structural commands act on whole
// sections.

private let source = """
Intro.

# Alpha

Alpha text.

## Alpha one

One text.

## Alpha two

Two text.

# Beta

Beta text.

"""

@MainActor private func editor() throws -> MarkdownBlockEditorModel {
    MarkdownBlockEditorModel(document: try MarkdownPreparer().prepare(source, mathRecognition: .enabled))
}

@MainActor private func visible(_ model: MarkdownBlockEditorModel) -> [String] {
    model.visibleRows.map { model.source(of: $0.id) }
}

@Test @MainActor func zoomingIntoASectionShowsOnlyItsBlocks() throws {
    let model = try editor()
    let alpha = model.rows[1].id
    let revision = model.document.revision
    model.perform(.focus(alpha))
    #expect(model.handle(.down, modifiers: [.command, .option]))
    #expect(model.zoom == BlockZoom(scope: alpha, outline: false))
    #expect(visible(model) == ["# Alpha", "Alpha text.", "## Alpha one", "One text.", "## Alpha two", "Two text."])
    #expect(model.breadcrumb.map(\.id) == [alpha])
    // Navigation stays inside the section.
    model.perform(.focusLast)
    #expect(model.source(of: model.focus!) == "Two text.")
    #expect(!model.perform(.focusNext))
    #expect(model.document.revision == revision)
}

@Test @MainActor func zoomingOutGoesThroughTheOutlineToTheParent() throws {
    let model = try editor()
    let ids = model.rows.map(\.id)
    model.perform(.focus(ids[3]))           // "## Alpha one"
    model.perform(.zoomIn)
    #expect(model.zoom.scope == ids[3])
    model.perform(.focusLast)                // "One text."
    // Out: the parent's outline, with the section focused.
    #expect(model.handle(.escape))
    #expect(model.zoom == BlockZoom(scope: ids[1], outline: true))
    #expect(visible(model) == ["## Alpha one", "## Alpha two"])
    #expect(model.focus == ids[3])
    #expect(model.sectionSize(of: ids[3]) == 1)
    // Out again: the document outline.
    model.perform(.zoomOut)
    #expect(model.zoom == BlockZoom(scope: nil, outline: true))
    #expect(visible(model) == ["# Alpha", "# Beta"])
    #expect(model.focus == ids[1])
    #expect(!model.perform(.zoomOut))
    // Escape leaves the outline; Return in the outline opens a section.
    model.perform(.focusNext)
    #expect(model.handle(.return))
    #expect(model.zoom == BlockZoom(scope: ids[7], outline: false))
    #expect(model.mode == .block)
    #expect(visible(model) == ["# Beta", "Beta text."])
    model.perform(.zoomOut)
    #expect(model.zoom == BlockZoom(scope: nil, outline: true))
    #expect(model.handle(.escape))
    #expect(model.zoom == BlockZoom())
    #expect(model.visibleRows.count == model.rows.count)
    #expect(!model.handle(.escape))
}

@Test @MainActor func zoomingOutOfAFlatSectionShowsTheParentOutline() throws {
    let model = try editor()
    let beta = model.rows[7].id
    model.perform(.focus(beta))
    model.perform(.zoomIn)
    model.perform(.zoomOut)
    #expect(model.zoom == BlockZoom(scope: nil, outline: true))
    #expect(model.focus == beta)
}

@Test @MainActor func outlineCommandsMoveWholeSections() async throws {
    let model = try editor()
    let ids = model.rows.map(\.id)
    model.perform(.focus(ids[1]))
    model.perform(.zoomOut)
    #expect(model.zoom.outline)
    // Move Beta's section above Alpha's.
    model.perform(.focusNext)
    #expect(model.handle(.up, modifiers: .option))
    await model.settle()
    #expect(model.document.source == """
    Intro.

    # Beta

    Beta text.

    # Alpha

    Alpha text.

    ## Alpha one

    One text.

    ## Alpha two

    Two text.

    """)
    #expect(model.zoom.outline)
    #expect(visible(model) == ["# Beta", "# Alpha"])
    #expect(model.source(of: model.focus!) == "# Beta")

    // Duplicate and delete whole sections.
    model.perform(.duplicateBlocks)
    await model.settle()
    #expect(visible(model) == ["# Beta", "# Beta", "# Alpha"])
    model.perform(.deleteBlocks)
    await model.settle()
    #expect(visible(model) == ["# Beta", "# Alpha"])
    let expected = try MarkdownPreparer().prepare(model.document.source, mathRecognition: .enabled)
    #expect(model.document.revision == expected.revision)
    // No slots in the outline.
    #expect(!model.perform(.insert(before: false)))
}

@Test @MainActor func editsInsideAZoomedSectionKeepTheZoom() async throws {
    let model = try editor()
    let alpha = model.rows[1].id
    model.perform(.focus(alpha))
    model.perform(.zoomIn)
    model.perform(.focusNext)
    model.perform(.edit(.end))
    model.draft = "Alpha text, edited."
    model.perform(.leaveContent)
    await model.settle()
    #expect(model.zoom.scope == alpha)
    #expect(visible(model)[1] == "Alpha text, edited.")
    // Deleting the zoomed heading falls back to the document.
    model.perform(.focusFirst)
    model.perform(.deleteBlocks)
    await model.settle()
    #expect(model.zoom == BlockZoom())
}
