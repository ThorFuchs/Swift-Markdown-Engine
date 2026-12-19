// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftUIMDCore
import Testing

private typealias Typography = SemanticStyleContract
private typealias Role = Typography.DocumentStyleRole

// Independent authored admitted values; no saved Studio record or
// installed Apple font is implied by these portable witnesses.
private func typographySelection(
    profile: Typography.ThemeRoleProfile = .markdownV2,
    mode: Typography.ResolvedThemeColorMode = .light,
    percent: Int = 100
) throws -> SemanticStyleSelection {
    func px(_ v: Double) -> Typography.ResolvedLength { .init(value: v, unit: .px)! }
    func rem(_ v: Double) -> Typography.ResolvedLength { .init(value: v, unit: .rem)! }
    let leading = Typography.ResolvedLeading(ratio: 1.5)!
    func value(_ mode: Typography.ResolvedThemeColorMode) -> Typography.ResolvedThemeMode {
        let paper = Typography.ResolvedThemeColor(hex: mode == .light ? "#FFFFFF" : "#101010")!
        let ink = Typography.ResolvedThemeColor(hex: mode == .light ? "#111111" : "#EEEEEE")!
        let accent = Typography.ResolvedThemeColor(hex: "#4488AA")!
        let styles: [Typography.ResolvedSemanticStyle] = profile.roles.map { role in
            switch role {
            case .paper: return .init(role: role, foreground: paper)
            case .body: return .init(role: role, font: mode == .light ? .georgia : .systemSans,
                foreground: ink, size: mode == .light ? px(20) : rem(1.5),
                layout: .init(leading: leading))
            case .paragraph: return .init(role: role, size: rem(1.25))
            case .h1: return .init(role: role, font: .helveticaNeue, size: rem(2),
                text: .init(weight: .semibold))
            case .strong: return .init(role: role, font: .avenirNext, text: .init(weight: .bolder, slant: .normal))
            case .emphasis: return .init(role: role, font: .timesNewRoman, text: .init(weight: .bolder, slant: .italic))
            case .link: return .init(role: role, text: .init(weight: .normal, slant: .normal))
            case .quote: return .init(role: role, font: .serif, size: rem(1.5),
                text: .init(weight: .bolder))
            case .listItem: return .init(role: role, font: .arial, text: .init(weight: .medium))
            case .taskListItem: return .init(role: role, text: .init(weight: .bolder))
            case .code: return .init(role: role, font: .monospace, size: px(14))
            case .inlineCode: return .init(role: role, font: .menlo, size: rem(0.875), surface: .solid(paper))
            case .unorderedMarker: return .init(role: role, marker: .disc)
            case .orderedMarker: return .init(role: role, marker: .decimal)
            case .thematicBreak: return .init(role: role, foreground: accent, layout: .init(before: px(0), after: px(8)))
            case .checkedMarker, .uncheckedMarker: return .init(role: role, foreground: ink, size: px(16), surface: .solid(paper))
            default: return .init(role: role)
            }
        }
        return .init(mode: mode, paper: paper, ink: ink, accent: accent, muted: ink,
            rule: accent, code: paper, layout: .init(leading: leading, measure: px(720),
                paragraphSpacing: px(16)), styles: styles)
    }
    let theme = Typography.ResolvedDocumentTheme(
        identity: .init(id: UUID(uuidString: "4A350AFD-6C1C-40B9-9041-8E8C2C48BB34")!,
            revision: 1, name: "NR09B.3 typography witness"),
        profile: profile, light: value(.light), dark: value(.dark), diagnostics: [])
    return try SemanticStyleSelection(snapshot: .init(encodedTheme: JSONEncoder().encode(theme)),
        mode: mode, adjustments: .init(textPercent: percent, leading: .relaxed, width: .wide))
}

private func projectedTypography(_ selection: SemanticStyleSelection, _ path: [Role])
    throws -> SemanticTypographyValue {
    try #require(SemanticTypographyProjection.resolve(selection: selection, rolePath: path))
}

@Test func nr09bTypographyRootReferenceAndScaleApplyExactlyOnce() throws {
    for percent in [85, 100, 125, 135] {
        let selection = try typographySelection(percent: percent)
        let scale = Double(percent) / 100
        let body = try projectedTypography(selection, [.body])
        let heading = try projectedTypography(selection, [.body, .h1, .strong])
        let inline = try projectedTypography(selection, [.body, .paragraph, .emphasis, .inlineCode])
        #expect(body.logicalFontPixels == 20 * scale)
        #expect(heading.logicalFontPixels == 32 * scale)
        #expect(inline.logicalFontPixels == 14 * scale)
        #expect(body.font == .georgia)
        #expect(heading.font == .avenirNext)
        #expect(inline.font == .menlo)
    }
}

