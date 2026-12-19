// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftUIMDCore
import Testing

@Test func codeCarrierRejectsByteMismatchAndWrongRevision() throws {
    let source = "```swift\nlet café = 1\n```"
    let doc = PreparedDisplayDocument(try MarkdownPreparer().prepare(source))
    let block = try #require(doc.blocks.first)
    guard case .code(let code) = block.content else { Issue.record("Expected code"); return }
    let valid = PreparedCodeHighlight(id: block.id, source: code.literal, language: "swift",
        runs: [.init(text: code.literal, scopes: ["keyword"])])
    #expect(valid.matches(code))
    let decomposed = code.literal.decomposedStringWithCanonicalMapping
    #expect(decomposed == code.literal)
    let wrong = PreparedCodeHighlight(id: block.id, source: code.literal, language: "swift",
        runs: [.init(text: decomposed, scopes: ["keyword"])])
    #expect(!wrong.matches(code))
    let result = PreparedCodeHighlights(revision: doc.revision, results: [block.id: .ready(valid)],
        attempts: 1, analyzedBytes: code.literal.utf8.count)
    #expect(result.highlight(for: block.id, code: code) != nil)
    // NR10.5 R2a: a foreign revision needs genuinely different input bytes.
    let fresh = PreparedDisplayDocument(try MarkdownPreparer().prepare(source + "\n"))
    #expect(result.highlight(for: try #require(fresh.blocks.first).id, code: code) == nil)
}

@Test func codeCarrierEnforcesTypedLanguageAndRunBounds() throws {
    let source = "```swift\nx\n```\n\n```math\nx\n```"
    let doc = PreparedDisplayDocument(try MarkdownPreparer().prepare(source))
    let first = try #require(doc.blocks.first)
    let last = try #require(doc.blocks.last)
    guard case .code(let code) = first.content, case .code(let math) = last.content else { return }
    #expect(CodeHighlightLanguage.explicit(for: code) == "swift")
    #expect(CodeHighlightLanguage.explicit(for: math) == nil)
    let wrongLanguage = PreparedCodeHighlight(id: first.id, source: code.literal, language: "python",
        runs: [.init(text: code.literal, scopes: [])])
    #expect(!wrongLanguage.matches(code))
    let tooManyScopes = PreparedCodeHighlight(id: first.id, source: code.literal, language: "swift",
        runs: [.init(text: code.literal, scopes: Array(repeating: "keyword", count: 33))])
    #expect(!tooManyScopes.matches(code))
    let tooLongScope = PreparedCodeHighlight(id: first.id, source: code.literal, language: "swift",
        runs: [.init(text: code.literal, scopes: [String(repeating: "s", count: 129)])])
    #expect(!tooLongScope.matches(code))
    let forged = PreparedCodeHighlight(id: last.id, source: math.literal, language: "math",
        runs: [.init(text: math.literal, scopes: [])])
    #expect(!forged.matches(math))
}

private final class InertHighlightProvider: CodeHighlightProvider {
    func prepare(_ document: PreparedDisplayDocument) async throws -> PreparedCodeHighlights {
        .init(revision: document.revision, results: [:], attempts: 0, analyzedBytes: 0)
    }
}

@Test func nr105AnnotationRegistrationBoundsItsIdentity() throws {
    #expect(MarkdownAnnotationEngineRegistration(identity: "") { InertHighlightProvider() } == nil)
    let long = String(repeating: "é", count: 129)
    #expect(MarkdownAnnotationEngineRegistration(identity: long) { InertHighlightProvider() } == nil)
    let edge = String(repeating: "a", count: 256)
    let registration = try #require(MarkdownAnnotationEngineRegistration(identity: edge) { InertHighlightProvider() })
    #expect(registration.identity == edge)
}
