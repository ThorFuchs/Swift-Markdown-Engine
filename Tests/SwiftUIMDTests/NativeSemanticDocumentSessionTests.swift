// SPDX-License-Identifier: Apache-2.0
import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
@testable import SwiftUIMD
import SwiftUIMDCore
import Testing
import UniformTypeIdentifiers
#if os(macOS)
import AppKit

private enum SemanticSessionFixtureError: Error { case notReady }

@MainActor
private func ready(_ session: NativeSemanticDocumentSession,
    _ inputs: NativeSemanticPresentationInputs) throws -> NativeSemanticPresentation {
    guard case .ready(let value) = session.phase(for: inputs) else {
        Issue.record("Expected current ready semantic presentation")
        throw SemanticSessionFixtureError.notReady
    }
    return value
}

private func inputs(_ request: SemanticMarkdownRequest, width: Double = 480,
    mode: SemanticStyleContract.ResolvedThemeColorMode = .light, catalog: UUID? = nil,
    highlighter: ObjectIdentifier? = nil, theme: NativeCodeTheme? = nil,
    rich: ObjectIdentifier? = nil) -> NativeSemanticPresentationInputs {
    .init(request: request, mode: mode, width: width, imageCatalog: catalog,
        highlightProvider: highlighter, codeTheme: theme, richProvider: rich, mathPointSize: 17)
}

private func solidPDF(width: CGFloat, height: CGFloat) -> Data {
    let buffer = NSMutableData()
    let consumer = CGDataConsumer(data: buffer as CFMutableData)!
    var box = CGRect(x: 0, y: 0, width: width, height: height)
    let context = CGContext(consumer: consumer, mediaBox: &box, nil)!
    context.beginPDFPage(nil)
    context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
    context.fill(box)
    context.endPDFPage()
    context.closePDF()
    return buffer as Data
}

private func solidPNG(width: Int, height: Int) throws -> Data {
    let context = try #require(CGContext(data: nil, width: width, height: height,
        bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let image = try #require(context.makeImage())
    let data = NSMutableData()
    let destination = try #require(CGImageDestinationCreateWithData(data as CFMutableData,
        UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, nil)
    #expect(CGImageDestinationFinalize(destination))
    return data as Data
}

@MainActor
private final class FixtureRichProvider: NativeRichArtifactProvider {
    private(set) var calls = 0

    func render(_ request: RichArtifactRequest) async throws -> NativeRichPDF {
        calls += 1
        switch request.content.kind {
        case .mathInline:
            return try NativeRichPDF(request: request, pdf: solidPDF(width: 20, height: 14),
                width: 20, height: 14, baseline: 10)
        case .mathDisplay:
            return try NativeRichPDF(request: request, pdf: solidPDF(width: 120, height: 40),
                width: 120, height: 40, baseline: 30)
        case .mermaid:
            throw RichArtifactError.invalidRequest
        default:
            throw RichArtifactError.invalidRequest
        }
    }
}

