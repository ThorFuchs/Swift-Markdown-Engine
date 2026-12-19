// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftUIMDCore
import Testing

private typealias GC = SemanticStyleContract
private typealias GR = GC.DocumentStyleRole

// Independent admitted resolved geometry fixture, not a saved Studio record.
private func geometrySelection(profile: GC.ThemeRoleProfile = .markdownV2,
    mode: GC.ResolvedThemeColorMode = .light,
    percent: Int = 100, leading: GC.ReaderThemeAdjustments.Leading = .themeDefault,
    width: GC.ReaderThemeAdjustments.Width = .themeDefault) throws -> SemanticStyleSelection {
    func px(_ n: Double) -> GC.ResolvedLength { .init(value: n, unit: .px)! }
    func rem(_ n: Double) -> GC.ResolvedLength { .init(value: n, unit: .rem)! }
    func ratio(_ n: Double) -> GC.ResolvedLeading { .init(ratio: n)! }
    func resolved(_ mode: GC.ResolvedThemeColorMode) -> GC.ResolvedThemeMode {
        let dark = mode == .dark
        let paper = GC.ResolvedThemeColor(hex: dark ? "#101010" : "#FFFFFF")!
        let ink = GC.ResolvedThemeColor(hex: dark ? "#EEEEEE" : "#111111")!
        let accent = GC.ResolvedThemeColor(hex: "#447799")!
        let baseLeading = ratio(dark ? 1.8 : 1.5)
        let spacing = dark ? px(24) : rem(1.25)
        let styles: [GC.ResolvedSemanticStyle] = profile.roles.map { role in
            switch role {
            case .paper: return .init(role: role, foreground: paper)
            case .body: return .init(role: role, font: .georgia, foreground: ink,
                size: px(20), layout: .init(leading: baseLeading))
            case .h1: return .init(role: role, layout: .init(leading: ratio(1.25), after: px(0)))
            case .h3: return .init(role: role, layout: .init(before: rem(2), after: rem(0.5)))
            case .paragraph: return .init(role: role, layout: .init(leading: ratio(1.35),
                firstLineIndent: rem(0.75), before: px(3)))
            case .quote: return .init(role: role, layout: .init(leading: ratio(1.65), before: rem(0.5)))
            case .listItem: return .init(role: role, layout: .init(leading: ratio(1.55)))
            case .taskListItem: return .init(role: role)
            case .orderedList: return .init(role: role, layout: .init(before: rem(0.25), after: px(0)))
            case .strong: return .init(role: role, text: .init(weight: .bold))
            case .emphasis: return .init(role: role, text: .init(slant: .italic))
            case .unorderedMarker: return .init(role: role, marker: .disc)
            case .orderedMarker: return .init(role: role, marker: .decimal)
            case .inlineCode: return .init(role: role, font: .menlo, size: px(15), surface: .solid(paper))
            case .thematicBreak: return .init(role: role, foreground: accent,
                layout: .init(before: rem(0.25), after: px(6)))
            case .checkedMarker, .uncheckedMarker: return .init(role: role, foreground: ink,
                size: px(16), surface: .solid(paper))
            case .table: return .init(role: role, layout: .init(before: px(2), measure: rem(30)))
            default: return .init(role: role)
            }
        }
        return .init(mode: mode, paper: paper, ink: ink, accent: accent, muted: ink,
            rule: accent, code: paper, layout: .init(leading: baseLeading,
                measure: dark ? px(640) : rem(45), paragraphSpacing: spacing), styles: styles)
    }
    let theme = GC.ResolvedDocumentTheme(identity: .init(id: UUID(uuidString: "739D6C9F-65AB-4403-A4D2-237BEFDC7A26")!,
        revision: 1, name: "NR09B.5a geometry witness"), profile: profile,
        light: resolved(.light), dark: resolved(.dark), diagnostics: [])
    return try SemanticStyleSelection(snapshot: .init(encodedTheme: JSONEncoder().encode(theme)),
        mode: mode, adjustments: .init(textPercent: percent, leading: leading, width: width))
}

@Test func nr09bGeometryReadingMeasureAndScaleAreIndependent() throws {
    let light = try geometrySelection()
    let dark = try geometrySelection(mode: .dark)
    let a = try #require(SemanticGeometryProjection.reading(selection: light))
    let b = try #require(SemanticGeometryProjection.reading(selection: dark))
    #expect(a.measure == .logicalPixels(720) && a.leading == 1.5 && a.paragraphSpacing == 20)
    #expect(b.measure == .logicalPixels(640) && b.leading == 1.8 && b.paragraphSpacing == 24)
    for percent in [85, 100, 135] {
        let scaled = try geometrySelection(percent: percent)
        #expect(SemanticGeometryProjection.reading(selection: scaled) == a)
        for (width, units) in [(GC.ReaderThemeAdjustments.Width.narrow, 52), (.standard, 68), (.wide, 84)] {
            let selected = try geometrySelection(percent: percent, leading: .relaxed, width: width)
            let result = try #require(SemanticGeometryProjection.reading(selection: selected))
            #expect(result.measure == .zeroAdvanceUnits(units))
            #expect(result.leading == 1.95 && result.paragraphSpacing == 20)
        }
    }
}

