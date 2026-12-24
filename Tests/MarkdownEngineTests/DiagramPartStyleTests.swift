// SPDX-License-Identifier: Apache-2.0
import DocumentStyles
import Foundation
import MarkdownCompiler
import MarkdownEngineDiagrams
import MarkdownSemantics
import SwiftUIMDDocumentStyles
import Testing

#if canImport(DiagramRuntime)
import DiagramRuntime
import Diagrams

/// The parts of a diagram, from the roles of a theme to the engine's request.
@Suite struct DiagramPartStyleTests {
    static func theme(_ parts: [ThemeRoleStyle]) throws -> ResolvedTheme {
        try ResolvedTheme(StyleTheme(
            name: "Parts",
            fonts: [
                ThemeFont(id: "font/body", label: "Body", family: "Source Serif 4", fallback: .serif),
                ThemeFont(id: "font/part", label: "Part", family: "Source Sans 3", fallback: .sansSerif),
            ],
            colors: [
                ThemeColor(id: "color/paper", label: "Paper", light: "#FFFFFF", dark: "#000000"),
                ThemeColor(id: "color/ink", label: "Ink", light: "#111111", dark: "#EEEEEE"),
                ThemeColor(id: "color/line", label: "Line", light: "#0B6E75", dark: "#5CC8CF"),
            ],
            surfaces: [
                ThemeSurface(id: "surface/flat", label: "Flat", light: "#F0F0F0", dark: "#101010"),
                ThemeSurface(
                    id: "surface/blend", label: "Blend", light: "#E0F0F0", lightSecondary: "#FFFFFF", dark: "#102020",
                    darkSecondary: "#000000"),
            ],
            scales: [
                ThemeScale(id: "scale/body", label: "Body", kind: .typeSize, value: 16),
                ThemeScale(id: "scale/small", label: "Small", kind: .typeSize, value: 0.75, unit: .rem),
                ThemeScale(id: "scale/line", label: "Line", kind: .spacing, value: 2),
                ThemeScale(id: "scale/huge", label: "Huge", kind: .spacing, value: 200),
            ],
            styles: [
                ThemeRoleStyle(role: .paper, foregroundRef: "color/paper"),
                ThemeRoleStyle(role: .body, fontRef: "font/body", foregroundRef: "color/ink", sizeRef: "scale/body"),
            ] + parts))
    }

    static func line(_ width: String, _ style: StyleBorderStyle = .solid) -> SemanticBoxBindings {
        SemanticBoxBindings(border: .line(width: width, color: "color/line", style: style))
    }

