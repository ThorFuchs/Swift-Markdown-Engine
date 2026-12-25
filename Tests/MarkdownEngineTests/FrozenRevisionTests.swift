// SPDX-License-Identifier: Apache-2.0
import Foundation
import MarkdownCompiler
import MarkdownEngineMath
import MarkdownSemantics
import MarkdownSession
import SwiftGFM
import SwiftMDTestSupport
import Synchronization
import Testing

/// Issue #10: a library client publishes a frozen revision with the same
/// confidence as the CLI, while the session keeps editing.
@Suite struct FrozenRevisionTests {
    // MARK: Fixtures

    /// Two equal formulas, a reference, a footnote, a diagram, a tab and
    /// multi-byte text, behind front matter.
    static let document = """
        ---
        title: Frozen
        lang: de
        ---

        # Überschrift

        First $x^2$ here.\tTabbed. See [ref].[^n]

        Second $x^2$ there.

        ```mermaid
        flowchart LR
          A --> B
        ```

        ```text
        $x^2$ literal
        ```

        [ref]: https://example.org
        [^n]: Fußnote.

        """

    static func variant(_ name: String) -> [UInt8] {
        let lf = Array(document.utf8)
        var crlf: [UInt8] = []
        for byte in lf {
            if byte == 0x0A { crlf.append(0x0D) }
            crlf.append(byte)
        }
        switch name {
        case "CRLF": return crlf
        case "BOM+LF": return [0xEF, 0xBB, 0xBF] + lf
        case "BOM+CRLF": return [0xEF, 0xBB, 0xBF] + crlf
        default: return lf
        }
    }

    /// Math and diagram doubles that count their calls by render key.
    final class Counting: ArtifactProvider, Sendable {
        let calls = Mutex<[String: Int]>([:])
        let formats: [String]
        let layoutDependencies: Set<LayoutDependency>
        let math: Bool
        init(math: Bool) {
            self.math = math
            formats = math ? ["application/mathml+xml"] : ["image/svg+xml", "application/pdf"]
            layoutDependencies = math ? [] : [.width]
        }
        var identity: ProviderIdentity {
            ProviderIdentity(name: math ? "CountingMath" : "CountingDiagram", version: "1", isTestDouble: true)
        }
        func accepts(_ kind: Occurrence.Kind) -> Bool {
            if math { return kind == .inlineMath || kind == .displayMath }
            if case .diagram = kind { return true }
            return false
        }
        func render(_ job: ArtifactJob) async throws(ArtifactFailure) -> RenderedArtifact {
            calls.withLock { $0[job.key.description, default: 0] += 1 }
            if math {
                return RenderedArtifact(
                    data: Array("<math><mi>\(job.input)</mi></math>".utf8), format: "application/mathml+xml",
                    provider: identity)
            }
            let pdf = job.key.format == "application/pdf"
            return RenderedArtifact(
                data: Array((pdf ? "%PDF-diagram" : "<svg xmlns=\"http://www.w3.org/2000/svg\"/>").utf8),
                format: pdf ? "application/pdf" : "image/svg+xml", size: (200, 40), provider: identity)
        }
        var total: Int { calls.withLock { $0.values.reduce(0, +) } }
        var maximumPerKey: Int { calls.withLock { $0.values.max() ?? 0 } }
    }

    /// A PDF-to-PNG converter double: a 400×80 pixel PNG header, the
    /// diagram drawn at twice its 200×40 point size.
    static let rasterDouble = ArtifactConverter(
        from: "application/pdf", to: "image/png", identity: ProviderIdentity(name: "RasterDouble", version: "1")
    ) { _ in
        [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52,
         0, 0, 0x01, 0x90, 0, 0, 0, 0x50, 8, 6, 0, 0, 0, 0, 0, 0, 0]
    }

