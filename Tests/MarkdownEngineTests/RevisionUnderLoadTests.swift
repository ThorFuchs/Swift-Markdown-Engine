// SPDX-License-Identifier: Apache-2.0
import Foundation
import MarkdownCompiler
import MarkdownSemantics
import MarkdownSession
import Synchronization
import Testing

/// A math double that holds every render of one input until released, so a
/// test can keep a full build of revision N in flight while the editor moves
/// on. A test double.
final class HeldMath: ArtifactProvider, Sendable {
    private struct State {
        var released = false
        var waiting: [CheckedContinuation<Void, Never>] = []
        var started = 0
    }
    let held: String
    private let base = MathDouble()
    private let state = Mutex(State())

    init(holding input: String) { held = input }

    var identity: ProviderIdentity { ProviderIdentity(name: "HeldMath", version: "1", isTestDouble: true) }
    var formats: [String] { base.formats }
    var layoutDependencies: Set<LayoutDependency> { [] }
    func accepts(_ kind: Occurrence.Kind) -> Bool { base.accepts(kind) }
    func render(_ job: ArtifactJob) async throws(ArtifactFailure) -> RenderedArtifact {
        if job.input == held {
            await withCheckedContinuation { continuation in
                let resume = state.withLock { state in
                    state.started += 1
                    if state.released { return true }
                    state.waiting.append(continuation)
                    return false
                }
                if resume { continuation.resume() }
            }
        }
        return try await base.render(job)
    }
    /// Lets every held render finish.
    func release() {
        let waiting = state.withLock { state in
            state.released = true
            defer { state.waiting = [] }
            return state.waiting
        }
        for continuation in waiting { continuation.resume() }
    }
    /// Renders of the held input that started.
    var started: Int { state.withLock { $0.started } }
}

/// Revision N is exported in full while the editor produces N+1, N+2 and an
/// undo; a held render result for N arrives last.
@Suite struct RevisionUnderLoadTests {
    /// Counter changes since the last call, per step.
    final class Ledger {
        let counters: EngineCounters
        private var last: [EngineCounters.Event: Int] = [:]
        private(set) var rows: [(String, [EngineCounters.Event: Int])] = []
        init(_ counters: EngineCounters) { self.counters = counters }
        @discardableResult
        func step(_ name: String) -> [EngineCounters.Event: Int] {
            let now = counters.snapshot
            var delta: [EngineCounters.Event: Int] = [:]
            for event in EngineCounters.Event.allCases {
                let value = now[event, default: 0] - last[event, default: 0]
                if value != 0 { delta[event] = value }
            }
            last = now
            rows.append((name, delta))
            return delta
        }
        var table: String {
            rows.map { name, delta in
                let values = EngineCounters.Event.allCases.map { "\($0.rawValue)=\(delta[$0, default: 0])" }
                return "\(name): " + values.joined(separator: " ")
            }.joined(separator: "\n")
        }
    }

    @Test func exportOfNStaysNWhileTheEditorMovesToNPlusOne() async throws {
        let editorMath = MathDouble()
        let sessionCounters = EngineCounters()
        let ledger = Ledger(sessionCounters)
        let session = MarkdownSession(providers: [editorMath], counters: sessionCounters)
        let source = try SourceText(bytes: Pilot.bytes)

        // Revision N: confirmed and frozen.
        try await session.open(source)
        #expect(ledger.step("open N") == [.parse: 1, .projection: 1])
        let n = try #require(await session.freeze())
        let idsN = n.blocks.map(\.id)
        let formulasN = n.occurrences.filter { $0.kind == .inlineMath }
        #expect(formulasN.map(\.payload) == ["x^2", "x^2"])

        // A full multi-target build of N, its x^2 render held back.
        let exportMath = HeldMath(holding: "x^2")
        let exportCounters = EngineCounters()
        let request = CompilationRequest(
            source: source, parameters: RenderParameters(width: 480), providers: [exportMath, DiagramDouble()],
            policy: .strict, budget: ResourceBudget(maximumRenders: 20), stylesheets: ["body { color: #123; }"])
        let export = Task {
            await Compiler.buildTargets(n, request: request, targets: [.html, .epub], counters: exportCounters)
        }
        while exportMath.started == 0 { await Task.yield() }

        // The editor asks for the second formula of N; the answer comes last.
        let held = try #require(await session.requestRender(formulasN[1].id))
        let heldResult = await session.run(held, providers: [editorMath])
        ledger.step("request N")

        // N+1: prepend a paragraph. Every block keeps its identity and moves.
        let prepend = try await session.apply(SourceEdit(base: n.revision, range: 0..<0, replacement: "Before.\n\n"))
        #expect(ledger.step("N+1 prepend")[.parse] == 1)
        let n1 = try #require(await session.freeze())
        #expect(Array(n1.blocks.map(\.id).dropFirst()) == idsN)
        #expect(prepend.inserted.count == 1 && prepend.removed.isEmpty && prepend.moved.isEmpty)
        #expect(prepend.cancelledRequests.isEmpty, "the held request keeps its key and follows its block")

        // An edit against N is refused now.
        await #expect(throws: SessionError.staleBase(expected: n1.revision, actual: n.revision)) {
            try await session.apply(SourceEdit(base: n.revision, range: 0..<0, replacement: "x"))
        }
        #expect(ledger.step("stale N refused")[.parse, default: 0] == 0)

