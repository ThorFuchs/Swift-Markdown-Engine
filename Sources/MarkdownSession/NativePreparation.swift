import MarkdownSemantics
import SwiftGFM
import SwiftUIMDCore

/// One top-level block prepared for native views, with the prepared
/// document it belongs to. A reused block keeps the document of the
/// revision that prepared it, so its ``PreparedNodeID`` and every layout
/// cached for it survive edits elsewhere.
public struct NativeBlock: Sendable, Identifiable {
    /// The session's identity of the block, nil for a prepared block the
    /// snapshot does not list, such as a footnote definition.
    public let blockID: BlockID?
    /// The prepared block.
    public let block: PreparedBlock
    /// The prepared document the block belongs to; pass both to
    /// `MarkdownView(block:in:)`.
    public let document: PreparedMarkdownDocument

    public var id: PreparedNodeID { block.id }
}

/// Native preparation of one session revision, read from the session's
/// snapshot instead of a second parse.
public struct NativePreparation: Sendable {
    /// The revision that was prepared.
    public let revision: DocumentRevision
    /// The whole prepared document of this revision.
    public let document: PreparedMarkdownDocument
    /// Top-level blocks in order; unchanged blocks are the earlier
    /// revision's values.
    public let blocks: [NativeBlock]
    /// How many blocks were carried over from the previous preparation.
    public let reusedBlocks: Int
}

extension DocumentSnapshot {
    /// Prepares this snapshot's parse for native views without parsing again.
    public func prepared(using preparer: MarkdownPreparer = MarkdownPreparer()) throws -> PreparedMarkdownDocument {
        try preparer.prepare(parsed: parse)
    }
}

extension MarkdownSession {
    /// Native preparation of the current snapshot.
    ///
    /// The SwiftGFM parse is the session's own; nothing is parsed again.
    /// A block whose session identity and rendered content (its
    /// ``BlockContentKey``) are unchanged is carried over from the previous
    /// call, so views keep their identity and layout. Content keys include
    /// what a block resolves from elsewhere, such as reference definitions,
    /// so a block whose meaning changed is never carried over.
    ///
    /// - Returns: Nil before the first bytes.
    public func nativePreparation(using preparer: MarkdownPreparer = MarkdownPreparer()) throws
        -> NativePreparation?
    {
        guard let snapshot else { return nil }
        if let cached = nativeCache, cached.revision == snapshot.revision { return cached }
        let document = try snapshot.prepared(using: preparer)
        // Prepared blocks carry parser byte ranges; snapshot blocks carry
        // original ranges. Both start at the block's first syntax byte.
        var identities: [Int: BlockID] = [:]
        for descriptor in snapshot.blocks { identities[descriptor.span.lowerBound] = descriptor.id }
        var previousByID: [BlockID: NativeBlock] = [:]
        var previousByKey: [BlockContentKey: [NativeBlock]] = [:]
        for block in nativeCache?.blocks ?? [] {
            if let id = block.blockID {
                previousByID[id] = block
            } else {
                previousByKey[block.block.contentKey, default: []].append(block)
            }
        }
        var reused = 0
        var blocks: [NativeBlock] = []
        for prepared in document.blocks {
            let id = prepared.utf8Range.flatMap {
                identities[snapshot.source.originalOffset(ofParserOffset: $0.lowerBound)]
            }
            let earlier: NativeBlock?
            if let id {
                earlier = previousByID[id]
            } else if var candidates = previousByKey[prepared.contentKey], !candidates.isEmpty {
                earlier = candidates.removeFirst()
                previousByKey[prepared.contentKey] = candidates
            } else {
                earlier = nil
            }
            if let earlier, earlier.block.contentKey == prepared.contentKey {
                blocks.append(NativeBlock(blockID: id, block: earlier.block, document: earlier.document))
                reused += 1
            } else {
                blocks.append(NativeBlock(blockID: id, block: prepared, document: document))
            }
        }
        let preparation = NativePreparation(
            revision: snapshot.revision, document: document, blocks: blocks, reusedBlocks: reused)
        nativeCache = preparation
        return preparation
    }

    /// Applies an edit and prepares its revision in one step. When the new
    /// text cannot be prepared, for example because it has more nodes than
    /// ``MarkdownPreparer/maximumNodes``, the edit is not applied either.
    package func apply(_ edit: SourceEdit, preparingWith preparer: MarkdownPreparer) throws -> NativePreparation? {
        try undoingOnFailure {
            try apply(edit)
            return try nativePreparation(using: preparer)
        }
    }

    /// The same for a structural edit.
    package func apply(_ edit: StructuralEdit, base: DocumentRevision, preparingWith preparer: MarkdownPreparer) throws
        -> NativePreparation?
    {
        try undoingOnFailure {
            try apply(edit, base: base)
            return try nativePreparation(using: preparer)
        }
    }
}
