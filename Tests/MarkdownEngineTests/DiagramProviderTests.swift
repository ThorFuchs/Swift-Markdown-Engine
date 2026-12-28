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
                source: try SourceText(bytes: Pilot.bytes), parameters: RenderParameters(appearance: .dark),
                providers: [diagrams], policy: .preview))
        let occurrences = build.snapshot.occurrences.filter { if case .diagram = $0.kind { true } else { false } }
        #expect(occurrences.count == 2)
        let mermaid = try #require(build.result(for: occurrences[0].id)).get()
        #expect(mermaid.format == "image/svg+xml")
        #expect(String(decoding: mermaid.data, as: UTF8.self).contains("<desc>dark</desc>"), "parameters set the appearance")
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

    @Test func alternateAppearancesRenderOnlyAppearanceDependentArtworkAgain() async throws {
        let diagrams = try await provider()
        let math = MathDouble()
        let single = EngineCounters()
        let light = try await Compiler.build(
            CompilationRequest(
                source: try SourceText(bytes: Pilot.bytes), providers: [math, diagrams]),
            counters: single)
        let both = EngineCounters()
        let build = try await Compiler.build(
            CompilationRequest(
                source: try SourceText(bytes: Pilot.bytes), alternateAppearances: [.dark], providers: [math, diagrams]),
            counters: both)
        // Only the Mermaid diagram depends on appearance; math and the
        // missing PlantUML backend are planned once per key.
        #expect(both.count(.render) == single.count(.render) + 2)
        let dark = try #require(build.variants[.dark])
        let mermaid = try #require(
            build.snapshot.occurrences.first { if case .diagram("mermaid") = $0.kind { true } else { false } })
        #expect(dark.keys[mermaid.id] != build.plan.keys[mermaid.id])
        let formula = try #require(build.snapshot.occurrences.first { $0.kind.name.contains("math") })
        #expect(dark.keys[formula.id] == build.plan.keys[formula.id])
        let darkArt = try #require(dark.keys[mermaid.id].flatMap { build.results[$0] }).get()
        #expect(String(decoding: darkArt.data, as: UTF8.self).contains("<desc>dark</desc>"))
        let html = String(decoding: try build.write(.html).files[0].data, as: UTF8.self)
        #expect(html.contains("appearance-light") && html.contains("appearance-dark"))
        #expect(!String(decoding: try light.write(.html).files[0].data, as: UTF8.self).contains("appearance-dark\""))
        // A failed dark variant blocks strict publication like any other.
        #expect(build.blockingProblems.contains { $0.message.hasPrefix("dark variant:") })
    }

    @Test func printTargetsGetThePlannedPDFAndResolveWithoutTheCompiler() async throws {
        let diagrams = try await provider()
        let snapshot = try DocumentSnapshot.read(
            SourceText("```mermaid\ngraph TD; A-->B\n```\n"), revision: DocumentRevision(1), profile: .viewMarkdownV1)
        let resolution = await ArtifactResolver.resolve(
            snapshot, providers: [diagrams], preferredFormats: ["application/pdf"])
        let artwork = try #require(snapshot.occurrences.first.flatMap { resolution.result(for: $0.id) }).get()
        #expect(artwork.format == "application/pdf")
        #expect(artwork.data == Array("%PDF".utf8))
        let (store, problems) = resolution.artifactStore()
        #expect(problems.isEmpty)
        #expect(store.artifacts(for: .diagram(language: "mermaid", source: "graph TD; A-->B\n")).map(\.format) == [.pdf])
        let web = await ArtifactResolver.resolve(snapshot, providers: [diagrams])
        #expect(try web.result(for: snapshot.occurrences[0].id)?.get().format == "image/svg+xml")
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

    /// A diagram document is a diagram like any other: the engine gets the JSON exactly as it stands in the block, and
    /// a mistake in it keeps the source.
    @Test func diagramDocumentsReachTheEngineUnchanged() async throws {
        let json = "{\n  \"version\": 1,\n\n  \"rows\": [2.10]\n}\n"
        let source = try SourceText("```diagram\n\(json)```\n")
        let snapshot = try DocumentSnapshot.read(source, revision: DocumentRevision(1), profile: .viewMarkdownV1)
        #expect(snapshot.occurrences.map(\.kind) == [.diagram(language: "diagram")])

        let drawn = try await Compiler.build(
            CompilationRequest(source: source, providers: [await documents(refusing: false)], policy: .strict))
        let html = String(decoding: try drawn.write(.html).files[0].data, as: UTF8.self)
        #expect(html.contains("<figure class=\"diagram\">"))
        let artwork = try #require(drawn.result(for: drawn.snapshot.occurrences[0].id)).get()
        #expect(String(decoding: artwork.data, as: UTF8.self).contains("<desc>\(json.utf8.count)</desc>"))

        let refused = try await Compiler.build(
            CompilationRequest(source: source, providers: [await documents(refusing: true)], policy: .preview))
        guard case .failure(.representation(let reason))? = refused.result(for: refused.snapshot.occurrences[0].id) else {
            Issue.record("expected the engine's own message")
            return
        }
        #expect(reason.contains("source.columns.region.order"))
        #expect(!refused.blockingProblems.isEmpty)
        #expect(String(decoding: try refused.write(.html).files[0].data, as: UTF8.self).contains("2.10"))
    }

    @MainActor
    private func documents(refusing: Bool) throws -> DiagramRuntimeProvider {
        let descriptor = DocumentDouble.descriptor
        return DiagramRuntimeProvider(
            runtime: DiagramRuntime(registry: try DiagramRegistry([.init(descriptor: descriptor) { DocumentDouble(refusing: refusing) }])),
            isTestDouble: true)
    }
}

/// Swift-Diagram-Engine's language for diagram documents, as a test double.
@MainActor
final class DocumentDouble: DiagramEngine {
    static let descriptor = DiagramEngineDescriptor(
        language: DiagramLanguage(id: "diagram")!, displayName: "Diagram document (test double)", engineVersion: "test-double-1",
        upstreamVersion: "0", package: "MarkdownEngineTests", fenceNames: ["diagram"], fileExtensions: ["diagram.json"],
        sourceFormat: .json, maximumSourceLength: 10_000)
    let refusing: Bool

    init(refusing: Bool) { self.refusing = refusing }

    func render(_ request: DiagramRequest) async throws -> DiagramArtwork {
        if refusing { throw DiagramError.parse("source.columns.region.order: This is not declared.") }
        let svg = "<svg xmlns=\"http://www.w3.org/2000/svg\"><desc>\(request.source.utf8.count)</desc></svg>"
        return DiagramArtwork(
            language: request.language, pdf: Data("%PDF".utf8), svg: svg, width: 120, height: 30,
            engineVersion: Self.descriptor.engineVersion)
    }
}
#endif
