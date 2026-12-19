// SPDX-License-Identifier: Apache-2.0
import Foundation

/// NR09C.3: one displayed reference to an endnote: the actual reference run
/// and the block that contains it (the scroll anchor of a backlink).
package struct SemanticEndnoteReferenceSite: Sendable, Hashable {
    package let runID: PreparedNodeID
    package let blockID: PreparedNodeID
    /// 1-based position among the references to the same note.
    package let ordinal: Int
}

/// NR09C.3: navigation facts of one validated endnote. Derived from the
/// pinned producer's endnote index only; never from labels or source text.
package struct SemanticEndnoteTarget: Sendable, Hashable {
    package let number: Int
    /// The endnote block in the root suffix (the scroll anchor of a jump).
    package let definitionBlockID: PreparedNodeID
    package let references: [SemanticEndnoteReferenceSite]
}

extension SemanticCompoundCompositionPlan {
    /// Endnotes in number order with their displayed reference sites.
    /// Empty without a validated endnote index.
    package var endnoteTargets: [SemanticEndnoteTarget] {
        guard let index = context.endnotes, index.revision == revision else { return [] }
        // The containing block of every displayed reference run.
        var blockOf: [PreparedNodeID: PreparedNodeID] = [:]
        func inline(_ projection: InlineTextProjection, block: PreparedNodeID) {
            for run in projection.runs where index.reference(for: run.id) != nil {
                blockOf[run.id] = block
            }
        }
        forEachLeafInDocumentOrder { entry in
            switch entry.block.content {
            case .paragraph(let text), .heading(_, let text): inline(text, block: entry.id)
            case .table(let table):
                for row in table.rows { for cell in row.cells { inline(cell.content, block: entry.id) } }
            default: break
            }
        }
        var result: [SemanticEndnoteTarget] = []
        for note in index.notes {
            var sites: [SemanticEndnoteReferenceSite] = []
            for run in note.referenceIDs {
                // A reference the plan does not display gets no backlink.
                guard let block = blockOf[run] else { continue }
                sites.append(.init(runID: run, blockID: block, ordinal: sites.count + 1))
            }
            result.append(.init(number: note.number, definitionBlockID: note.id, references: sites))
        }
        return result
    }
}
