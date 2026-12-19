// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftGFM
import SwiftUIMDCore
import Testing

private let preparer = MarkdownPreparer()

private func text(_ runs: [PreparedInline]) -> String {
    runs.compactMap { run in
        if case .text(let value) = run.content { return value }
        return nil
    }.joined()
}

@Test func headingsAndNestedInlineTraits() throws {
    let doc = try preparer.prepare("# Heading\n\n**bold *both*** ~~strike~~ `code`\n")
    #expect(doc.blocks.count == 2)
    let heading = try #require(doc.blocks.first)
    guard case .heading(let level, let title) = heading.content,
          case .paragraph(let runs) = doc.blocks[1].content else {
        Issue.record("Expected heading and paragraph"); return
    }
    #expect(level == 1)
    #expect(text(title) == "Heading")
    #expect(heading.sourceRange?.start.line == 1)
    let both = try #require(runs.first { if case .text("both") = $0.content { true } else { false } })
    #expect(both.traits == [.strong, .emphasis])
    let strike = try #require(runs.first { if case .text("strike") = $0.content { true } else { false } })
    #expect(strike.traits.contains(.strikethrough))
    #expect(runs.contains { if case .code("code") = $0.content { true } else { false } })
}

@Test func softAndHardBreaksRemainDistinct() throws {
    let doc = try preparer.prepare("first\nsecond  \nthird\n")
    guard case .paragraph(let runs) = try #require(doc.blocks.first).content else {
        Issue.record("Expected paragraph"); return
    }
    #expect(runs.contains { if case .softBreak = $0.content { true } else { false } })
    #expect(runs.contains { if case .hardBreak = $0.content { true } else { false } })
}

@Test func wholeDocumentReferencesAndLinkedImage() throws {
    let source = "[Read][docs] and [![*alt*](/image.png)](/outer).\n\n[docs]: /manual \"Reference\"\n"
    let doc = try preparer.prepare(source)
    #expect(doc.blocks.count == 1)
    guard case .paragraph(let runs) = try #require(doc.blocks.first).content else {
        Issue.record("Expected paragraph"); return
    }
    let read = try #require(runs.first { if case .text("Read") = $0.content { true } else { false } })
    #expect(read.link?.destination == "/manual")
    #expect(read.link?.title == "Reference")
    let imageRun = try #require(runs.first { if case .image = $0.content { true } else { false } })
    guard case .image(let image) = imageRun.content else { return }
    #expect(image.destination == "/image.png")
    #expect(imageRun.link?.destination == "/outer")
    #expect(text(image.alt) == "alt")
    #expect(image.alt.first?.traits.contains(.emphasis) == true)
    #expect(Array(doc.source.utf8) == Array(source.utf8))
}

@Test func listsPreserveStartTightnessAndTaskStates() throws {
    let doc = try preparer.prepare("7) first\n   - [x] done\n   - [ ] todo\n8) second\n")
    guard case .list(let outer) = try #require(doc.blocks.first).content else {
        Issue.record("Expected ordered list"); return
    }
    #expect(outer.style == .ordered(start: 7, delimiter: .parenthesis))
    #expect(outer.tight)
    #expect(outer.items.count == 2)
    let first = try #require(outer.items.first)
    #expect(first.checked == nil)
    let nested = try #require(first.blocks.first { if case .list = $0.content { true } else { false } })
    guard case .list(let list) = nested.content else { return }
    #expect(list.style == .bullet)
    #expect(list.items.map(\.checked) == [true, false])
}

@Test func tablesPreserveAlignmentHeaderAndCells() throws {
    let doc = try preparer.prepare("| left | center | right |\n| :--- | :---: | ---: |\n| a | **b** | c |\n")
    guard case .table(let table) = try #require(doc.blocks.first).content else {
        Issue.record("Expected table"); return
    }
    #expect(table.alignments == [.left, .center, .right])
    #expect(table.rows.map(\.isHeader) == [true, false])
    #expect(table.rows.map { $0.cells.count } == [3, 3])
    let body = try #require(table.rows.last)
    let center = try #require(body.cells.dropFirst().first)
    #expect(text(center.content) == "b")
    #expect(center.content.first?.traits.contains(.strong) == true)
}

