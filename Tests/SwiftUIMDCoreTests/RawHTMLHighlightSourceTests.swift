// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftGFM
import SwiftUIMDCore
import Testing

@Test func nr09bRawHTMLInventoryRetainsTypedLiteralAndNoSyntheticCodeFence() throws {
    let source = "<div class=\"note\">\n<script>example()</script>\n</div>\n\nText <em>literal</em>.\n\n| H |\n| --- |\n| <b>x</b> |\n\n```html\n<i>fence</i>\n```\n"
    let doc = PreparedDisplayDocument(try MarkdownPreparer().prepare(source))
    let index = try #require(RawHTMLHighlightInventory.prepare(doc))
    #expect(index.revision == doc.revision)
    let block = try #require(doc.document.blocks.first)
    guard case .opaque(.html(let raw)) = block.content else { Issue.record("Expected HTML"); return }
    let first = try #require(index.source(for: block.id))
    #expect(first.placement == .block && first.source.utf8.elementsEqual(raw.utf8))
    #expect(first.source.contains("<script>example()</script>"))
    let paragraph = try #require(doc.blocks.first { if case .paragraph = $0.content { true } else { false } })
    guard case .paragraph(let runs) = paragraph.content else { Issue.record("Expected paragraph"); return }
    let actual = runs.runs.filter { $0.role == .rawHTML }
    #expect(actual.map(\.text) == ["<em>", "</em>"])
    for run in actual {
        let input = try #require(index.source(for: run.id))
        #expect(input.placement == .inline && input.source.utf8.elementsEqual(run.text.utf8))
    }
    let tableBlock = try #require(doc.blocks.first { if case .table = $0.content { true } else { false } })
    guard case .table(let table) = tableBlock.content else { Issue.record("Expected table"); return }
    let cell = try #require(table.rows.last?.cells.first)
    let tags = cell.content.runs.filter { $0.role == .rawHTML }
    #expect(tags.map(\.text) == ["<b>", "</b>"])
    for tag in tags { #expect(index.source(for: tag.id)?.placement == .inline) }
    #expect(index.sources.count == 5)
    let code = try #require(doc.blocks.last)
    #expect(index.source(for: code.id) == nil)
    #expect(Array(doc.document.source.utf8) == Array(source.utf8))
}

@Test func nr09bRawHTMLHighlightAdmissionRequiresExactBytesRoleLanguageAndScopes() throws {
    let doc = PreparedDisplayDocument(try MarkdownPreparer().prepare("A <b>B</b>."))
    let index = try #require(RawHTMLHighlightInventory.prepare(doc))
    let input = try #require(index.sources.first)
    let value = PreparedCodeHighlight(id: input.id, source: input.source,
        language: RawHTMLHighlightSource.language, runs: [.init(text: input.source, scopes: ["tag"])])
    #expect(input.admits(value))
    let wrongLanguage = PreparedCodeHighlight(id: input.id, source: input.source, language: "swift", runs: value.runs)
    #expect(!input.admits(wrongLanguage))
    let changed = PreparedCodeHighlight(id: input.id, source: input.source + " ", language: value.language, runs: value.runs)
    #expect(!input.admits(changed))
    let empty = PreparedCodeHighlight(id: input.id, source: input.source, language: value.language, runs: [])
    #expect(!input.admits(empty))
    let malformed = PreparedCodeHighlight(id: input.id, source: input.source, language: value.language,
        runs: [.init(text: input.source, scopes: [""])])
    #expect(!input.admits(malformed))
    // NR10.5 R2a: a foreign revision needs genuinely different input bytes.
    let other = PreparedDisplayDocument(try MarkdownPreparer().prepare("A <b>B</b>.\n"))
    let foreign = try #require(RawHTMLHighlightInventory.prepare(other)?.sources.first)
    #expect(index.source(for: foreign.id) == nil)
    #expect(!foreign.admits(value))
}
