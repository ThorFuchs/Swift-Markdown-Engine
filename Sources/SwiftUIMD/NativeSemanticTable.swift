// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftUI
import SwiftUIMDCore
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

package struct NativeSemanticTableCellPreparation: Identifiable {
    package let geometry: SemanticTableCellGeometry
    package var id: PreparedNodeID { geometry.id }
    package let paint: NativeSemanticPaintPreparation
    package let widthPoints: Double
    package let measuredHeightPoints: Double
    /// NR09C.4: typed position and column header, prepared with the cell.
    package let accessibility: SemanticTableCellAccessibility?
    /// NR09E: the cell role's line box (line height and half-leading).
    package let lineBox: NativeSemanticLineBox?
    fileprivate let surfaceView: NativeSemanticSurfaceView
}

package struct NativeSemanticTableRowPreparation: Identifiable {
    package let geometry: SemanticTableRowGeometry
    package var id: PreparedNodeID { geometry.id }
    package let originY: Double
    package let heightPoints: Double
    package let cells: [NativeSemanticTableCellPreparation]
    fileprivate let surfaceView: NativeSemanticSurfaceView
}

/// One prepared native v2 table at a host-supplied usable width.
/// The content may be wider than its viewport; the two are distinct.
package struct NativeSemanticTablePreparation {
    package let geometry: SemanticTableGeometry
    package let selection: SemanticStyleSelection
    package let revision: UUID
    package let tracks: SemanticTableTrackLayout
    package let contentHeightPoints: Double
    package let rows: [NativeSemanticTableRowPreparation]
    fileprivate let surfaceView: NativeSemanticSurfaceView
}

