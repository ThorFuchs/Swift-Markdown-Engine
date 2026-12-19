// SPDX-License-Identifier: Apache-2.0
import SwiftGFM
import SwiftUIMDCore
import Testing

private func projectBlocks(_ source: String) throws -> (PreparedMarkdownDocument, [BlockDisplayProjection]) {
    let doc = try MarkdownPreparer().prepare(source)
    return (doc, doc.blocks.map { BlockDisplayProjection($0, configuration: doc.configuration) })
}

@Test func orderedMarkersFollowStartAndSequenceNotAuthoredNumerals() throws {
    let (_, blocks) = try projectBlocks("8) first\n4) second\n99) third\n")
    guard case .list(let list) = try #require(blocks.first).content else {
        Issue.record("Expected ordered list"); return
    }
    #expect(list.style == .ordered(start: 8, delimiter: .parenthesis))
    #expect(list.items.map(\.marker.text) == ["8)", "9)", "10)"])
    #expect(list.items.allSatisfy { $0.checked == nil })
}

@Test func orderedTasksKeepOrdinalAndReadOnlyState() throws {
    let (_, blocks) = try projectBlocks("7. [x] checked\n8. [ ] unchecked\n9. ordinary\n")
    guard case .list(let list) = try #require(blocks.first).content else {
        Issue.record("Expected ordered tasks"); return
    }
    #expect(list.items.map(\.marker.text) == ["7.", "8.", "9."])
    #expect(list.items.map(\.checked) == [true, false, nil])
}

@Test func nestedQuoteListAndTaskKeepHierarchyAndIdentity() throws {
    let source = "> Intro\n>\n> 8. first\n>    - [x] done\n>    - [ ] todo\n> 9. second\n>\n> > inner\n"
    let (doc, blocks) = try projectBlocks(source)
    guard case .quote(let original) = try #require(doc.blocks.first).content,
          case .quote(let children) = try #require(blocks.first).content else {
        Issue.record("Expected quote"); return
    }
    #expect(children.map(\.id) == original.map(\.id))
    #expect(children.count == 3)
    guard children.count == 3, case .list(let list) = children[1].content,
          case .quote(let inner) = children[2].content else {
        Issue.record("Expected list and nested quote"); return
    }
    #expect(list.items.map(\.marker.text) == ["8.", "9."])
    let item = try #require(list.items.first)
    let nested = try #require(item.blocks.first { if case .list = $0.content { true } else { false } })
    guard case .list(let tasks) = nested.content else { return }
    // RED at the pinned producer boundary: in this particular quoted/nested
    // form cmark emits ordinary items. Prove that independently, do not infer
    // checkboxes from text, and preserve the original literal markers.
    let engine = MarkdownEngine(configuration: doc.configuration)
    let parsed = try engine.parse(source)
    var typedTasks: [Bool] = []
    parsed.walk { node in
        if case .taskListItem(_, let checked) = node.kind { typedTasks.append(checked) }
        return .visitChildren
    }
    #expect(typedTasks.isEmpty)
    let html = try engine.render(source)
    #expect(!html.contains("type=\"checkbox\""))
    #expect(html.contains("[x] done"))
    #expect(html.contains("[ ] todo"))
    #expect(tasks.items.map(\.checked) == [nil, nil])
    let literals = tasks.items.compactMap { item -> String? in
        guard case .paragraph(let text)? = item.blocks.first?.content else { return nil }
        return text.plainText
    }
    #expect(literals == ["[x] done", "[ ] todo"])
    #expect(tasks.items.map(\.marker.text) == ["•", "•"])

    // Differential control: the same nesting outside the quote is recognized
    // by the producer and must remain a real typed task list in our projection.
    let unquoted = "8. first\n   - [x] done\n   - [ ] todo\n9. second\n"
    let (_, control) = try projectBlocks(unquoted)
    guard case .list(let parent) = try #require(control.first).content,
          case .list(let nestedControl)? = parent.items.first?.blocks.first(where: {
              if case .list = $0.content { true } else { false }
          })?.content else {
        Issue.record("Missing unquoted nested list control"); return
    }
    #expect(nestedControl.items.map(\.checked) == [true, false])
    #expect(inner.count == 1)
    #expect(tasks.items.allSatisfy { $0.id.revision == doc.revision })
    #expect(Array(doc.source.utf8) == Array(source.utf8))
}

@Test func tightAndLooseListsRetainParserSemantics() throws {
    let (_, blocks) = try projectBlocks("- first\n- second\n\nOutside\n\n- first\n\n- second\n")
    let lists = blocks.compactMap { block -> ListDisplayProjection? in
        if case .list(let list) = block.content { return list }
        return nil
    }
    #expect(lists.map(\.tight) == [true, false])
}

@Test func tableProjectionPreservesAlignmentHeaderEmptyCellsAndEscapedPipe() throws {
    let source = "| Left | Center | Right | None |\n| :--- | :---: | ---: | --- |\n| a\\|b | | **bold** | `code` |\n| short |\n"
    let (doc, blocks) = try projectBlocks(source)
    guard case .table(let raw) = try #require(doc.blocks.first).content,
          case .table(let table) = try #require(blocks.first).content else {
        Issue.record("Expected table"); return
    }
    #expect(table.alignments == [.left, .center, .right, .none])
    #expect(table.rows.map(\.isHeader) == [true, false, false])
    #expect(table.rows.map(\.id) == raw.rows.map(\.id))
    #expect(table.rows.map { $0.cells.map(\.id) } == raw.rows.map { $0.cells.map(\.id) })
    #expect(table.rows.map { $0.cells.count } == raw.rows.map { $0.cells.count })
    guard table.rows.count == 3, table.rows[1].cells.count == 4 else {
        Issue.record("Unexpected backend geometry"); return
    }
    let cells = table.rows[1].cells
    #expect(cells.map(\.column) == [0, 1, 2, 3])
    #expect(cells.map(\.alignment) == table.alignments)
    #expect(cells.map { $0.content.plainText } == ["a|b", "", "bold", "code"])
    #expect(cells[2].content.runs.first?.traits.contains(.strong) == true)
    #expect(cells[3].content.runs.first?.role == .code)
    #expect(Array(doc.source.utf8) == Array(source.utf8))
}

@Test func tablesUseWholeDocumentReferenceContextAndBackendGeometry() throws {
    let source = "| A | B |\n| --- | --- |\n| [read][ref] | ![alt](/image) | extra |\n\n[ref]: /manual\n"
    let (doc, blocks) = try projectBlocks(source)
    guard case .table(let raw) = try #require(doc.blocks.first).content,
          case .table(let table) = try #require(blocks.first).content else {
        Issue.record("Expected table"); return
    }
    #expect(table.rows.map { $0.cells.count } == raw.rows.map { $0.cells.count })
    let body = try #require(table.rows.last)
    let first = try #require(body.cells.first)
    let second = try #require(body.cells.dropFirst().first)
    #expect(first.content.runs.first?.link?.destination == "/manual")
    #expect(second.content.plainText == "[Image: alt]")
    #expect(second.content.runs.first?.role == .imageFallback)
    #expect(doc.source == source)
}
