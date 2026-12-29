// SPDX-License-Identifier: Apache-2.0
// Imported from the Adapters/SwiftUIMDDiagrams harness of SwiftUI-MD 9c21104.
// Its two document style tests are in DiagramDocumentStyleTests.swift.
#if os(macOS) && Diagrams
import AppKit
import CoreGraphics
import Diagrams
import Foundation
@testable import SwiftUIMD
@testable import SwiftUIMDCore
import SwiftUIMDDiagrams
import Testing

// 0.3.0: real Diagram Engine qualification. No fixtures stand in for the
// engines; every rendering assertion observes actual engine output.

private func request(_ kind: SpecialContentKind, _ source: String,
                     appearance: RichArtifactAppearance = .light) throws -> RichArtifactRequest {
    try #require(RichArtifactRequest(content: .init(kind: kind, source: source), appearance: appearance))
}

private let mermaid = "graph LR\n  A --> B\n"
private let vegaLite = #"{"data": {"values": [{"a": "A", "b": 2}, {"a": "B", "b": 5}]}, "mark": "bar", "encoding": {"x": {"field": "a", "type": "nominal"}, "y": {"field": "b", "type": "quantitative"}}}"#
private let echarts = #"{"xAxis": {"data": ["A", "B"]}, "yAxis": {}, "series": [{"type": "bar", "data": [2, 5]}]}"#

@Test func diagramKindsNameTheirLanguage() throws {
    #expect(SpecialContentKind.diagram(.mermaid) == .mermaid)
    #expect(SpecialContentKind.mermaid.diagramLanguage == .mermaid)
    let vega = SpecialContentKind.diagram(.vegaLite)
    #expect(vega.id == "diagram.vega-lite" && vega.placement == .block)
    #expect(vega.utf8Limit == SpecialContentKind.diagramUTF8Limit)
    #expect(vega.diagramLanguage == .vegaLite)
    #expect(SpecialContentKind.mathDisplay.diagramLanguage == nil)
}

@Test func standardWithDiagramsAdmitsEveryEngineFence() throws {
    let admission = SpecialContentAdmission.standardWithDiagrams
    #expect(admission.kind(for: .fence("mermaid")) == .mermaid)
    #expect(admission.kind(for: .fence("vega-lite")) == .diagram(.vegaLite))
    #expect(admission.kind(for: .fence("echarts")) == .diagram(.echarts))
    #expect(admission.kind(for: .fence("g2")) == .diagram(.g2))
    #expect(admission.kind(for: .fence("dot")) == .diagram(.graphviz))
    #expect(admission.kind(for: .fence("graphviz")) == .diagram(.graphviz))
    #expect(admission.kind(for: .fence("plantuml")) == .diagram(.plantUML))
    #expect(admission.kind(for: .fence("math")) == .mathDisplay)
    #expect(admission.kind(for: .fence("json")) == nil)
    // Every kind a registration renders is admitted by some fence.
    #expect(MarkdownArtworkEngineRegistration.diagrams.kinds.isSubset(of: admission.kinds))
}

@Test func registrationClaimsTheLinkedLanguages() throws {
    let registration = MarkdownArtworkEngineRegistration.diagrams
    #expect(registration.identity == DiagramArtworkProvider.revision)
    #expect(registration.identity.hasPrefix("swift-diagrams/pdf-1/"))
    #expect(registration.concurrencyLimit == 1)
    let kinds = Set([DiagramLanguage.mermaid, .vegaLite, .echarts, .g2, .graphviz, .plantUML].map(SpecialContentKind.diagram))
    #expect(kinds.isSubset(of: registration.kinds))
    // The catalog accepts it next to a math engine.
    _ = try MarkdownEngineCatalog.none.adding(registration)
}

@Test @MainActor func providerRendersEveryChartLanguage() async throws {
    _ = NSApplication.shared
    let provider = DiagramArtworkProvider()
    #expect(provider.artworkIdentity == DiagramArtworkProvider.revision)
    for (kind, source) in [(SpecialContentKind.mermaid, mermaid), (.diagram(.vegaLite), vegaLite),
                           (.diagram(.echarts), echarts)] {
        for appearance in [RichArtifactAppearance.light, .dark] {
            let artwork = try await provider.render(request(kind, source, appearance: appearance))
            #expect(artwork.width >= 1 && artwork.height >= 1, "\(kind) \(appearance)")
            #expect(artwork.pdf.starts(with: Data("%PDF".utf8)), "\(kind)")
        }
    }
    #expect(provider.producerCalls == 6)
    // An equal request is answered from the engine's cache.
    _ = try await provider.render(request(.mermaid, mermaid))
    #expect(provider.producerCalls == 6)
}

@Test @MainActor func providerRefusesOtherKindsAndKeepsParseErrors() async throws {
    _ = NSApplication.shared
    let provider = DiagramArtworkProvider()
    await #expect(throws: RichArtifactError.invalidRequest) {
        try await provider.render(request(.mathDisplay, "x^2"))
    }
    let unknown = try #require(SpecialContentKind(id: "diagram.unknown", placement: .block, utf8Limit: 100))
    await #expect(throws: RichArtifactError.invalidRequest) {
        try await provider.render(request(unknown, "a"))
    }
    do {
        _ = try await provider.render(request(.diagram(.vegaLite), #"{"mark": "#))
        Issue.record("A broken specification must not render")
    } catch let error as DiagramError {
        guard case .parse = error else { Issue.record("Expected a parse error, got \(error)"); return }
    }
}

@Test @MainActor func documentRendersDiagramFencesThroughTheEngineHost() async throws {
    _ = NSApplication.shared
    let catalog = try MarkdownEngineCatalog.none.adding(.diagrams)
    let host = MarkdownEngineHost()
    let session = NativeSemanticDocumentSession(engines: host)
    let source = "```mermaid\n\(mermaid)```\n\n```vega-lite\n\(vegaLite)\n```\n\n```json\n{}\n```\n\nInline $x$ stays source.\n"
    let semantic = SemanticMarkdownRequest(source: .init(source, mathRecognition: .enabled),
                                           style: try .canonicalDefault())
    let inputs = NativeSemanticSourceRequest.inputs(semantic, colorScheme: .light, width: 480,
        resources: nil, highlighting: nil, richProvider: nil, mathPointSize: 0,
        admission: .standardWithDiagrams, engineCatalog: catalog)
    await session.load(inputs, resources: nil, highlighting: nil, richProvider: nil)
    guard case .ready(let presentation) = session.phase(for: inputs) else {
        Issue.record("Semantic presentation is not ready"); return
    }
    let artwork = try #require(presentation.richArtwork)
    // Two diagrams; the plain JSON fence stays code and the formula source.
    #expect(artwork.blockIDs.count == 2 && artwork.inlineAttachments.isEmpty)
    #expect(host.creations == 1 && host.renders == 2)
}
#endif
