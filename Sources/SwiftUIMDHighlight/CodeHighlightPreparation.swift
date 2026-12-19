// SPDX-License-Identifier: Apache-2.0
// 0.2.0 (P0-8): compiled only with the `Highlighting` package trait (on by default).
#if Highlighting
import Foundation
import SwiftHighlight
import SwiftUIMDCore

/// Bounded typed-occurrence SwiftHighlight analysis, separate from parse and
/// appearance. An instance owns its grammar registry; no work in view body.
/// Cancellation is cooperative; ICU regex execution has no hard deadline.
public actor CodeHighlightPreparation: CodeHighlightProvider {
    /// NR10.5 R4: engine identity; part of every shared analysis key.
    public static let revision = "swift-highlight-1/scopes-1"
    public static let maximumBlocks = CodeHighlightInput.maximumCount
    public static let maximumBlockBytes = 16 * 1024
    public static let maximumBatchBytes = 128 * 1024
    public static let maximumTokensPerBlock = 4096
    public static let maximumBatchRuns = 16384

    private let highlighter = Highlighter()

    public init() {}

    /// Explicit single-language code-fence admission; raw HTML uses its own typed input.
    /// Rich formula/diagram fences and ordinary indented code are excluded.
    public nonisolated static func language(for code: PreparedCode) -> String? {
        CodeHighlightLanguage.explicit(for: code)
    }

    public func prepare(_ document: PreparedDisplayDocument) async throws -> PreparedCodeHighlights {
        try Task.checkCancellation()
        var results: [PreparedNodeID: CodeHighlightDisposition] = [:]
        var attempts = 0
        var bytes = 0
        var runCount = 0
        for input in CodeHighlightInput.collect(document) {
            try Task.checkCancellation()
            let language = input.language
            let source = input.source
            guard highlighter.hasLanguage(named: language) else {
                results[input.id] = .unsupportedLanguage(language)
                continue
            }
            let count = source.utf8.count
            guard count <= Self.maximumBlockBytes,
                  count <= Self.maximumBatchBytes - bytes else {
                results[input.id] = .inputBudgetExceeded
                continue
            }
            attempts += 1
            bytes += count
            do {
                let result = try highlighter.highlightStrict(source, as: language, ignoreIllegals: false)
                try Task.checkCancellation()
                guard !result.illegal else {
                    results[input.id] = .rejected
                    continue
                }
                guard result.tokens.count <= Self.maximumTokensPerBlock,
                      result.tokens.allSatisfy({ $0.scopes.count <= 32 &&
                          $0.scopes.allSatisfy { $0.utf8.count <= 128 } }) else {
                    results[input.id] = .outputBudgetExceeded
                    continue
                }
                try result.validateSource(source)
                // The producer validates UTF-16 scalar boundaries, not
                // grapheme boundaries. Split UTF-16 directly, including
                // all plain gaps, then verify exact UTF-8 conservation.
                let units = Array(source.utf16)
                var cursor = 0
                var runs: [PreparedCodeRun] = []
                for token in result.tokens {
                    let start = token.range.location
                    let end = start + token.range.length
                    if start > cursor {
                        runs.append(.init(text: String(decoding: units[cursor..<start], as: UTF16.self), scopes: []))
                    }
                    runs.append(.init(text: String(decoding: units[start..<end], as: UTF16.self), scopes: token.scopes))
                    cursor = end
                }
                if cursor < units.count {
                    runs.append(.init(text: String(decoding: units[cursor...], as: UTF16.self), scopes: []))
                }
                guard runs.map(\.text).joined().utf8.elementsEqual(source.utf8) else {
                    results[input.id] = .rejected
                    continue
                }
                guard runs.count <= Self.maximumBatchRuns - runCount else {
                    results[input.id] = .outputBudgetExceeded
                    continue
                }
                let value = PreparedCodeHighlight(id: input.id, source: source,
                                                  language: language, runs: runs)
                guard input.admits(value) else {
                    results[input.id] = .rejected
                    continue
                }
                runCount += runs.count
                results[input.id] = .ready(value)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                try Task.checkCancellation()
                results[input.id] = .rejected
            }
        }
        try Task.checkCancellation()
        return .init(revision: document.revision, results: results,
                     attempts: attempts, analyzedBytes: bytes)
    }
}

extension MarkdownAnnotationEngineRegistration {
    /// NR10.5 R4: Swift-Highlight analysis of typed code fences. The engine
    /// host creates the analyser only when a document first contains code,
    /// and shares each document's analysis across its views.
    public static let swiftHighlight = MarkdownAnnotationEngineRegistration(
        identity: CodeHighlightPreparation.revision) { CodeHighlightPreparation() }!
}
#endif
