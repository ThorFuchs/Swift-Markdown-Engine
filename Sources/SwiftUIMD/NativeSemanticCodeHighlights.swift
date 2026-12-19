// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftUI
import SwiftUIMDCore

/// NR09B.7b.1: host-supplied code highlights bound to the actual semantic
/// code and raw HTML block occurrences of one immutable preparation.
/// The semantic style stays the authority for the code font, default ink
/// and surface; the code theme contributes scope colors and bold/italic
/// only. Exact source bytes must survive, otherwise the literal is shown.
/// No analysis, execution or HTML interpretation happens here.
package struct NativeSemanticCodeHighlights: Sendable {
    package static let maximumBytes = 128 * 1024
    package static let maximumRuns = 16384

    package let revision: UUID
    private let values: [PreparedNodeID: (literal: String, text: AttributedString)]

    package var count: Int { values.count }
    package var blockIDs: Set<PreparedNodeID> { Set(values.keys) }

    /// Prepare outside view body for a whole-document preparation.
    @MainActor package static func prepare(_ highlights: PreparedCodeHighlights,
        display: PreparedDisplayDocument, preparation: NativeSemanticDocumentPreparation,
        theme: NativeCodeTheme) -> Self {
        prepare(highlights, display: display, revision: preparation.revision,
            candidates: preparation.codeCandidates, theme: theme)
    }

    /// Prepare outside view body for an expanded focus preparation.
    @MainActor package static func prepare(_ highlights: PreparedCodeHighlights,
        display: PreparedDisplayDocument, preparation: NativeSemanticFocusedPreparation,
        theme: NativeCodeTheme) -> Self {
        prepare(highlights, display: display, revision: preparation.revision,
            candidates: preparation.codeCandidates, theme: theme)
    }

    @MainActor private static func prepare(_ highlights: PreparedCodeHighlights,
        display: PreparedDisplayDocument, revision: UUID,
        candidates: [PreparedNodeID: NativeSemanticCodeBlockPreparation],
        theme: NativeCodeTheme) -> Self {
        guard highlights.revision == revision, display.revision == revision,
              highlights.results.count <= CodeHighlightInput.maximumCount,
              (0...CodeHighlightInput.maximumCount).contains(highlights.attempts),
              (0...maximumBytes).contains(highlights.analyzedBytes) else {
            return .init(revision: revision, values: [:])
        }
        var values: [PreparedNodeID: (literal: String, text: AttributedString)] = [:]
        var bytes = 0
        var runs = 0
        // Actual typed block inputs only (fences and raw HTML blocks), in
        // prepared traversal order; inline raw HTML stays a paragraph run.
        for input in CodeHighlightInput.collect(display) {
            if case .rawHTML(let html) = input, html.placement != .block { continue }
            guard let code = candidates[input.id],
                  let value = highlights.highlight(for: input),
                  value.source.utf8.elementsEqual(code.literal.utf8),
                  value.source.utf8.count <= maximumBytes - bytes,
                  value.runs.count <= maximumRuns - runs else { continue }
            var text = AttributedString()
            for run in value.runs {
                var segment = AttributedString(run.text)
                let scope = theme.style(for: run.scopes)
                var font = code.font.font
                if scope?.bold == true { font = font.weight(.bold) }
                if scope?.italic == true { font = font.italic() }
                segment.swiftUI.font = font
                segment.swiftUI.foregroundColor = scope?.color ?? nativePaintColor(code.foreground.color)
                text.append(segment)
            }
            guard String(text.characters).utf8.elementsEqual(code.literal.utf8) else { continue }
            bytes += value.source.utf8.count
            runs += value.runs.count
            values[input.id] = (code.literal, text)
        }
        return .init(revision: revision, values: values)
    }

    fileprivate init(revision: UUID,
        values: [PreparedNodeID: (literal: String, text: AttributedString)]) {
        self.revision = revision
        self.values = values
    }

    /// Exact occurrence and literal; anything else keeps the literal path.
    func highlighted(_ preparation: NativeSemanticCodeBlockPreparation) -> AttributedString? {
        guard preparation.blockID.revision == revision,
              let value = values[preparation.blockID],
              value.literal.utf8.elementsEqual(preparation.literal.utf8) else { return nil }
        return value.text
    }
}

private struct NativeSemanticCodeHighlightsKey: EnvironmentKey {
    static let defaultValue: NativeSemanticCodeHighlights? = nil
}

extension EnvironmentValues {
    var nativeSemanticCodeHighlights: NativeSemanticCodeHighlights? {
        get { self[NativeSemanticCodeHighlightsKey.self] }
        set { self[NativeSemanticCodeHighlightsKey.self] = newValue }
    }
}