private func geometryLeading(_ selection: SemanticStyleSelection, _ path: [GR]) throws -> SemanticLeadingValue {
    try #require(SemanticGeometryProjection.leading(selection: selection, rolePath: path))
}

@Test func nr09bGeometryLeadingHonorsHeadingsAndDirectParentOverrides() throws {
    let selection = try geometrySelection()
    let body = try geometryLeading(selection, [.body])
    let para = try geometryLeading(selection, [.body, .paragraph, .strong])
    let h1 = try geometryLeading(selection, [.body, .h1, .emphasis])
    let h2 = try geometryLeading(selection, [.body, .h2])
    let quote = try geometryLeading(selection, [.body, .quote, .paragraph])
    let list = try geometryLeading(selection, [.body, .quote, .unorderedList, .listItem, .paragraph])
    #expect(body.ratio == 1.5 && body.source == .role(.body))
    #expect(para.ratio == 1.35 && para.source == .role(.paragraph))
    #expect(h1.ratio == 1.25 && h1.source == .role(.h1))
    #expect(h2.ratio == 1.2 && h2.source == .headingBaseline(.h2))
    #expect(quote.ratio == 1.65 && quote.source == .role(.quote))
    #expect(list.ratio == 1.55 && list.source == .role(.listItem))
    for profile in [GC.ThemeRoleProfile.markdownV1, .markdownV2] {
        let selected = try geometrySelection(profile: profile)
        let task = try geometryLeading(selected, [.body, .unorderedList, .taskListItem, .paragraph])
        // Proposed native same-element layout overlay; CSS parity is not claimed.
        #expect(task.ratio == 1.55 && task.source == .role(.listItem))
    }
}

@Test func nr09bGeometryWindowLeadingOverridesReadingRolesNotHeadingPolicy() throws {
    for (adjustment, value) in [(GC.ReaderThemeAdjustments.Leading.tight, 1.45),
                               (.normal, 1.70), (.relaxed, 1.95)] {
        let selection = try geometrySelection(percent: 135, leading: adjustment)
        for path: [GR] in [[.body], [.body, .paragraph], [.body, .quote, .paragraph, .link],
                           [.body, .orderedList, .taskListItem, .paragraph]] {
            let projected = try geometryLeading(selection, path)
            #expect(projected.ratio == value && projected.source == .windowAdjustment)
        }
        let h1 = try geometryLeading(selection, [.body, .h1])
        let h2 = try geometryLeading(selection, [.body, .h2, .strong])
        #expect(h1.ratio == 1.25 && h1.source == .role(.h1))
        #expect(h2.ratio == 1.2 && h2.source == .headingBaseline(.h2))
    }
    let selection = try geometrySelection()
    for path: [GR] in [[], [.paragraph], [.body, .paper], [.body, .body]] {
        #expect(SemanticGeometryProjection.leading(selection: selection, rolePath: path) == nil)
    }
}

@Test func nr09bGeometryLocalSpacingConservesExplicitZeroAndCanonicalDefaults() throws {
    let selection = try geometrySelection()
    let scaled = try geometrySelection(percent: 135, leading: .relaxed, width: .narrow)
    let expected: [(GR, Double, Double)] = [
        (.h1, 0, 0), (.h2, 32, 9.6), (.h3, 32, 8), (.h4, 24, 12),
        (.paragraph, 3, 20), (.quote, 8, 20), (.code, 0, 20),
        (.orderedList, 4, 0), (.unorderedList, 0, 20), (.table, 2, 20),
        (.thematicBreak, 4, 6)
    ]
    for (role, before, after) in expected {
        let value = try #require(SemanticGeometryProjection.blockSpacing(selection: selection, role: role))
        #expect(value.before == before && value.after == after)
        #expect(SemanticGeometryProjection.blockSpacing(selection: scaled, role: role) == value)
    }
    let dark = try geometrySelection(mode: .dark)
    let darkQuote = try #require(SemanticGeometryProjection.blockSpacing(selection: dark, role: .quote))
    #expect(darkQuote.before == 8 && darkQuote.after == 24)
    let v1 = try geometrySelection(profile: .markdownV1)
    for role: GR in [.table, .thematicBreak, .image, .inlineCode, .listItem, .strong, .paper] {
        #expect(SemanticGeometryProjection.blockSpacing(selection: v1, role: role) == nil)
    }
    #expect(SemanticGeometryProjection.blockSpacing(selection: selection, role: .image) == nil)
}