@Test func quoteCodeRuleAndInertHTML() throws {
    let source = "> quote\n\n---\n\n```mermaid\ngraph TD\n```\n\n<div>raw</div>\n\nText <b>raw</b>.\n"
    let doc = try preparer.prepare(source)
    #expect(doc.blocks.count == 5)
    guard case .quote(let quoted) = try #require(doc.blocks.first).content else {
        Issue.record("Expected quote"); return
    }
    #expect(quoted.count == 1)
    #expect(doc.blocks.contains { if case .thematicBreak = $0.content { true } else { false } })
    let codeBlock = try #require(doc.blocks.first { if case .code = $0.content { true } else { false } })
    guard case .code(let code) = codeBlock.content else { return }
    #expect(code.info == "mermaid")
    #expect(code.literal == "graph TD\n")
    #expect(code.fence?.character == "`")
    #expect(doc.blocks.contains { if case .opaque(.html) = $0.content { true } else { false } })
    #expect(doc.diagnostics.filter { $0.kind == .rawHTML }.count == 3)
    #expect(Array(doc.source.utf8) == Array(source.utf8))
}

@Test func optionalFootnotesAreRepresentedButDeferred() throws {
    let doc = try preparer.prepare("A[^label].\n\n[^label]: Footnote.\n",
                                   configuration: .init(extensions: [], options: [.footnotes]))
    guard case .paragraph(let runs) = try #require(doc.blocks.first).content else {
        Issue.record("Expected paragraph"); return
    }
    #expect(runs.contains { if case .footnoteReference(literal: "1") = $0.content { true } else { false } })
    #expect(doc.blocks.contains { if case .footnoteDefinition(literal: "label", blocks: _) = $0.content { true } else { false } })
    #expect(doc.diagnostics.filter { $0.kind == .deferredFootnote }.count == 2)
}

@Test func repeatedTextHasDistinctRevisionScopedIdentity() throws {
    let source = "same\n\nsame\n"
    let a = try preparer.prepare(source)
    let b = try preparer.prepare(source)
    // Repeated text inside one document keeps distinct occurrence identity.
    #expect(Set(a.blocks.map(\.id)).count == 2)
    #expect(a.blocks.map { $0.id.path } == [[0], [1]])
    #expect(a.blocks.allSatisfy { $0.id.revision == a.revision })
    // NR10.5 R2a (owner decision §5.2): the revision is derived from the
    // exact input, so re-preparing identical text shares the identity and a
    // changed text does not.
    #expect(a.revision == b.revision)
    #expect(a.blocks[0].id == b.blocks[0].id)
    let c = try preparer.prepare(source + "\n")
    #expect(c.revision != a.revision)
    #expect(c.blocks[0].id != a.blocks[0].id)
}

@Test func existingParseAndExactUnicodeSource() throws {
    let source = "e\u{301} λ\r\n\r\nnext\r\n"
    let parsed = try MarkdownEngine().parse(source)
    let doc = try preparer.prepare(parsed: parsed)
    #expect(Array(doc.source.utf8) == Array(source.utf8))
    #expect(doc.configuration == parsed.configuration)
    #expect(doc.blocks.allSatisfy { $0.sourceRange == nil })
    let positioned = try preparer.prepare(source)
    #expect(positioned.configuration.options.contains(.sourcePositions))
    #expect(positioned.blocks.first?.sourceRange != nil)
}

@Test func existingParseDepthAndInputAreBounded() throws {
    let deep = try MarkdownEngine().parse(String(repeating: "> ", count: 80) + "x\n")
    #expect(throws: MarkdownPreparationError.depthLimit) { try preparer.prepare(parsed: deep) }
    let oversize = String(repeating: "x", count: MarkdownPreparer.maximumInputBytes + 1)
    #expect(throws: MarkdownPreparationError.inputLimit) { try preparer.prepare(oversize) }
}

@Test func explicitParserProfileAndStricterLimits() throws {
    let doc = try preparer.prepare("~~text~~", configuration: .cmarkDefault)
    guard case .paragraph(let runs) = try #require(doc.blocks.first).content else {
        Issue.record("Expected paragraph"); return
    }
    #expect(text(runs) == "~~text~~")
    #expect(runs.allSatisfy { !$0.traits.contains(.strikethrough) })
    let limited = MarkdownConfiguration(
        extensions: .gfm, options: [], width: 0,
        limits: .init(maximumInputUTF8Bytes: 2)
    )
    #expect(throws: MarkdownEngineError.self) { try preparer.prepare("abc", configuration: limited) }
}

@Test func emptyAndReferenceOnlyDocumentsRetainSource() throws {
    let empty = try preparer.prepare("")
    #expect(empty.blocks.isEmpty)
    #expect(empty.diagnostics.isEmpty)
    let source = "[unused]: /example\n"
    let reference = try preparer.prepare(source)
    #expect(reference.blocks.isEmpty)
    #expect(reference.source == source)
}
