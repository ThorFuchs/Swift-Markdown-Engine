// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftGFM
import SwiftUIMDCore
import Testing

private typealias NR09B = SemanticStyleContract
private typealias NR09BRole = NR09B.DocumentStyleRole

private func contextDisplay(_ source: String,
                            math: MarkdownMathRecognition = .disabled) throws -> PreparedDisplayDocument {
    PreparedDisplayDocument(try MarkdownPreparer().prepare(source, mathRecognition: math))
}

private func contextParagraph(_ document: PreparedDisplayDocument) throws -> InlineTextProjection {
    guard case .paragraph(let text) = try #require(document.blocks.first).content else {
        throw ContextFixtureFailure.expectedParagraph
    }
    return text
}

private enum ContextFixtureFailure: Error { case expectedParagraph }

// Independent authored semantic-value fixture, not a saved Style Studio record.
// The exact donor encoder/CSS projector remains separately qualified in NR09A.
private func contextSelection(profile: NR09B.ThemeRoleProfile = .markdownV2,
                              mode: NR09B.ResolvedThemeColorMode = .light,
                              adjustments: NR09B.ReaderThemeAdjustments = .init()) throws
    -> SemanticStyleSelection {
    func px(_ value: Double) -> NR09B.ResolvedLength { .init(value: value, unit: .px)! }
    let leading = NR09B.ResolvedLeading(ratio: 1.5)!
    func makeMode(_ mode: NR09B.ResolvedThemeColorMode) -> NR09B.ResolvedThemeMode {
        let paper = NR09B.ResolvedThemeColor(hex: mode == .light ? "#FFFFFF" : "#101010")!
        let ink = NR09B.ResolvedThemeColor(hex: mode == .light ? "#111111" : "#EEEEEE")!
        let accent = NR09B.ResolvedThemeColor(hex: mode == .light ? "#225577" : "#99BBDD")!
        let styles: [NR09B.ResolvedSemanticStyle] = profile.roles.map { role in
            switch role {
            case .paper: return .init(role: role, foreground: paper)
            case .body: return .init(role: role, font: .georgia, foreground: ink, size: px(17),
                text: .init(weight: .normal, slant: .normal), layout: .init(leading: leading))
            case .paragraph: return .init(role: role, font: .arial, foreground: ink, size: px(19),
                layout: .init(firstLineIndent: px(0)))
            case .strong: return .init(role: role, font: .helveticaNeue,
                text: .init(weight: .bold, slant: .normal, decoration: .some(.none)))
            case .emphasis: return .init(role: role, font: .menlo,
                text: .init(weight: .normal, slant: .italic))
            case .link: return .init(role: role, foreground: accent, text: .init(decoration: .underline))
            case .quote: return .init(role: role, foreground: accent, size: px(21))
            case .listItem: return .init(role: role, font: .avenirNext)
            case .taskListItem: return .init(role: role, foreground: accent)
            case .unorderedMarker: return .init(role: role, marker: .disc)
            case .orderedMarker: return .init(role: role, marker: .decimal)
            case .inlineCode: return .init(role: role, font: .menlo, size: px(15), surface: .solid(paper))
            case .thematicBreak: return .init(role: role, foreground: accent, layout: .init(before: px(0), after: px(8)))
            case .checkedMarker, .uncheckedMarker: return .init(role: role, foreground: ink, size: px(16), surface: .solid(paper))
            case .tableHeaderRow, .tableBodyRow: return .init(role: role, foreground: accent)
            case .tableHeader: return .init(role: role, text: .init(weight: .bold))
            case .tableBodyCell: return .init(role: role, foreground: ink)
            default: return .init(role: role)
            }
        }
        return .init(mode: mode, paper: paper, ink: ink, accent: accent, muted: ink,
            rule: accent, code: paper, layout: .init(leading: leading, measure: px(720),
                paragraphSpacing: px(16)), styles: styles)
    }
    let theme = NR09B.ResolvedDocumentTheme(
        identity: .init(id: UUID(uuidString: "9BCE99C1-5240-4DB6-8674-46D9D58F7A09")!,
                        revision: 1, name: "NR09B context witness"),
        profile: profile, light: makeMode(.light), dark: makeMode(.dark), diagnostics: [])
    let snapshot = try SemanticStyleSnapshot(encodedTheme: JSONEncoder().encode(theme))
    return try SemanticStyleSelection(snapshot: snapshot, mode: mode, adjustments: adjustments)
}

@Test func nr09bOrderedInlineRolesConserveBothNestingOrders() throws {
    let source = "**outer *first* end** and *outer **second** end*"
    let display = try contextDisplay(source)
    let projected = try contextParagraph(display)
    guard case .paragraph(let prepared) = try #require(display.document.blocks.first).content else {
        throw ContextFixtureFailure.expectedParagraph
    }
    let first = try #require(projected.runs.first { $0.text == "first" })
    let second = try #require(projected.runs.first { $0.text == "second" })
    #expect(first.traits == [.strong, .emphasis])
    #expect(second.traits == first.traits)
    #expect(first.semanticRolePath == [.strong, .emphasis])
    #expect(second.semanticRolePath == [.emphasis, .strong])
    #expect(first.semanticRolePath != second.semanticRolePath)
    #expect(prepared.map(\.id) == projected.runs.map(\.id))
    #expect(prepared.map(\.semanticRolePath) == projected.runs.map(\.semanticRolePath))
    #expect(Array(display.document.source.utf8) == Array(source.utf8))
}

