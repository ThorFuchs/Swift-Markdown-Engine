// SPDX-License-Identifier: Apache-2.0
import Foundation

/// A typed syntax-analysis occurrence, never an executable document fragment.
/// The inventory is shared by the adapter and future native admission paths.
public enum CodeHighlightInput: Sendable {
    case fence(id: PreparedNodeID, code: PreparedCode, language: String)
    case rawHTML(RawHTMLHighlightSource)

    public var id: PreparedNodeID {
        switch self {
        case .fence(let id, _, _): id
        case .rawHTML(let html): html.id
        }
    }

    public var source: String {
        switch self {
        case .fence(_, let code, _): code.literal
        case .rawHTML(let html): html.source
        }
    }

    public var language: String {
        switch self {
        case .fence(_, _, let language): language
        case .rawHTML: RawHTMLHighlightSource.language
        }
    }

    public func admits(_ value: PreparedCodeHighlight) -> Bool {
        guard id == value.id, language == value.language else { return false }
        switch self {
        case .fence(_, let code, _): return value.matches(code)
        case .rawHTML(let html): return html.admits(value)
        }
    }

    /// One shared bounded budget, in actual prepared traversal order. The
    /// producer has already placed retained footnotes at the root suffix.
    /// No text scanning, synthetic fences, or image-alt analysis.
    public static let maximumCount = 32

    public static func collect(_ display: PreparedDisplayDocument) -> [Self] {
        var pending = Array(display.document.blocks.reversed())
        var inputs: [Self] = []
        func append(_ input: Self) {
            guard inputs.count < maximumCount, input.id.revision == display.revision else { return }
            inputs.append(input)
        }
        func inlines(_ runs: [PreparedInline]) {
            for run in runs {
                guard inputs.count < maximumCount else { return }
                if case .opaque(.html(let source)) = run.content {
                    append(.rawHTML(.init(id: run.id, placement: .inline, source: source)))
                }
            }
        }
        while inputs.count < maximumCount, let block = pending.popLast() {
            switch block.content {
            case .code(let code):
                if let language = CodeHighlightLanguage.explicit(for: code) {
                    append(.fence(id: block.id, code: code, language: language))
                }
            case .opaque(.html(let source)):
                append(.rawHTML(.init(id: block.id, placement: .block, source: source)))
            case .paragraph(let runs), .heading(_, let runs):
                inlines(runs)
            case .quote(let children), .footnoteDefinition(_, let children):
                pending.append(contentsOf: children.reversed())
            case .list(let list):
                for item in list.items.reversed() {
                    pending.append(contentsOf: item.blocks.reversed())
                }
            case .table(let table):
                rows: for row in table.rows {
                    for cell in row.cells {
                        guard inputs.count < maximumCount else { break rows }
                        inlines(cell.content)
                    }
                }
            default: break
            }
        }
        return inputs
    }
}

extension PreparedCodeHighlights {
    /// Exact occurrence-scoped lookup for either admitted input kind.
    public func highlight(for input: CodeHighlightInput) -> PreparedCodeHighlight? {
        guard input.id.revision == revision,
              case .ready(let value)? = results[input.id],
              input.admits(value) else { return nil }
        return value
    }
}
