// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftGFM
import SwiftUIMDCore
import Testing

@Test func mathProjectionPreservesTypedLeavesFallbackAndTraits() throws {
    let source = "# Energy **$E=mc^2$**\n\n$$\r\n\\frac{1}{2}\r\n$$"
    let doc = try MarkdownPreparer().prepare(source, mathRecognition: .enabled)
    #expect(doc.mathRecognition == .enabled)
    #expect(Array(doc.source.utf8) == Array(source.utf8))
    #expect(doc.diagnostics.isEmpty)
    #expect(doc.blocks.count == 2)
    guard case .heading(let level, let runs) = try #require(doc.blocks.first).content,
          case .mathDisplay(let display) = try #require(doc.blocks.last).content else {
        Issue.record("Expected typed heading and display math"); return
    }
    #expect(level == 1)
    let inline = try #require(runs.last)
    guard case .mathInline(let formula) = inline.content else {
        Issue.record("Expected typed inline math"); return
    }
    #expect(inline.traits.contains(.strong))
    #expect(formula.literal == "E=mc^2")
    #expect(formula.fallback == "$E=mc^2$")
    #expect(formula.index == 0)
    #expect(display.index == 1)
    #expect(Array(display.literal.utf8) == Array("\\frac{1}{2}\r\n".utf8))
    #expect(Array(display.fallback.utf8) == Array("$$\r\n\\frac{1}{2}\r\n$$".utf8))
    #expect(inline.id.revision == doc.revision)
    let view = PreparedDisplayDocument(doc)
    guard case .heading(_, let text) = try #require(view.blocks.first).content,
          case .mathDisplay(let projected) = try #require(view.blocks.last).content else {
        Issue.record("Expected typed display projection"); return
    }
    #expect(text.plainText == "Energy $E=mc^2$")
    let projectedInline = try #require(text.runs.last)
    #expect(projectedInline.role == .mathInline)
    #expect(projectedInline.formula?.index == 0)
    #expect(projectedInline.richSource(admission: .standard)?.source == formula.literal)
    #expect(projectedInline.id == inline.id)
    #expect(projected.index == 1)
}

