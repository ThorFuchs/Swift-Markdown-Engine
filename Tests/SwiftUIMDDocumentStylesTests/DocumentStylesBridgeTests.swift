// SPDX-License-Identifier: Apache-2.0
import DocumentStyles
import Foundation
import SwiftUIMDCore
@testable import SwiftUIMDDocumentStyles
import Testing

@Suite("DS01 DocumentStyles bridge")
struct DocumentStylesBridgeTests {
    private typealias Contract = SemanticStyleContract

    @Test func everyBuiltinThemeAndPresetIsAdmitted() throws {
        for theme in BuiltinThemes.all + BuiltinThemes.readerPresets {
            let resolved = try ResolvedTheme(theme)
            let snapshot = try DocumentStylesBridge.snapshot(resolved)
            #expect(snapshot.purpose == .saved)
            #expect(snapshot.theme.profile == .markdownV2)
            #expect(snapshot.theme.identity.id == theme.id)
            #expect(snapshot.theme.light.styles.count == Contract.ThemeRoleProfile.markdownV2.roles.count)
        }
    }

    @Test func valuesAreThoseOfTheResolvedTheme() throws {
        let petrol = try ResolvedTheme(#require(BuiltinThemes.all.first))
        let snapshot = try DocumentStylesBridge.snapshot(petrol)
        for (source, target) in [(petrol.light, snapshot.mode(.light)), (petrol.dark, snapshot.mode(.dark))] {
            #expect(target.paper.hex == source.paper.hex)
            #expect(target.ink.hex == source.ink.hex)
            #expect(target.accent.hex == source.accent.hex)
            #expect(target.layout.leading.ratio == source.leading)
            for role in Contract.ThemeRoleProfile.markdownV2.roles where role.isEditableInCurrentProfile {
                let from = try #require(DocumentStyleRole(rawValue: role.rawValue).map(source.style(for:)))
                let to = try #require(target.style(for: role))
                if role.properties.contains(.foreground) { #expect(to.foreground?.hex == from.foreground?.hex) }
                if role.properties.contains(.size) { #expect(to.size?.value == from.size?.value) }
                if role.properties.contains(.before) { #expect(to.layout.before?.value == from.layout.before?.value) }
            }
        }
        let inline = try #require(snapshot.style(for: .inlineCode, mode: .light))
        #expect(inline.font == .menlo)
        #expect(inline.size?.value == 15)
        #expect(inline.surface == .solid(Contract.ResolvedThemeColor(hex: petrol.light.code.hex)!))
        // Reserved slots stay empty.
        #expect(snapshot.style(for: .image, mode: .light) == .init(role: .image))
    }

    @Test func fontsMapToTheNativeVocabulary() throws {
        #expect(DocumentStylesBridge.nativeFont(.init(family: "georgia", generic: .serif)) == .georgia)
        #expect(DocumentStylesBridge.nativeFont(.init(family: ResolvedFont.systemFamily, generic: .sansSerif))
            == .systemSans)
        #expect(DocumentStylesBridge.nativeFont(.init(family: "Literata", generic: .serif)) == nil)

        var theme = try #require(BuiltinThemes.all.first).customizedCopy()
        try theme.setFont("font/body", family: "Literata", fallback: .serif)
        let snapshot = try DocumentStylesBridge.snapshot(ResolvedTheme(theme))
        #expect(snapshot.purpose == .working)
        #expect(snapshot.style(for: .body, mode: .light)?.font == .serif)
        #expect(snapshot.theme.diagnostics.contains { $0.issue == .fontFallback && $0.role == .body })
    }

    @Test func documentOverridesReachTheNativeSnapshot() throws {
        let petrol = try #require(BuiltinThemes.all.first)
        let overrides = DocumentStyleOverrides(colors: ["color/accent": .init(light: "#AA0000", dark: "#FF8888")])
        let plain = try DocumentStylesBridge.snapshot(ResolvedTheme(petrol))
        let changed = try DocumentStylesBridge.snapshot(ResolvedTheme(petrol, overrides: overrides))
        #expect(changed != plain)
        #expect(changed.mode(.light).accent.hex == "#AA0000")
        #expect(changed.style(for: .link, mode: .dark)?.foreground?.hex == "#FF8888")
    }

    @Test func richContentStyleComesFromTheSameTheme() throws {
        var theme = try #require(BuiltinThemes.all.first).customizedCopy()
        theme.formatVersion = 4
        theme.fonts.append(ThemeFont(id: "font/math", label: "Math", family: "STIX Two Math", fallback: .serif))
        theme.palettes = [ThemePalette(id: "palette/series", label: "Series", light: ["#112233", "#445566"],
                                       dark: ["#AABBCC", "#DDEEFF"])]
        theme.styles += [
            ThemeRoleStyle(role: .displayMath, fontRef: "font/math", foregroundRef: "color/accent"),
            ThemeRoleStyle(role: .diagram, paletteRef: "palette/series"),
        ]
        let resolved = try ResolvedTheme(theme)
        let light = RichContentStyle(resolved, mode: .light)
        let dark = RichContentStyle(resolved, mode: .dark)
        #expect(light.styleIdentity == resolved.styleIdentity)
        #expect(light.artworkKey != dark.artworkKey)
        #expect(light.displayMath.fontFamily == "STIX Two Math")
        #expect(light.mathInk(display: true).hex == resolved.light.accent.hex)
        #expect(light.mathInk(display: false).hex == resolved.light.style(for: .body).foreground?.hex)
        #expect(light.palette.map(\.hex) == ["#112233", "#445566"])
        #expect(dark.palette.map(\.hex) == ["#AABBCC", "#DDEEFF"])
        #expect(light.diagram.alignment == .center)
        #expect(light.diagram.spaceBefore == resolved.light.paragraphSpacing.value)
    }
}
