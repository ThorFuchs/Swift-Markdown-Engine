// SPDX-License-Identifier: Apache-2.0
import Foundation

/// A snapshot-local structural location, never a persistent editor anchor.
/// A list has item sequences; it is not flattened into its parent's sequence.
package enum SemanticBlockSequenceID: Hashable, Sendable {
    case document(UUID)
    case quote(PreparedNodeID)
    case listItem(PreparedNodeID)
    case footnote(PreparedNodeID)
}

package struct SemanticBlockSequence: Sendable {
    package let id: SemanticBlockSequenceID
    package let parent: SemanticBlockSequenceID?
    /// Quote/list/footnote block in the parent's sequence; nil for the root.
    package let containerBlockID: PreparedNodeID?
    package let blocks: [BlockDisplayProjection]
}

/// Read-only navigation of existing prepared blocks. No new parse, UI state,
/// edit authority, stable cross-revision anchors, or implicit expansion.
package struct SemanticBlockSequenceIndex: Sendable {
    package let revision: UUID
    package let root: SemanticBlockSequenceID
    private let sequences: [SemanticBlockSequenceID: SemanticBlockSequence]
    private let children: [PreparedNodeID: [SemanticBlockSequenceID]]
    private let containing: [PreparedNodeID: SemanticBlockSequenceID]

    package func sequence(_ id: SemanticBlockSequenceID) -> SemanticBlockSequence? { sequences[id] }
    package func childSequences(for blockID: PreparedNodeID) -> [SemanticBlockSequenceID] {
        children[blockID] ?? []
    }
    package func containingSequence(for blockID: PreparedNodeID) -> SemanticBlockSequenceID? {
        containing[blockID]
    }
    package func breadcrumbs(to id: SemanticBlockSequenceID) -> [SemanticBlockSequenceID]? {
        var path: [SemanticBlockSequenceID] = []
        var visited = Set<SemanticBlockSequenceID>()
        var current: SemanticBlockSequenceID? = id
        while let key = current {
            guard visited.insert(key).inserted, let sequence = sequences[key] else { return nil }
            path.append(key)
            current = sequence.parent
        }
        guard path.last == root else { return nil }
        return Array(path.reversed())
    }

    /// Preserve the direct block sequence at every actual container.
    /// Recursion is bounded by the admitted preparation depth, not UI zoom.
    package static func prepare(_ display: PreparedDisplayDocument) -> Self? {
        let root = SemanticBlockSequenceID.document(display.revision)
        var sequences: [SemanticBlockSequenceID: SemanticBlockSequence] = [:]
        var children: [PreparedNodeID: [SemanticBlockSequenceID]] = [:]
        var containing: [PreparedNodeID: SemanticBlockSequenceID] = [:]
        var definitions: [PreparedNodeID: [PreparedBlock]] = [:]
        for block in display.document.blocks {
            if case .footnoteDefinition(_, let blocks) = block.content {
                guard definitions.updateValue(blocks, forKey: block.id) == nil else { return nil }
            }
        }

        func add(_ id: SemanticBlockSequenceID, parent: SemanticBlockSequenceID?,
                 container: PreparedNodeID?, blocks: [BlockDisplayProjection]) -> Bool {
            guard sequences[id] == nil else { return false }
            sequences[id] = .init(id: id, parent: parent, containerBlockID: container, blocks: blocks)
            for block in blocks {
                guard block.id.revision == display.revision,
                      containing.updateValue(id, forKey: block.id) == nil else { return false }
                switch block.content {
                case .quote(let nested):
                    let key = SemanticBlockSequenceID.quote(block.id)
                    children[block.id] = [key]
                    guard add(key, parent: id, container: block.id, blocks: nested) else { return false }
                case .list(let list):
                    var keys: [SemanticBlockSequenceID] = []
                    for item in list.items {
                        guard item.id.revision == display.revision else { return false }
                        let key = SemanticBlockSequenceID.listItem(item.id)
                        keys.append(key)
                        guard add(key, parent: id, container: block.id, blocks: item.blocks) else { return false }
                    }
                    children[block.id] = keys
                case .deferred(let preview) where preview.kind == .footnote:
                    guard let raw = definitions[block.id] else { return false }
                    let key = SemanticBlockSequenceID.footnote(block.id)
                    children[block.id] = [key]
                    let nested = raw.map { BlockDisplayProjection($0, configuration: display.document.configuration) }
                    guard add(key, parent: id, container: block.id, blocks: nested) else { return false }
                default:
                    // Tables are atomic at block level; cell inlines do
                    // not become synthetic paragraphs or block sequences.
                    break
                }
            }
            return true
        }
        guard add(root, parent: nil, container: nil, blocks: display.blocks) else { return nil }
        return .init(revision: display.revision, root: root, sequences: sequences,
            children: children, containing: containing)
    }
}
