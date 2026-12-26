// SPDX-License-Identifier: Apache-2.0
import CoreGraphics
import Foundation
import Observation
import SwiftGFM
import SwiftUI
import Testing
@testable import SwiftUIMD
import SwiftUIMDCore

// 0.2.0: the contracts of View Markdown's Edit view (a host-owned stack of
// `MarkdownView(block:in:)` rows over a document prepared after every edit).

#if os(macOS)
import AppKit

private enum EditViewFixtureError: Error { case notReady }

private func editPDF(width: CGFloat, height: CGFloat) -> Data {
    let buffer = NSMutableData()
    let consumer = CGDataConsumer(data: buffer as CFMutableData)!
    var box = CGRect(x: 0, y: 0, width: width, height: height)
    let context = CGContext(consumer: consumer, mediaBox: &box, nil)!
    context.beginPDFPage(nil)
    context.setFillColor(CGColor(red: 0, green: 0.5, blue: 0, alpha: 1))
    context.fill(box)
    context.endPDFPage()
    context.closePDF()
    return buffer as Data
}

/// Records every request; optionally answers busy a number of times first.
@MainActor
private final class RecordingProvider: NativeRichArtifactProvider {
    private(set) var requests: [RichArtifactRequest] = []
    var busyAnswers: Int
    let identity: String?

    init(busyAnswers: Int = 0, identity: String? = nil) {
        self.busyAnswers = busyAnswers
        self.identity = identity
    }

    var artworkIdentity: String? { identity }

    func render(_ request: RichArtifactRequest) async throws -> NativeRichPDF {
        requests.append(request)
        if busyAnswers > 0 {
            busyAnswers -= 1
            throw RichArtifactError.busy
        }
        switch request.content.kind {
        case .mathInline:
            return try NativeRichPDF(request: request, pdf: editPDF(width: 20, height: 14),
                width: 20, height: 14, baseline: 10)
        default:
            return try NativeRichPDF(request: request, pdf: editPDF(width: 120, height: 40),
                width: 120, height: 40, baseline: 30)
        }
    }
}

private actor CountingHighlighter: CodeHighlightProvider {
    private(set) var documents = 0
    private(set) var analysed = 0

    func prepare(_ document: PreparedDisplayDocument) async throws -> PreparedCodeHighlights {
        documents += 1
        var results: [PreparedNodeID: CodeHighlightDisposition] = [:]
        for input in CodeHighlightInput.collect(document) {
            analysed += 1
            let source = input.source
            results[input.id] = .ready(.init(id: input.id, source: source, language: input.language,
                runs: [.init(text: String(source.prefix(3)), scopes: ["keyword"]),
                       .init(text: String(source.dropFirst(3)), scopes: [])]))
        }
        return .init(revision: document.revision, results: results, attempts: results.count,
            analyzedBytes: results.values.count * 16)
    }

    func counts() -> (documents: Int, analysed: Int) { (documents, analysed) }
}

@MainActor
private final class RecordingAuthority: NativeLinkAuthority {
    private(set) var activated: [SemanticLinkOccurrence] = []
    func admits(_ link: SemanticLinkOccurrence) -> Bool { true }
    func activate(_ link: SemanticLinkOccurrence) { activated.append(link) }
}

@MainActor
private final class SilentNavigator: NativeDocumentNavigator {
    func reveal(_ request: NativeSemanticNavigationRequest) {}
}

@MainActor
private func ready(_ session: NativeSemanticDocumentSession,
    _ inputs: NativeSemanticPresentationInputs) throws -> NativeSemanticPresentation {
    guard case .ready(let value) = session.phase(for: inputs) else {
        Issue.record("Expected a ready presentation")
        throw EditViewFixtureError.notReady
    }
    return value
}

