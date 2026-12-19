// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftUIMDCore
import Testing

private typealias HC = SemanticStyleContract

private func horizontalSelection(profile: HC.ThemeRoleProfile = .markdownV2,
    paragraphAlignment: HC.StyleAlignment? = .center, indent: Double? = 1.25,
    listAlignment: HC.StyleAlignment? = .end, taskAlignment: HC.StyleAlignment? = .start,
    percent: Int = 100) throws -> SemanticStyleSelection {
    func px(_ n: Double) -> HC.ResolvedLength { .init(value: n, unit: .px)! }
    func rem(_ n: Double) -> HC.ResolvedLength { .init(value: n, unit: .rem)! }
    let leading = HC.ResolvedLeading(ratio: 1.5)!
    func mode(_ mode: HC.ResolvedThemeColorMode) -> HC.ResolvedThemeMode {
        let paper = HC.ResolvedThemeColor(hex: "#FFFFFF")!
        let ink = HC.ResolvedThemeColor(hex: "#111111")!
        let accent = HC.ResolvedThemeColor(hex: "#225577")!
        let styles: [HC.ResolvedSemanticStyle] = profile.roles.map { role in
            switch role {
            case .paper: return .init(role: role, foreground: paper)
            case .body: return .init(role: role, font: .monospace, foreground: ink,
                size: px(20), layout: .init(leading: leading))
            case .paragraph: return .init(role: role, layout: .init(
                alignment: paragraphAlignment, firstLineIndent: indent.map(rem)))
            case .listItem: return .init(role: role, layout: .init(alignment: listAlignment))
            case .taskListItem: return .init(role: role, layout: .init(alignment: taskAlignment))
            case .strong: return .init(role: role, text: .init(weight: .bold))
            case .emphasis: return .init(role: role, text: .init(slant: .italic))
            case .link: return .init(role: role, foreground: accent)
            case .unorderedMarker: return .init(role: role, marker: .disc)
            case .orderedMarker: return .init(role: role, marker: .decimal)
            case .inlineCode: return .init(role: role, font: .monospace, size: px(15), surface: .solid(paper))
            case .thematicBreak: return .init(role: role, foreground: accent, layout: .init(before: px(0), after: px(8)))
            case .checkedMarker, .uncheckedMarker: return .init(role: role, foreground: ink, size: px(16), surface: .solid(paper))
            default: return .init(role: role)
            }
        }
        return .init(mode: mode, paper: paper, ink: ink, accent: accent, muted: ink, rule: accent,
            code: paper, layout: .init(leading: leading, measure: px(720), paragraphSpacing: px(20)), styles: styles)
    }
    let theme = HC.ResolvedDocumentTheme(identity: .init(
        id: UUID(uuidString: "042E692E-AB61-4784-B7AF-20557E29CB3B")!, revision: 1,
        name: "NR09B.6b.3 horizontal witness"), profile: profile,
        light: mode(.light), dark: mode(.dark), diagnostics: [])
    return try SemanticStyleSelection(snapshot: .init(encodedTheme: JSONEncoder().encode(theme)),
        mode: .light, adjustments: .init(textPercent: percent))
}