@MainActor
package enum NativeSemanticTableRenderer {
    /// Bound the two native measurements per actual cell and the aggregate
    /// logical extents. Refusal leaves the host's fallback available.
    package static let maximumCells = 4096

    private struct CellDraft {
        let geometry: SemanticTableCellGeometry
        let paint: NativeSemanticPaintPreparation
        let surface: NativeSemanticSurfaceView
        let lineBox: NativeSemanticLineBox?
    }


    /// Explicit typed cell bindings, no new parsing or resource access.
    package static func prepare(_ block: BlockDisplayProjection,
        context: SemanticRoleContextIndex, selection: SemanticStyleSelection,
        availableWidth: Double, style: NativeInlineStyle = .init(),
        attachments: [PreparedNodeID: NativeInlineAttachment] = [:]) throws
        -> NativeSemanticTablePreparation? {
        guard block.id.revision == context.revision,
              selection.snapshot.theme.profile == .markdownV2,
              availableWidth.isFinite, availableWidth > 0,
              availableWidth <= SemanticTableTrackLayout.maximumExtent,
              case .table(let raw) = block.content,
              !raw.rows.isEmpty,
              let geometry = SemanticTableProjection.prepare(block, context: context, selection: selection),
              let tableSurface = NativeSemanticSurfaceRenderer.prepare(geometry.surface) else { return nil }

        let columns = geometry.columns.count
        guard columns > 0, columns <= SemanticTableTrackLayout.maximumColumns,
              raw.rows.count <= maximumCells / columns,
              raw.rows.count == geometry.rows.count else { return nil }
        let cellAccessibility = raw.cellAccessibility
        var runIDs = Set<PreparedNodeID>()
        for (row, resolved) in zip(raw.rows, geometry.rows) {
            guard row.id == resolved.id, row.cells.count == columns,
                  resolved.cells.count == columns else { return nil }
            for (index, cell) in row.cells.enumerated() {
                let target = resolved.cells[index]
                guard cell.id == target.id, cell.column == index,
                      target.column == index, cell.alignment == geometry.columns[index],
                      target.runIDs == cell.content.runs.map(\.id) else { return nil }
                for id in target.runIDs {
                    guard id.revision == context.revision, runIDs.insert(id).inserted else { return nil }
                }
            }
        }
        for id in attachments.keys where !runIDs.contains(id) {
            throw InlineAttachmentBindingError.unknownOccurrence(id)
        }

        let padX = 2 * geometry.cellPaddingInline
        let padY = 2 * geometry.cellPaddingBlock
        let extent = SemanticTableTrackLayout.maximumExtent
        guard padX.isFinite, padX >= 0, padY.isFinite, padY >= 0 else { return nil }

        var preferred = Array(repeating: 32.0, count: columns)
        var minimum = preferred
        var drafts: [[CellDraft]] = []
        var lineBoxes: [[SemanticStyleContract.DocumentStyleRole]: NativeSemanticLineBox?] = [:]
        var rowSurfaces: [NativeSemanticSurfaceView] = []
        drafts.reserveCapacity(raw.rows.count)
        rowSurfaces.reserveCapacity(raw.rows.count)
        for (row, resolved) in zip(raw.rows, geometry.rows) {
            guard let rowSurface = NativeSemanticSurfaceRenderer.prepare(resolved.surface) else { return nil }
            rowSurfaces.append(rowSurface)
            var cells: [CellDraft] = []
            cells.reserveCapacity(columns)
            for (index, cell) in row.cells.enumerated() {
                let target = resolved.cells[index]
                var local: [PreparedNodeID: NativeInlineAttachment] = [:]
                for id in target.runIDs {
                    if let explicit = attachments[id] { local[id] = explicit }
                }
                guard let paint = try NativeSemanticPaintRenderer.prepare(cell.content,
                    context: context, selection: selection, style: style, attachments: local),
                    let surface = NativeSemanticSurfaceRenderer.prepare(target.surface),
                    let measured = measureIntrinsic(paint.text) else { return nil }
                let widestArt = local.values.map { $0.metrics.width }.max() ?? 0
                let low = max(32, widestArt + padX, padX + 1)
                let high = max(low, measured.width + padX)
                guard high.isFinite, high <= extent else { return nil }
                minimum[index] = max(minimum[index], low)
                preferred[index] = max(preferred[index], high)
                let path = context.rolePath(for: target.id) ?? []
                if lineBoxes[path] == nil { lineBoxes[path] = .some(NativeSemanticVerticalRenderer.lineBox(selection: selection, rolePath: path)) }
                cells.append(.init(geometry: target, paint: paint, surface: surface,
                    lineBox: lineBoxes[path] ?? nil))
            }
            drafts.append(cells)
        }

        guard let tracks = SemanticTableTrackLayout.resolve(width: geometry.width,
            availableWidth: availableWidth, preferredColumnWidths: preferred,
            minimumColumnWidths: minimum, ruleWidth: geometry.ruleWidth) else { return nil }

        var rows: [NativeSemanticTableRowPreparation] = []
        rows.reserveCapacity(drafts.count)
        var y = tracks.ruleWidth
        for (rowIndex, cells) in drafts.enumerated() {
            var prepared: [NativeSemanticTableCellPreparation] = []
            prepared.reserveCapacity(columns)
            var rowHeight = padY
            for (column, cell) in cells.enumerated() {
                let width = tracks.columnWidths[column]
                let usable = width - padX
                guard usable > 0,
                      let measured = measureWrapped(cell.paint.text, width: usable,
                        alignment: cell.geometry.alignment, lineBox: cell.lineBox),
                      measured.width <= usable + 1 else { return nil }
                let height = measured.height
                rowHeight = max(rowHeight, height + padY)
                prepared.append(.init(geometry: cell.geometry, paint: cell.paint,
                    widthPoints: width, measuredHeightPoints: height,
                    accessibility: cellAccessibility[cell.geometry.id],
                    lineBox: cell.lineBox, surfaceView: cell.surface))
            }
            guard rowHeight.isFinite, rowHeight > 0,
                  y + rowHeight + tracks.ruleWidth <= extent else { return nil }
            rows.append(.init(geometry: geometry.rows[rowIndex], originY: y,
                heightPoints: rowHeight, cells: prepared, surfaceView: rowSurfaces[rowIndex]))
            y += rowHeight + tracks.ruleWidth
        }
        return .init(geometry: geometry, selection: selection, revision: context.revision,
            tracks: tracks, contentHeightPoints: y, rows: rows, surfaceView: tableSurface)
    }

    private static func measureIntrinsic(_ text: NativeInlineText) -> (width: Double, height: Double)? {
        measure(MarkdownInlineView(content: text)
            .fixedSize().environment(\.layoutDirection, .leftToRight),
            proposedWidth: SemanticTableTrackLayout.maximumExtent)
    }

    private static func measureWrapped(_ text: NativeInlineText, width: Double,
        alignment: TableDisplayAlignment, lineBox: NativeSemanticLineBox?) -> (width: Double, height: Double)? {
        measure(NativeSemanticTableCellText(text: text, width: width, alignment: alignment, lineBox: lineBox)
            .environment(\.layoutDirection, .leftToRight), proposedWidth: width)
    }

    private static func measure<V: View>(_ view: V, proposedWidth: Double) -> (width: Double, height: Double)? {
        #if os(macOS)
        let host = NSHostingView(rootView: view)
        let size = host.fittingSize
        #elseif os(iOS)
        let host = UIHostingController(rootView: view)
        let size = host.sizeThatFits(in: CGSize(width: CGFloat(proposedWidth),
            height: CGFloat(SemanticTableTrackLayout.maximumExtent)))
        #else
        return nil
        #endif
        #if os(macOS) || os(iOS)
        let width = Double(size.width), height = Double(size.height)
        let maximum = SemanticTableTrackLayout.maximumExtent
        guard width.isFinite, height.isFinite, width >= 0, height >= 0,
              width <= maximum, height <= maximum else { return nil }
        return (width, height)
        #endif
    }
}