private func editInputs(_ request: SemanticMarkdownRequest, width: Double = 480,
    mode: SemanticStyleContract.ResolvedThemeColorMode = .light,
    rich: ObjectIdentifier? = nil, mathPointSize: Double = 0,
    highlighter: ObjectIdentifier? = nil, links: ObjectIdentifier? = nil,
    navigator: ObjectIdentifier? = nil, edges: MarkdownBlockEdges = .hostOwned)
    -> NativeSemanticPresentationInputs {
    .init(request: request, mode: mode, width: width, imageCatalog: nil, highlightProvider: highlighter,
        codeTheme: nil, richProvider: rich, mathPointSize: mathPointSize, linkAuthority: links,
        navigator: navigator, edges: edges)
}

// P0-1, P0-2, P0-7: an explicit provider runs through the shared engine
// host; results are content-keyed and bound synchronously on a new revision.
@Test @MainActor func v020ExplicitArtworkIsContentKeyedAndBoundSynchronously() async throws {
    _ = NSApplication.shared
    let style = try SemanticStyleSnapshot.canonicalDefault()
    let host = MarkdownEngineHost()
    let provider = RecordingProvider()
    let first = try MarkdownPreparer().prepare("Intro.\n\nArea $x^2$ here.\n", mathRecognition: .enabled)
    let session = NativeSemanticDocumentSession(plans: SemanticPlanStore(), engines: host)
    let a = editInputs(SemanticMarkdownRequest(document: first, style: style), rich: ObjectIdentifier(provider))
    session.present(a, resources: nil, highlighting: nil, richProvider: provider)
    #expect(try ready(session, a).richArtwork?.inlineAttachments.isEmpty == true)
    await session.load(a, resources: nil, highlighting: nil, richProvider: provider)
    #expect(try ready(session, a).richArtwork?.inlineAttachments.count == 1)
    #expect(provider.requests.count == 1)

    // P0-7: the request carries the role's ink and the style's size, not
    // black/white and a host-chosen 18 pt.
    let request = try #require(provider.requests.first)
    let plan = try ready(session, a).plan
    let occurrence = try #require(plan.richOccurrences.first)
    let expected = plan.artworkStyle(for: occurrence.id)
    #expect(request.foreground == expected.ink && request.foreground != nil)
    #expect(request.mathPointSize == expected.pointSize)

    // An edit elsewhere: new revision, same formula bytes. The document
    // view binds the cached artwork in `present`, before any load.
    let second = try MarkdownPreparer().prepare("Intro, edited.\n\nArea $x^2$ here.\n",
        mathRecognition: .enabled)
    #expect(second.revision != first.revision)
    let b = editInputs(SemanticMarkdownRequest(document: second, style: style), rich: ObjectIdentifier(provider))
    session.present(b, resources: nil, highlighting: nil, richProvider: provider)
    #expect(try ready(session, b).richArtwork?.inlineAttachments.count == 1)
    #expect(session.statistics().cachedArtworkBindings >= 1)
    await session.load(b, resources: nil, highlighting: nil, richProvider: provider)
    #expect(provider.requests.count == 1)

    // Two instances with one declared identity share results across views.
    let declaredA = RecordingProvider(identity: "fixture/1")
    let declaredB = RecordingProvider(identity: "fixture/1")
    let viewA = NativeSemanticDocumentSession(plans: SemanticPlanStore(), engines: host)
    let viewB = NativeSemanticDocumentSession(plans: SemanticPlanStore(), engines: host)
    let inA = editInputs(SemanticMarkdownRequest(document: first, style: style), rich: ObjectIdentifier(declaredA))
    let inB = editInputs(SemanticMarkdownRequest(document: second, style: style), rich: ObjectIdentifier(declaredB))
    await viewA.load(inA, resources: nil, highlighting: nil, richProvider: declaredA)
    await viewB.load(inB, resources: nil, highlighting: nil, richProvider: declaredB)
    #expect(declaredA.requests.count + declaredB.requests.count == 1)
    #expect(try ready(viewB, inB).richArtwork?.inlineAttachments.count == 1)
    // An explicit size still wins.
    let sized = NativeSemanticDocumentSession(plans: SemanticPlanStore(), engines: MarkdownEngineHost())
    let small = RecordingProvider()
    let inSized = editInputs(SemanticMarkdownRequest(document: first, style: style),
        rich: ObjectIdentifier(small), mathPointSize: 11)
    await sized.load(inSized, resources: nil, highlighting: nil, richProvider: small)
    #expect(small.requests.map(\.mathPointSize) == [11])
}

