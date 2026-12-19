// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftUIMDCore
import Testing

private typealias TC = SemanticStyleContract

private func tableSelection(profile: TC.ThemeRoleProfile = .markdownV2,
    mode: TC.ResolvedThemeColorMode = .light, percent: Int = 100,
    fixedMeasure: Bool = true, explicitCell: Bool = false) throws -> SemanticStyleSelection {
    func px(_ n: Double) -> TC.ResolvedLength { .init(value: n, unit: .px)! }
    func rem(_ n: Double) -> TC.ResolvedLength { .init(value: n, unit: .rem)! }
    func color(_ hex: String) -> TC.ResolvedThemeColor { .init(hex: hex)! }
    let leading = TC.ResolvedLeading(ratio: 1.5)!
    func resolved(_ mode: TC.ResolvedThemeColorMode) -> TC.ResolvedThemeMode {
        let dark = mode == .dark
        let paper = color(dark ? "#101010" : "#FFFFFF")
        let ink = color(dark ? "#EEEEEE" : "#111111")
        let accent = color(dark ? "#99BBDD" : "#225577")
        let rule = color(dark ? "#667788" : "#445566")
        let fill = color(dark ? "#303030" : "#EEEEEE")
        let styles: [TC.ResolvedSemanticStyle] = profile.roles.map { role in
            switch role {
            case .paper: return .init(role: role, foreground: paper)
            case .body: return .init(role: role, font: .georgia, foreground: ink,
                size: px(20), layout: .init(leading: leading))
            case .strong: return .init(role: role, text: .init(weight: .bold))
            case .emphasis: return .init(role: role, text: .init(slant: .italic))
            case .unorderedMarker: return .init(role: role, marker: .disc)
            case .orderedMarker: return .init(role: role, marker: .decimal)
            case .inlineCode: return .init(role: role, font: .menlo, size: px(15), surface: .solid(paper))
            case .thematicBreak: return .init(role: role, foreground: accent, layout: .init(before: px(0), after: px(8)))
            case .checkedMarker, .uncheckedMarker: return .init(role: role, foreground: ink, size: px(16), surface: .solid(paper))
            case .table: return .init(role: role, surface: .solid(fill), layout: .init(
                before: rem(0.5), after: px(0), measure: fixedMeasure ? rem(30) : nil))
            case .tableHeaderRow: return .init(role: role, foreground: accent, surface: .solid(paper))
            case .tableHeader: return .init(role: role, surface: .solid(fill))
            case .tableBodyRow: return .init(role: role, foreground: accent,
                surface: .linearTwoStop(paper, accent, degrees: -35))
            case .tableBodyCell: return .init(role: role,
                foreground: explicitCell ? ink : nil, surface: explicitCell ? .solid(paper) : nil)
            default: return .init(role: role)
            }
        }
        return .init(mode: mode, paper: paper, ink: ink, accent: accent, muted: ink,
            rule: rule, code: fill, layout: .init(leading: leading, measure: px(720),
                paragraphSpacing: px(20)), styles: styles)
    }
    let theme = TC.ResolvedDocumentTheme(identity: .init(
        id: UUID(uuidString: "E9107E07-0DAB-4F55-8637-381187C6755A")!,
        revision: 1, name: "NR09B.6b.1 table witness"), profile: profile,
        light: resolved(.light), dark: resolved(.dark), diagnostics: [])
    return try SemanticStyleSelection(snapshot: .init(encodedTheme: JSONEncoder().encode(theme)),
        mode: mode, adjustments: .init(textPercent: percent))
}