private actor FixtureHighlighter: CodeHighlightProvider {
    private var calls = 0

    func prepare(_ document: PreparedDisplayDocument) async throws -> PreparedCodeHighlights {
        calls += 1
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

    func count() -> Int { calls }
}

/// Holds exactly one source preparation until released.
private actor PreparationGate {
    private var held: CheckedContinuation<Void, Never>?
    private var observer: CheckedContinuation<Void, Never>?

    func hold() async {
        await withCheckedContinuation { continuation in
            held = continuation
            observer?.resume()
            observer = nil
        }
    }

    func waitUntilHeld() async {
        if held != nil { return }
        await withCheckedContinuation { observer = $0 }
    }

    func release() {
        held?.resume()
        held = nil
    }
}

@Test @MainActor func nr09b7SemanticSessionReusesLayersAcrossWidthAndAppearance() async throws {
    _ = NSApplication.shared
    let cache = MarkdownPreparationCache()
    let session = NativeSemanticDocumentSession(cache: cache)
    let request = SemanticMarkdownRequest(source: .init("# Title\n\nBody text."),
        style: try .canonicalDefault())
    let wide = inputs(request)
    await session.load(wide, resources: nil, highlighting: nil, richProvider: nil)
    let first = try ready(session, wide)
    #expect(first.preparation.sequence(first.preparation.root)?.availableWidth == 480)
    #expect(first.plan.selection.mode == .light)
    await session.load(wide, resources: nil, highlighting: nil, richProvider: nil)
    #expect(session.statistics().nativePreparations == 1)

    // Width is layout only: same plan, same portable document.
    let narrow = inputs(request, width: 360)
    if case .ready = session.phase(for: narrow) {} else { Issue.record("Width keeps the readable result") }
    await session.load(narrow, resources: nil, highlighting: nil, richProvider: nil)
    let second = try ready(session, narrow)
    #expect(second.preparation.sequence(second.preparation.root)?.availableWidth == 360)
    #expect(second.display.revision == first.display.revision)
    #expect(session.statistics().planBuilds == 1)
    #expect(session.statistics().nativePreparations == 2)

    // Appearance selects another plan and never shows the old one.
    let dark = inputs(request, width: 360, mode: .dark)
    if case .loading = session.phase(for: dark) {} else { Issue.record("Appearance must not show stale paint") }
    await session.load(dark, resources: nil, highlighting: nil, richProvider: nil)
    #expect(try ready(session, dark).plan.selection.mode == .dark)
    #expect(session.statistics().planBuilds == 2)
    let core = await cache.statistics()
    #expect(core.parseAttempts == 1)
}

@Test @MainActor func nr09b7SemanticSessionBindsProvidersAndCatalogIntoOnePresentation() async throws {
    _ = NSApplication.shared
    let source = "Alpha $a$ text.\n\n$$\nb\n$$\n\n```swift\nlet x = 1\n```\n\n![Pic](pic.png)\n"
    let request = SemanticMarkdownRequest(source: .init(source, mathRecognition: .enabled),
        style: try .canonicalDefault())
    let picture = try #require(MarkdownImageResourceKey("pic.png"))
    let images = [picture: try NativeRasterImage(data: solidPNG(width: 80, height: 40))]
    let catalog = try #require(NativeImageResources(source: source, images: images))
    let rich = FixtureRichProvider()
    let highlighter = FixtureHighlighter()
    let options = NativeCodeHighlightOptions(provider: highlighter)
    let session = NativeSemanticDocumentSession()
    let key = inputs(request, catalog: catalog.identity, highlighter: ObjectIdentifier(highlighter),
        theme: options.light, rich: ObjectIdentifier(rich))
    await session.load(key, resources: catalog, highlighting: options, richProvider: rich)
    let value = try ready(session, key)
    #expect(value.images?.standaloneBlockIDs.count == 1)
    #expect(value.richArtwork?.blockIDs.count == 1)
    #expect(value.richArtwork?.inlineAttachments.count == 1)
    #expect(value.codeHighlights?.count == 1)
    let root = try #require(value.preparation.sequence(value.preparation.root))
    guard case .paragraph(let paragraph) = try #require(root.blocks.first).content else {
        Issue.record("Expected semantic paragraph"); return
    }
    #expect(paragraph.vertical.paint.text.attachmentCount == 1)
    #expect(rich.calls == 2)
    #expect(await highlighter.count() == 1)

    // Unchanged inputs and a new width reuse every binding.
    await session.load(key, resources: catalog, highlighting: options, richProvider: rich)
    let narrow = inputs(request, width: 300, catalog: catalog.identity,
        highlighter: ObjectIdentifier(highlighter), theme: options.light, rich: ObjectIdentifier(rich))
    await session.load(narrow, resources: catalog, highlighting: options, richProvider: rich)
    let rebound = try ready(session, narrow)
    #expect(rebound.preparation.sequence(rebound.preparation.root)?.availableWidth == 300)
    #expect(rebound.richArtwork?.inlineAttachments.count == 1)
    #expect(rebound.codeHighlights?.count == 1)
    #expect(rich.calls == 2)
    #expect(await highlighter.count() == 1)
    #expect(session.statistics().analysisAttempts == 1)
    #expect(session.statistics().renderRequests == 2)
}