// P0-2: busy is retried and never recorded as a failure.
@Test @MainActor func v020BusyIsRetriedAndNeverRecordedAsFailure() async throws {
    _ = NSApplication.shared
    let style = try SemanticStyleSnapshot.canonicalDefault()
    let document = try MarkdownPreparer().prepare("$$\ny\n$$\n", mathRecognition: .enabled)
    let flaky = RecordingProvider(busyAnswers: 2)
    let session = NativeSemanticDocumentSession(plans: SemanticPlanStore(), engines: MarkdownEngineHost())
    let inputs = editInputs(SemanticMarkdownRequest(document: document, style: style), rich: ObjectIdentifier(flaky))
    await session.load(inputs, resources: nil, highlighting: nil, richProvider: flaky)
    #expect(flaky.requests.count == 3)
    #expect(session.statistics().busyRetries == 2)
    let shown = try ready(session, inputs)
    #expect(shown.richArtwork?.blockIDs.count == 1)
    if case .ready? = shown.richArtwork?.blocks.values.values.first {} else {
        Issue.record("The retried artwork must be ready")
    }

    // Always busy: nothing is recorded; the source stays and a later load asks again.
    let stuck = RecordingProvider(busyAnswers: 1_000)
    let other = NativeSemanticDocumentSession(plans: SemanticPlanStore(), engines: MarkdownEngineHost())
    let stuckInputs = editInputs(SemanticMarkdownRequest(document: document, style: style),
        rich: ObjectIdentifier(stuck))
    await other.load(stuckInputs, resources: nil, highlighting: nil, richProvider: stuck)
    // Each round asks with its own retries; later rounds ask again without
    // waiting for another input change.
    #expect(stuck.requests.count ==
        (NativeSemanticDocumentSession.maximumBusyRetries + 1) * (NativeSemanticDocumentSession.busyRounds + 1))
    #expect(try ready(other, stuckInputs).richArtwork?.blockIDs.isEmpty == true)
    stuck.busyAnswers = 0
    await other.load(stuckInputs, resources: nil, highlighting: nil, richProvider: stuck)
    #expect(try ready(other, stuckInputs).richArtwork?.blockIDs.count == 1)
}

