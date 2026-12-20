// SPDX-License-Identifier: Apache-2.0
// Imported from SwiftUI-MD PR 61 (the two document style tests of its
// Adapters/SwiftUIMDDiagrams harness), with the real Diagram Engine runtime.
#if os(macOS) && Diagrams
import AppKit
import CoreGraphics
import Diagrams
import DocumentStyles
import Foundation
@testable import SwiftUIMD
@testable import SwiftUIMDCore
import SwiftUIMDDiagrams
import SwiftUIMDDocumentStyles
import Testing

private func request(_ kind: SpecialContentKind, _ source: String,
                     appearance: RichArtifactAppearance = .light) throws -> RichArtifactRequest {
    try #require(RichArtifactRequest(content: .init(kind: kind, source: source), appearance: appearance))
}

private let mermaid = "graph LR\n  A --> B\n"
private let echarts = #"{"xAxis": {"data": ["A", "B"]}, "yAxis": {}, "series": [{"type": "bar", "data": [2, 5]}]}"#

@Test @MainActor func documentStyleFollowsTheStylesheet() throws {
    let theme = try ResolvedTheme(#require(BuiltinThemes.all.first))
    let style = DiagramDocumentStyle(theme)
    for (mode, diagram) in [(RichArtifactAppearance.light, style.light), (.dark, style.dark)] {
        let content = RichContentStyle(theme, mode: mode)
        #expect(diagram.ink?.hex == (content.diagram.foreground ?? content.ink).hex, "\(mode)")
        #expect(diagram.lineColor?.hex == content.rule.hex, "\(mode)")
        #expect(diagram.accent?.hex == content.accent.hex, "\(mode)")
        #expect(diagram.palette.isEmpty || diagram.palette.count >= 2, "\(mode)")
        #expect(style.style(for: mode) == diagram)
        try diagram.validate()
    }
    #expect(style.light != style.dark)
    // The identity is stable and carries the style into the artwork identity.
    #expect(style.identity.hasPrefix("style-") && style.identity.utf8.count == 22)
    #expect(DiagramDocumentStyle(theme).identity == style.identity)
    #expect(DiagramDocumentStyle(light: style.dark, dark: style.light).identity != style.identity)
    let registration = MarkdownArtworkEngineRegistration.diagrams(style: style)
    #expect(registration.identity == DiagramArtworkProvider.revision + "/" + style.identity)
    #expect(registration.kinds == MarkdownArtworkEngineRegistration.diagrams.kinds)
    #expect(DiagramArtworkProvider(documentStyle: style).artworkIdentity == registration.identity)
}

@Test @MainActor func providerDrawsInTheDocumentStyle() async throws {
    _ = NSApplication.shared
    let theme = try ResolvedTheme(#require(BuiltinThemes.all.first))
    let styled = DiagramArtworkProvider(documentStyle: DiagramDocumentStyle(theme))
    for (kind, source) in [(SpecialContentKind.mermaid, mermaid), (.diagram(.echarts), echarts)] {
        for appearance in [RichArtifactAppearance.light, .dark] {
            let artwork = try await styled.render(request(kind, source, appearance: appearance))
            #expect(artwork.width >= 1 && artwork.height >= 1, "\(kind) \(appearance)")
            #expect(artwork.pdf.starts(with: Data("%PDF".utf8)), "\(kind)")
        }
    }
    #expect(styled.producerCalls == 4)
}
#endif