@Test @MainActor func nr09b7SemanticSessionNeverPublishesAnObsoleteGeneration() async throws {
    _ = NSApplication.shared
    let gate = PreparationGate()
    let slow = MarkdownSourceRequest("Slow document.")
    let session = NativeSemanticDocumentSession(prepare: { request in
        if request == slow { await gate.hold() }
        return PreparedDisplayDocument(try MarkdownPreparer().prepare(request.source))
    })
    let style = try SemanticStyleSnapshot.canonicalDefault()
    let first = inputs(SemanticMarkdownRequest(source: slow, style: style))
    let second = inputs(SemanticMarkdownRequest(source: .init("Fast document."), style: style))
    let pending = Task { await session.load(first, resources: nil, highlighting: nil, richProvider: nil) }
    await gate.waitUntilHeld()
    await session.load(second, resources: nil, highlighting: nil, richProvider: nil)
    let shown = try ready(session, second)
    await gate.release()
    await pending.value
    #expect(try ready(session, second).display.revision == shown.display.revision)
    if case .loading = session.phase(for: first) {} else { Issue.record("Obsolete input must stay unpublished") }
    #expect(session.statistics().staleDiscards == 1)
    #expect(shown.display.document.source == "Fast document.")
}
// NR09B.7c.1: the session publishes an explicit V1 refusal, never a
// legacy presentation, and the source request is conserved.
@Test @MainActor func nr09b7SemanticSessionRefusesMarkdownV1Explicitly() async throws {
    typealias C = SemanticStyleContract
    let theme = try SemanticStyleSnapshot.canonicalDefault().theme
    func v1Mode(_ mode: C.ResolvedThemeMode) -> C.ResolvedThemeMode {
        .init(mode: mode.mode, paper: mode.paper, ink: mode.ink, accent: mode.accent, muted: mode.muted,
            rule: mode.rule, code: mode.code, layout: mode.layout,
            styles: mode.styles.filter { C.ThemeRoleProfile.markdownV1.roles.contains($0.role) })
    }
    let v1 = C.ResolvedDocumentTheme(identity: theme.identity, profile: .markdownV1,
        light: v1Mode(theme.light), dark: v1Mode(theme.dark), diagnostics: theme.diagnostics)
    let style = try SemanticStyleSnapshot(encodedTheme: JSONEncoder().encode(v1))
    let source = "# Title\n\n| a |\n| - |\n| b |\n"
    let request = SemanticMarkdownRequest(source: .init(source), style: style)
    let session = NativeSemanticDocumentSession()
    let current = inputs(request)
    await session.load(current, resources: nil, highlighting: nil, richProvider: nil)
    guard case .failed(let reason) = session.phase(for: current) else {
        Issue.record("A V1 style must be refused explicitly"); return
    }
    #expect(reason == NativeSemanticProfileRefusal.markdownV1.description)
    #expect(session.statistics().nativePreparations == 0)
    #expect(request.source.source == source)
}
@Test @MainActor func nr105SessionAdmissionIsPartOfThePlanIdentity() async throws {
    _ = NSApplication.shared
    let source = "Alpha $a$ text.\n\n$$\nb\n$$\n\n```mermaid\ngraph LR\nA --> B\n```\n"
    let request = SemanticMarkdownRequest(source: .init(source, mathRecognition: .enabled),
        style: try .canonicalDefault())
    let rich = FixtureRichProvider()
    let session = NativeSemanticDocumentSession()
    let standard = inputs(request, rich: ObjectIdentifier(rich))
    #expect(standard.admission == .standard)
    await session.load(standard, resources: nil, highlighting: nil, richProvider: rich)
    let first = try ready(session, standard)
    #expect(first.plan.admission == .standard)
    #expect(first.plan.richOccurrences.map(\.source.kind) == [.mathInline, .mathDisplay, .mermaid])
    #expect(first.richArtwork?.inlineAttachments.count == 1)
    #expect(first.richArtwork?.blockIDs.count == 2)  // display formula ready, diagram failed visibly
    #expect(rich.calls == 3)

    // No admission: another plan, nothing requested, every source stays readable.
    var none = standard
    none.admission = .none
    if case .loading = session.phase(for: none) {} else { Issue.record("Admission must not show the old plan") }
    await session.load(none, resources: nil, highlighting: nil, richProvider: rich)
    let plain = try ready(session, none)
    #expect(plain.plan.admission == .none)
    #expect(plain.plan.richOccurrences.isEmpty)
    #expect(plain.richArtwork?.blockIDs.isEmpty ?? true)
    #expect(plain.richArtwork?.inlineAttachments.isEmpty ?? true)
    #expect(rich.calls == 3)
    #expect(session.statistics().planBuilds == 2)
    #expect(plain.display.revision == first.display.revision)
}

