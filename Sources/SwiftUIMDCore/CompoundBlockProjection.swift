// SPDX-License-Identifier: Apache-2.0
import SwiftGFM

/// A marker is structural display metadata, not a source token.
package enum ListDisplayMarker: Sendable, Equatable {
    case bullet
    case ordered(number: Int, delimiter: MarkdownListDelimiter)

    package var text: String {
        switch self {
        case .bullet: "•"
        case .ordered(let number, let delimiter):
            String(number) + (delimiter == .period ? "." : ")")
        }
    }
}

package struct ListDisplayItem: Sendable, Identifiable {
    package let id: PreparedNodeID
    package let sourceRange: MarkdownSourceRange?
    package let backendIndex: Int
    package let marker: ListDisplayMarker
    package let checked: Bool?
    package let blocks: [BlockDisplayProjection]
}

package struct ListDisplayProjection: Sendable {
    package let style: MarkdownListStyle
    package let tight: Bool
    package let items: [ListDisplayItem]

    init(_ list: PreparedList, configuration: MarkdownConfiguration) {
        style = list.style
        tight = list.tight
        items = list.items.enumerated().map { offset, item in
            let marker: ListDisplayMarker
            switch list.style {
            case .bullet: marker = .bullet
            case .ordered(let start, let delimiter):
                // Pinned cmark starts are bounded integers, and NR01 bounds
                // the admitted node count. Use ordinal, not backendIndex.
                marker = .ordered(number: start + offset, delimiter: delimiter)
            }
            return .init(id: item.id, sourceRange: item.sourceRange,
                         backendIndex: item.backendIndex, marker: marker,
                         checked: item.checked, blocks: item.blocks.map {
                             BlockDisplayProjection($0, configuration: configuration)
                         })
        }
    }
}

/// Physical column alignment. The native Grid keeps source column order.
package enum TableDisplayAlignment: Sendable, Equatable {
    case none, left, center, right

    init(_ value: MarkdownTableAlignment) {
        switch value {
        case .none: self = .none
        case .left: self = .left
        case .center: self = .center
        case .right: self = .right
        }
    }
}

package struct TableDisplayCell: Sendable, Identifiable {
    package let id: PreparedNodeID
    package let sourceRange: MarkdownSourceRange?
    package let column: Int
    package let alignment: TableDisplayAlignment
    package let content: InlineTextProjection
}

package struct TableDisplayRow: Sendable, Identifiable {
    package let id: PreparedNodeID
    package let sourceRange: MarkdownSourceRange?
    package let isHeader: Bool
    package let cells: [TableDisplayCell]
}

package struct TableDisplayProjection: Sendable {
    package let alignments: [TableDisplayAlignment]
    package let rows: [TableDisplayRow]

    init(_ table: PreparedTable, configuration: MarkdownConfiguration) {
        let columns = table.alignments.map(TableDisplayAlignment.init)
        alignments = columns
        // Preserve the actual backend geometry, including empty cells.
        // No independent Markdown splitting, padding or truncation.
        rows = table.rows.map { row in
            .init(id: row.id, sourceRange: row.sourceRange, isHeader: row.isHeader,
                  cells: row.cells.enumerated().map { index, cell in
                      .init(id: cell.id, sourceRange: cell.sourceRange, column: index,
                            alignment: columns.indices.contains(index) ? columns[index] : .none,
                            content: .init(cell.content, configuration: configuration))
                  })
        }
    }
}
