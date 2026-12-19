// SPDX-License-Identifier: Apache-2.0
import Foundation

package enum SemanticTableWidthRequest: Equatable, Sendable {
    case legacyIntrinsic
    case fillAvailable
    case maximumLogicalPixels(Double)
}

/// Source alignment and occurrence IDs are preserved. Text values
/// refer to the cell context, not to each inline leaf or fallback glyph.
package struct SemanticTableCellGeometry: Equatable, Sendable {
    package let id: PreparedNodeID
    package let column: Int
    package let alignment: TableDisplayAlignment
    package let runIDs: [PreparedNodeID]
    package let typography: SemanticTypographyValue
    package let foreground: SemanticForegroundValue
    package let surface: SemanticSurfacePaint
}

package struct SemanticTableRowGeometry: Equatable, Sendable {
    package let id: PreparedNodeID
    package let isHeader: Bool
    /// One-based body ordinal, independent of header count.
    package let bodyOrdinal: Int?
    package let declaredSurface: SemanticSurfacePaint
    /// Row-local effective paint (even body rows are transparent in v2).
    package let surface: SemanticSurfacePaint
    package let cells: [SemanticTableCellGeometry]
}

/// Local compound layers. Do not turn a row gradient into a separate
/// gradient for each cell. This is not a measured column/row layout.
package struct SemanticTableGeometry: Equatable, Sendable {
    package let blockID: PreparedNodeID
    package let columns: [TableDisplayAlignment]
    package let width: SemanticTableWidthRequest
    package let spacing: SemanticLocalBlockSpacing?
    package let surface: SemanticSurfacePaint
    package let ruleColor: SemanticStyleContract.ResolvedThemeColor
    package let ruleWidth: Double
    package let cellPaddingBlock: Double
    package let cellPaddingInline: Double
    package let rows: [SemanticTableRowGeometry]
}

/// Immediate indexed requests. No measurement, cell fabrication, or
/// surface duplication. Body ordinal advances only for actual body rows.
package enum SemanticTableProjection {
    private typealias C = SemanticStyleContract
    private typealias Role = C.DocumentStyleRole

    package static func prepare(_ block: BlockDisplayProjection,
        context: SemanticRoleContextIndex, selection: SemanticStyleSelection) -> SemanticTableGeometry? {
        guard case .table(let table) = block.content,
              let path = context.rolePath(for: block.id), path.last == .table else { return nil }

        let modern = selection.snapshot.theme.profile == .markdownV2
        let mode = selection.resolvedMode
        let width: SemanticTableWidthRequest
        let spacing: SemanticLocalBlockSpacing?
        if modern {
            guard let style = mode.style(for: .table),
                  let local = SemanticGeometryProjection.blockSpacing(selection: selection, role: .table)
            else { return nil }
            if let measure = style.layout.measure {
                let length = measure.value * (measure.unit == .rem ? C.rootFontPixels : 1)
                guard length.isFinite, length > 0 else { return nil }
                width = .maximumLogicalPixels(length)
            } else {
                width = .fillAvailable
            }
            spacing = local
        } else {
            width = .legacyIntrinsic
            spacing = nil
        }

        var bodyCount = 0
        var rows: [SemanticTableRowGeometry] = []
        rows.reserveCapacity(table.rows.count)
        for row in table.rows {
            let rowRole: Role = row.isHeader ? .tableHeaderRow : .tableBodyRow
            let rowPath = path + [rowRole]
            guard context.rolePath(for: row.id) == rowPath else { return nil }
            let ordinal: Int?
            if row.isHeader { ordinal = nil }
            else { bodyCount += 1; ordinal = bodyCount }
            let declared = SemanticPaintProjection.surface(selection: selection, role: rowRole)
            let effective: SemanticSurfacePaint
            if modern, let ordinal, ordinal % 2 == 0 {
                effective = .transparent
            } else {
                effective = declared
            }
            var cells: [SemanticTableCellGeometry] = []
            cells.reserveCapacity(row.cells.count)
            for cell in row.cells {
                let role: Role = row.isHeader ? .tableHeader : .tableBodyCell
                let cellPath = rowPath + [role]
                guard context.rolePath(for: cell.id) == cellPath,
                      let typography = SemanticTypographyProjection.resolve(selection: selection, rolePath: cellPath),
                      let foreground = SemanticPaintProjection.foreground(selection: selection, rolePath: cellPath)
                else { return nil }
                for run in cell.content.runs {
                    guard context.rolePath(for: run.id) == cellPath + run.semanticRolePath else { return nil }
                }
                cells.append(.init(id: cell.id, column: cell.column, alignment: cell.alignment,
                    runIDs: cell.content.runs.map(\.id), typography: typography, foreground: foreground,
                    surface: SemanticPaintProjection.surface(selection: selection, role: role)))
            }
            rows.append(.init(id: row.id, isHeader: row.isHeader, bodyOrdinal: ordinal,
                declaredSurface: declared, surface: effective, cells: cells))
        }
        return .init(blockID: block.id, columns: table.alignments, width: width, spacing: spacing,
            surface: SemanticPaintProjection.surface(selection: selection, role: .table),
            ruleColor: mode.rule, ruleWidth: 1, cellPaddingBlock: 8, cellPaddingInline: 9.6,
            rows: rows)
    }
}
