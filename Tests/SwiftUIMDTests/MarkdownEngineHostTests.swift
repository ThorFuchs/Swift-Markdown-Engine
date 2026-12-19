// SPDX-License-Identifier: Apache-2.0
import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import SwiftUIMD
import SwiftUIMDCore

#if os(macOS)
import AppKit

private enum EngineFixtureError: Error { case notReady }

private func enginePDF(width: CGFloat, height: CGFloat) -> Data {
    let buffer = NSMutableData()
    let consumer = CGDataConsumer(data: buffer as CFMutableData)!
    var box = CGRect(x: 0, y: 0, width: width, height: height)
    let context = CGContext(consumer: consumer, mediaBox: &box, nil)!
    context.beginPDFPage(nil)
    context.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1))
    context.fill(box)
    context.endPDFPage()
    context.closePDF()
    return buffer as Data
}

/// Counts factory calls per engine identity.
@MainActor
private final class EngineFactoryLog {
    var made: [String: Int] = [:]
}

/// Holds a render until the test opens the gate.
@MainActor
private final class EngineGate {
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private(set) var isOpen = false
    var pending: Int { waiting.count }

    func pass() async {
        if isOpen { return }
        await withCheckedContinuation { waiting.append($0) }
    }

    func open() {
        isOpen = true
        let all = waiting
        waiting = []
        for continuation in all { continuation.resume() }
    }
}

@MainActor
private final class FixtureEngine: NativeRichArtifactProvider {
    private(set) var requests: [RichArtifactRequest] = []
    let gate: EngineGate?

    init(gate: EngineGate? = nil) { self.gate = gate }

    func render(_ request: RichArtifactRequest) async throws -> NativeRichPDF {
        requests.append(request)
        if let gate { await gate.pass() }
        if request.content.kind.placement.contains(.inline) {
            return try NativeRichPDF(request: request, pdf: enginePDF(width: 20, height: 14),
                width: 20, height: 14, baseline: 10)
        }
        return try NativeRichPDF(request: request, pdf: enginePDF(width: 120, height: 40),
            width: 120, height: 40, baseline: 30)
    }
}

@MainActor
private func catalog(_ log: EngineFactoryLog, math: FixtureEngine? = nil,
    diagram: FixtureEngine? = nil, includeDiagram: Bool = true) throws -> MarkdownEngineCatalog {
    let mathEngine = math ?? FixtureEngine()
    var value = try MarkdownEngineCatalog.none.adding(try #require(MarkdownArtworkEngineRegistration(
        identity: "fixture-math/1", kinds: [.mathInline, .mathDisplay]) {
            log.made["fixture-math/1", default: 0] += 1
            return mathEngine
        }))
    if includeDiagram {
        let diagramEngine = diagram ?? FixtureEngine()
        value = try value.adding(try #require(MarkdownArtworkEngineRegistration(
            identity: "fixture-diagram/1", kinds: [.mermaid]) {
                log.made["fixture-diagram/1", default: 0] += 1
                return diagramEngine
            }))
    }
    return value
}

@MainActor
private func engineInputs(_ text: String, catalog: MarkdownEngineCatalog)
    throws -> NativeSemanticPresentationInputs {
    let document = try MarkdownPreparer().prepare(text, mathRecognition: .enabled)
    return .init(request: SemanticMarkdownRequest(document: document, style: try .canonicalDefault()),
        mode: .light, width: 480, imageCatalog: nil, highlightProvider: nil, codeTheme: nil,
        richProvider: nil, mathPointSize: 0, engineCatalog: catalog)
}

@MainActor
private func readyPresentation(_ session: NativeSemanticDocumentSession,
    _ inputs: NativeSemanticPresentationInputs) throws -> NativeSemanticPresentation {
    guard case .ready(let value) = session.phase(for: inputs) else {
        Issue.record("Expected a ready presentation")
        throw EngineFixtureError.notReady
    }
    return value
}

/// Lease release hops to the main actor; give it bounded turns.
@MainActor
private func settle(_ host: MarkdownEngineHost, until done: () -> Bool) async {
    for _ in 0..<200 where !done() { await Task.yield() }
}