@Test func nr09bLinkCodeAndImageRolesPreserveLeafAndAltBoundaries() throws {
    let display = try contextDisplay("**[*linked* and " + String(repeating: "\u{60}", count: 1)
        + "code" + String(repeating: "\u{60}", count: 1) + "](/manual)** ![*alt*](/image)")
    let text = try contextParagraph(display)
    let linked = try #require(text.runs.first { $0.text == "linked" })
    let code = try #require(text.runs.first { $0.role == .code })
    let image = try #require(text.runs.first { $0.role == .imageFallback })
    #expect(linked.semanticRolePath == [.strong, .link, .emphasis])
    #expect(code.semanticRolePath == [.strong, .link, .inlineCode])
    #expect(image.semanticRolePath == [.image])
    #expect(linked.link?.destination == "/manual")
    #expect(code.text == "code")
    #expect(image.image?.altText == "alt")
    guard case .paragraph(let prepared) = try #require(display.document.blocks.first).content,
          case .image(let rawImage) = try #require(prepared.first { $0.id == image.id }).content else {
        Issue.record("Missing prepared image occurrence"); return
    }
    #expect(rawImage.alt.first?.semanticRolePath == [.emphasis])
}

@Test func nr09bCompoundContextRetainsQuoteListTaskAndTableHierarchy() throws {
    let source = "> Quoted\n>\n> 8. first\n> 9. second\n\n- [x] checked\n- [ ] unchecked\n\n| H |\n| ---: |\n| **cell** |\n"
    let display = try contextDisplay(source)
    let index = SemanticRoleContextIndex(display)
    #expect(index.revision == display.revision)
    guard case .quote(let quoted) = try #require(display.blocks.first).content,
          case .list(let ordered) = try #require(quoted.last).content,
          case .list(let tasks) = try #require(display.blocks.dropFirst().first).content,
          case .table(let table) = try #require(display.blocks.last).content else {
        Issue.record("Unexpected compound fixture topology"); return
    }
    let paragraph = try #require(quoted.first)
    #expect(index.rolePath(for: paragraph.id) == [.body, .quote, .paragraph])
    let item = try #require(ordered.items.first)
    let itemParagraph = try #require(item.blocks.first)
    #expect(index.rolePath(for: item.id) == [.body, .quote, .orderedList, .listItem])
    #expect(index.rolePath(for: itemParagraph.id) == [.body, .quote, .orderedList, .listItem, .paragraph])
    #expect(tasks.items.map(\.checked) == [true, false])
    for task in tasks.items {
        #expect(index.rolePath(for: task.id) == [.body, .unorderedList, .taskListItem])
        let p = try #require(task.blocks.first)
        #expect(index.rolePath(for: p.id) == [.body, .unorderedList, .taskListItem, .paragraph])
    }
    let header = try #require(table.rows.first)
    let cell = try #require(table.rows.last?.cells.first)
    let headCell = try #require(header.cells.first)
    let run = try #require(cell.content.runs.first)
    #expect(index.rolePath(for: header.id) == [.body, .table, .tableHeaderRow])
    #expect(index.rolePath(for: headCell.id) == [.body, .table, .tableHeaderRow, .tableHeader])
    #expect(index.rolePath(for: cell.id) == [.body, .table, .tableBodyRow, .tableBodyCell])
    #expect(index.rolePath(for: run.id) == [.body, .table, .tableBodyRow, .tableBodyCell, .strong])
    #expect(cell.alignment == .right)
    #expect(Array(display.document.source.utf8) == Array(source.utf8))
}

@Test func nr09bContextIsRevisionScopedAndRetainsRichOccurrenceIdentity() async throws {
    let cache = MarkdownPreparationCache()
    let source = "**$x$** and $x$."
    let request = MarkdownSourceRequest(source, mathRecognition: .enabled)
    let prepared = try await cache.prepare(request)
    let text = try contextParagraph(prepared)
    let math = text.runs.filter { $0.role == .mathInline }
    #expect(math.count == 2)
    let first = try #require(math.first)
    let second = try #require(math.last)
    let index = SemanticRoleContextIndex(prepared)
    #expect(index.rolePath(for: first.id) == [.body, .paragraph, .strong, .inlineMath])
    #expect(index.rolePath(for: second.id) == [.body, .paragraph, .inlineMath])
    #expect(first.id != second.id)
    #expect(first.richSource(admission: .standard) == second.richSource(admission: .standard))
    #expect(first.formula?.index == 0)
    #expect(second.formula?.index == 1)
    // NR10.5 R2a: a foreign revision needs genuinely different input bytes.
    let foreign = try contextDisplay(source + "\n", math: .enabled)
    let foreignID = try #require(foreign.blocks.first).id
    #expect(index.rolePath(for: foreignID) == nil)
    let roles = try #require(index.rolePath(for: first.id))
    let light = try contextSelection()
    let dark = try contextSelection(mode: .dark, adjustments: .init(textPercent: 125))
    _ = SemanticTextContextDeclarations(selection: light, rolePath: roles)
    _ = SemanticTextContextDeclarations(selection: dark, rolePath: roles)
    let again = try await cache.prepare(request)
    let stats = await cache.statistics()
    #expect(again.revision == prepared.revision)
    #expect(stats.parseAttempts == 1)
    #expect(stats.displayProjections == 1)
    #expect(stats.hits == 1)
    #expect(Array(again.document.source.utf8) == Array(source.utf8))
}

