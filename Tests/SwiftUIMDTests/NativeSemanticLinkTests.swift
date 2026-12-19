// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftUI
@testable import SwiftUIMD
import SwiftUIMDCore
import Testing
#if os(macOS)
import AppKit

private let nativeLinkSource = """
See [the **guide**](https://example.com/guide "Guide"), [mail](mailto:a@example.com) and [bad](<a b>).

Second [cell](https://example.com/cell) here.
"""

/// Host fixture: admits only https destinations and records activations.
@MainActor
private final class HTTPSOnlyAuthority: NativeLinkAuthority {
    private(set) var asked: [String] = []
    private(set) var activated: [SemanticLinkOccurrence] = []
    func admits(_ link: SemanticLinkOccurrence) -> Bool {
        asked.append(link.destination)
        return link.url?.scheme == "https"
    }
    func activate(_ link: SemanticLinkOccurrence) { activated.append(link) }
}

private func linkPlan(_ source: String = nativeLinkSource) throws -> SemanticCompoundCompositionPlan {
    let display = PreparedDisplayDocument(try MarkdownPreparer().prepare(source))
    return try #require(SemanticCompoundCompositionPlan.prepare(display,
        selection: try .canonicalDefault(mode: .light)))
}

@MainActor
private func firstParagraphText(_ preparation: NativeSemanticDocumentPreparation) throws -> AttributedString {
    let root = try #require(preparation.sequence(preparation.root))
    guard case .paragraph(let paragraph) = try #require(root.blocks.first).content else {
        Issue.record("Expected semantic paragraph"); return AttributedString()
    }
    return paragraph.vertical.paint.text.attributedString
}

private func linkedText(_ text: AttributedString) -> [String: URL] {
    var result: [String: URL] = [:]
    for run in text.runs { if let link = run.link { result[String(text[run.range].characters)] = link } }
    return result
}

@Test @MainActor func nr09c1LinksStayInertWithoutHostAuthority() throws {
    _ = NSApplication.shared
    let plan = try linkPlan()
    let links = NativeSemanticLinks.prepare(authority: nil, plan: plan)
    #expect(links.revision == plan.revision)
    #expect(links.admitted.isEmpty)
    // Without an authority every occurrence is refused, never dropped.
    #expect(links.refused.map(\.text) == ["the guide", "mail", "bad", "cell"])
    let preparation = try #require(try NativeSemanticSequenceRenderer.prepare(plan,
        availableWidth: 480, links: links))
    #expect(try firstParagraphText(preparation).runs.allSatisfy { $0.link == nil })
}

@Test @MainActor func nr09c1HostAdmittedLinksCarryOpaqueRevisionTokens() throws {
    _ = NSApplication.shared
    let plan = try linkPlan()
    let authority = HTTPSOnlyAuthority()
    let links = NativeSemanticLinks.prepare(authority: authority, plan: plan)
    // The invalid destination is refused before the host is asked.
    #expect(authority.asked == ["https://example.com/guide", "mailto:a@example.com",
                                "https://example.com/cell"])
    #expect(links.admitted.map(\.text) == ["the guide", "cell"])
    #expect(links.refused.map(\.text) == ["mail", "bad"])
    let guide = links.admitted[0]
    // One token per occurrence, shared by all its runs; no destination leaks.
    let token = try #require(links.token(forRun: guide.runIDs[0]))
    #expect(guide.runIDs.allSatisfy { links.token(forRun: $0) == token })
    #expect(token.scheme == NativeSemanticLinks.tokenScheme)
    #expect(!token.absoluteString.contains("example.com"))
    #expect(links.token(forRun: links.admitted[1].id) != token)
    #expect(links.refused.allSatisfy { links.token(forRun: $0.id) == nil })

    let preparation = try #require(try NativeSemanticSequenceRenderer.prepare(plan,
        availableWidth: 480, links: links))
    let linked = linkedText(try firstParagraphText(preparation))
    #expect(Set(linked.keys) == ["the ", "guide"])
    #expect(Set(linked.values) == [token])
}