private func horizontalInput(_ source: String) throws -> (PreparedDisplayDocument, BlockDisplayProjection, SemanticRoleContextIndex) {
    let doc = PreparedDisplayDocument(try MarkdownPreparer().prepare(source))
    return (doc, try #require(doc.blocks.first), SemanticRoleContextIndex(doc))
}

@Test func nr09bParagraphHorizontalGeometryPreservesExplicitAndDefaultIndentAndAlignment() throws {
    let (_, block, index) = try horizontalInput("Paragraph")
    for alignment in [HC.StyleAlignment.start, .center, .end, .justify] {
        for percent in [85, 135] {
            let selection = try horizontalSelection(paragraphAlignment: alignment, percent: percent)
            let value = try #require(SemanticParagraphHorizontalProjection.prepare(block, context: index, selection: selection))
            #expect(value.blockID == block.id)
            #expect(value.alignment == alignment && value.alignmentSource == .role(.paragraph))
            #expect(value.firstLineIndent == 20 && value.indentSource == .paragraph)
        }
    }
    let zeroSelection = try horizontalSelection(paragraphAlignment: .start, indent: 0)
    let zero = try #require(SemanticParagraphHorizontalProjection.prepare(block, context: index, selection: zeroSelection))
    #expect(zero.firstLineIndent == 0 && zero.indentSource == .paragraph)
    #expect(zero.alignment == .start && zero.alignmentSource == .role(.paragraph))
    let defaults = try horizontalSelection(paragraphAlignment: nil, indent: nil)
    let baseline = try #require(SemanticParagraphHorizontalProjection.prepare(block, context: index, selection: defaults))
    #expect(baseline.firstLineIndent == 0 && baseline.indentSource == .baseline)
    #expect(baseline.alignment == .start && baseline.alignmentSource == .baseline)
}

@Test func nr09bParagraphHorizontalGeometryDirectListOverridesDoNotEraseNestedQuoteRequests() throws {
    let source = "- first\n\n  > nested quote\n"
    let (doc, block, index) = try horizontalInput(source)
    guard case .list(let list) = block.content else { Issue.record("Expected list"); return }
    let first = try #require(list.items.first)
    let paragraph = try #require(first.blocks.first)
    let quote = try #require(first.blocks.first { if case .quote = $0.content { true } else { false } })
    guard case .quote(let children) = quote.content else { Issue.record("Expected quote"); return }
    let nestedParagraph = try #require(children.first)
    let selection = try horizontalSelection()
    let direct = try #require(SemanticParagraphHorizontalProjection.prepare(paragraph, context: index, selection: selection))
    let nested = try #require(SemanticParagraphHorizontalProjection.prepare(nestedParagraph, context: index, selection: selection))
    #expect(direct.alignment == .end && direct.alignmentSource == .role(.listItem))
    #expect(direct.firstLineIndent == 0 && direct.indentSource == .directListParagraph)
    #expect(nested.alignment == .center && nested.alignmentSource == .role(.paragraph))
    #expect(nested.firstLineIndent == 20 && nested.indentSource == .paragraph)
    let inherited = try horizontalSelection(paragraphAlignment: nil)
    let deeper = try #require(SemanticParagraphHorizontalProjection.prepare(nestedParagraph, context: index, selection: inherited))
    #expect(deeper.alignment == .end && deeper.alignmentSource == .role(.listItem))
    let absentParent = try horizontalSelection(listAlignment: nil)
    let own = try #require(SemanticParagraphHorizontalProjection.prepare(paragraph, context: index, selection: absentParent))
    #expect(own.alignment == .center && own.alignmentSource == .role(.paragraph))
    #expect(own.firstLineIndent == 0)
    #expect(Array(doc.document.source.utf8) == Array(source.utf8))

    let (_, tasks, taskContext) = try horizontalInput("- [x] checked\n- ordinary\n")
    guard case .list(let taskList) = tasks.content else { Issue.record("Expected tasks"); return }
    #expect(taskList.items.first?.checked == true)
    let task = try #require(taskList.items.first?.blocks.first)
    let v2 = try #require(SemanticParagraphHorizontalProjection.prepare(task, context: taskContext, selection: selection))
    #expect(v2.alignment == .start && v2.alignmentSource == .role(.taskListItem))
    let nilTask = try horizontalSelection(taskAlignment: nil)
    let overlay = try #require(SemanticParagraphHorizontalProjection.prepare(task, context: taskContext, selection: nilTask))
    #expect(overlay.alignment == .end && overlay.alignmentSource == .role(.listItem))
    let v1Selection = try horizontalSelection(profile: .markdownV1)
    let v1 = try #require(SemanticParagraphHorizontalProjection.prepare(task, context: taskContext, selection: v1Selection))
    #expect(v1.alignment == .end && v1.alignmentSource == .role(.listItem))
    // NR10.5 R2a: a foreign revision needs genuinely different input bytes.
    let (_, _, foreign) = try horizontalInput(source + "\n")
    #expect(SemanticParagraphHorizontalProjection.prepare(paragraph, context: foreign, selection: selection) == nil)
    #expect(SemanticParagraphHorizontalProjection.prepare(block, context: index, selection: selection) == nil)
}