        // N+2: only the second x^2 becomes x^3.
        let second = try #require(n1.occurrences.filter { $0.kind == .inlineMath }.last?.span)
        let edit = try await session.apply(
            SourceEdit(base: n1.revision, range: (second.lowerBound + 3)..<(second.lowerBound + 4), replacement: "3"))
        #expect(ledger.step("N+2 x^3")[.parse] == 1)
        let n2 = try #require(await session.freeze())
        #expect(n2.occurrences.filter { $0.kind == .inlineMath }.map(\.payload) == ["x^2", "x^3"])
        #expect(edit.changed == [formulasN[1].id.block])
        #expect(edit.cancelledRequests.map(\.request) == [held.request])
        #expect(n2.blocks.map(\.id) == n1.blocks.map(\.id))

        // The held result of N arrives last and is refused.
        guard case .rejectedStale = await session.deliver(heldResult, for: held) else {
            Issue.record("a late result for N was bound in N+2")
            return
        }
        #expect(ledger.step("late N result")[.staleResultRejected] == 1)

        // Undo to x^2: same bytes as N+1, identities kept; a request for the
        // second formula is new and only binds through its valid key.
        try await session.apply(
            SourceEdit(base: n2.revision, range: (second.lowerBound + 3)..<(second.lowerBound + 4), replacement: "2"))
        ledger.step("N+3 undo")
        let n3 = try #require(await session.freeze())
        #expect(n3.source == n1.source && n3.blocks.map(\.id) == n1.blocks.map(\.id))
        let undoFormulas = n3.occurrences.filter { $0.kind == .inlineMath }
        let again = try #require(await session.requestRender(undoFormulas[1].id))
        #expect(again.request != held.request && again.job.key == held.job.key)
        let outcome = await session.deliver(await session.run(again, providers: [editorMath]), for: again)
        #expect(outcome == .accepted(undoFormulas.map(\.id)), "one key, both formulas")
        #expect(await session.requestRender(undoFormulas[0].id) == nil)
        #expect(ledger.step("render after undo") == [.render: 1, .renderCacheHit: 1])

        // A width change alone parses nothing.
        _ = await session.setParameters(RenderParameters(width: 320))
        #expect(ledger.step("width change")[.parse, default: 0] == 0)

        // Release the export: it holds N, twice x^2, without parsing.
        exportMath.release()
        let parts = await export.value
        #expect(exportCounters.count(.parse) == 0 && exportCounters.count(.projection) == 0)
        for part in parts {
            #expect(part.build.snapshot.revision == n.revision)
            #expect(part.build.inputProblems.isEmpty)
            #expect(part.build.parameters.width == 480)
            #expect(part.build.stylesheets == ["body { color: #123; }"])
            #expect(part.build.providers.contains(exportMath.identity))
        }
        let html = String(decoding: try parts[0].build.write(.html).files[0].data, as: UTF8.self)
        #expect(html.components(separatedBy: "<mtext>x^2</mtext>").count == 3)
        #expect(!html.contains("x^3") && !html.contains("Before."))
        let destination = FileManager.default.temporaryDirectory.appendingPathComponent("load-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: destination) }
        try Publisher.publish(parts, to: destination)
        let published = try FileManager.default.contentsOfDirectory(atPath: destination.path).sorted()
        #expect(published.contains("index.html") && published.contains { $0.hasSuffix(".epub") })
        // One x^2 key: one held render, shared by every target.
        #expect(exportMath.started == 1)

        print("RevisionUnderLoad session counters per step\n" + ledger.table)
        print("RevisionUnderLoad export counters " + exportCounters.summary)
    }

    @Test func aStyleOrWidthChangeOfAFrozenSnapshotParsesNothing() async throws {
        let counters = EngineCounters()
        let snapshot = try DocumentSnapshot.read(
            SourceText(bytes: Pilot.bytes), revision: DocumentRevision(1), profile: .viewMarkdownV1, counters: counters)
        let source = snapshot.source
        let narrow = await Compiler.build(
            snapshot, request: CompilationRequest(source: source, parameters: RenderParameters(width: 320), providers: [DiagramDouble()]))
        let wide = await Compiler.build(
            snapshot,
            request: CompilationRequest(
                source: source, parameters: RenderParameters(width: 640), providers: [DiagramDouble()],
                stylesheets: ["h1 { color: red; }"]))
        #expect(counters.count(.parse) == 1 && counters.count(.projection) == 1)
        #expect(narrow.inputProblems.isEmpty && wide.inputProblems.isEmpty)
        let diagram = try #require(snapshot.occurrences.first { $0.kind == .diagram(language: "mermaid") })
        #expect(narrow.plan.keys[diagram.id] != wide.plan.keys[diagram.id], "width is part of a diagram key")
        let html = String(decoding: try wide.write(.html).files[0].data, as: UTF8.self)
        #expect(html.contains("h1 { color: red; }"), "\(html.prefix(600))")
        #expect(html.contains("width: 640.00pt"))
    }

    @Test func equalKeysShareWorkButEachLocationKeepsItsDiagnostic() async throws {
        let math = MathDouble()
        let source = SourceText("First $x^2$ and second $x^2$.\n\nNote.[^n]\n\n[^n]: Again $x^2$.\n")
        let counters = EngineCounters()
        let rendered = try await Compiler.build(
            CompilationRequest(source: source, providers: [math], policy: .preview), counters: counters)
        let uses = rendered.snapshot.occurrences.filter { $0.kind == .inlineMath }
        #expect(uses.count == 3)
        #expect(Set(uses.map { rendered.plan.keys[$0.id] }).count == 1)
        #expect(counters.count(.render) == 1, "one key, one render")

        // Without a provider every location reports its own fallback.
        let missing = try await Compiler.build(CompilationRequest(source: source, policy: .preview))
        let fallbacks = missing.diagnostics.filter { $0.code == "missing-capability" }
        #expect(fallbacks.compactMap(\.span) == uses.compactMap(\.span), "\(missing.diagnostics.map(\.description))")
    }
}
