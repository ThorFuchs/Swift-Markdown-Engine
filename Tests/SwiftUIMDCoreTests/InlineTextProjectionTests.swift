// SPDX-License-Identifier: Apache-2.0
import SwiftGFM
import SwiftUIMDCore
import Testing

private func project(
    _ source: String, configuration: MarkdownConfiguration = .gfm
) throws -> InlineTextProjection {
    let doc = try MarkdownPreparer().prepare(source, configuration: configuration)
    guard case .paragraph(let runs) = try #require(doc.blocks.first).content else {
        throw ProjectionFixtureError.notParagraph
    }
    return InlineTextProjection(runs, configuration: doc.configuration)
}

private enum ProjectionFixtureError: Error { case notParagraph }

@Test func projectionRetainsLiteralTextAndTraits() throws {
    let p = try project("**bold *both*** ~~gone~~ `x*y` \\*literal\\* &amp; λ")
    #expect(p.plainText == "bold both gone x*y *literal* & λ")
    let both = try #require(p.runs.first { $0.text == "both" })
    #expect(both.traits == [.strong, .emphasis])
    let code = try #require(p.runs.first { $0.role == .code })
    #expect(code.text == "x*y")
    #expect(p.runs.contains { $0.text == "gone" && $0.traits.contains(.strikethrough) })
    #expect(Set(p.runs.map(\.id)).count == p.runs.count)
}

@Test func projectionHonorsActualBreakProfile() throws {
    let source = "one\ntwo  \nthree"
    let regular = try project(source)
    #expect(regular.plainText == "one two\nthree")
    #expect(regular.runs.first { $0.role == .softBreak }?.text == " ")
    #expect(regular.runs.first { $0.role == .hardBreak }?.text == "\n")
    for options: MarkdownOptions in [[.hardBreaks], [.hardBreaks, .noBreaks]] {
        let hard = try project(source, configuration: .init(options: options))
        #expect(hard.plainText == "one\ntwo\nthree")
    }
    let noBreaks = try project(source, configuration: .init(options: [.noBreaks]))
    #expect(noBreaks.plainText == "one two\nthree")
}

@Test func projectionKeepsInertLinkAndFallbackMetadata() throws {
    let p = try project("[Read][ref] ![*alt*](/image) ![](/empty) <b>x</b>\n\n[ref]: /manual")
    #expect(p.plainText == "Read [Image: alt] [Image] <b>x</b>")
    let read = try #require(p.runs.first { $0.text == "Read" })
    #expect(read.link?.destination == "/manual")
    let fallbacks = p.runs.filter(\.isFallback)
    #expect(fallbacks.map(\.role) == [.imageFallback, .imageFallback, .rawHTML, .rawHTML])
    #expect(!p.plainText.contains("/image"))
}

@Test func projectionUsesBackendFootnoteLiteralWithoutInventingLabel() throws {
    let p = try project("A[^note].\n\n[^note]: details.", configuration: .init(options: [.footnotes]))
    #expect(p.plainText == "A[Footnote reference: 1].")
    #expect(p.runs.contains { $0.role == .footnoteFallback && $0.isFallback })
}

@Test func projectionKeepsUnicodeAndSourceIdentity() throws {
    let p = try project("e\u{301} 👩‍💻 Ελληνικά العربية")
    #expect(Array(p.plainText.utf8) == Array("e\u{301} 👩‍💻 Ελληνικά العربية".utf8))
    #expect(p.runs.allSatisfy { $0.id.revision == p.runs.first?.id.revision })
}