@Test func nr09bInlineCascadeChoosesInnermostExplicitDeclaration() throws {
    let selection = try contextSelection()
    let a = SemanticTextContextDeclarations(selection: selection, rolePath: [.body, .paragraph, .strong, .emphasis])
    let b = SemanticTextContextDeclarations(selection: selection, rolePath: [.body, .paragraph, .emphasis, .strong])
    for property: NR09B.DocumentStyleProperty in [.font, .weight, .slant] {
        #expect(a.sourceRole(for: property) == .emphasis)
        #expect(b.sourceRole(for: property) == .strong)
    }
    #expect(a.sourceRole(for: .foreground) == .paragraph)
    #expect(a.sourceRole(for: .size) == .paragraph)
    #expect(selection.resolvedMode.style(for: .emphasis)?.text.weight == .normal)
    #expect(selection.resolvedMode.style(for: .strong)?.text.slant == .normal)
    #expect(selection.resolvedMode.style(for: .strong)?.text.decoration == NR09B.StyleTextDecoration.none)
    #expect(selection.resolvedMode.style(for: .paragraph)?.layout.firstLineIndent?.value == 0)
    #expect(selection.resolvedMode.style(for: .emphasis)?.foreground == nil)
    // These are not inheritable typography declarations. Do not infer that
    // an explicit decoration:none cancels an ancestor's painted decoration.
    #expect(a.sourceRole(for: .surface) == nil)
    #expect(a.sourceRole(for: .decoration) == nil)
}

@Test func nr09bContextualParagraphOverridesArePropertySpecificAndImmediate() throws {
    let selection = try contextSelection()
    let quote = SemanticTextContextDeclarations(selection: selection, rolePath: [.body, .quote, .paragraph])
    #expect(quote.sourceRole(for: .foreground) == .quote)
    #expect(quote.sourceRole(for: .size) == .quote)
    #expect(quote.sourceRole(for: .font) == .paragraph)
    let list = SemanticTextContextDeclarations(selection: selection,
        rolePath: [.body, .quote, .orderedList, .listItem, .paragraph])
    #expect(list.sourceRole(for: .font) == .listItem)
    #expect(list.sourceRole(for: .size) == .paragraph)
    #expect(list.sourceRole(for: .foreground) == .paragraph)
    let task = SemanticTextContextDeclarations(selection: selection,
        rolePath: [.body, .unorderedList, .taskListItem, .paragraph])
    #expect(task.sourceRole(for: .foreground) == .taskListItem)
    #expect(task.sourceRole(for: .font) == .listItem)
    #expect(task.sourceRole(for: .size) == .paragraph)
}

@Test func nr09bTableAndV1ContextsRespectProfileActivation() throws {
    let v2 = try contextSelection()
    let v1 = try contextSelection(profile: .markdownV1)
    let header: [NR09BRole] = [.body, .table, .tableHeaderRow, .tableHeader]
    let cell: [NR09BRole] = [.body, .table, .tableBodyRow, .tableBodyCell]
    let headerV2 = SemanticTextContextDeclarations(selection: v2, rolePath: header)
    let cellV2 = SemanticTextContextDeclarations(selection: v2, rolePath: cell)
    #expect(headerV2.sourceRole(for: .foreground) == .tableHeaderRow)
    #expect(headerV2.sourceRole(for: .weight) == .tableHeader)
    #expect(cellV2.sourceRole(for: .foreground) == .tableBodyCell)
    #expect(SemanticTextContextDeclarations(selection: v1, rolePath: header).sourceRole(for: .foreground) == .body)
    #expect(SemanticTextContextDeclarations(selection: v1, rolePath: cell).sourceRole(for: .foreground) == .body)
    let task: [NR09BRole] = [.body, .unorderedList, .taskListItem, .paragraph]
    #expect(SemanticTextContextDeclarations(selection: v1, rolePath: task).sourceRole(for: .font) == .listItem)
    let inline: [NR09BRole] = [.body, .paragraph, .inlineCode]
    #expect(SemanticTextContextDeclarations(selection: v2, rolePath: inline).sourceRole(for: .font) == .inlineCode)
    #expect(SemanticTextContextDeclarations(selection: v1, rolePath: inline).sourceRole(for: .font) == .paragraph)
    #expect(SemanticTextContextDeclarations(selection: v2, rolePath: [.body, .paragraph, .image]).sourceRole(for: .font) == .paragraph)
}
