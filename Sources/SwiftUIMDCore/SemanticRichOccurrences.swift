// SPDX-License-Identifier: Apache-2.0
import Foundation

/// NR09B.7b.2: one actual rich-artifact occurrence of a semantic plan.
/// Typed inline formulas, display formulas and explicitly named fences only;
/// no dollar scanning, synthetic fences or second grammar. NR10.5 R1: the
/// plan's admission table decides which of them are special.
package struct SemanticRichOccurrence: Sendable, Hashable {
    package enum Placement: Sendable, Hashable { case inline, block }

    package let id: PreparedNodeID
    package let source: RichArtifactSource
    package let placement: Placement
    /// Readable fallback and accessibility label: the delimited formula
    /// fallback, or the exact fence literal.
    package let fallback: String
}

/// NR09B.7b.3: one actual image run of a semantic plan. Opaque parsed
/// destination only; no URL, path or resource inference.
package struct SemanticImageOccurrence: Sendable {
    package let id: PreparedNodeID
    /// The containing paragraph, heading or table block.
    package let blockID: PreparedNodeID
    package let reference: PreparedImageReference
    /// The sole unlinked run of a paragraph: eligible for a responsive
    /// standalone image block. Everything else is an inline reservation.
    package let standalone: Bool
}

extension SemanticCompoundCompositionPlan {
    /// Leaf entries in document order: root first, each container's retained
    /// child sequence in place, endnote bodies at the root suffix.
    func forEachLeafInDocumentOrder(_ body: (SemanticCompoundBlockPlan) -> Void) {
        func visit(_ id: SemanticBlockSequenceID) {
            guard let sequence = sequence(id) else { return }
            for entry in sequence.blocks {
                switch entry.content {
                case .quote(_, let child), .endnote(_, let child): visit(child)
                case .list(_, let items): items.forEach(visit)
                case .leaf: body(entry)
                }
            }
        }
        visit(root)
    }

    /// The caller applies its own request budget.
    package var richOccurrences: [SemanticRichOccurrence] {
        var result: [SemanticRichOccurrence] = []
        func inline(_ projection: InlineTextProjection) {
            for run in projection.runs {
                guard let source = run.richSource(admission: admission), let formula = run.formula else { continue }
                result.append(.init(id: run.id, source: source, placement: .inline,
                    fallback: formula.fallback))
            }
        }
        forEachLeafInDocumentOrder { entry in
            switch entry.block.content {
            case .paragraph(let text), .heading(_, let text):
                inline(text)
            case .table(let table):
                for row in table.rows { for cell in row.cells { inline(cell.content) } }
            case .mathDisplay(let formula):
                if let kind = admission.kind(for: .typedDisplayFormula) {
                    result.append(.init(id: entry.id, source: .init(kind: kind,
                        source: formula.literal), placement: .block, fallback: formula.fallback))
                }
            case .code(let code):
                if let source = RichArtifactSource(code: code, admission: admission) {
                    result.append(.init(id: entry.id, source: source, placement: .block,
                        fallback: code.literal))
                }
            case .thematicBreak, .quote, .list, .deferred:
                break
            }
        }
        return result
    }

    /// Image runs in document order. The caller applies its own budget.
    package var imageOccurrences: [SemanticImageOccurrence] {
        var result: [SemanticImageOccurrence] = []
        func inline(_ projection: InlineTextProjection, block: PreparedNodeID, paragraph: Bool) {
            for run in projection.runs {
                guard run.role == .imageFallback, let reference = run.image else { continue }
                result.append(.init(id: run.id, blockID: block, reference: reference,
                    standalone: paragraph && projection.runs.count == 1 && run.link == nil))
            }
        }
        forEachLeafInDocumentOrder { entry in
            switch entry.block.content {
            case .paragraph(let text): inline(text, block: entry.id, paragraph: true)
            case .heading(_, let text): inline(text, block: entry.id, paragraph: false)
            case .table(let table):
                for row in table.rows {
                    for cell in row.cells { inline(cell.content, block: entry.id, paragraph: false) }
                }
            default: break
            }
        }
        return result
    }
}

/// 0.2.0 (P0-7): the style inputs of one occurrence's artwork.
package struct SemanticArtworkStyle: Sendable, Hashable {
    /// The occurrence role's resolved text size in points (1 to 128).
    package let pointSize: Double
    /// The occurrence role's resolved foreground in the plan's colour mode.
    package let ink: SemanticStyleContract.ResolvedThemeColor?
}

extension SemanticCompoundCompositionPlan {
    /// 0.2.0 (P0-7): size and ink come from the style snapshot: the
    /// occurrence's role (`math.inline`, `math.display`, the containing
    /// heading, …) with reader adjustments, falling back to body text.
    /// Never a per-view or appearance-only choice.
    package func artworkStyle(for id: PreparedNodeID) -> SemanticArtworkStyle {
        let body: [SemanticStyleContract.DocumentStyleRole] = [.body, .paragraph]
        let path = context.rolePath(for: id)
        let size = path.flatMap { SemanticTypographyProjection.resolve(selection: selection, rolePath: $0) }?
            .logicalFontPixels
            ?? SemanticTypographyProjection.resolve(selection: selection, rolePath: body)?.logicalFontPixels
            ?? 18
        let ink = path.flatMap { SemanticPaintProjection.foreground(selection: selection, rolePath: $0) }?.color
            ?? SemanticPaintProjection.foreground(selection: selection, rolePath: body)?.color
        return .init(pointSize: min(max(size, 1), 128), ink: ink)
    }
}
