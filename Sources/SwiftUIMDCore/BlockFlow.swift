// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftGFM

extension PreparedMarkdownDocument {
    /// 0.2.0 (P0-5): the vertical gap, in points, that the native document
    /// view places between `block` and the top-level block before it: the
    /// collapsed sibling spacing of NR09E, `max(previous.after, block.before)`,
    /// from the style's resolved block spacing. The first block has no gap
    /// (the host owns the document's outer edges).
    ///
    /// A host that stacks one ``PreparedBlock`` per row can use it as the
    /// row's top padding (or pass `edges: .documentFlow` to the block view),
    /// so that a stack of block views has the same rhythm as one document
    /// view. Throws when the style is not admitted.
    public func gap(before block: PreparedBlock, style: SemanticStyleSnapshot,
                    mode: SemanticStyleContract.ResolvedThemeColorMode,
                    adjustments: SemanticStyleContract.ReaderThemeAdjustments = .init()) throws -> Double {
        let selection = try SemanticStyleSelection(snapshot: style, mode: mode, adjustments: adjustments)
        return gap(before: block.id, selection: selection) ?? 0
    }

    /// The collapsed gap before the top-level block `id`; nil when `id` is
    /// not a top-level block of this revision.
    package func gap(before id: PreparedNodeID, selection: SemanticStyleSelection) -> Double? {
        guard id.revision == revision, id.path.count == 1, let index = id.path.first,
              blocks.indices.contains(index), blocks[index].id == id else { return nil }
        guard index > 0 else { return 0 }
        let previous = Self.topLevelSpacing(blocks[index - 1], selection: selection)
        let current = Self.topLevelSpacing(blocks[index], selection: selection)
        return BlockSpacingPolicy.collapsed.gap(after: .init(before: previous.before, after: previous.after) ?? .zero,
            before: .init(before: current.before, after: current.after) ?? .zero)
    }

    /// A top-level block's own local spacing request, as the native leaf and
    /// container preparations apply it (NR09E).
    package static func topLevelSpacing(_ block: PreparedBlock,
        selection: SemanticStyleSelection) -> SemanticLocalBlockSpacing {
        typealias Role = SemanticStyleContract.DocumentStyleRole
        let role: Role?
        switch block.content {
        case .paragraph, .mathDisplay, .opaque(.custom): role = .paragraph
        case .heading(let level, _):
            let headings: [Role] = [.h1, .h2, .h3, .h4, .h5, .h6]
            role = (1...headings.count).contains(level) ? headings[level - 1] : nil
        case .code, .opaque(.html): role = .code
        case .thematicBreak: role = .thematicBreak
        case .quote: role = .quote
        case .list(let list): role = list.style == .bullet ? .unorderedList : .orderedList
        case .table: role = .table
        case .footnoteDefinition: role = nil
        }
        return role.flatMap { SemanticGeometryProjection.blockSpacing(selection: selection, role: $0) }
            ?? SemanticLocalBlockSpacing(before: 0, after: 0)
    }

    /// The top-level block `id` of this revision, found by its index.
    package func topLevelBlock(_ id: PreparedNodeID) -> PreparedBlock? {
        guard id.revision == revision, id.path.count == 1, let index = id.path.first,
              blocks.indices.contains(index), blocks[index].id == id else { return nil }
        return blocks[index]
    }

    /// 0.2.0 (P0-4): the same document reduced to one top-level block, for
    /// block-scoped analysis (code highlighting). Not a parse: the block keeps
    /// its identity, revision and content; the source stays the whole source.
    package func scoped(to block: PreparedBlock) -> PreparedMarkdownDocument {
        PreparedMarkdownDocument(revision: revision, source: source, configuration: configuration,
            mathRecognition: mathRecognition, containsTablesWithoutMath: containsTablesWithoutMath,
            blocks: [block], diagnostics: diagnostics.filter { $0.nodeID.path.starts(with: block.id.path) })
    }
}

extension PreparedNodeID {
    /// 0.2.0 (P0-3): the same occurrence in another revision where the
    /// enclosing top-level block moved from `old` to `new` with an equal
    /// content key. Nil for an ID outside `old`.
    package func rebased(from old: PreparedNodeID, to new: PreparedNodeID) -> PreparedNodeID? {
        guard revision == old.revision, path.starts(with: old.path) else { return nil }
        return PreparedNodeID(revision: new.revision, path: new.path + path.dropFirst(old.path.count))
    }
}

extension SemanticLinkOccurrence {
    /// 0.2.0 (P0-3): this occurrence with every ID rebased; nil when any ID
    /// lies outside `old`.
    package func rebased(from old: PreparedNodeID, to new: PreparedNodeID) -> SemanticLinkOccurrence? {
        guard let id = id.rebased(from: old, to: new), let block = blockID.rebased(from: old, to: new)
        else { return nil }
        var runs: [PreparedNodeID] = []
        for run in runIDs {
            guard let value = run.rebased(from: old, to: new) else { return nil }
            runs.append(value)
        }
        return .init(id: id, runIDs: runs, blockID: block, destination: destination, title: title,
            text: text, url: url)
    }
}
