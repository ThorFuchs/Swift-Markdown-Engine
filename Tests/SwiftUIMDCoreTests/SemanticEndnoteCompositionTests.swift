// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftGFM
import SwiftUIMDCore
import Testing

private typealias EC = SemanticStyleContract

private func endnoteSelection() throws -> SemanticStyleSelection {
    func px(_ n: Double) -> EC.ResolvedLength { .init(value: n, unit: .px)! }
    func color(_ hex: String) -> EC.ResolvedThemeColor { .init(hex: hex)! }
    let leading = EC.ResolvedLeading(ratio: 1.5)!
    func mode(_ mode: EC.ResolvedThemeColorMode) -> EC.ResolvedThemeMode {
        let paper = color("#FFFFFF"), ink = color("#111111")
        let styles: [EC.ResolvedSemanticStyle] = EC.ThemeRoleProfile.markdownV2.roles.map { role in
            switch role {
            case .paper: return .init(role: role, foreground: paper)
            case .body: return .init(role: role, font: .systemSans, foreground: ink,
                size: px(20), layout: .init(leading: leading))
            case .strong: return .init(role: role, text: .init(weight: .bold))
            case .emphasis: return .init(role: role, text: .init(slant: .italic))
            case .unorderedMarker: return .init(role: role, marker: .disc)
            case .orderedMarker: return .init(role: role, marker: .decimal)
            case .inlineCode: return .init(role: role, font: .monospace, size: px(15), surface: .solid(paper))
            case .thematicBreak: return .init(role: role, foreground: ink,
                layout: .init(before: px(0), after: px(8)))
            case .checkedMarker, .uncheckedMarker:
                return .init(role: role, foreground: ink, size: px(14), surface: .solid(paper))
            default: return .init(role: role)
            }
        }
        return .init(mode: mode, paper: paper, ink: ink, accent: ink, muted: ink, rule: ink,
            code: paper, layout: .init(leading: leading, measure: px(720), paragraphSpacing: px(20)),
            styles: styles)
    }
    let theme = EC.ResolvedDocumentTheme(identity: .init(
        id: UUID(uuidString: "2B3C4D5E-6F70-4182-93A4-B5C6D7E8F901")!, revision: 1,
        name: "NR09B.6c.4 endnote witness"), profile: .markdownV2,
        light: mode(.light), dark: mode(.dark), diagnostics: [])
    return try SemanticStyleSelection(snapshot: .init(encodedTheme: JSONEncoder().encode(theme)),
        mode: .light, adjustments: .init(textPercent: 100))
}

private let endnoteSource = """
Alpha[^a] and beta[^b].

<div class="x">raw</div>

[^b]: Second note.

[^a]: First note with a quote.

    > Quoted in note.
"""

@Test func nr09bEndnoteContextIndexesBodiesReferencesAndRawHTML() throws {
    let configuration = MarkdownConfiguration(extensions: .gfm, options: [.footnotes])
    let display = PreparedDisplayDocument(try MarkdownPreparer().prepare(endnoteSource, configuration: configuration))
    let context = SemanticRoleContextIndex(display)
    let endnotes = try #require(context.endnotes)
    #expect(endnotes.notes.map(\.number) == [1, 2])
    #expect(endnotes.notes.map(\.label) == ["a", "b"])
    // Actual retained definition bodies have footnote-context role paths.
    let first = try #require(endnotes.notes.first)
    let body = try #require(first.blocks.first)
    #expect(context.rolePath(for: body.id) == [.body, .footnote, .paragraph])
    let quote = try #require(first.blocks.last)
    #expect(context.rolePath(for: quote.id) == [.body, .footnote, .quote])
    // References resolve by the actual occurrence ID, in visitation order.
    guard case .paragraph(let text) = try #require(display.blocks.first).content else {
        Issue.record("Expected paragraph"); return
    }
    let refs = text.runs.filter { $0.role == .footnoteFallback }
    try #require(refs.count == 2)
    #expect(refs.compactMap { context.endnoteReference(for: $0.id)?.number } == [1, 2])
    #expect(context.endnoteReference(for: refs[0].id)?.definitionID == first.id)
    // Exact typed raw HTML literal, not the inert preview text.
    let html = try #require(display.blocks.first {
        if case .deferred(let preview) = $0.content { return preview.kind == .rawHTML }
        return false
    })
    let raw = try #require(context.rawHTMLSource(for: html.id))
    #expect(raw.placement == .block && raw.source.hasPrefix("<div class=\"x\">raw</div>"))
    // Foreign revisions never resolve.
    // NR10.5 R2a: a foreign revision needs genuinely different input bytes.
    let foreign = PreparedDisplayDocument(try MarkdownPreparer().prepare(endnoteSource + "\n", configuration: configuration))
    #expect(context.endnoteReference(for: try #require(foreign.blocks.first).id) == nil)
    #expect(context.rawHTMLSource(for: try #require(foreign.blocks.dropFirst().first).id) == nil)
    #expect(Array(display.document.source.utf8) == Array(endnoteSource.utf8))
}

@Test func nr09bCompositionAdmitsNumberedEndnoteSequencesAndReferenceScale() throws {
    let configuration = MarkdownConfiguration(extensions: .gfm, options: [.footnotes])
    let display = PreparedDisplayDocument(try MarkdownPreparer().prepare(endnoteSource, configuration: configuration))
    let selection = try endnoteSelection()
    let plan = try #require(SemanticCompoundCompositionPlan.prepare(display, selection: selection))
    let root = try #require(plan.sequence(plan.root))
    #expect(root.blocks.map(\.id) == display.blocks.map(\.id))
    var numbers: [Int] = []
    for entry in root.blocks {
        guard case .endnote(let number, let sequenceID) = entry.content else { continue }
        numbers.append(number)
        #expect(sequenceID == .footnote(entry.id))
        let note = try #require(plan.sequence(sequenceID))
        #expect(note.parent == plan.root && note.containerBlockID == entry.id)
        #expect(note.breadcrumbs == [plan.root, sequenceID])
        #expect(note.blocks.allSatisfy { $0.rolePath.starts(with: [.body, .footnote]) })
        if number == 1 {
            // Nested compounds inside a note are composed normally.
            guard case .quote(_, let nested) = try #require(note.blocks.last).content else {
                Issue.record("Expected composed quote in note"); continue
            }
            #expect(plan.sequence(nested)?.parent == sequenceID)
        }
    }
    #expect(numbers == [1, 2])

    // Disabled footnotes: no definitions, nothing admitted, literal kept.
    let plain = PreparedDisplayDocument(try MarkdownPreparer().prepare(endnoteSource))
    let plainPlan = try #require(SemanticCompoundCompositionPlan.prepare(plain, selection: selection))
    let plainRoot = try #require(plainPlan.sequence(plainPlan.root))
    #expect(!plainRoot.blocks.contains { if case .endnote = $0.content { true } else { false } })

    let base = try #require(SemanticTypographyProjection.resolve(selection: selection,
        rolePath: [.body, .paragraph, .footnoteReference]))
    let reference = SemanticTypographyProjection.endnoteReference(base)
    #expect(reference.logicalFontPixels == base.logicalFontPixels * 0.75)
    #expect(reference.font == base.font && reference.weight == base.weight && reference.slant == base.slant)
}
