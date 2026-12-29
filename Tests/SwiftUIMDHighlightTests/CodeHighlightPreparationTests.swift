// SPDX-License-Identifier: Apache-2.0
// Imported from the Adapters/SwiftUIMDHighlight harness of SwiftUI-MD 9c21104.
#if Highlighting
import Foundation
@testable import SwiftUIMDCore
import SwiftUIMDHighlight
import Testing

private func display(_ source: String) throws -> PreparedDisplayDocument {
    PreparedDisplayDocument(try MarkdownPreparer().prepare(source))
}

@Test func highlightsWholeCodeBlockAndConservesExactUTF8() async throws {
    let source = #"""
    ```swift
    let name = "café é 👩‍💻"
    // comment
    let answer = 42
    ```
    """#
    let doc = try display(source)
    let block = try #require(doc.blocks.first)
    guard case .code(let code) = block.content else {
        Issue.record("Expected code"); return
    }
    let results = try await CodeHighlightPreparation().prepare(doc)
    let highlight = try #require(results.highlight(for: block.id, code: code))
    #expect(results.revision == doc.revision)
    #expect(results.attempts == 1)
    #expect(highlight.runs.map(\.text).joined().utf8.elementsEqual(code.literal.utf8))
    #expect(highlight.runs.contains { $0.scopes.contains("keyword") && $0.text.contains("let") })
    #expect(highlight.runs.contains { $0.scopes.contains("string") })
    #expect(highlight.runs.contains { $0.scopes.contains("comment") })
    #expect(highlight.runs.contains { $0.scopes.isEmpty && !$0.text.isEmpty })
}

@Test func explicitLanguageAdmissionExcludesRichAndAmbiguousFences() async throws {
    let source = """
    ```JS
    const answer = 42;
    ```

    ```math
    x^2
    ```

    ```mermaid
    graph LR
      A --> B
    ```

    ```swift extra
    let x = 1
    ```

        indented

    ```unknown-nr08-language
    plain
    ```
    """
    let doc = try display(source)
    let results = try await CodeHighlightPreparation().prepare(doc)
    #expect(doc.blocks.count == 6)
    #expect(results.results.count == 2)
    #expect(results.attempts == 1)
    let first = try #require(doc.blocks.first)
    guard case .code(let code) = first.content else { return }
    #expect(results.highlight(for: first.id, code: code)?.language == "js")
    let last = try #require(doc.blocks.last)
    guard case .unsupportedLanguage(let language)? = results.results[last.id] else {
        Issue.record("Unknown language must remain literal"); return
    }
    #expect(language == "unknown-nr08-language")
    for block in doc.blocks.dropFirst().dropLast() {
        #expect(results.results[block.id] == nil)
    }
}

@Test func nestedCodeUsesRevisionScopedOccurrenceAndRejectsOtherSource() async throws {
    let source = "> ```swift\n> let x = 1\n> ```\n\n- item\n\n  ```swift\n  let x = 2\n  ```"
    let doc = try display(source)
    let results = try await CodeHighlightPreparation().prepare(doc)
    #expect(results.results.count == 2)
    guard case .quote(let quote) = try #require(doc.blocks.first).content,
          case .list(let list) = try #require(doc.blocks.last).content else {
        Issue.record("Expected nested containers"); return
    }
    let first = try #require(quote.first)
    let second = try #require(list.items.first?.blocks.last)
    guard case .code(let a) = first.content, case .code(let b) = second.content else {
        Issue.record("Expected nested code"); return
    }
    #expect(results.highlight(for: first.id, code: a) != nil)
    #expect(results.highlight(for: second.id, code: b) != nil)
    #expect(results.highlight(for: first.id, code: b) == nil)
    // NR10.5 R2a: a foreign revision needs genuinely different input bytes.
    let fresh = try display(source + "\n")
    guard case .quote(let freshQuote) = try #require(fresh.blocks.first).content else { return }
    let freshBlock = try #require(freshQuote.first)
    #expect(freshBlock.id.revision != first.id.revision)
    #expect(results.highlight(for: freshBlock.id, code: a) == nil)
}

@Test func inputAndOccurrenceBudgetsLeaveSourceIntact() async throws {
    let big = "```swift\n" + String(repeating: "x", count: CodeHighlightPreparation.maximumBlockBytes + 1) + "\n```"
    let many = Array(repeating: "```swift\nlet x = 1\n```", count: 34).joined(separator: "\n\n")
    let doc = try display(big + "\n\n" + many)
    let result = try await CodeHighlightPreparation().prepare(doc)
    #expect(doc.blocks.count == 35)
    #expect(result.results.count == 32)
    #expect(result.attempts == 31)
    let first = try #require(doc.blocks.first)
    guard case .inputBudgetExceeded? = result.results[first.id] else {
        Issue.record("Oversized source must be rejected before analysis"); return
    }
    #expect(result.analyzedBytes <= CodeHighlightPreparation.maximumBatchBytes)
    #expect(result.results[try #require(doc.blocks.last).id] == nil)
}

@Test func rawHTMLUsesExplicitXMLGrammarAndPreservesTypedOccurrenceBytes() async throws {
    let source = """
    <div class="note">
    <strong>café</strong>
    </div>

    Text <em>literal</em>.

    | H |
    | --- |
    | <b>x</b> |

    First[^n].

    [^n]: Note <i>here</i>.

    ```html
    <p>fenced</p>
    ```
    """
    let doc = PreparedDisplayDocument(try MarkdownPreparer().prepare(source,
        configuration: .init(extensions: .gfm, options: [.footnotes])))
    let inventory = try #require(RawHTMLHighlightInventory.prepare(doc))
    try #require(inventory.sources.count == 7)
    let result = try await CodeHighlightPreparation().prepare(doc)
    #expect(result.revision == doc.revision)
    #expect(result.attempts == 8)
    #expect(result.results.count == 8)
    for input in inventory.sources {
        guard case .ready(let value)? = result.results[input.id] else {
            Issue.record("Expected explicit XML analysis for actual HTML occurrence")
            continue
        }
        #expect(input.admits(value))
        #expect(value.language == "xml")
        #expect(value.runs.map(\.text).joined().utf8.elementsEqual(input.source.utf8))
    }
    let htmlBlock = try #require(inventory.sources.first)
    if case .ready(let value)? = result.results[htmlBlock.id] {
        #expect(value.runs.contains { !$0.scopes.isEmpty })
    }
    let fence = try #require(doc.blocks.first { if case .code = $0.content { true } else { false } })
    guard case .code(let code) = fence.content else { return }
    #expect(result.highlight(for: fence.id, code: code)?.language == "html")
    #expect(doc.document.source.utf8.elementsEqual(source.utf8))
}

@Test func rawHTMLAndCodeShareOneOccurrenceAndInputBudget() async throws {
    let big = "<div>\n" + String(repeating: "x", count: CodeHighlightPreparation.maximumBlockBytes + 1) + "\n</div>"
    let pairs = Array(repeating: "Tag <b>.\n\n```swift\nlet x = 1\n```", count: 16)
    let source = ([big] + pairs).joined(separator: "\n\n")
    let doc = try display(source)
    let inventory = try #require(RawHTMLHighlightInventory.prepare(doc))
    try #require(inventory.sources.count == 17)
    let result = try await CodeHighlightPreparation().prepare(doc)
    let oversized = try #require(inventory.sources.first)
    guard case .inputBudgetExceeded? = result.results[oversized.id] else {
        Issue.record("Oversized raw HTML must be refused before analysis")
        return
    }
    #expect(result.results.count == 32)
    #expect(result.attempts == 31)
    #expect(result.analyzedBytes <= CodeHighlightPreparation.maximumBatchBytes)
    let last = try #require(doc.blocks.last)
    #expect(result.results[last.id] == nil)
    #expect(doc.document.source.utf8.elementsEqual(source.utf8))
}

@Test func nr105SwiftHighlightRegistrationCreatesTheAnalyserLazily() async throws {
    let registration = MarkdownAnnotationEngineRegistration.swiftHighlight
    #expect(registration.identity == CodeHighlightPreparation.revision)
    let engine = try registration.make()
    let doc = try display("```swift\nlet x = 1\n```")
    let block = try #require(doc.blocks.first)
    guard case .code(let code) = block.content else {
        Issue.record("Expected code"); return
    }
    let results = try await engine.prepare(doc)
    #expect(results.highlight(for: block.id, code: code) != nil)
}
#endif
