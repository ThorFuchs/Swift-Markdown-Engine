// SPDX-License-Identifier: Apache-2.0
import Foundation

/// A direct block entry, not a second parsed tree or an editor anchor.
/// Leaves retain the exact prepared projection for subsequent native
/// preparation; compound geometry is resolved from the original role path.
package struct SemanticCompoundBlockPlan: Identifiable, Sendable {
    package enum Content: Sendable {
        case leaf
        case quote(SemanticQuoteGeometry, sequence: SemanticBlockSequenceID)
        case list(SemanticListGeometry, itemSequences: [SemanticBlockSequenceID])
        /// Actual root-suffix footnote definition with its validated
        /// pinned-producer number and retained body sequence.
        case endnote(number: Int, sequence: SemanticBlockSequenceID)
    }

    package let block: BlockDisplayProjection
    package var id: PreparedNodeID { block.id }
    package let rolePath: [SemanticStyleContract.DocumentStyleRole]
    package let content: Content
}

/// One immediate sequence; nested blocks stay atomic at this level.
/// Local before/after spacing belongs to the individual block renderer.
/// No second inter-block gap or implicit margin collapse is introduced here.
package struct SemanticCompoundSequencePlan: Sendable {
    package let id: SemanticBlockSequenceID
    package let parent: SemanticBlockSequenceID?
    package let containerBlockID: PreparedNodeID?
    package let breadcrumbs: [SemanticBlockSequenceID]
    package let blocks: [SemanticCompoundBlockPlan]
}

/// A snapshot-local, read-only composition plan shared by the root and
/// focused sequence readers. Native layout/attachment preparation is a
/// separate phase. Endnote bodies are admitted only for a validated endnote index.
package struct SemanticCompoundCompositionPlan: Sendable {
    package let revision: UUID
    package let root: SemanticBlockSequenceID
    package let selection: SemanticStyleSelection
    package let context: SemanticRoleContextIndex
    private let sequences: [SemanticBlockSequenceID: SemanticCompoundSequencePlan]

    package func sequence(_ id: SemanticBlockSequenceID) -> SemanticCompoundSequencePlan? {
        sequences[id]
    }

    /// NR10.5 R1: the special-content admission this plan was prepared with.
    package var admission: SpecialContentAdmission { context.admission }

    package static func prepare(_ display: PreparedDisplayDocument,
        selection: SemanticStyleSelection, admission: SpecialContentAdmission = .standard) -> Self? {
        guard let index = SemanticBlockSequenceIndex.prepare(display) else { return nil }
        let context = SemanticRoleContextIndex(display, admission: admission)
        var pending: [(id: SemanticBlockSequenceID, parent: SemanticBlockSequenceID?, container: PreparedNodeID?)] =
            [(index.root, nil, nil)]
        var sequences: [SemanticBlockSequenceID: SemanticCompoundSequencePlan] = [:]
        var seenBlocks = Set<PreparedNodeID>()
        while let request = pending.popLast() {
            guard sequences[request.id] == nil,
                  let sequence = index.sequence(request.id),
                  sequence.parent == request.parent,
                  sequence.containerBlockID == request.container,
                  let breadcrumbs = index.breadcrumbs(to: request.id) else { return nil }
            var entries: [SemanticCompoundBlockPlan] = []
            entries.reserveCapacity(sequence.blocks.count)
            for block in sequence.blocks {
                guard block.id.revision == display.revision,
                      seenBlocks.insert(block.id).inserted,
                      index.containingSequence(for: block.id) == sequence.id,
                      let path = context.rolePath(for: block.id) else { return nil }
                let content: SemanticCompoundBlockPlan.Content
                switch block.content {
                case .quote(let children):
                    let childID = SemanticBlockSequenceID.quote(block.id)
                    guard index.childSequences(for: block.id) == [childID],
                          let child = index.sequence(childID),
                          child.blocks.map(\.id) == children.map(\.id),
                          let geometry = SemanticCompoundGeometry.quote(block, context: context, selection: selection)
                    else { return nil }
                    content = .quote(geometry, sequence: childID)
                    pending.append((childID, sequence.id, block.id))
                case .list(let list):
                    let itemIDs = list.items.map { SemanticBlockSequenceID.listItem($0.id) }
                    guard index.childSequences(for: block.id) == itemIDs,
                          let geometry = SemanticCompoundGeometry.list(block, context: context, selection: selection),
                          geometry.items.map(\.id) == list.items.map(\.id) else { return nil }
                    for (item, childID) in zip(list.items, itemIDs) {
                        guard item.id.revision == display.revision,
                              let child = index.sequence(childID),
                              child.blocks.map(\.id) == item.blocks.map(\.id) else { return nil }
                        pending.append((childID, sequence.id, block.id))
                    }
                    content = .list(geometry, itemSequences: itemIDs)
                case .deferred(let preview) where preview.kind == .footnote:
                    // Only a validated root-suffix definition with the
                    // exact retained body; otherwise the visible deferred
                    // leaf is preserved exactly.
                    let childID = SemanticBlockSequenceID.footnote(block.id)
                    if sequence.id == index.root,
                       let note = context.endnotes?.notes.first(where: { $0.id == block.id }),
                       index.childSequences(for: block.id) == [childID],
                       let child = index.sequence(childID),
                       child.blocks.map(\.id) == note.blocks.map(\.id) {
                        content = .endnote(number: note.number, sequence: childID)
                        pending.append((childID, sequence.id, block.id))
                    } else {
                        content = .leaf
                    }
                default:
                    content = .leaf
                }
                entries.append(.init(block: block, rolePath: path, content: content))
            }
            sequences[sequence.id] = .init(id: sequence.id, parent: sequence.parent,
                containerBlockID: sequence.containerBlockID, breadcrumbs: breadcrumbs, blocks: entries)
        }
        return .init(revision: display.revision, root: index.root, selection: selection,
            context: context, sequences: sequences)
    }
}