/// NR09C.4: the cell is one element; its position is read after its text.
private struct NativeSemanticTableCellAccessibilityModifier: ViewModifier {
    let value: SemanticTableCellAccessibility?
    @Environment(\.nativeSemanticStrings) private var strings

    func body(content: Content) -> some View {
        if let value {
            content
                .accessibilityElement(children: .combine)
                .accessibilityValue(Text(verbatim: strings.describe(value)))
        } else {
            content
        }
    }
}

private struct NativeSemanticTableCellText: View {
    let text: NativeInlineText
    let width: Double
    let alignment: TableDisplayAlignment
    var lineBox: NativeSemanticLineBox? = nil
    /// Nil while a cell is only measured.
    var containerID: PreparedNodeID? = nil

    var body: some View {
        MarkdownInlineView(content: text, containerID: containerID)
            .lineSpacing(CGFloat(lineBox?.lineSpacingPoints ?? 0))
            .multilineTextAlignment(alignment.nativeTableTextAlignment)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, CGFloat(lineBox?.halfLeadingPoints ?? 0))
            .frame(width: CGFloat(width), alignment: alignment.nativeTableFrameAlignment)
    }
}

private extension TableDisplayAlignment {
    var nativeTableTextAlignment: TextAlignment {
        switch self {
        case .none, .left: .leading
        case .center: .center
        case .right: .trailing
        }
    }

    var nativeTableFrameAlignment: Alignment {
        switch self {
        case .none, .left: .topLeading
        case .center: .top
        case .right: .topTrailing
        }
    }
}

/// The complete table content, not the scroll viewport. Allows a host
/// to inspect/offscreen-render the full content without a scroll surface.
@MainActor
package struct NativeSemanticTableContentView: View {
    package let preparation: NativeSemanticTablePreparation
    @Environment(\.nativeSelectionFlow) private var flow
    package init(preparation: NativeSemanticTablePreparation) {
        self.preparation = preparation
    }

    private var rule: CGFloat { CGFloat(preparation.tracks.ruleWidth) }
    private var ruleColor: Color {
        let rgb = preparation.geometry.ruleColor.rgb
        return Color(.sRGB, red: Double((rgb >> 16) & 255) / 255,
            green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
    }

    package var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(preparation.rows) { row in
                if row.id != preparation.rows.first?.id {
                    Rectangle().fill(ruleColor).frame(height: rule)
                }
                HStack(alignment: .top, spacing: 0) {
                    ForEach(row.cells) { cell in
                        NativeSemanticTableCellText(text: cell.paint.text,
                            width: cell.widthPoints - 2 * preparation.geometry.cellPaddingInline,
                            alignment: cell.geometry.alignment, lineBox: cell.lineBox, containerID: cell.id)
                            .padding(.horizontal, CGFloat(preparation.geometry.cellPaddingInline))
                            .padding(.vertical, CGFloat(preparation.geometry.cellPaddingBlock))
                            .frame(width: CGFloat(cell.widthPoints), height: CGFloat(row.heightPoints),
                                alignment: cell.geometry.alignment.nativeTableFrameAlignment)
                            .background(cell.surfaceView)
                            .modifier(NativeSemanticTableCellAccessibilityModifier(value: cell.accessibility))
                            .accessibilityAddTraits(row.geometry.isHeader ? .isHeader : [])
                    }
                }
                .frame(width: CGFloat(preparation.tracks.contentWidth) - 2 * rule,
                    height: CGFloat(row.heightPoints), alignment: .topLeading)
                .background(row.surfaceView)
                .environment(\.nativeSelectionFlow, flow.entering(row: row.id, of: preparation.geometry.blockID))
            }
        }
        .padding(rule)
        .frame(width: CGFloat(preparation.tracks.contentWidth),
            height: CGFloat(preparation.contentHeightPoints), alignment: .topLeading)
        .background(preparation.surfaceView)
        .overlay(Rectangle().strokeBorder(ruleColor, lineWidth: rule))
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: .contain)
    }
}

/// Owns the table viewport and local outer spacing, not sibling collapse.
@MainActor
package struct NativeSemanticTableView: View {
    package let preparation: NativeSemanticTablePreparation
    package init(preparation: NativeSemanticTablePreparation) {
        self.preparation = preparation
    }
    package var body: some View {
        Group {
            if preparation.tracks.requiresHorizontalScroll {
                ScrollView(.horizontal) {
                    NativeSemanticTableContentView(preparation: preparation)
                        .environment(\.nativeSelectionScrolls, true)
                }
            } else {
                NativeSemanticTableContentView(preparation: preparation)
            }
        }
        .frame(width: CGFloat(preparation.tracks.viewportWidth), alignment: .leading)
        .padding(.top, CGFloat(preparation.geometry.spacing?.before ?? 0))
        .padding(.bottom, CGFloat(preparation.geometry.spacing?.after ?? 0))
        .environment(\.layoutDirection, .leftToRight)
    }
}
