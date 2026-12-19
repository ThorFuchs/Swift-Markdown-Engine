// SPDX-License-Identifier: Apache-2.0
import Foundation
import MarkdownCompiler
import MarkdownEngineDiagrams
import MarkdownSemantics
import Testing

#if canImport(DiagramRuntime)
import DiagramRuntime
import Diagrams

/// A Mermaid backend that draws a fixed SVG. A test double behind the real runtime.
@MainActor
final class MermaidDouble: DiagramEngine {
    static let descriptor = DiagramEngineDescriptor(
        language: .mermaid, displayName: "Mermaid (test double)", engineVersion: "test-double-1",
        upstreamVersion: "0", package: "MarkdownEngineTests", fenceNames: ["mermaid"], fileExtensions: ["mmd"],
        sourceFormat: .text, maximumSourceLength: 10_000)
    func render(_ request: DiagramRequest) async throws -> DiagramArtwork {
        let svg = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"120\" height=\"30\">"
            + "<desc>\(request.appearance.rawValue)</desc></svg>"
        return DiagramArtwork(
            language: .mermaid, pdf: Data("%PDF".utf8), svg: svg, width: 120, height: 30,
            engineVersion: Self.descriptor.engineVersion)
    }
}

/// Diagrams through Swift-Diagram-Engine's runtime: rendered where a backend
/// is registered, missing capabilities with their reason elsewhere.
@Suite struct DiagramProviderTests {
    @MainActor
    func provider() throws -> DiagramRuntimeProvider {
        let registry = try DiagramRegistry([.init(descriptor: MermaidDouble.descriptor) { MermaidDouble() }])
        let plantUML = BackendCapability(
            language: .plantUML, displayName: "PlantUML", package: "Swift-PlantUML", platforms: [],
            outputs: [.svg], supportsDarkAppearance: true, sourceFormat: .text, limitations: [])
        return DiagramRuntimeProvider(
            runtime: DiagramRuntime(registry: registry, capabilities: [plantUML]), isTestDouble: true)
    }

    @Test func runtimeRendersRegisteredBackendsAndExplainsMissingOnes() async throws {
        let diagrams = try await provider()
        #expect(diagrams.identity.version == "mermaid@test-double-1")
        #expect(diagrams.identity.isTestDouble)
        let build = try await Compiler.build(
            CompilationRequest(
                source: try SourceText(bytes: Pilot.bytes), parameters: RenderParameters(themeIdentity: "dark"),
                providers: [diagrams], policy: .preview))
        let occurrences = build.snapshot.occurrences.filter { if case .diagram = $0.kind { true } else { false } }
        #expect(occurrences.count == 2)
        let mermaid = try #require(build.result(for: occurrences[0].id)).get()
        #expect(mermaid.format == "image/svg+xml")
        #expect(String(decoding: mermaid.data, as: UTF8.self).contains("<desc>dark</desc>"), "theme sets appearance")
        #expect(mermaid.provider.isTestDouble)
        guard case .failure(.missingCapability(let reason))? = build.result(for: occurrences[1].id) else {
            Issue.record("PlantUML should be a missing capability")
            return
        }
        #expect(reason.contains("plantuml") && reason.contains("not available"), "\(reason)")
        // The source of the missing diagram is kept; the rendered one is embedded.
        let html = String(decoding: try build.write(.html).files[0].data, as: UTF8.self)
        #expect(html.contains("<figure class=\"diagram\">"))
        #expect(html.contains("Alice -&gt; Bob: Light"))
    }

    @Test func unknownFenceLanguagesAreMissingCapabilities() async throws {
        let diagrams = try await provider()
        let build = try await Compiler.build(
            CompilationRequest(source: SourceText("```graphviz\ndigraph { a -> b }\n```\n"), providers: [diagrams]))
        let occurrence = try #require(build.snapshot.occurrences.first)
        guard case .failure(.missingCapability(let reason))? = build.result(for: occurrence.id) else {
            Issue.record("expected a missing capability")
            return
        }
        #expect(reason.contains("graphviz"), "\(reason)")
    }
}
#endif