@Test @MainActor func nr105PreparedDocumentInputNeverParsesAndSharesOnePlan() async throws {
    _ = NSApplication.shared
    let text = "# Title\n\nBody with $x$ and **bold**.\n"
    // The host prepares twice, independently; identical input, identical revision.
    let first = try MarkdownPreparer().prepare(text, mathRecognition: .enabled)
    let again = try MarkdownPreparer().prepare(text, mathRecognition: .enabled)
    #expect(first.revision == again.revision)
    let style = try SemanticStyleSnapshot.canonicalDefault()
    let store = SemanticPlanStore()
    let cacheA = MarkdownPreparationCache()
    let cacheB = MarkdownPreparationCache()
    let viewA = NativeSemanticDocumentSession(cache: cacheA, plans: store)
    let viewB = NativeSemanticDocumentSession(cache: cacheB, plans: store)
    let inputsA = inputs(SemanticMarkdownRequest(document: first, style: style))
    let inputsB = inputs(SemanticMarkdownRequest(document: again, style: style), width: 300)
    #expect(inputsA.request == inputsB.request)
    await viewA.load(inputsA, resources: nil, highlighting: nil, richProvider: nil)
    await viewB.load(inputsB, resources: nil, highlighting: nil, richProvider: nil)
    let a = try ready(viewA, inputsA)
    let b = try ready(viewB, inputsB)
    // No parse anywhere: the views took the prepared value as is.
    #expect(await cacheA.statistics().parseAttempts == 0)
    #expect(await cacheB.statistics().parseAttempts == 0)
    #expect(a.display.revision == first.revision && b.display.revision == first.revision)
    // One plan for both views; each view keeps only its width-specific layout.
    #expect(store.builds == 1 && store.hits == 1 && store.count == 1)
    #expect(viewA.statistics().planBuilds == 1 && viewB.statistics().planBuilds == 0)
    #expect(a.preparation.sequence(a.preparation.root)?.availableWidth == 480)
    #expect(b.preparation.sequence(b.preparation.root)?.availableWidth == 300)

    // Another style is another plan; another text another revision.
    let dark = inputs(SemanticMarkdownRequest(document: first, style: style), mode: .dark)
    await viewA.load(dark, resources: nil, highlighting: nil, richProvider: nil)
    #expect(store.builds == 2)
    let changed = try MarkdownPreparer().prepare(text + "More.\n", mathRecognition: .enabled)
    #expect(changed.revision != first.revision)
    #expect(SemanticMarkdownRequest(document: changed, style: style) != inputsA.request)
}

@Test @MainActor func nr105PlanStoreIsBoundedAndLeastRecentlyUsedLeavesFirst() throws {
    let store = SemanticPlanStore()
    let style = try SemanticStyleSnapshot.canonicalDefault()
    let selection = try SemanticStyleSelection(snapshot: style, mode: .light)
    var keys: [SemanticPlanKey] = []
    for index in 0...SemanticPlanStore.maximumEntries {
        let display = PreparedDisplayDocument(try MarkdownPreparer().prepare("Block \(index).\n"))
        let key = SemanticPlanKey(revision: display.revision, style: style, adjustments: .init(),
            mode: .light, admission: .standard)
        keys.append(key)
        _ = try store.plan(for: key) {
            try #require(SemanticCompoundCompositionPlan.prepare(display, selection: selection))
        }
        if index == 0 { continue }
        // Touch the first key so it stays most recently used.
        _ = try store.plan(for: keys[0]) { Issue.record("first key must stay cached"); throw CancellationError() }
    }
    #expect(store.count == SemanticPlanStore.maximumEntries)
    #expect(store.builds == SemanticPlanStore.maximumEntries + 1)
    // keys[1] was the least recently used and left first.
    var rebuilt = false
    let display = PreparedDisplayDocument(try MarkdownPreparer().prepare("Block 1.\n"))
    _ = try store.plan(for: keys[1]) {
        rebuilt = true
        return try #require(SemanticCompoundCompositionPlan.prepare(display, selection: selection))
    }
    #expect(rebuilt)
}

