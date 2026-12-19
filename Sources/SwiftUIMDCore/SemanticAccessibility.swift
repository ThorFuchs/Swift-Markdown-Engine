// SPDX-License-Identifier: Apache-2.0
import Foundation

/// NR09C.2: block-level accessibility semantics derived from the typed plan
/// at preparation. Never inferred from paint, geometry or rendered glyphs.
package enum SemanticBlockAccessibility: Sendable, Hashable {
    /// ATX/setext heading level 1...6.
    case heading(level: Int)
    /// A list container; task counts only for actual GFM task items.
    case list(ordered: Bool, items: Int, checkedTasks: Int, uncheckedTasks: Int)
    /// Backend table geometry: rows include header rows.
    case table(rows: Int, columns: Int, headerRows: Int)
    /// A display formula with its exact source literal (spoken trimmed).
    case displayFormula(source: String)
}

/// NR09C.2: inline accessibility of attachment-capable runs.
package enum SemanticInlineAccessibility: Sendable, Hashable {
    case formula(source: String)
    /// Alt text; empty when the author gave none (announced as "Image").
    case image(alt: String)
}

/// NR09C.4: position of an actual table cell, derived from the typed table.
/// `row` counts header rows; both are 1-based. `columnHeader` is the plain
/// text of the column's first header cell, for body cells only.
package struct SemanticTableCellAccessibility: Sendable, Hashable {
    package let row: Int
    package let column: Int
    package let isHeader: Bool
    package let columnHeader: String?

    package init(row: Int, column: Int, isHeader: Bool, columnHeader: String?) {
        self.row = row
        self.column = column
        self.isHeader = isHeader
        self.columnHeader = columnHeader
    }
}

extension TableDisplayProjection {
    /// Spoken header names are bounded; the cell text itself is unchanged.
    package static let maximumSpokenHeaderLength = 120

    /// Every actual cell keyed by its id (NR09C.4).
    package var cellAccessibility: [PreparedNodeID: SemanticTableCellAccessibility] {
        let headerRow = rows.first(where: \.isHeader)
        var headers: [Int: String] = [:]
        for cell in headerRow?.cells ?? [] {
            let name = cell.content.plainText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty { headers[cell.column] = String(name.prefix(Self.maximumSpokenHeaderLength)) }
        }
        var result: [PreparedNodeID: SemanticTableCellAccessibility] = [:]
        for (rowIndex, row) in rows.enumerated() {
            for cell in row.cells {
                result[cell.id] = .init(row: rowIndex + 1, column: cell.column + 1,
                    isHeader: row.isHeader, columnHeader: row.isHeader ? nil : headers[cell.column])
            }
        }
        return result
    }
}

/// English spoken strings: the established API, delegating to
/// `SemanticAccessibilityStrings.english` (NR09C.3b localizes).
package enum SemanticAccessibilityText {
    package static func describe(_ value: SemanticBlockAccessibility) -> String? {
        SemanticAccessibilityStrings.english.describe(value)
    }

    package static func describe(_ value: SemanticInlineAccessibility) -> String {
        SemanticAccessibilityStrings.english.describe(value)
    }

    /// Name of the accessibility action that activates an admitted link.
    package static func linkAction(_ text: String) -> String {
        SemanticAccessibilityStrings.english.linkAction(text)
    }

    /// NR09C.3: backlink from endnote `number` to its `ordinal`-th reference.
    package static func backlink(number: Int, ordinal: Int, of count: Int) -> String {
        SemanticAccessibilityStrings.english.backlink(number: number, ordinal: ordinal, of: count)
    }
}

extension SemanticCompoundCompositionPlan {
    /// Every entry in document order, containers before their children.
    private func forEachEntryInDocumentOrder(_ body: (SemanticCompoundBlockPlan) -> Void) {
        func visit(_ id: SemanticBlockSequenceID) {
            guard let sequence = sequence(id) else { return }
            for entry in sequence.blocks {
                body(entry)
                switch entry.content {
                case .quote(_, let child), .endnote(_, let child): visit(child)
                case .list(_, let items): items.forEach(visit)
                case .leaf: break
                }
            }
        }
        visit(root)
    }

    /// Every block with block-level semantics, keyed by block id.
    package var blockAccessibility: [PreparedNodeID: SemanticBlockAccessibility] {
        var result: [PreparedNodeID: SemanticBlockAccessibility] = [:]
        forEachEntryInDocumentOrder { entry in
            switch entry.block.content {
            case .heading(let level, _):
                result[entry.id] = .heading(level: level)
            case .list(let list):
                let ordered: Bool
                switch list.style {
                case .bullet: ordered = false
                case .ordered: ordered = true
                }
                result[entry.id] = .list(ordered: ordered, items: list.items.count,
                    checkedTasks: list.items.filter { $0.checked == true }.count,
                    uncheckedTasks: list.items.filter { $0.checked == false }.count)
            case .table(let table):
                result[entry.id] = .table(rows: table.rows.count,
                    columns: table.rows.map(\.cells.count).max() ?? table.alignments.count,
                    headerRows: table.rows.filter(\.isHeader).count)
            case .mathDisplay(let formula):
                result[entry.id] = .displayFormula(source: formula.literal)
            default:
                break
            }
        }
        return result
    }

    /// Inline formula and image runs, keyed by run id.
    package var inlineAccessibility: [PreparedNodeID: SemanticInlineAccessibility] {
        var result: [PreparedNodeID: SemanticInlineAccessibility] = [:]
        func inline(_ projection: InlineTextProjection) {
            for run in projection.runs {
                if run.role == .mathInline, let formula = run.formula {
                    result[run.id] = .formula(source: formula.literal)
                } else if run.role == .imageFallback, let image = run.image {
                    result[run.id] = .image(alt: image.altText)
                }
            }
        }
        forEachLeafInDocumentOrder { entry in
            switch entry.block.content {
            case .paragraph(let text), .heading(_, let text): inline(text)
            case .table(let table):
                for row in table.rows { for cell in row.cells { inline(cell.content) } }
            default: break
            }
        }
        return result
    }
}