@Test func mathProjectionUsesExistingParseAndRetainsExcludedContexts() throws {
    let source = #"""
    > [**$x$**][ref]

    - $$z$$

    `$code$` \$escaped\$ ![$alt$](/image)

    | H |
    | - |
    | $table$ |

    ```swift
    $code$
    ```

    [ref]: /manual
    """#
    let parsed = try MarkdownEngine().parseRecognizingMath(source)
    let doc = try MarkdownPreparer().prepare(parsed: parsed)
    #expect(doc.mathRecognition == .enabled)
    #expect(doc.containsTablesWithoutMath)
    #expect(doc.source == source)
    guard case .quote(let quote) = try #require(doc.blocks.first).content,
          case .paragraph(let runs) = try #require(quote.first).content else {
        Issue.record("Expected nested quote"); return
    }
    let linked = try #require(runs.first)
    guard case .mathInline(let math) = linked.content else {
        Issue.record("Expected linked math"); return
    }
    #expect(math.literal == "x")
    #expect(linked.traits.contains(.strong))
    #expect(linked.link?.destination == "/manual")
    let list = try #require(doc.blocks.first { if case .list = $0.content { true } else { false } })
    guard case .list(let items) = list.content,
          case .mathDisplay(let z) = try #require(items.items.first?.blocks.first).content else {
        Issue.record("Expected nested display"); return
    }
    #expect(z.literal == "z")
    let ordinary = try #require(doc.blocks.first { if case .paragraph = $0.content { true } else { false } })
    guard case .paragraph(let ordinaryRuns) = ordinary.content else { return }
    let projection = InlineTextProjection(ordinaryRuns, configuration: doc.configuration)
    #expect(projection.runs.allSatisfy { $0.richSource(admission: .standard) == nil })
    #expect(projection.plainText.contains("$code$"))
    #expect(projection.plainText.contains("$escaped$"))
    #expect(projection.plainText.contains("[Image: $alt$]"))
    let table = try #require(doc.blocks.first { if case .table = $0.content { true } else { false } })
    guard case .table(let value) = table.content else { return }
    #expect(value.rows.flatMap(\.cells).allSatisfy {
        InlineTextProjection($0.content, configuration: doc.configuration).runs.allSatisfy { $0.richSource(admission: .standard) == nil }
    })
}

@Test func mathProfileAndExactBytesAreIndependentCacheKeys() async throws {
    let cache = MarkdownPreparationCache()
    let source = "A $x$ and $x$."
    let plain = MarkdownSourceRequest(source)
    let math = MarkdownSourceRequest(source, mathRecognition: .enabled)
    #expect(plain != math)
    let a = try await cache.prepare(plain)
    let b = try await cache.prepare(math)
    let c = try await cache.prepare(math)
    let d = try await cache.prepare(plain)
    #expect(a.revision != b.revision)
    #expect(b.revision == c.revision)
    #expect(a.revision == d.revision)
    #expect(a.document.mathRecognition == .disabled)
    #expect(b.document.mathRecognition == .enabled)
    guard case .paragraph(let ordinary) = try #require(a.blocks.first).content,
          case .paragraph(let typed) = try #require(b.blocks.first).content else {
        Issue.record("Expected paragraph"); return
    }
    #expect(ordinary.runs.allSatisfy { $0.richSource(admission: .standard) == nil })
    let occurrences = typed.runs.filter { $0.role == .mathInline }
    #expect(occurrences.count == 2)
    #expect(Set(occurrences.map(\.id)).count == 2)
    #expect(Set(occurrences.compactMap { $0.richSource(admission: .standard) }).count == 1)
    let stats = await cache.statistics()
    #expect(stats.parseAttempts == 2)
    #expect(stats.displayProjections == 2)
    #expect(stats.hits == 2)
}

@Test func malformedMathProfileFailsExplicitlyAndOrdinaryParseRemainsAvailable() async throws {
    let cache = MarkdownPreparationCache()
    let source = "Before $x$.\n\n$$\nUnclosed\n\n# Later"
    let request = MarkdownSourceRequest(source, mathRecognition: .enabled)
    do {
        _ = try await cache.prepare(request)
        Issue.record("Unclosed display must refuse the opt-in profile")
    } catch MarkdownMathError.unclosedDisplay {}
    let stats = await cache.statistics()
    #expect(stats.entries == 0)
    #expect(stats.parseAttempts == 1)
    let plain = try await cache.prepare(.init(source))
    #expect(plain.document.source == source)
    #expect(plain.document.mathRecognition == .disabled)
    #expect(plain.blocks.contains { if case .heading = $0.content { true } else { false } })
}

@Test func mathRichSourceKeysKeepCanonicallyEquivalentFormulaBytesSeparate() throws {
    let source = "$é$ $e\u{0301}$"
    let doc = try MarkdownPreparer().prepare(source, mathRecognition: .enabled)
    let display = PreparedDisplayDocument(doc)
    guard case .paragraph(let text) = try #require(display.blocks.first).content else {
        Issue.record("Expected paragraph"); return
    }
    let keys = text.runs.compactMap { $0.richSource(admission: .standard) }
    #expect(keys.count == 2)
    #expect(Set(keys).count == 2)
    #expect(keys.map(\.utf8) == [Data("é".utf8), Data("e\u{0301}".utf8)])
}

@Test func decodedTableMathProducerPreservesTypedFormulaIdentityAndProvenance() throws {
    let source = #"""
    Outside $outer$.

    | H | I |
    | --- | --- |
    | $x^2$ | ![alt](/image) |
    | $a\|b$ | `$code$` |
    """#
    let preparer = MarkdownPreparer()
    let doc = try preparer.prepare(source, mathRecognition: .enabledIncludingTableCells)
    #expect(doc.mathRecognition == .enabledIncludingTableCells)
    #expect(!doc.containsTablesWithoutMath)
    #expect(doc.source.utf8.elementsEqual(source.utf8))
    let display = PreparedDisplayDocument(doc)
    guard case .paragraph(let paragraph) = try #require(display.blocks.first).content,
          case .table(let table) = try #require(display.blocks.last).content else {
        Issue.record("Expected paragraph and actual table")
        return
    }
    let outer = try #require(paragraph.runs.first { $0.role == .mathInline })
    #expect(outer.formula?.origin == .documentSource)
    let cells = table.rows.flatMap(\.cells)
    let math = cells.flatMap { $0.content.runs }.filter { $0.role == .mathInline }
    #expect(math.compactMap { $0.formula?.literal } == ["x^2", "a|b"])
    #expect(math.compactMap { $0.formula?.fallback } == ["$x^2$", "$a|b$"])
    #expect(math.compactMap { $0.formula?.origin } == [.decodedTableCell, .decodedTableCell])
    #expect(math.compactMap { $0.formula?.index } == [1, 2])
    #expect(math.compactMap { $0.richSource(admission: .standard)?.source } == ["x^2", "a|b"])
    #expect(Set(math.map(\.id)).count == 2)
    let context = SemanticRoleContextIndex(display)
    for run in math {
        #expect(run.id.revision == doc.revision)
        #expect(context.rolePath(for: run.id) == [.body, .table, .tableBodyRow, .tableBodyCell, .inlineMath])
    }
    #expect(cells.flatMap { $0.content.runs }.contains { $0.role == .imageFallback })
    #expect(cells.flatMap { $0.content.runs }.contains { $0.role == .code && $0.text == "$code$" })
    // The existing parse-consumption API must retain the selected profile.
    let parsed = try MarkdownEngine().parseRecognizingMath(source, tableCells: .decodedCellContent)
    let fromAST = try preparer.prepare(parsed: parsed)
    #expect(fromAST.mathRecognition == doc.mathRecognition)
    #expect(fromAST.source.utf8.elementsEqual(source.utf8))
    #expect(!fromAST.containsTablesWithoutMath)
}

@Test func tableMathProducerKeepsActualGFMDelimitersAndExclusions() throws {
    let source = #"""
    | H | I |
    | --- | --- |
    | $a|b$ |
    | $a\|b$ | ![$alt$](/image) |
    | [read](/$dest$) | $$display$$ |
    """#
    let preparer = MarkdownPreparer()
    let doc = try preparer.prepare(source, mathRecognition: .enabledIncludingTableCells)
    let legacy = try preparer.prepare(source, mathRecognition: .enabled)
    let plain = try preparer.prepare(source)
    guard case .table(let table) = try #require(PreparedDisplayDocument(doc).blocks.first).content,
          case .table(let excluded) = try #require(PreparedDisplayDocument(legacy).blocks.first).content,
          case .table(let ordinary) = try #require(PreparedDisplayDocument(plain).blocks.first).content else {
        Issue.record("Expected actual tables")
        return
    }
    #expect(table.rows.map { $0.cells.count } == ordinary.rows.map { $0.cells.count })
    #expect(table.rows[1].cells.map { $0.content.plainText } == ["$a", "b$"])
    let math = table.rows.flatMap(\.cells).flatMap { $0.content.runs }.filter { $0.role == .mathInline }
    #expect(math.compactMap { $0.formula?.literal } == ["a|b"])
    #expect(excluded.rows.flatMap(\.cells).flatMap { $0.content.runs }.allSatisfy { $0.richSource(admission: .standard) == nil })
    #expect(ordinary.rows.flatMap(\.cells).flatMap { $0.content.runs }.allSatisfy { $0.richSource(admission: .standard) == nil })
    #expect(legacy.containsTablesWithoutMath && !plain.containsTablesWithoutMath)
    #expect(doc.source.utf8.elementsEqual(source.utf8))
}

@Test func tableMathProfileIsAnIndependentExactCacheKey() async throws {
    let source = "| H |\n| --- |\n| $x$ |"
    let plain = MarkdownSourceRequest(source)
    let excluded = MarkdownSourceRequest(source, mathRecognition: .enabled)
    let included = MarkdownSourceRequest(source, mathRecognition: .enabledIncludingTableCells)
    #expect(plain != excluded && excluded != included && included != plain)
    let cache = MarkdownPreparationCache()
    let a = try await cache.prepare(plain)
    let b = try await cache.prepare(excluded)
    let c = try await cache.prepare(included)
    let d = try await cache.prepare(included)
    #expect(Set([a.revision, b.revision, c.revision]).count == 3)
    #expect(c.revision == d.revision)
    #expect(c.document.mathRecognition == .enabledIncludingTableCells)
    #expect(b.document.mathRecognition == .enabled && b.document.containsTablesWithoutMath)
    #expect(!c.document.containsTablesWithoutMath)
    let stats = await cache.statistics()
    #expect(stats.parseAttempts == 3 && stats.displayProjections == 3 && stats.hits == 1)
}