    @Test func theRolesOfAThemeStyleTheParts() throws {
        let style = DiagramDocumentStyle(try Self.theme([
            ThemeRoleStyle(
                role: .diagramNode, fontRef: "font/part", foregroundRef: "color/ink", sizeRef: "scale/small",
                surfaceRef: "surface/flat", text: .init(weight: .semibold, slant: .normal),
                box: SemanticBoxBindings(
                    border: .line(width: "scale/line", color: "color/line", style: .solid), radius: .token("scale/line"))),
            ThemeRoleStyle(role: .diagramEdge, box: Self.line("scale/line", .dashed)),
            ThemeRoleStyle(role: .diagramNote, surfaceRef: "surface/blend", box: .init(border: .zero)),
        ]))
        for (diagram, ink, fill, blend, line) in [
            (style.light, "#111111", "#F0F0F0", "#E0F0F0", "#0B6E75"),
            (style.dark, "#EEEEEE", "#101010", "#102020", "#5CC8CF"),
        ] {
            try diagram.validate()
            #expect(diagram.parts == [
                .node: DiagramPartStyle(
                    fontFamily: "Source Sans 3", fontSize: 12, bold: true, italic: false, ink: DiagramColor(hex: ink),
                    fill: DiagramColor(hex: fill), lineColor: DiagramColor(hex: line), lineWidth: 2, radius: 2),
                .edge: DiagramPartStyle(lineColor: DiagramColor(hex: line), lineWidth: 2),
                .note: DiagramPartStyle(fill: DiagramColor(hex: blend), lineWidth: 0),
            ])
        }
    }

    /// Every role of a part has a counterpart that the engines know.
    @Test func everyPartHasARole() {
        #expect(DocumentStyleRole.allCases.compactMap(\.diagramPart).map(DiagramPart.init) == DiagramPart.all)
    }

    @Test func aThemeWithoutPartsKeepsItsStyleAndIdentity() throws {
        for theme in try BuiltinThemes.all.map({ try ResolvedTheme($0) }) {
            let general = DiagramDocumentStyle(
                light: DiagramDocumentStyle.style(RichContentStyle(theme, mode: .light)),
                dark: DiagramDocumentStyle.style(RichContentStyle(theme, mode: .dark)))
            #expect(DiagramDocumentStyle(theme) == general)
        }
        // SHA-256 of the sorted JSON, computed outside Swift. Version 0.2.0 took it from CryptoKit.
        let red = DiagramStyle(ink: DiagramColor(hex: "#FF0000"))
        #expect(DiagramDocumentStyle(light: red, dark: red).identity == "style-e73124e47ce9e3e4")
    }

    /// An engine refuses a request with a value out of range, so the value is left out.
    @Test func aValueNoEngineTakesIsLeftOut() throws {
        let style = DiagramDocumentStyle(try Self.theme([ThemeRoleStyle(role: .diagramGroup, box: Self.line("scale/huge"))]))
        #expect(style.light.parts == [.group: DiagramPartStyle(lineColor: DiagramColor(hex: "#0B6E75"))])
        try style.light.validate()
    }

    @Test func anExportedDocumentDrawsInTheStyle() async throws {
        let theme = try Self.theme([ThemeRoleStyle(role: .diagramNode, surfaceRef: "surface/flat")])
        let plain = try await Self.provider(nil)
        let styled = try await Self.provider(DiagramDocumentStyle(theme))
        // Another style is another render key.
        #expect(plain.identity.version == "mermaid@test-double-1")
        #expect(styled.identity.version == "mermaid@test-double-1/" + DiagramDocumentStyle(theme).identity)
        for (provider, light, dark) in [(plain, "none", "none"), (styled, "#F0F0F0", "#101010")] {
            let build = try await Compiler.build(
                CompilationRequest(
                    source: SourceText("```mermaid\ngraph TD; A-->B\n```\n"), alternateAppearances: [.dark],
                    providers: [provider], theme: theme))
            let diagram = try #require(build.snapshot.occurrences.first).id
            func drawing(_ plan: ArtifactPlan) throws -> String {
                let artwork = try #require(plan.keys[diagram].flatMap { build.results[$0] }).get()
                return String(decoding: artwork.data, as: UTF8.self)
            }
            #expect(try drawing(build.plan).contains("<desc>light \(light)</desc>"))
            #expect(try drawing(#require(build.variants[.dark])).contains("<desc>dark \(dark)</desc>"))
        }
    }

    @MainActor static func provider(_ style: DiagramDocumentStyle?) throws -> DiagramRuntimeProvider {
        let registry = try DiagramRegistry([.init(descriptor: MermaidDouble.descriptor) { StyledDouble() }])
        return DiagramRuntimeProvider(
            runtime: DiagramRuntime(registry: registry, capabilities: []), documentStyle: style, isTestDouble: true)
    }
}

/// A backend that writes the appearance and the fill of a node into its SVG.
@MainActor private final class StyledDouble: DiagramEngine {
    static let descriptor = MermaidDouble.descriptor
    func render(_ request: DiagramRequest) async throws -> DiagramArtwork {
        let fill = request.style?.parts[.node]?.fill?.hex ?? "none"
        return DiagramArtwork(
            language: .mermaid, pdf: Data("%PDF".utf8),
            svg: "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"120\" height=\"30\">"
                + "<desc>\(request.appearance.rawValue) \(fill)</desc></svg>",
            width: 120, height: 30, engineVersion: Self.descriptor.engineVersion)
    }
}
#endif
