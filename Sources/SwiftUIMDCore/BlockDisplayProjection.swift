// SPDX-License-Identifier: Apache-2.0
import SwiftGFM

/// An explicit limitation, not a substitute implementation of a rich block.
package struct DeferredBlockPreview: Sendable, Equatable {
    package enum Kind: Sendable, Equatable {
        case rawHTML, custom, footnote

        package var label: String {
            switch self {
            case .rawHTML: "Raw HTML"
            case .custom: "Custom block"
            case .footnote: "Footnote"
            }
        }
    }

    package let kind: Kind
    /// Inert semantic text, NOT an exact Markdown excerpt or rich layout.
    package let text: String
}

/// Native-independent block display projection. Uses the existing parse
/// and its profile; no parser, I/O, resource resolution or style evaluation.
package struct BlockDisplayProjection: Sendable, Identifiable {
    package enum Content: Sendable {
        case paragraph(InlineTextProjection)
        case heading(level: Int, text: InlineTextProjection)
        case code(PreparedCode)
        case mathDisplay(PreparedFormula)
        case thematicBreak
        case quote([BlockDisplayProjection])
        case list(ListDisplayProjection)
        case table(TableDisplayProjection)
        case deferred(DeferredBlockPreview)
    }

    package let id: PreparedNodeID
    package let sourceRange: MarkdownSourceRange?
    package let content: Content

    private init(id: PreparedNodeID, sourceRange: MarkdownSourceRange?, content: Content) {
        self.id = id
        self.sourceRange = sourceRange
        self.content = content
    }

    package init(_ block: PreparedBlock, configuration: MarkdownConfiguration) {
        id = block.id
        sourceRange = block.sourceRange
        switch block.content {
        case .paragraph(let inline):
            content = .paragraph(.init(inline, configuration: configuration))
        case .heading(let level, let inline):
            content = .heading(level: level, text: .init(inline, configuration: configuration))
        case .code(let code):
            content = .code(code)
        case .mathDisplay(let formula):
            content = .mathDisplay(formula)
        case .thematicBreak:
            content = .thematicBreak
        case .quote(let blocks):
            var children = blocks.map { Self($0, configuration: configuration) }
            if let alert = block.alert, let first = children.first, case .paragraph(let text) = first.content {
                children[0] = Self(id: first.id, sourceRange: first.sourceRange,
                    content: .paragraph(text.titled(alert, replacing: block.alertMarkerCount)))
            }
            content = .quote(children)
        case .list(let list):
            content = .list(.init(list, configuration: configuration))
        case .table(let table):
            content = .table(.init(table, configuration: configuration))
        case .opaque(.html):
            content = .deferred(.init(kind: .rawHTML, text: Self.preview(block, configuration)))
        case .opaque(.custom):
            content = .deferred(.init(kind: .custom, text: Self.preview(block, configuration)))
        case .footnoteDefinition:
            content = .deferred(.init(kind: .footnote, text: Self.preview(block, configuration)))
        }
    }

    // Recursion is bounded by the admitted NR01 AST depth. The original
    // source remains available on the document; no source range slicing.
    package static func preview(_ block: PreparedBlock, _ profile: MarkdownConfiguration) -> String {
        func inline(_ runs: [PreparedInline]) -> String {
            InlineTextProjection(runs, configuration: profile).plainText
        }
        func children(_ blocks: [PreparedBlock]) -> String {
            blocks.map { preview($0, profile) }.joined(separator: "\n\n")
        }
        switch block.content {
        case .paragraph(let runs), .heading(_, let runs):
            return inline(runs)
        case .quote(let blocks):
            return children(blocks)
        case .list(let list):
            return list.items.map { item in
                let label: String
                switch item.checked {
                case true?: label = "[Task: checked]"
                case false?: label = "[Task: unchecked]"
                case nil: label = "[Item]"
                }
                return label + " " + children(item.blocks)
            }.joined(separator: "\n")
        case .table(let table):
            return table.rows.map { row in
                row.cells.map { inline($0.content) }.joined(separator: " | ")
            }.joined(separator: "\n")
        case .code(let code):
            return code.literal
        case .mathDisplay(let formula):
            return formula.fallback
        case .thematicBreak:
            return "—"
        case .opaque(.html(let value)):
            return value
        case .opaque(.custom(let enter, let exit, let hasChildren)):
            return enter + (hasChildren ? "\n[Unsupported child content; original Markdown retained]\n" : "") + exit
        case .footnoteDefinition(let literal, let blocks):
            return "[Footnote: \(literal)]\n" + children(blocks)
        }
    }
}