@Test func nr09bTypographyRelativeWeightDependsOnOrderedComputedAncestors() throws {
    let selection = try typographySelection()
    let strong = try projectedTypography(selection, [.body, .paragraph, .strong])
    let nested = try projectedTypography(selection, [.body, .paragraph, .strong, .emphasis])
    let reverse = try projectedTypography(selection, [.body, .paragraph, .emphasis, .strong])
    let repeatRole = try projectedTypography(selection, [.body, .strong, .strong])
    let reset = try projectedTypography(selection, [.body, .strong, .emphasis, .link, .strong])
    #expect(strong.weight == 700)
    #expect(nested.weight == 900)
    #expect(reverse.weight == 900)
    #expect(repeatRole.weight == 900)
    #expect(reset.weight == 700)
    #expect(nested.font == .timesNewRoman && nested.slant == .italic)
    #expect(reverse.font == .avenirNext && reverse.slant == .normal)
}

@Test func nr09bTypographyDirectParagraphInheritsComputedParentWithoutReapplyingBolder() throws {
    let selection = try typographySelection()
    let quote = try projectedTypography(selection, [.body, .quote, .paragraph])
    let quoteInline = try projectedTypography(selection, [.body, .quote, .paragraph, .strong])
    let list = try projectedTypography(selection, [.body, .quote, .unorderedList, .listItem, .paragraph])
    let task = try projectedTypography(selection, [.body, .unorderedList, .taskListItem, .paragraph])
    #expect(quote.weight == 700)
    #expect(quote.font == .serif && quote.logicalFontPixels == 24)
    #expect(quoteInline.weight == 900)
    #expect(list.weight == 500)
    #expect(list.font == .arial && list.logicalFontPixels == 20)
    // Task override is a same-element overlay, not a new nested list item.
    #expect(task.weight == 700 && task.font == .arial)
}

@Test func nr09bTypographyModeAndCanonicalBaselineAreExplicit() throws {
    let light = try typographySelection()
    let dark = try typographySelection(mode: .dark)
    let body = try projectedTypography(light, [.body])
    let darkBody = try projectedTypography(dark, [.body])
    let header = try projectedTypography(light, [.body, .table, .tableHeaderRow, .tableHeader])
    let link = try projectedTypography(light, [.body, .h1, .emphasis, .link])
    #expect(body.weight == 400 && body.slant == .normal)
    #expect(darkBody.font == .systemSans && darkBody.logicalFontPixels == 24)
    #expect(header.weight == 700)
    #expect(link.weight == 400 && link.slant == .normal)
    #expect(link.font == .timesNewRoman && link.logicalFontPixels == 32)
}

@Test func nr09bTypographyProfileDoesNotActivateReservedOrOutsideRoles() throws {
    let v1 = try typographySelection(profile: .markdownV1)
    let v2 = try typographySelection()
    let inline: [Role] = [.body, .paragraph, .inlineCode]
    let old = try projectedTypography(v1, inline)
    let new = try projectedTypography(v2, inline)
    #expect(old.font == .georgia && old.logicalFontPixels == 20)
    #expect(new.font == .menlo && new.logicalFontPixels == 14)
    let image = try projectedTypography(v2, [.body, .paragraph, .image])
    #expect(image == (try projectedTypography(v2, [.body, .paragraph])))
    let task = try projectedTypography(v1, [.body, .unorderedList, .taskListItem, .paragraph])
    #expect(task.weight == 500 && task.font == .arial)
}

@Test func nr09bTypographyRejectsMissingBodyAndPaperAsTextAncestor() throws {
    let selection = try typographySelection()
    #expect(SemanticTypographyProjection.resolve(selection: selection, rolePath: []) == nil)
    #expect(SemanticTypographyProjection.resolve(selection: selection, rolePath: [.paragraph]) == nil)
    #expect(SemanticTypographyProjection.resolve(selection: selection, rolePath: [.body, .paper, .paragraph]) == nil)
    #expect(SemanticTypographyProjection.resolve(selection: selection, rolePath: [.body, .body]) == nil)
    #expect(SemanticTypographyProjection.resolve(selection: selection, rolePath: [.body]) != nil)
}