@Test @MainActor func nr09c1RoutingReachesOnlyTheHostForOwnTokens() throws {
    _ = NSApplication.shared
    let plan = try linkPlan()
    let authority = HTTPSOnlyAuthority()
    let links = NativeSemanticLinks.prepare(authority: authority, plan: plan)
    let cell = try #require(links.admitted.last)
    let token = try #require(links.token(forRun: cell.id))
    links.route(token)
    #expect(authority.activated == [cell])
    // External URLs and tokens of another revision are discarded.
    links.route(URL(string: "https://example.com/cell")!)
    let other = NativeSemanticLinks.prepare(authority: authority, plan: try linkPlan(nativeLinkSource + "\nMore.\n"))
    let otherFirst = try #require(other.admitted.first)
    let foreign = try #require(other.token(forRun: otherFirst.id))
    links.route(foreign)
    #expect(authority.activated == [cell])
    // A foreign grant is never rebound into a preparation.
    #expect(throws: NativeSemanticLinkError.foreignRevision) {
        _ = try NativeSemanticSequenceRenderer.prepare(plan, availableWidth: 480, links: other)
    }
}

@Test @MainActor func nr09c1LinkBudgetRefusesExcessOccurrencesVisibly() throws {
    _ = NSApplication.shared
    let count = NativeSemanticLinks.maximumOccurrences + 3
    let source = (0..<count).map { "[l\($0)](https://example.com/\($0))" }.joined(separator: " ")
    let plan = try linkPlan(source)
    let authority = HTTPSOnlyAuthority()
    let links = NativeSemanticLinks.prepare(authority: authority, plan: plan)
    #expect(links.admitted.count == NativeSemanticLinks.maximumOccurrences)
    #expect(links.refused.count == 3)
    #expect(authority.asked.count == NativeSemanticLinks.maximumOccurrences)
}

@Test @MainActor func nr09c1SessionBindsLinkAuthorityPerRevision() async throws {
    _ = NSApplication.shared
    let request = SemanticMarkdownRequest(source: .init(nativeLinkSource), style: try .canonicalDefault())
    let session = NativeSemanticDocumentSession()
    let authority = HTTPSOnlyAuthority()
    func key(_ authority: HTTPSOnlyAuthority?) -> NativeSemanticPresentationInputs {
        .init(request: request, mode: .light, width: 480, imageCatalog: nil, highlightProvider: nil,
            codeTheme: nil, richProvider: nil, mathPointSize: 17,
            linkAuthority: authority.map(ObjectIdentifier.init))
    }
    let bare = key(nil)
    await session.load(bare, resources: nil, highlighting: nil, richProvider: nil)
    guard case .ready(let inert) = session.phase(for: bare) else { Issue.record("Expected ready"); return }
    #expect(inert.links?.admitted.isEmpty ?? true)
    #expect(try firstParagraphText(inert.preparation).runs.allSatisfy { $0.link == nil })

    let granted = key(authority)
    await session.load(granted, resources: nil, highlighting: nil, richProvider: nil, links: authority)
    guard case .ready(let value) = session.phase(for: granted) else { Issue.record("Expected ready"); return }
    let links = try #require(value.links)
    #expect(links.revision == value.display.revision)
    #expect(links.admitted.map(\.text) == ["the guide", "cell"])
    #expect(!linkedText(try firstParagraphText(value.preparation)).isEmpty)
    // The same authority at another width reuses the grant decision.
    let narrow = NativeSemanticPresentationInputs(request: request, mode: .light, width: 300,
        imageCatalog: nil, highlightProvider: nil, codeTheme: nil, richProvider: nil,
        mathPointSize: 17, linkAuthority: ObjectIdentifier(authority))
    await session.load(narrow, resources: nil, highlighting: nil, richProvider: nil, links: authority)
    #expect(authority.asked.count == 3)
    #expect(session.statistics().planBuilds == 1)
}
#endif