private func tableInput(trailing: String = "") throws -> (PreparedDisplayDocument, BlockDisplayProjection, SemanticRoleContextIndex) {
    let source = "| L | C | R | N |\n| :--- | :---: | ---: | --- |\n| [read](/manual) | | **bold** | ![alt](/image) |\n| second | x | y | z |\n| third | a | b | c |\n"
    let doc = PreparedDisplayDocument(try MarkdownPreparer().prepare(source + trailing, mathRecognition: .enabled))
    return (doc, try #require(doc.blocks.first), SemanticRoleContextIndex(doc))
}

@Test func nr09bTableGeometryRetainsActualColumnsRowsCellsAndInlineIdentity() throws {
    let (doc, block, index) = try tableInput()
    guard case .table(let original) = block.content else { Issue.record("Expected table"); return }
    let selection = try tableSelection(percent: 125)
    let table = try #require(SemanticTableProjection.prepare(block, context: index, selection: selection))
    #expect(table.blockID == block.id)
    #expect(table.columns == [.left, .center, .right, .none])
    #expect(table.columns == original.alignments)
    #expect(table.rows.map(\.id) == original.rows.map(\.id))
    #expect(table.rows.map(\.isHeader) == [true, false, false, false])
    #expect(table.rows.map(\.bodyOrdinal) == [nil, 1, 2, 3])
    try #require(table.rows.count == 4 && original.rows.count == 4)
    try #require(table.rows.allSatisfy { $0.cells.count == 4 })
    try #require(original.rows.allSatisfy { $0.cells.count == 4 })
    for (row, raw) in zip(table.rows, original.rows) {
        #expect(row.cells.map(\.id) == raw.cells.map(\.id))
        #expect(row.cells.map(\.column) == raw.cells.map(\.column))
        #expect(row.cells.map(\.alignment) == raw.cells.map(\.alignment))
        #expect(row.cells.map(\.runIDs) == raw.cells.map { $0.content.runs.map(\.id) })
    }
    #expect(table.rows[1].cells[1].runIDs.isEmpty == original.rows[1].cells[1].content.runs.isEmpty)
    #expect(original.rows[1].cells[0].content.runs.first?.link?.destination == "/manual")
    #expect(original.rows[1].cells[3].content.runs.first?.role == .imageFallback)
    #expect(table.rows[0].cells[0].typography.weight == 700)
    #expect(table.rows[0].cells[0].typography.logicalFontPixels == 25)
    #expect(table.rows[0].cells[0].foreground.sourceRole == .tableHeaderRow)
    #expect(table.rows[1].cells[0].foreground.sourceRole == .tableBodyRow)
    #expect(doc.document.source.contains("![alt](/image)"))
}

@Test func nr09bTableGeometryRetainsOddRowGradientAndIndependentCellLayers() throws {
    let (_, block, index) = try tableInput()
    for mode in [TC.ResolvedThemeColorMode.light, .dark] {
        let selected = try tableSelection(mode: mode)
        let geometry = try #require(SemanticTableProjection.prepare(block, context: index, selection: selected))
        try #require(geometry.rows.count == 4)
        let paper = selected.resolvedMode.paper
        let accent = selected.resolvedMode.accent
        let fill = selected.resolvedMode.code
        let gradient = SemanticSurfacePaint.explicit(.linearTwoStop(paper, accent, degrees: -35))
        #expect(geometry.surface == .explicit(.solid(fill)))
        #expect(geometry.rows[0].surface == .explicit(.solid(paper)))
        #expect(geometry.rows[1].declaredSurface == gradient)
        #expect(geometry.rows[1].surface == gradient)
        #expect(geometry.rows[2].declaredSurface == gradient)
        #expect(geometry.rows[2].surface == .transparent)
        #expect(geometry.rows[3].surface == gradient)
        #expect(geometry.rows[0].cells.allSatisfy { $0.surface == .explicit(.solid(fill)) })
        #expect(geometry.rows.dropFirst().allSatisfy { $0.cells.allSatisfy { $0.surface == .transparent } })
        let explicit = try tableSelection(mode: mode, explicitCell: true)
        let independent = try #require(SemanticTableProjection.prepare(block, context: index, selection: explicit))
        try #require(independent.rows.count == 4)
        #expect(independent.rows[1].surface == gradient)
        #expect(independent.rows[2].surface == .transparent)
        #expect(independent.rows[1].cells.allSatisfy {
            $0.surface == .explicit(.solid(paper)) && $0.foreground.sourceRole == .tableBodyCell
        })
    }
}

@Test func nr09bTableGeometryFixedLengthAndProfileGuardsConserveLegacyScope() throws {
    let (_, block, index) = try tableInput()
    for percent in [85, 135] {
        let selection = try tableSelection(percent: percent)
        let fixed = try #require(SemanticTableProjection.prepare(block, context: index, selection: selection))
        #expect(fixed.width == .maximumLogicalPixels(480))
        #expect(fixed.spacing?.before == 8 && fixed.spacing?.after == 0)
        #expect(fixed.ruleWidth == 1 && fixed.ruleColor == selection.resolvedMode.rule)
        #expect(fixed.cellPaddingBlock == 8 && fixed.cellPaddingInline == 9.6)
        let automatic = try tableSelection(percent: percent, fixedMeasure: false)
        let fill = try #require(SemanticTableProjection.prepare(block, context: index, selection: automatic))
        #expect(fill.width == .fillAvailable)
    }
    let v1 = try tableSelection(profile: .markdownV1)
    let legacy = try #require(SemanticTableProjection.prepare(block, context: index, selection: v1))
    #expect(legacy.width == .legacyIntrinsic && legacy.spacing == nil)
    #expect(legacy.surface == .outsideProfile)
    try #require(legacy.rows.count >= 2)
    try #require(legacy.rows[0].cells.first != nil && legacy.rows[1].cells.first != nil)
    #expect(legacy.rows[0].surface == .outsideProfile)
    #expect(legacy.rows[0].cells[0].surface == .explicit(.solid(v1.resolvedMode.code)))
    #expect(legacy.rows[1].cells[0].surface == .outsideProfile)
    #expect(legacy.rows[1].cells[0].foreground.sourceRole == .body)
    // NR10.5 R2a: a foreign revision needs genuinely different input bytes.
    let (_, _, foreign) = try tableInput(trailing: "\n")
    #expect(SemanticTableProjection.prepare(block, context: foreign, selection: v1) == nil)
    let other = PreparedDisplayDocument(try MarkdownPreparer().prepare("Paragraph"))
    let paragraph = try #require(other.blocks.first)
    #expect(SemanticTableProjection.prepare(paragraph, context: SemanticRoleContextIndex(other), selection: v1) == nil)
}
