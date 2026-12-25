// SPDX-License-Identifier: Apache-2.0
import Foundation
import MarkdownCompiler
import MarkdownEngineMath
import MarkdownSemantics
import MarkdownSession
import SwiftMD
import Testing

@Suite struct PublicationAndProviderTests {
    func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("engine-tests-\(UUID().uuidString)")
    }

    @Test func missingDiagramProviderPreviewKeepsSourceAndStrictPublishesNothing() async throws {
        let source = try SourceText(bytes: Pilot.bytes)
        let math = SwiftMathMLProvider()
        let counters = EngineCounters()
        let preview = try await Compiler.build(
            CompilationRequest(source: source, providers: [math], mathContext: math, policy: .preview),
            counters: counters)
        #expect(counters.count(.parse) == 1)
        #expect(counters.count(.render) == 2, "x^2 twice shares one job; the display fraction is the other")

        // Preview: published, diagram source retained, diagnostics at both locations.
        let root = temporaryDirectory()
        let out = root.appendingPathComponent("preview")
        let diagnostics = try Publisher.publish(preview, targets: [.html, .manifest], to: out)
        let html = try String(contentsOf: out.appendingPathComponent("index.html"), encoding: .utf8)
        #expect(html.contains("flowchart LR"))
        #expect(html.contains("Alice -&gt; Bob: Light"))
        #expect(html.contains("<mfrac>"))
        let missing = diagnostics.filter { $0.code == "missing-capability" }
        #expect(missing.compactMap(\.span) == [144..<181, 183..<236])
        let manifest = try String(contentsOf: out.appendingPathComponent("build-manifest.json"), encoding: .utf8)
        #expect(manifest.contains("\"testDouble\" : false"))
        #expect(manifest.contains(Pilot.expected.sha256))

        // Strict: refused, and an existing publication stays untouched.
        let strict = try await Compiler.build(
            CompilationRequest(source: source, providers: [math], mathContext: math, policy: .strict))
        let target = root.appendingPathComponent("strict")
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        try Data("previous".utf8).write(to: target.appendingPathComponent("index.html"))
        #expect(throws: PublicationError.self) {
            try Publisher.publish(strict, targets: [.html, .text, .manifest], to: target)
        }
        let contents = try FileManager.default.contentsOfDirectory(atPath: target.path)
        #expect(contents == ["index.html"])
        #expect(try String(contentsOf: target.appendingPathComponent("index.html"), encoding: .utf8) == "previous")
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: root.path).filter { $0.hasPrefix(".") }
        #expect(leftovers.isEmpty, "no staging directory remains")

        // With a diagram provider (a labelled test double) strict succeeds.
        let complete = try await Compiler.build(
            CompilationRequest(
                source: source, providers: [math, DiagramDouble()], mathContext: math, policy: .strict))
        try Publisher.publish(complete, targets: [.html, .manifest], to: target)
        let published = try String(contentsOf: target.appendingPathComponent("build-manifest.json"), encoding: .utf8)
        #expect(published.contains("\"name\" : \"DiagramDouble\""))
        #expect(published.contains("\"testDouble\" : true"))
        try? FileManager.default.removeItem(at: root)
    }

    @Test func exhaustedBudgetIsAReportedFailureClass() async throws {
        let math = MathDouble()
        let build = try await Compiler.build(
            CompilationRequest(
                source: try SourceText(bytes: Pilot.bytes), providers: [math, DiagramDouble()], policy: .strict,
                budget: ResourceBudget(maximumRenders: 2)))
        let categories = build.blockingProblems.map(\.code)
        #expect(categories == ["budget-exhausted", "budget-exhausted"])
        #expect(build.blockingProblems.compactMap(\.span) == [144..<181, 183..<236])
        #expect(throws: PublicationError.self) {
            try Publisher.publish(build, targets: [.html], to: temporaryDirectory())
        }
    }

    @Test func anOversizedArtifactFailsAloneUnderThePerArtifactLimit() async throws {
        let math = MathDouble()
        let unlimited = try await Compiler.build(
            CompilationRequest(
                source: try SourceText(bytes: Pilot.bytes), providers: [math, DiagramDouble()], policy: .strict))
        #expect(unlimited.blockingProblems.isEmpty)
        let build = try await Compiler.build(
            CompilationRequest(
                source: try SourceText(bytes: Pilot.bytes), providers: [math, DiagramDouble()], policy: .strict,
                budget: ResourceBudget(maximumBytesPerArtifact: 1)))
        #expect(!build.blockingProblems.isEmpty)
        #expect(build.blockingProblems.allSatisfy { $0.code == "budget-exhausted" })
        #expect(build.blockingProblems.allSatisfy { $0.message.contains("per artifact") })
    }

    @Test func aRepresentationFailureIsNotPassedOffAsArtwork() async throws {
        let math = SwiftMathMLProvider()
        let build = try await Compiler.build(
            CompilationRequest(
                source: SourceText("Bad $\\frac{1}$ formula.\n"), providers: [math], mathContext: math,
                policy: .strict))
        #expect(build.blockingProblems.map(\.code) == ["representation"])
        #expect(build.blockingProblems.first?.span == 4..<14)
    }

    @Test func widthChangeInvalidatesLayoutButNotTheGrammar() async throws {
        let counters = EngineCounters()
        let math = MathDouble()
        let session = MarkdownSession(
            parameters: RenderParameters(width: 320), providers: [math, DiagramDouble()], counters: counters)
        try await session.open(try SourceText(bytes: Pilot.bytes))
        #expect(counters.count(.parse) == 1)
        let invalidated = await session.setParameters(RenderParameters(width: 640))
        let snapshot = try #require(await session.snapshot)
        let kinds = invalidated.compactMap { id in snapshot.occurrences.first { $0.id == id }?.kind.name }
        #expect(kinds == ["diagram.mermaid", "diagram.plantuml"])
        #expect(counters.count(.parse) == 1, "a width change does not parse")
    }

    @Test func lazyPlanRendersVisibleBlocksThenBoundedPrefetch() async throws {
        let math = MathDouble()
        let session = MarkdownSession(providers: [math, DiagramDouble()])
        try await session.open(try SourceText(bytes: Pilot.bytes))
        let snapshot = try #require(await session.snapshot)
        await session.activate(snapshot.blocks[2].id)
        let plan = try #require(await session.blockPlan(visible: 0..<2, prefetch: 3))
        let actions = plan.blocks.map { entry -> String in
            switch entry.action {
            case .render: "render"
            case .prefetch: "prefetch"
            case .placeholder: "placeholder"
            case .source: "source"
            }
        }
        #expect(actions == [
            "render", "render", "source", "prefetch", "prefetch", "placeholder", "placeholder", "placeholder",
            "placeholder",
        ])
        if case .source(let text) = plan.blocks[2].action { #expect(text == "$$\n\\frac{1}{2}\n$$") }
        // Visible: one shared x^2 job; prefetch: the table has none, then mermaid.
        #expect(plan.jobs.map(\.key.kind) == ["math.inline", "diagram.mermaid"])
        #expect(math.jobs.withLock { $0.isEmpty }, "planning renders nothing")
    }

    static func macroDocument(_ name: String) -> String {
        """
        Define $\\gdef\\\(name){a}$ and use $\\\(name)+1$.

        Redefine $\\gdef\\\(name){b}$ and use $\\\(name)+1$ again.[^n]

        [^n]: In a note: $\\\(name)+1$.

        """
    }

    /// `\\v+1` twice with a redefinition of `\\v` in between, then once in a
    /// footnote: contexts follow source order before deduplication.
    @Test(arguments: ["v", "vv"])
    func orderedMacroContextsKeepTheirOwnOccurrence(_ name: String) async throws {
        let math = SwiftMathMLProvider()
        let source = SourceText(Self.macroDocument(name))
        let build = try await Compiler.build(
            CompilationRequest(source: source, providers: [math], mathContext: math, policy: .preview))
        let uses = build.snapshot.occurrences.filter { $0.payload == "\\\(name)+1" }
        #expect(uses.count == 3)
        let contexts = uses.map { build.plan.contexts[$0.id]?.macros ?? [:] }
        #expect(contexts == [["\\\(name)": "a"], ["\\\(name)": "b"], ["\\\(name)": "b"]])
        let keys = uses.map { build.plan.keys[$0.id]! }
        #expect(keys[0] != keys[1], "separated by a redefinition")
        #expect(keys[1] == keys[2], "the footnote follows the second definition in source order")
        #expect(Set(uses.compactMap(\.span)).count == 3, "each occurrence keeps its own location")

        let rendered = try uses.map { String(decoding: try build.result(for: $0.id)!.get().data, as: UTF8.self) }
        let expectation = {
            #expect(rendered[0].contains("<mi>a</mi>"))
            #expect(rendered[1].contains("<mi>b</mi>"))
            #expect(rendered[2].contains("<mi>b</mi>"))
        }
        if name == "v" {
            // KaTeX lets option macros override the builtin \\v accent; Swift Math
            // Engine 1.0.1 keeps the accent. A provider divergence, not an
            // ordering one: the contexts and keys above are already correct.
            withKnownIssue("Swift-Math-Engine 1.0.1: option macros do not override builtin \\v") { expectation() }
        } else {
            expectation()
        }

        // Writers bind each use to its own artwork, the footnote's included.
        let (_, binding) = build.artifactStore()
        #expect(binding.isEmpty, "\(binding)")
        let html = String(decoding: try build.write(.html).files[0].data, as: UTF8.self)
        Self.expectInOrder(rendered, in: html)

        // Editing the first definition updates later contexts until they converge.
        let session = MarkdownSession(providers: [math], mathContext: math)
        try await session.open(source)
        let before = try #require(await session.plan)
        let first = try #require(await session.snapshot?.occurrences.first { $0.payload == "\\gdef\\\(name){a}" })
        try await session.apply(
            SourceEdit(base: DocumentRevision(1), range: first.span!, replacement: "$\\gdef\\\(name){c}$"))
        let after = try #require(await session.plan)
        let newUses = try #require(await session.snapshot).occurrences.filter { $0.payload == "\\\(name)+1" }
        #expect(after.contexts[newUses[0].id]?.macros == ["\\\(name)": "c"])
        #expect(after.keys[newUses[0].id] != before.keys[uses[0].id])
        #expect(after.keys[newUses[1].id] == before.keys[uses[1].id], "converged after the redefinition")
    }

    /// Each string appears in the text after the one before it.
    static func expectInOrder(_ parts: [String], in text: String, sourceLocation: SourceLocation = #_sourceLocation) {
        var rest = text[...]
        for part in parts {
            guard let found = rest.range(of: part) else {
                Issue.record("missing in order: \(part)", sourceLocation: sourceLocation)
                return
            }
            rest = rest[found.upperBound...]
        }
    }

    /// Equal spellings in one paragraph, separated by a redefinition, keep
    /// their own artwork in every writer that reads the store.
    @Test func equalSpellingsInOneBlockBindByPosition() async throws {
        let math = SwiftMathMLProvider()
        let source = SourceText("Use $\\gdef\\w{a}$ $\\w+1$, then $\\gdef\\w{b}$ $\\w+1$ and $\\w+1$.\n")
        let build = try await Compiler.build(
            CompilationRequest(
                source: source, providers: [math], mathContext: math, converters: [SwiftMathOMMLConverter.converter()],
                policy: .strict))
        let uses = build.snapshot.occurrences.filter { $0.payload == "\\w+1" }
        #expect(uses.count == 3)
        let rendered = try uses.map { String(decoding: try build.result(for: $0.id)!.get().data, as: UTF8.self) }
        #expect(rendered[0].contains("<mi>a</mi>") && rendered[1].contains("<mi>b</mi>") && rendered[2] == rendered[1])
        let (store, binding) = build.artifactStore()
        #expect(binding.isEmpty)
        #expect(store.artifacts(for: ArtifactRequest.math(tex: "\\w+1", display: false)).isEmpty,
                "an ambiguous spelling has no request-wide artwork")
        let html = String(decoding: try build.write(.html).files[0].data, as: UTF8.self)
        Self.expectInOrder(rendered, in: html)
        let docx = try build.write(.docx)
        #expect(docx.diagnostics.filter { $0.severity == .error }.isEmpty, "\(docx.diagnostics)")
    }

    @Test func providerVersionMatchesTheResolvedPackage() throws {
        let resolved = try String(contentsOf: Pilot.root.appendingPathComponent("Package.resolved"), encoding: .utf8)
        let pin = try #require(resolved.range(of: "\"identity\" : \"swift-math-engine\""))
        let tail = resolved[pin.upperBound...]
        let version = try #require(tail.range(of: "\"version\" : \"")).upperBound
        let end = try #require(tail[version...].firstIndex(of: "\""))
        #expect(String(tail[version..<end]) == swiftMathEngineVersion)
    }
}
