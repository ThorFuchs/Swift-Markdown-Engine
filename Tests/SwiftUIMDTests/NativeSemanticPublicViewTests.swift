// SPDX-License-Identifier: Apache-2.0
import CoreGraphics
import Foundation
import SwiftUI
@testable import SwiftUIMD
import SwiftUIMDCore
import Testing
#if os(macOS)
import AppKit

// NR09B.7c.3: both public source views build one semantic request; a
// style-less view uses the embedded canonical default resolved theme.

@MainActor
private final class PublicFixtureRichProvider: NativeRichArtifactProvider {
    func render(_ request: RichArtifactRequest) async throws -> NativeRichPDF {
        throw RichArtifactError.invalidRequest
    }
}

private actor PublicFixtureHighlighter: CodeHighlightProvider {
    func prepare(_ document: PreparedDisplayDocument) async throws -> PreparedCodeHighlights {
        .init(revision: document.revision, results: [:], attempts: 0, analyzedBytes: 0)
    }
}

private func darkVariant(of snapshot: SemanticStyleSnapshot) throws -> SemanticStyleSnapshot {
    // The dark palette in both modes: a distinct, explicit host style.
    typealias C = SemanticStyleContract
    let theme = snapshot.theme
    func relabel(_ value: C.ResolvedThemeMode, as mode: C.ResolvedThemeColorMode) -> C.ResolvedThemeMode {
        .init(mode: mode, paper: value.paper, ink: value.ink, accent: value.accent, muted: value.muted,
            rule: value.rule, code: value.code, layout: value.layout, styles: value.styles)
    }
    let variant = C.ResolvedDocumentTheme(identity: theme.identity, profile: theme.profile,
        light: relabel(theme.dark, as: .light), dark: theme.dark, diagnostics: theme.diagnostics)
    return try SemanticStyleSnapshot(encodedTheme: JSONEncoder().encode(variant))
}

@Test @MainActor func nr09b7PublicViewsBuildSemanticRequestsWithCanonicalDefault() throws {
    let canonical = try SemanticStyleSnapshot.canonicalDefault()
    let plain = MarkdownView(markdown: "# Title\n\nBody.")
    let request = try plain.semanticRequest.get()
    #expect(request.style == canonical)
    #expect(request.source == MarkdownSourceRequest("# Title\n\nBody.", configuration: .gfm,
        mathRecognition: .disabled))

    let host = try darkVariant(of: canonical)
    let styled = try MarkdownView(markdown: "Body.", style: host).semanticRequest.get()
    #expect(styled.style == host && styled.style != canonical)

    let rich = NativeRichMarkdownView(markdown: "Body $x$.", provider: PublicFixtureRichProvider())
    let richRequest = try rich.semanticRequest.get()
    #expect(richRequest.style == canonical)
    #expect(richRequest.source.mathRecognition == .enabled)
}

@Test @MainActor func nr09b7PublicInputsFollowColorSchemeWidthAndBindings() throws {
    let request = SemanticMarkdownRequest(source: .init("Body."), style: try .canonicalDefault())
    let highlighter = PublicFixtureHighlighter()
    let options = NativeCodeHighlightOptions(provider: highlighter)
    let provider = PublicFixtureRichProvider()
    let light = NativeSemanticSourceRequest.inputs(request, colorScheme: .light, width: 412,
        resources: nil, highlighting: options, richProvider: provider, mathPointSize: 18)
    let dark = NativeSemanticSourceRequest.inputs(request, colorScheme: .dark, width: 412,
        resources: nil, highlighting: options, richProvider: provider, mathPointSize: 18)
    #expect(light.mode == .light && dark.mode == .dark)
    #expect(light.width == 412 && light.mathPointSize == 18)
    #expect(light.codeTheme == options.light && dark.codeTheme == options.dark)
    #expect(light.highlightProvider == ObjectIdentifier(highlighter))
    #expect(light.richProvider == ObjectIdentifier(provider))
    #expect(!light.sameDocument(as: dark))
    let bare = NativeSemanticSourceRequest.inputs(request, colorScheme: .light, width: 412,
        resources: nil, highlighting: nil, richProvider: nil, mathPointSize: 0)
    #expect(bare.codeTheme == nil && bare.highlightProvider == nil && bare.richProvider == nil)
}

@Test @MainActor func nr09b7PublicPresentationRendersEagerAndLazyIdentically() async throws {
    _ = NSApplication.shared
    let source = "# Title\n\nFirst paragraph with enough words to wrap.\n\n- one\n- two\n\n```swift\nlet x = 1\n```\n"
    let request = SemanticMarkdownRequest(source: .init(source), style: try .canonicalDefault())
    let session = NativeSemanticDocumentSession()
    let inputs = NativeSemanticSourceRequest.inputs(request, colorScheme: .light, width: 360,
        resources: nil, highlighting: nil, richProvider: nil, mathPointSize: 0)
    await session.load(inputs, resources: nil, highlighting: nil, richProvider: nil)
    guard case .ready(let presentation) = session.phase(for: inputs) else {
        Issue.record("Expected ready presentation"); return
    }
    func render(_ layout: MarkdownLayoutMode) throws -> CGImage {
        let renderer = ImageRenderer(content: NativeSemanticPresentationView(presentation: presentation,
            layout: layout).fixedSize(horizontal: true, vertical: true).background(Color.white)
            .environment(\.colorScheme, .light))
        renderer.scale = 1
        return try #require(renderer.cgImage)
    }
    let eager = try render(.eager)
    let lazy = try render(.lazy)
    #expect(eager.width == 360 && eager.height > 60)
    #expect(lazy.width == eager.width && lazy.height == eager.height)
    func bytes(_ image: CGImage) throws -> [UInt8] {
        let data = try #require(image.dataProvider?.data)
        return Array(data as Data)
    }
    #expect(try bytes(lazy) == bytes(eager))
    let ink = try bytes(eager).enumerated().filter { $0.offset % 4 == 0 && $0.element < 120 }.count
    #expect(ink > 200)
}
#endif