@Test @MainActor func nr105EngineCatalogRefusesAmbiguousRegistrations() throws {
    #expect(MarkdownArtworkEngineRegistration(identity: "", kinds: [.mathInline]) { FixtureEngine() } == nil)
    #expect(MarkdownArtworkEngineRegistration(identity: "x", kinds: []) { FixtureEngine() } == nil)
    #expect(MarkdownArtworkEngineRegistration(identity: "x", kinds: [.mathInline],
        concurrencyLimit: 0) { FixtureEngine() } == nil)
    let math = try #require(MarkdownArtworkEngineRegistration(identity: "m", kinds: [.mathInline]) {
        FixtureEngine() })
    let again = try #require(MarkdownArtworkEngineRegistration(identity: "m", kinds: [.mermaid]) {
        FixtureEngine() })
    let other = try #require(MarkdownArtworkEngineRegistration(identity: "o", kinds: [.mathInline]) {
        FixtureEngine() })
    let value = try MarkdownEngineCatalog.none.adding(math)
    #expect(throws: MarkdownEngineCatalogError.duplicateIdentity("m")) { try value.adding(again) }
    #expect(throws: MarkdownEngineCatalogError.kindClaimedTwice(.mathInline)) { try value.adding(other) }
    #expect(value.artworkEngine(for: .mathInline)?.identity == "m")
    #expect(value.artworkEngine(for: .mermaid) == nil)
    #expect(value == (try MarkdownEngineCatalog.none.adding(math)) && value != .none)
}

@Test @MainActor func nr105EngineIsNeverCreatedWithoutItsKind() async throws {
    _ = NSApplication.shared
    let log = EngineFactoryLog()
    let host = MarkdownEngineHost()
    let engines = try catalog(log)

    // No special content: no engine at all.
    let plain = NativeSemanticDocumentSession(engines: host)
    let none = try engineInputs("Just text.\n", catalog: engines)
    await plain.load(none, resources: nil, highlighting: nil, richProvider: nil)
    _ = try readyPresentation(plain, none)
    #expect(host.creations == 0 && log.made.isEmpty && host.liveEngines.isEmpty)

    // Only math: only the math engine starts.
    let session = NativeSemanticDocumentSession(engines: host)
    let math = try engineInputs("Area $a^2$ here.\n", catalog: engines)
    await session.load(math, resources: nil, highlighting: nil, richProvider: nil)
    let value = try readyPresentation(session, math)
    #expect(value.richArtwork?.inlineAttachments.count == 1)
    #expect(log.made == ["fixture-math/1": 1] && host.creations == 1)
    #expect(host.liveEngines == ["fixture-math/1"])
}

@Test @MainActor func nr105OneEngineInstanceServesTwoDocuments() async throws {
    _ = NSApplication.shared
    let log = EngineFactoryLog()
    let host = MarkdownEngineHost()
    let engine = FixtureEngine()
    let engines = try catalog(log, math: engine)
    let first = NativeSemanticDocumentSession(engines: host)
    let second = NativeSemanticDocumentSession(engines: host)
    let a = try engineInputs("One $x$ and $y$.\n", catalog: engines)
    let b = try engineInputs("Two $x$ only.\n", catalog: engines)
    await first.load(a, resources: nil, highlighting: nil, richProvider: nil)
    await second.load(b, resources: nil, highlighting: nil, richProvider: nil)
    #expect(try readyPresentation(first, a).richArtwork?.inlineAttachments.count == 2)
    #expect(try readyPresentation(second, b).richArtwork?.inlineAttachments.count == 1)
    // One instance; `$x$` is rendered once and shared by both documents.
    #expect(log.made["fixture-math/1"] == 1 && host.creations == 1)
    #expect(host.renders == 2 && engine.requests.count == 2 && host.cacheHits == 1)
    // Sizes derive from the resolved style, not from a per-view value.
    #expect(engine.requests.allSatisfy { (1...128).contains($0.mathPointSize) })
}