    /// A provider that holds every render until the test opens the gate.
    final class Gate: ArtifactProvider, Sendable {
        private let state = Mutex<(open: Bool, waiters: [CheckedContinuation<Void, Never>], started: Int)>(
            (false, [], 0))
        var identity: ProviderIdentity { ProviderIdentity(name: "GatedMath", version: "1", isTestDouble: true) }
        var formats: [String] { ["application/mathml+xml"] }
        var layoutDependencies: Set<LayoutDependency> { [] }
        func accepts(_ kind: Occurrence.Kind) -> Bool { kind == .inlineMath || kind == .displayMath }
        var started: Int { state.withLock { $0.started } }
        func open() {
            let waiters = state.withLock { state -> [CheckedContinuation<Void, Never>] in
                state.open = true
                defer { state.waiters = [] }
                return state.waiters
            }
            for waiter in waiters { waiter.resume() }
        }
        func render(_ job: ArtifactJob) async throws(ArtifactFailure) -> RenderedArtifact {
            await withCheckedContinuation { continuation in
                let resumeNow = state.withLock { state -> Bool in
                    state.started += 1
                    if state.open { return true }
                    state.waiters.append(continuation)
                    return false
                }
                if resumeNow { continuation.resume() }
            }
            return RenderedArtifact(
                data: Array("<math><mi>\(job.input)</mi></math>".utf8), format: "application/mathml+xml",
                provider: identity)
        }
    }

    // MARK: Session, API and CLI agree; a frozen revision adds no parse

    @Test(arguments: ["LF", "CRLF", "BOM+LF", "BOM+CRLF"])
    func frozenSessionRevisionBuildsWithoutParsing(_ name: String) async throws {
        let source = try SourceText(bytes: Self.variant(name))
        let counters = EngineCounters()
        let session = MarkdownSession(options: .publication, counters: counters)
        try await session.open(source)
        let frozen = try #require(await session.freeze())
        #expect(counters.count(.parse) == 1)

        let request = CompilationRequest(source: source, options: .publication, providers: [MathDouble()])
        let fromSession = await Compiler.build(frozen, request: request, counters: counters)
        #expect(counters.count(.parse) == 1, "building a frozen revision adds no parse")
        #expect(counters.count(.projection) == 1)
        #expect(fromSession.inputProblems.isEmpty)

        // The API's own parse (and the CLI, which calls the same read with
        // .publication) gives the same meaning, spans, metadata and order.
        let fresh = try await Compiler.build(request)
        #expect(SemanticTrace.render(fresh.snapshot) == SemanticTrace.render(frozen))
        #expect(fresh.snapshot.frontMatter == frozen.frontMatter)
        #expect(fresh.title == "Frozen" && fromSession.language == "de")
        #expect(fresh.snapshot.occurrences.map(\.span) == frozen.occurrences.map(\.span))
        #expect(fresh.diagnostics == fromSession.diagnostics)
        // Spans are original spans: each formula's bytes spell it.
        for occurrence in frozen.occurrences where occurrence.kind == .inlineMath {
            let span = try #require(occurrence.span)
            #expect(String(decoding: source.bytes[span], as: UTF8.self) == "$x^2$")
        }
    }

    @Test func unfinishedStreamIsProvisionalAndStrictRefusesIt() async throws {
        let bytes = Array("# Ü\n\nText $x^2$ and Ü".utf8)
        let session = MarkdownSession()
        await session.beginStream()
        // Cut inside the final Ü: the incomplete scalar waits.
        try await session.append(Array(bytes.dropLast(1)))
        let partial = try #require(await session.freeze())
        #expect(partial.isProvisional)
        #expect(SemanticTrace.render(partial).contains("\nprovisional\n"))

        let strict = await Compiler.build(
            partial, request: CompilationRequest(source: partial.source, providers: [MathDouble()], policy: .strict))
        #expect(strict.inputProblems.map(\.code) == ["provisional-source"])
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("stream-\(UUID().uuidString)")
        #expect(throws: PublicationError.self) { try Publisher.publish(strict, targets: [.html], to: directory) }
        #expect(!FileManager.default.fileExists(atPath: directory.path))
        let preview = await Compiler.build(
            partial, request: CompilationRequest(source: partial.source, providers: [MathDouble()]))
        #expect(preview.inputProblems.allSatisfy { $0.severity == .warning })

        try await session.append([bytes.last!])
        try await session.finish()
        let final = try #require(await session.freeze())
        #expect(!final.isProvisional)
        let fresh = try DocumentSnapshot.read(
            SourceText(bytes: bytes), revision: final.revision, profile: .viewMarkdownV1)
        #expect(SemanticTrace.render(final, detail: [.spans, .source]) == SemanticTrace.render(fresh, detail: [.spans, .source]))
    }