@Test @MainActor func nr105BlockViewsPresentImmediatelyWithDocumentContext() throws {
    _ = NSApplication.shared
    let text = "# Title\n\nBody with a note.[^n]\n\n- one\n- two\n\n[^n]: The note.\n"
    let document = try MarkdownPreparer().prepare(text)
    let style = try SemanticStyleSnapshot.canonicalDefault()
    let store = SemanticPlanStore()
    let wholeDocument = NativeSemanticDocumentSession(plans: store)
    let whole = inputs(SemanticMarkdownRequest(document: document, style: style))
    wholeDocument.present(whole, resources: nil, highlighting: nil, richProvider: nil)
    let all = try ready(wholeDocument, whole)
    let topLevel = try #require(all.preparation.sequence(all.preparation.root)).blocks.map(\.id)
    #expect(topLevel.count >= 3)

    #expect(Set(topLevel).count == topLevel.count)
    for id in topLevel {
        // Synchronous: ready without awaiting, in the update that knows the width.
        let session = NativeSemanticDocumentSession(cache: .init(), plans: store)
        let key = inputs(SemanticMarkdownRequest(document: document, block: id, style: style))
        #expect(key.request != whole.request)
        session.present(key, resources: nil, highlighting: nil, richProvider: nil)
        let value = try ready(session, key)
        let root = try #require(value.preparation.sequence(value.preparation.root))
        #expect(root.blocks.map(\.id) == [id])
        #expect(value.display.revision == document.revision)
        #expect(session.statistics().nativePreparations == 1 && session.statistics().planBuilds == 0)
    }
    // The whole document and every block view share one plan.
    #expect(store.builds == 1 && store.hits == topLevel.count)

    // Without a width nothing is prepared; a foreign block is refused visibly.
    let early = NativeSemanticDocumentSession(plans: store)
    let zero = inputs(SemanticMarkdownRequest(document: document, style: style), width: 0)
    early.present(zero, resources: nil, highlighting: nil, richProvider: nil)
    guard case .loading = early.phase(for: zero) else { Issue.record("Expected no presentation"); return }
    let other = try MarkdownPreparer().prepare("Other.\n")
    let foreign = inputs(SemanticMarkdownRequest(document: document,
        block: try #require(other.blocks.first).id, style: style))
    early.present(foreign, resources: nil, highlighting: nil, richProvider: nil)
    guard case .failed(let reason) = early.phase(for: foreign) else {
        Issue.record("Expected a visible refusal"); return
    }
    #expect(reason == NativeSemanticSessionFailure.blockOutsideDocument.description)
}

@Test @MainActor func nr105HundredsOfBlockViewsStayWithinBudget() async throws {
    _ = NSApplication.shared
    let count = 300
    let text = (0..<count).map { "Paragraph \($0) with $x_{\($0)}$." }.joined(separator: "\n\n") + "\n"
    let document = try MarkdownPreparer().prepare(text, mathRecognition: .enabled)
    #expect(document.blocks.count == count)
    let style = try SemanticStyleSnapshot.canonicalDefault()
    let store = SemanticPlanStore()
    let cache = MarkdownPreparationCache()
    let rich = FixtureRichProvider()
    var sessions: [NativeSemanticDocumentSession] = []
    for block in document.blocks {
        let session = NativeSemanticDocumentSession(cache: cache, plans: store)
        let key = inputs(SemanticMarkdownRequest(document: document, block: block.id, style: style),
            rich: ObjectIdentifier(rich))
        session.present(key, resources: nil, highlighting: nil, richProvider: rich)
        // Shown at once with its readable formula source, before any artwork.
        let first = try ready(session, key)
        #expect(first.preparation.sequence(first.preparation.root)?.blocks.count == 1)
        await session.load(key, resources: nil, highlighting: nil, richProvider: rich)
        let value = try ready(session, key)
        #expect(value.richArtwork?.inlineAttachments.count == 1)
        sessions.append(session)
    }
    // No parsing in any view; one plan for all views.
    #expect(await cache.statistics().parseAttempts == 0)
    #expect(store.builds == 1 && store.hits == count - 1)
    // Each view renders only its own occurrence and prepares its own block:
    // the first layout, then once more with its artwork bound.
    #expect(rich.calls == count)
    #expect(sessions.allSatisfy { $0.statistics().renderRequests == 1 })
    #expect(sessions.allSatisfy { $0.statistics().nativePreparations == 2 })
    #expect(sessions.allSatisfy { $0.statistics().planBuilds <= 1 })
}

#endif