@Test @MainActor func nr105MathIsNotBlockedBySlowDiagram() async throws {
    _ = NSApplication.shared
    let log = EngineFactoryLog()
    let host = MarkdownEngineHost()
    let gate = EngineGate()
    let engines = try catalog(log, diagram: FixtureEngine(gate: gate))
    let session = NativeSemanticDocumentSession(engines: host)
    let key = try engineInputs("```mermaid\ngraph TD\n  A --> B\n```\n\nThen $m$.\n", catalog: engines)
    let loading = Task { @MainActor in
        await session.load(key, resources: nil, highlighting: nil, richProvider: nil)
    }
    // The formula after the diagram is published while the diagram waits.
    await settle(host) {
        guard case .ready(let value) = session.phase(for: key) else { return false }
        return value.richArtwork?.inlineAttachments.count == 1
    }
    let partial = try readyPresentation(session, key)
    #expect(partial.richArtwork?.inlineAttachments.count == 1)
    #expect(partial.richArtwork?.blockIDs.isEmpty ?? true)
    #expect(gate.pending == 1)

    gate.open()
    await loading.value
    let complete = try readyPresentation(session, key)
    #expect(complete.richArtwork?.blockIDs.count == 1)
    #expect(complete.richArtwork?.inlineAttachments.count == 1)
    #expect(host.creations == 2)
}

@Test @MainActor func nr105EnginesAreReleasedAfterUse() async throws {
    _ = NSApplication.shared
    let log = EngineFactoryLog()
    let host = MarkdownEngineHost()
    let engines = try catalog(log)
    let first = NativeSemanticDocumentSession(engines: host)
    let second = NativeSemanticDocumentSession(engines: host)
    let a = try engineInputs("First $p$.\n", catalog: engines)
    let b = try engineInputs("Second $q$.\n", catalog: engines)
    await first.load(a, resources: nil, highlighting: nil, richProvider: nil)
    await second.load(b, resources: nil, highlighting: nil, richProvider: nil)
    #expect(host.liveEngines == ["fixture-math/1"])

    // Still used by the second document.
    first.releaseEngines()
    await settle(host) { false }
    #expect(host.liveEngines == ["fixture-math/1"])

    // No user left: the instance goes away; the artwork stays shown.
    second.releaseEngines()
    await settle(host) { host.liveEngines.isEmpty }
    #expect(host.liveEngines.isEmpty)
    #expect(try readyPresentation(second, b).richArtwork?.inlineAttachments.count == 1)

    // A later document starts a fresh instance; cached results need none.
    let third = NativeSemanticDocumentSession(engines: host)
    await third.load(a, resources: nil, highlighting: nil, richProvider: nil)
    #expect(try readyPresentation(third, a).richArtwork?.inlineAttachments.count == 1)
    #expect(host.creations == 1 && host.cacheHits == 1)
    let fresh = try engineInputs("Third $r$.\n", catalog: engines)
    await third.load(fresh, resources: nil, highlighting: nil, richProvider: nil)
    #expect(host.creations == 2 && log.made["fixture-math/1"] == 2)
}

@Test @MainActor func nr105KindsWithoutEngineKeepTheirSource() async throws {
    _ = NSApplication.shared
    let log = EngineFactoryLog()
    let host = MarkdownEngineHost()
    let mathOnly = try catalog(log, includeDiagram: false)
    let session = NativeSemanticDocumentSession(engines: host)
    let key = try engineInputs("```mermaid\ngraph TD\n  A --> B\n```\n", catalog: mathOnly)
    await session.load(key, resources: nil, highlighting: nil, richProvider: nil)
    let value = try readyPresentation(session, key)
    #expect(value.richArtwork?.blockIDs.isEmpty ?? true)
    #expect(host.creations == 0 && session.statistics().renderRequests == 0)

    // Without any catalog nothing rich is bound, exactly as before R3.
    let bare = NativeSemanticDocumentSession(engines: host)
    let plain = try engineInputs("Area $a^2$ here.\n", catalog: .none)
    await bare.load(plain, resources: nil, highlighting: nil, richProvider: nil)
    #expect(try readyPresentation(bare, plain).richArtwork == nil)
    #expect(host.creations == 0)
}
// NR10.5 R4: annotation engine fixtures.
private actor FixtureAnnotator: CodeHighlightProvider {
    func prepare(_ document: PreparedDisplayDocument) async throws -> PreparedCodeHighlights {
        var results: [PreparedNodeID: CodeHighlightDisposition] = [:]
        for input in CodeHighlightInput.collect(document) {
            let source = input.source
            results[input.id] = .ready(.init(id: input.id, source: source, language: input.language,
                runs: [.init(text: String(source.prefix(3)), scopes: ["keyword"]),
                       .init(text: String(source.dropFirst(3)), scopes: [])]))
        }
        return .init(revision: document.revision, results: results, attempts: results.count,
            analyzedBytes: results.count * 16)
    }
}