// P0-3: a block view keeps its presentation when its content key and
// bindings are unchanged, whatever happened to the rest of the document.
@Test @MainActor func v020BlockViewKeepsItsPresentationAcrossRevisions() async throws {
    _ = NSApplication.shared
    let style = try SemanticStyleSnapshot.canonicalDefault()
    let store = SemanticPlanStore()
    let host = MarkdownEngineHost()
    let provider = RecordingProvider()
    let authority = RecordingAuthority()
    let before = try MarkdownPreparer().prepare(
        "First.\n\nSee [docs](https://example.com) and $a$.\n\nLast.\n", mathRecognition: .enabled)
    var sessions: [NativeSemanticDocumentSession] = []
    var shown: [NativeSemanticPresentation] = []
    for block in before.blocks {
        let session = NativeSemanticDocumentSession(plans: store, engines: host)
        let key = editInputs(SemanticMarkdownRequest(document: before, block: block.id, style: style),
            rich: ObjectIdentifier(provider), links: ObjectIdentifier(authority))
        session.present(key, resources: nil, highlighting: nil, richProvider: provider, links: authority)
        await session.load(key, resources: nil, highlighting: nil, richProvider: provider, links: authority)
        shown.append(try ready(session, key))
        sessions.append(session)
    }
    #expect(provider.requests.count == 1)
    let preparations = sessions.map { $0.statistics().nativePreparations }

    // Edit the first block and insert a new one before it: every other
    // block moved and got a new node ID, but kept its content key.
    let after = try MarkdownPreparer().prepare(
        "New.\n\nFirst, edited.\n\nSee [docs](https://example.com) and $a$.\n\nLast.\n", mathRecognition: .enabled)
    #expect(after.blocks[2].contentKey == before.blocks[1].contentKey)
    #expect(after.blocks[3].contentKey == before.blocks[2].contentKey)
    for (index, session) in sessions.enumerated() {
        let block = after.blocks[index + 1]
        let key = editInputs(SemanticMarkdownRequest(document: after, block: block.id, style: style),
            rich: ObjectIdentifier(provider), links: ObjectIdentifier(authority))
        session.present(key, resources: nil, highlighting: nil, richProvider: provider, links: authority)
        let value = try ready(session, key)
        if index == 0 {
            // Changed content: presented again, synchronously.
            #expect(session.statistics().keptPresentations == 0)
            #expect(session.statistics().nativePreparations == preparations[0] + 1)
            #expect(value.display.revision == after.revision)
        } else {
            #expect(session.statistics().keptPresentations == 1)
            #expect(session.statistics().nativePreparations == preparations[index])
            #expect(value.preparation.revision == shown[index].preparation.revision)
        }
        await session.load(key, resources: nil, highlighting: nil, richProvider: provider, links: authority)
        if index > 0 { #expect(session.statistics().nativePreparations == preparations[index]) }
    }
    // No new artwork request; the formula stayed bound.
    #expect(provider.requests.count == 1)

    // A kept block's link activates the occurrence of the current revision.
    let kept = try ready(sessions[1], editInputs(SemanticMarkdownRequest(document: after,
        block: after.blocks[2].id, style: style), rich: ObjectIdentifier(provider),
        links: ObjectIdentifier(authority)))
    let links = try #require(kept.links)
    let occurrence = try #require(links.admitted.first)
    let token = try #require(links.token(forRun: occurrence.id))
    links.route(token)
    let activated = try #require(authority.activated.last)
    #expect(activated.id.revision == after.revision)
    #expect(activated.blockID == after.blocks[2].id)
    #expect(activated.destination == "https://example.com")

    // Another width is new layout, never a kept presentation.
    let narrow = editInputs(SemanticMarkdownRequest(document: after, block: after.blocks[3].id, style: style),
        width: 300, rich: ObjectIdentifier(provider), links: ObjectIdentifier(authority))
    sessions[2].present(narrow, resources: nil, highlighting: nil, richProvider: provider, links: authority)
    #expect(try ready(sessions[2], narrow).preparation.revision == after.revision)
    #expect(sessions[2].statistics().keptPresentations == 1)
}

// A macro defined before a formula is an input of its artwork: the block
// itself did not change, but its artwork did.
@Test @MainActor func aChangedMacroPresentsLaterFormulasAgain() async throws {
    _ = NSApplication.shared
    let style = try SemanticStyleSnapshot.canonicalDefault()
    func prepare(_ body: String) throws -> PreparedMarkdownDocument {
        try MarkdownPreparer().prepare("Let $\\gdef\\R{\(body)}$.\n\nThen $\\R$.\n\nPlain.\n", mathRecognition: .enabled)
    }
    let before = try prepare("a"), after = try prepare("b")
    #expect(before.blocks[1].contentKey == after.blocks[1].contentKey)
    let provider = RecordingProvider()
    for (index, kept) in [(1, 0), (2, 1)] {
        let session = NativeSemanticDocumentSession(plans: SemanticPlanStore(), engines: MarkdownEngineHost())
        for document in [before, after] {
            let key = editInputs(SemanticMarkdownRequest(document: document, block: document.blocks[index].id,
                style: style), rich: ObjectIdentifier(provider))
            session.present(key, resources: nil, highlighting: nil, richProvider: provider)
            await session.load(key, resources: nil, highlighting: nil, richProvider: provider)
            _ = try ready(session, key)
        }
        #expect(session.statistics().keptPresentations == kept)
    }
    #expect(provider.requests.map(\.content.source) == ["\\R", "\\R"])
    #expect(provider.requests.map(\.mathDefinitions) == [["\\gdef\\R{a}"], ["\\gdef\\R{b}"]])
}

// P0-3: a view that first saw `.loading` for the new revision observes the
// kept presentation (it is republished), and a document-flow gap follows the
// new previous block.
@Test @MainActor func v020KeptPresentationIsObservedWithItsNewGap() throws {
    _ = NSApplication.shared
    let style = try SemanticStyleSnapshot.canonicalDefault()
    let before = try MarkdownPreparer().prepare("Lead paragraph.\n\nKept block.\n")
    let after = try MarkdownPreparer().prepare("# Lead heading\n\nKept block.\n")
    #expect(before.blocks[1].contentKey == after.blocks[1].contentKey)
    let session = NativeSemanticDocumentSession(plans: SemanticPlanStore(), engines: MarkdownEngineHost())
    let a = editInputs(SemanticMarkdownRequest(document: before, block: before.blocks[1].id, style: style),
        edges: .documentFlow)
    session.present(a, resources: nil, highlighting: nil, richProvider: nil)
    let first = try ready(session, a)
    let b = editInputs(SemanticMarkdownRequest(document: after, block: after.blocks[1].id, style: style),
        edges: .documentFlow)
    final class Flag: @unchecked Sendable { var changed = false }
    let flag = Flag()
    withObservationTracking {
        if case .loading = session.phase(for: b) {} else { Issue.record("Expected loading before present") }
    } onChange: {
        flag.changed = true
    }
    session.present(b, resources: nil, highlighting: nil, richProvider: nil)
    #expect(flag.changed)
    #expect(session.statistics().keptPresentations == 1)
    let kept = try ready(session, b)
    #expect(kept.preparation.revision == first.preparation.revision)
    let gap = try after.gap(before: after.blocks[1], style: style, mode: .light)
    #expect(abs(kept.topInset - gap) < 0.0001)
    #expect(gap != first.topInset)
}

// P0-3: endnote navigation is revision-scoped, so a block taking part in
// it is presented again when a navigator is bound.
@Test @MainActor func v020BlocksWithBoundEndnotesArePresentedAgain() async throws {
    _ = NSApplication.shared
    let style = try SemanticStyleSnapshot.canonicalDefault()
    let configuration = MarkdownConfiguration(options: [.footnotes])
    let navigator = SilentNavigator()
    let before = try MarkdownPreparer().prepare("Text[^a].\n\nPlain.\n\n[^a]: Note.\n", configuration: configuration)
    let after = try MarkdownPreparer().prepare("Text[^a].\n\nPlain, edited.\n\n[^a]: Note.\n",
        configuration: configuration)
    #expect(before.blocks[0].contentKey == after.blocks[0].contentKey)
    let session = NativeSemanticDocumentSession(plans: SemanticPlanStore(), engines: MarkdownEngineHost())
    let a = editInputs(SemanticMarkdownRequest(document: before, block: before.blocks[0].id, style: style),
        navigator: ObjectIdentifier(navigator))
    session.present(a, resources: nil, highlighting: nil, richProvider: nil, navigator: navigator)
    let b = editInputs(SemanticMarkdownRequest(document: after, block: after.blocks[0].id, style: style),
        navigator: ObjectIdentifier(navigator))
    session.present(b, resources: nil, highlighting: nil, richProvider: nil, navigator: navigator)
    #expect(session.statistics().keptPresentations == 0)
    #expect(try ready(session, b).preparation.revision == after.revision)
}

// P0-4: shared per-revision work and per-block-view budgets.
@Test @MainActor func v020BlockViewsShareRevisionWorkAndHaveTheirOwnBudgets() async throws {
    _ = NSApplication.shared
    let style = try SemanticStyleSnapshot.canonicalDefault()
    let count = 40
    // 40 code fences: a document-wide budget of 32 would leave the last
    // eight unhighlighted. The first and last fences are identical.
    var parts = (0..<count).map { "```swift\nlet value\($0) = \($0)\n```" }
    parts[count - 1] = parts[0]
    let document = try MarkdownPreparer().prepare(parts.joined(separator: "\n\n") + "\n")
    #expect(document.blocks.count == count)
    let store = SemanticPlanStore()
    let host = MarkdownEngineHost()
    let highlighter = CountingHighlighter()
    let options = NativeCodeHighlightOptions(provider: highlighter)
    var sessions: [NativeSemanticDocumentSession] = []
    for block in document.blocks {
        let session = NativeSemanticDocumentSession(plans: store, engines: host)
        let key = editInputs(SemanticMarkdownRequest(document: document, block: block.id, style: style),
            highlighter: ObjectIdentifier(highlighter))
        session.present(key, resources: nil, highlighting: options, richProvider: nil)
        await session.load(key, resources: nil, highlighting: options, richProvider: nil)
        #expect(try ready(session, key).codeHighlights?.count == 1)
        sessions.append(session)
    }
    // One display projection and one plan for all views.
    #expect(store.displayBuilds == 1)
    #expect(store.builds == 1 && store.hits == count - 1)
    // Each code block analysed once; the repeated fence came from the cache.
    let counts = await highlighter.counts()
    #expect(counts.analysed == count - 1)
    #expect(host.codeBlockAnalyses == count - 1)

    // A new revision (another fence appended): cached runs are bound in
    // `present`, without a new analysis.
    let longer = try MarkdownPreparer().prepare(parts.joined(separator: "\n\n") + "\n\nTail.\n")
    let session = NativeSemanticDocumentSession(plans: store, engines: host)
    let key = editInputs(SemanticMarkdownRequest(document: longer, block: longer.blocks[5].id, style: style),
        highlighter: ObjectIdentifier(highlighter))
    session.present(key, resources: nil, highlighting: options, richProvider: nil)
    #expect(try ready(session, key).codeHighlights?.count == 1)
    #expect(await highlighter.counts().analysed == count - 1)
}

// P0-5: the block gap equals the document view's collapsed sibling spacing.
@Test @MainActor func v020DocumentFlowEdgesMatchTheDocumentRhythm() async throws {
    _ = NSApplication.shared
    let style = try SemanticStyleSnapshot.canonicalDefault()
    let document = try MarkdownPreparer().prepare(
        "# Title\n\nBody text.\n\n## Section\n\n- one\n- two\n\n> Quote.\n\n```swift\nlet x = 1\n```\n\n---\n\nEnd.\n")
    let whole = NativeSemanticDocumentSession(plans: SemanticPlanStore(), engines: MarkdownEngineHost())
    let all = editInputs(SemanticMarkdownRequest(document: document, style: style))
    whole.present(all, resources: nil, highlighting: nil, richProvider: nil)
    let preparation = try ready(whole, all).preparation
    let root = try #require(preparation.sequence(preparation.root))
    #expect(root.blocks.count == document.blocks.count)
    for (index, block) in document.blocks.enumerated() {
        let gap = try document.gap(before: block, style: style, mode: .light)
        #expect(abs(gap - root.blocks[index].placementSpacing.before) < 0.0001)
        let session = NativeSemanticDocumentSession(plans: SemanticPlanStore(), engines: MarkdownEngineHost())
        let key = editInputs(SemanticMarkdownRequest(document: document, block: block.id, style: style),
            edges: .documentFlow)
        session.present(key, resources: nil, highlighting: nil, richProvider: nil)
        #expect(abs(try ready(session, key).topInset - gap) < 0.0001)
        let hostOwned = editInputs(SemanticMarkdownRequest(document: document, block: block.id, style: style))
        let plain = NativeSemanticDocumentSession(plans: SemanticPlanStore(), engines: MarkdownEngineHost())
        plain.present(hostOwned, resources: nil, highlighting: nil, richProvider: nil)
        #expect(try ready(plain, hostOwned).topInset == 0)
    }
}

// P0-6: refusals stay local to the block view.
@Test @MainActor func v020RefusalsShowTheBlocksOwnSource() async throws {
    _ = NSApplication.shared
    let style = try SemanticStyleSnapshot.canonicalDefault()
    let document = try MarkdownPreparer().prepare("First paragraph.\n\nSecond *paragraph*.\n")
    #expect(MarkdownView(block: document.blocks[1], in: document).blockSource == "Second *paragraph*.")
    #expect(MarkdownView(block: document.blocks[1], in: document, fallbackSource: "Host text").blockSource
        == "Host text")
    #expect(MarkdownView(document: document).blockSource == nil)

    // A block of another document: a block-local refusal.
    let other = try MarkdownPreparer().prepare("Other.\n")
    let session = NativeSemanticDocumentSession(plans: SemanticPlanStore(), engines: MarkdownEngineHost())
    let foreign = editInputs(SemanticMarkdownRequest(document: document, block: other.blocks[0].id, style: style))
    session.present(foreign, resources: nil, highlighting: nil, richProvider: nil)
    guard case .failed = session.phase(for: foreign) else { Issue.record("Expected a refusal"); return }
    #expect(session.failureIsBlockLocal)

    // A refused style is document-level.
    typealias C = SemanticStyleContract
    let theme = style.theme
    func v1Mode(_ mode: C.ResolvedThemeMode) -> C.ResolvedThemeMode {
        .init(mode: mode.mode, paper: mode.paper, ink: mode.ink, accent: mode.accent, muted: mode.muted,
            rule: mode.rule, code: mode.code, layout: mode.layout,
            styles: mode.styles.filter { C.ThemeRoleProfile.markdownV1.roles.contains($0.role) })
    }
    let v1 = C.ResolvedDocumentTheme(identity: theme.identity, profile: .markdownV1,
        light: v1Mode(theme.light), dark: v1Mode(theme.dark), diagnostics: theme.diagnostics)
    let refused = try SemanticStyleSnapshot(encodedTheme: JSONEncoder().encode(v1))
    let documentLevel = editInputs(SemanticMarkdownRequest(document: document, block: document.blocks[0].id,
        style: refused))
    let second = NativeSemanticDocumentSession(plans: SemanticPlanStore(), engines: MarkdownEngineHost())
    second.present(documentLevel, resources: nil, highlighting: nil, richProvider: nil)
    guard case .failed = second.phase(for: documentLevel) else { Issue.record("Expected a refusal"); return }
    #expect(!second.failureIsBlockLocal)
}

// P0-7: a palette that travels with the style becomes the code theme.
@Test @MainActor func v020CodePaletteBecomesTheCodeTheme() throws {
    let red = try #require(SemanticStyleContract.ResolvedThemeColor(hex: "#CC0000"))
    let palette = CodeTokenPalette(scopes: ["keyword": .init(color: red, bold: true),
                                            "comment": .init(italic: true)])
    let theme = NativeCodeTheme(palette: palette, base: .light)
    #expect(theme.foreground == NativeCodeTheme.light.foreground)
    #expect(theme.style(for: ["keyword.control"])?.bold == true)
    #expect(theme.style(for: ["keyword"])?.color == nativePaintColor(red))
    #expect(theme.style(for: ["comment"])?.italic == true)
    #expect(theme.style(for: ["string"]) == nil)
}

#endif