    // MARK: Compatibility is explicit

    @Test func incompatibleSnapshotReuseIsObservable() async throws {
        let source = SourceText(Self.document)
        let snapshot = try DocumentSnapshot.read(
            source, revision: DocumentRevision(1), profile: .viewMarkdownV1, options: .publication)
        var noMermaid = SemanticOptions.publication
        noMermaid.diagramLanguages.remove("mermaid")
        var otherProfile = MarkdownParseProfile.viewMarkdownV1
        otherProfile.configuration.options.formSymmetricDifference([.smartPunctuation])
        let cases: [(String, CompilationRequest)] = [
            ("source", CompilationRequest(source: SourceText(Self.document + "x"), options: .publication)),
            ("profile", CompilationRequest(source: source, profile: otherProfile, options: .publication)),
            ("front matter", CompilationRequest(source: source, options: .standard)),
            ("diagram languages", CompilationRequest(source: source, options: noMermaid)),
        ]
        for (name, request) in cases {
            var strict = request
            strict.policy = .strict
            let build = await Compiler.build(snapshot, request: strict)
            #expect(build.inputProblems.count == 1, "\(name): \(build.inputProblems)")
            #expect(build.inputProblems.first?.code == "snapshot-mismatch")
            #expect(build.inputProblems.first?.severity == .error)
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent("mismatch-\(UUID().uuidString)")
            #expect(throws: PublicationError.self, "\(name)") {
                try Publisher.publish(build, targets: [.text], to: directory)
            }
            // The snapshot is authoritative: the build still reads it.
            #expect(build.snapshot.frontMatter?.title == "Frozen")
            let preview = await Compiler.build(snapshot, request: request)
            #expect(preview.inputProblems.first?.severity == .warning, "\(name)")
        }
        let matching = await Compiler.build(snapshot, request: CompilationRequest(source: source, options: .publication))
        #expect(matching.inputProblems.isEmpty)
    }

    // MARK: Live edits while revision N is exported

    @Test func exportOfRevisionNSurvivesEditsAndStaleResults() async throws {
        let markdown = "# Titel\n\nFirst $x^2$ here.\n\nSecond $x^2$ there.\n\n```mermaid\nflowchart LR\n  A --> B\n```\n"
        let counters = EngineCounters()
        let gate = Gate()
        let diagrams = DiagramDouble()
        let session = MarkdownSession(providers: [gate, diagrams], counters: counters)
        try await session.open(SourceText(markdown))
        let revisionN = try #require(await session.freeze())
        let blocksN = revisionN.blocks
        let mathN = revisionN.occurrences.filter { $0.kind == .inlineMath }
        #expect(mathN.count == 2)

        // A held session render for the second formula of N.
        let ticket = try #require(await session.requestRender(mathN[1].id))
        // A frozen export of N, held by the same gate.
        let export = Task {
            await Compiler.build(
                revisionN, request: CompilationRequest(source: revisionN.source, providers: [gate, diagrams]),
                counters: counters)
        }
        while gate.started == 0 { await Task.yield() }

        // N+1: a paragraph before everything. N+2: only the second formula changes.
        let inserted = "Neu.\n\n"
        let delta1 = try await session.apply(SourceEdit(base: revisionN.revision, range: 0..<0, replacement: inserted))
        #expect(delta1.inserted.count == 1 && delta1.changed.isEmpty && delta1.removed.isEmpty)
        let afterInsert = try #require(await session.freeze())
        let secondSpan = try #require(afterInsert.occurrences.filter { $0.kind == .inlineMath }[1].span)
        #expect(secondSpan == mathN[1].span!.lowerBound + inserted.utf8.count..<mathN[1].span!.upperBound + inserted.utf8.count)
        let delta2 = try await session.apply(
            SourceEdit(base: afterInsert.revision, range: secondSpan, replacement: "$x^3$"))
        let current = try #require(await session.freeze())
        let mathNow = current.occurrences.filter { $0.kind == .inlineMath }

        // Unchanged blocks keep identity; only the second formula's paragraph changed.
        #expect(delta2.changed == [mathN[1].id.block])
        for block in blocksN where block.id != mathN[1].id.block {
            #expect(current.block(block.id)?.contentDigest == block.contentDigest)
        }
        // The first formula keeps its identity slot and key; the second is new work.
        #expect(mathNow[0].id.block == mathN[0].id.block && mathNow[0].payload == "x^2")
        #expect(mathNow[1].payload == "x^3")
        #expect(mathNow[0].span == mathN[0].span!.lowerBound + inserted.utf8.count..<mathN[0].span!.upperBound + inserted.utf8.count)
        #expect(delta2.cancelledRequests.map(\.request) == [ticket.request])
        // The late result for the old formula is refused.
        let late = await session.run(ticket, providers: [MathDouble()])
        guard case .rejectedStale = await session.deliver(late, for: ticket) else {
            Issue.record("a superseded result was accepted")
            return
        }
        #expect(counters.count(.staleResultRejected) == 1)

        // The export of N completes with N's content.
        gate.open()
        let buildN = await export.value
        #expect(buildN.snapshot.revision == revisionN.revision)
        let textN = String(decoding: try buildN.write(.html).files[0].data, as: UTF8.self)
        #expect(textN.components(separatedBy: "<mi>x^2</mi>").count - 1 == 2, "both occurrences written")
        #expect(gate.started == 1, "equal formulas of N share one render")
        #expect(!textN.contains("x^3") && !textN.contains("Neu."))
        // A new export uses the current revision; neither export parsed.
        let parsesBefore = counters.count(.parse)
        let buildNext = await Compiler.build(current, request: CompilationRequest(source: current.source, providers: [MathDouble(), diagrams]), counters: counters)
        #expect(buildNext.snapshot.revision == DocumentRevision(revisionN.revision.number + 2))
        #expect(String(decoding: try buildNext.write(.html).files[0].data, as: UTF8.self).contains("x^3"))
        #expect(counters.count(.parse) == parsesBefore)

        // A width change redraws only width-dependent artwork; no grammar work.
        let redraw = await session.setParameters(RenderParameters(width: 320))
        let diagram = try #require(current.occurrences.first { if case .diagram = $0.kind { true } else { false } })
        #expect(redraw == [diagram.id])
        #expect(counters.count(.parse) == parsesBefore)
    }

    @Test func macroRedefinitionSeparatesEqualSpellings() async throws {
        let markdown = "$\\gdef\\a{1}$ $\\a$\n\n$\\gdef\\a{2}$ $\\a$\n"
        let math = SwiftMathMLProvider()
        let counters = EngineCounters()
        let session = MarkdownSession(providers: [math], mathContext: math, counters: counters)
        try await session.open(SourceText(markdown))
        let snapshot = try #require(await session.freeze())
        let build = await Compiler.build(
            snapshot, request: CompilationRequest(source: snapshot.source, providers: [math], mathContext: math))
        let uses = snapshot.occurrences.filter { $0.kind == .inlineMath && $0.payload == "\\a" }
        #expect(uses.count == 2)
        let keys = uses.map { build.plan.keys[$0.id] }
        #expect(keys[0] != keys[1], "the same spelling in another macro context is another render")
        guard case .success(let first)? = build.result(for: uses[0].id),
            case .success(let second)? = build.result(for: uses[1].id)
        else {
            Issue.record("formulas did not render")
            return
        }
        #expect(String(decoding: first.data, as: UTF8.self).contains(">1<"))
        #expect(String(decoding: second.data, as: UTF8.self).contains(">2<"))

        // Editing only the second definition changes only the later use's key.
        let definition = try #require(snapshot.occurrences.filter { $0.kind == .inlineMath }[2].span)
        try await session.apply(SourceEdit(base: snapshot.revision, range: definition, replacement: "$\\gdef\\a{3}$"))
        let next = try #require(await session.freeze())
        let rebuilt = await Compiler.build(
            next, request: CompilationRequest(source: next.source, providers: [math], mathContext: math))
        let nextUses = next.occurrences.filter { $0.kind == .inlineMath && $0.payload == "\\a" }
        #expect(rebuilt.plan.keys[nextUses[0].id] == keys[0])
        #expect(rebuilt.plan.keys[nextUses[1].id] != keys[1])
    }

    // MARK: One render per key per publication

    @Test func targetFamiliesShareEqualRenderKeys() async throws {
        let math = Counting(math: true)
        let diagrams = Counting(math: false)
        let source = SourceText(Self.document)
        let counters = EngineCounters()
        let snapshot = try DocumentSnapshot.read(
            source, revision: DocumentRevision(1), profile: .viewMarkdownV1, options: .publication, counters: counters)
        let request = CompilationRequest(
            source: source, options: .publication, providers: [math, diagrams], converters: [SwiftMathOMMLConverter.converter()],
            pdf: PDFRenderer(name: "Recorder", version: "1") { _, _ in PDFRendering(pdf: Array("%PDF-".utf8), pageCount: 1) })
        let parts = await Compiler.buildTargets(
            snapshot, request: request, targets: [.docx, .pdf, .html, .typst, .epub], rasterConverters: [Self.rasterDouble],
            counters: counters)
        #expect(parts.map(\.targets) == [[.html, .epub], [.pdf, .typst], [.docx]])
        #expect(math.maximumPerKey == 1 && math.total == 1, "one formula spelling, rendered once for all targets")
        #expect(diagrams.maximumPerKey == 1 && diagrams.total == 2, "SVG for pages, PDF for print and Word")
        #expect(counters.count(.renderCacheHit) == 3, "math for print and Word, the PDF diagram for Word")
        #expect(counters.count(.parse) == 1)

        // Word: native equations, the raster keeps the drawing's frame, relationships resolve.
        let docx = try parts[2].build.write(.docx)
        let entries = Dictionary(
            TestSupport.entries(Data(docx.files[0].data)).map { ($0.name, String(decoding: $0.data, as: UTF8.self)) },
            uniquingKeysWith: { first, _ in first })
        let body = try #require(entries["word/document.xml"])
        #expect(body.components(separatedBy: "<m:oMath>").count - 1 == 2)
        // 200 × 40 pt drawn at 400 × 80 px: placed at 200 × 40 pt = 2 540 000 × 508 000 EMU.
        #expect(body.contains("<wp:extent cx=\"2540000\" cy=\"508000\"/>"), "\(body)")
        let relationships = try #require(entries["word/_rels/document.xml.rels"])
        for target in entries.keys where target.hasPrefix("word/media/") {
            #expect(relationships.contains("Target=\"\(target.dropFirst("word/".count))\""))
        }
        for (name, text) in entries where name.hasSuffix(".xml") || name.hasSuffix(".rels") {
            #expect(TestSupport.isWellFormedXML(Data(text.utf8)), "\(name)")
        }
    }

    // MARK: Strict multi-target publication

    @Test func cancelledExportPublishesNothing() async throws {
        let source = SourceText(Self.document)
        let snapshot = try DocumentSnapshot.read(
            source, revision: DocumentRevision(1), profile: .viewMarkdownV1, options: .publication)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("cancel-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let existing = directory.appendingPathComponent("index.html")
        try Data("previous publication".utf8).write(to: existing)
        defer { try? FileManager.default.removeItem(at: directory) }

        // The export task is cancelled while it runs: renders stop as
        // `cancelled`, and even a preview publishes nothing.
        let math = MathDouble()
        let export = Task { () async -> (FrozenBuild, Result<[EngineDiagnostic], any Error>) in
            withUnsafeCurrentTask { $0?.cancel() }
            let build = await Compiler.build(
                snapshot, request: CompilationRequest(source: source, options: .publication, providers: [math, DiagramDouble()]))
            return (build, Result { try Publisher.publish(build, targets: [.html, .docx], to: directory) })
        }
        let (build, outcome) = await export.value
        #expect(math.jobs.withLock { $0.isEmpty }, "no provider call after cancellation")
        #expect(build.diagnostics.contains { $0.code == "cancelled" })
        guard case .failure(let error) = outcome, case PublicationError.cancelled = error else {
            Issue.record("a cancelled export published: \(outcome)")
            return
        }
        #expect(try Data(contentsOf: existing) == Data("previous publication".utf8))
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path) == ["index.html"])
    }

    @Test(arguments: [false, true])
    func strictFailureLeavesTheDestinationByteIdentical(reversed: Bool) async throws {
        let source = SourceText(Self.document)
        let snapshot = try DocumentSnapshot.read(
            source, revision: DocumentRevision(1), profile: .viewMarkdownV1, options: .publication)
        let complete = await Compiler.build(
            snapshot, request: CompilationRequest(source: source, options: .publication, providers: [MathDouble(), DiagramDouble()]))
        // No diagram provider: strict, and the missing diagram is required.
        let strictMissing = await Compiler.build(
            snapshot, request: CompilationRequest(source: source, options: .publication, providers: [MathDouble()], policy: .strict))
        let previewMissing = await Compiler.build(
            snapshot, request: CompilationRequest(source: source, options: .publication, providers: [MathDouble()]))

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("strict-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let existing = directory.appendingPathComponent("index.html")
        try Data("previous publication".utf8).write(to: existing)

        // HTML succeeds, the strict DOCX part fails: nothing is published.
        var parts: [(build: FrozenBuild, targets: [OutputTarget])] = [(complete, [.html]), (strictMissing, [.docx, .typst])]
        if reversed { parts.reverse() }
        do {
            try Publisher.publish(parts, to: directory)
            Issue.record("strict publication with a missing diagram succeeded")
        } catch PublicationError.incomplete(let problems) {
            // Each problem once, with its location.
            #expect(Set(problems).count == problems.count, "\(problems)")
            #expect(problems.allSatisfy { $0.span != nil })
            #expect(problems.contains { $0.code == "missing-capability" })
        }
        #expect(try Data(contentsOf: existing) == Data("previous publication".utf8))
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path) == ["index.html"])

        // A preview part with the same gap publishes with located warnings.
        var mixed: [(build: FrozenBuild, targets: [OutputTarget])] = [(complete, [.html]), (previewMissing, [.docx])]
        if reversed { mixed.reverse() }
        let diagnostics = try Publisher.publish(mixed, to: directory)
        #expect(diagnostics.contains { $0.code == "fallback:diagram-as-source" && $0.span != nil && $0.severity == .warning })
        #expect(Set(diagnostics).count == diagnostics.count)
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted() == ["document.docx", "index.html"])
        try? FileManager.default.removeItem(at: directory)
    }

    @Test func strictRefusesFailedConversionsAndApproximations() async throws {
        let source = SourceText("$$\n\\begin{array}{l|r} a & b \\\\ \\hline c & d \\end{array}\n$$\n")
        let math = SwiftMathMLProvider()
        let failing = ArtifactConverter(
            from: "application/mathml+xml", to: "application/omml+xml",
            identity: ProviderIdentity(name: "FailingOMML", version: "1")) { _ in nil }
        let request = CompilationRequest(
            source: source, providers: [math], mathContext: math, typstMath: SwiftMathTypstRenderer.renderer(),
            converters: [failing], policy: .strict)
        let build = try await Compiler.build(request)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("loss-\(UUID().uuidString)")
        for target in [OutputTarget.docx, .typst] {
            do {
                try Publisher.publish(build, targets: [.html, target], to: directory)
                Issue.record("strict \(target) published a lossy formula")
            } catch PublicationError.incomplete(let problems) {
                #expect(problems.allSatisfy { $0.span != nil }, "\(problems)")
            }
        }
        #expect(!FileManager.default.fileExists(atPath: directory.path))
        var preview = request
        preview.policy = .preview
        let draft = try await Compiler.build(preview)
        let reported = try Publisher.publish(draft, targets: [.docx, .typst], to: directory)
        #expect(reported.contains { $0.code == "math-approximated" && $0.span != nil })
        #expect(reported.contains { $0.code.hasPrefix("fallback:math") || $0.code.hasPrefix("math-conversion") })
        try? FileManager.default.removeItem(at: directory)
    }
}