private func annotationCatalog() throws -> MarkdownEngineCatalog {
    try MarkdownEngineCatalog.none.adding(try #require(MarkdownAnnotationEngineRegistration(
        identity: "fixture-annotation/1") { FixtureAnnotator() }))
}

@Test @MainActor func nr105CatalogHoldsOneAnnotationEngine() throws {
    let value = try annotationCatalog()
    let second = try #require(MarkdownAnnotationEngineRegistration(identity: "other/1") { FixtureAnnotator() })
    #expect(throws: MarkdownEngineCatalogError.annotationClaimedTwice) { try value.adding(second) }
    let clash = try #require(MarkdownArtworkEngineRegistration(identity: "fixture-annotation/1",
        kinds: [.mermaid]) { FixtureEngine() })
    #expect(throws: MarkdownEngineCatalogError.duplicateIdentity("fixture-annotation/1")) {
        try value.adding(clash)
    }
    #expect(value.annotationEngine?.identity == "fixture-annotation/1")
    let same = try annotationCatalog()
    #expect(value != .none && value == same)
}

@Test @MainActor func nr105AnnotationEngineStartsOnlyForCode() async throws {
    _ = NSApplication.shared
    let host = MarkdownEngineHost()
    let engines = try annotationCatalog()
    let plain = NativeSemanticDocumentSession(engines: host)
    let text = try engineInputs("Just text.\n", catalog: engines)
    await plain.load(text, resources: nil, highlighting: nil, richProvider: nil)
    #expect(try readyPresentation(plain, text).codeHighlights == nil)
    #expect(host.annotationCreations == 0 && host.analysisRuns == 0 && host.liveEngines.isEmpty)

    let session = NativeSemanticDocumentSession(engines: host)
    let code = try engineInputs("```swift\nlet x = 1\n```\n", catalog: engines)
    await session.load(code, resources: nil, highlighting: nil, richProvider: nil)
    #expect(try readyPresentation(session, code).codeHighlights?.count == 1)
    #expect(host.annotationCreations == 1 && host.analysisRuns == 1)
    #expect(host.liveEngines == ["fixture-annotation/1"])

    session.releaseEngines()
    await settle(host) { host.liveEngines.isEmpty }
    #expect(host.liveEngines.isEmpty)
}

@Test @MainActor func nr105OneAnalysisServesEveryView() async throws {
    _ = NSApplication.shared
    let host = MarkdownEngineHost()
    let engines = try annotationCatalog()
    let first = NativeSemanticDocumentSession(engines: host)
    let second = NativeSemanticDocumentSession(engines: host)
    let source = "```swift\nlet x = 1\n```\n\n```python\nprint(2)\n```\n"
    let a = try engineInputs(source, catalog: engines)
    let b = try engineInputs(source, catalog: engines)
    await first.load(a, resources: nil, highlighting: nil, richProvider: nil)
    await second.load(b, resources: nil, highlighting: nil, richProvider: nil)
    #expect(try readyPresentation(first, a).codeHighlights?.count == 2)
    #expect(try readyPresentation(second, b).codeHighlights?.count == 2)
    #expect(host.annotationCreations == 1 && host.analysisRuns == 1 && host.cacheHits == 1)
}
#endif
