// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Stable identity of one top-level block across revisions of a document
/// model. Unlike ``PreparedNodeID``, it does not change when the document is
/// prepared again: an unchanged block, a moved block and the block being
/// edited keep their identity. Use it as the identity of a row in a
/// host-owned stack of block views.
public struct MarkdownBlockID: Hashable, Sendable, CustomStringConvertible {
    let value: UInt64

    public var description: String {
        isProvisional ? "slot-\(value & ~Self.provisionalBit)" : "block-\(value)"
    }

    private static let provisionalBit: UInt64 = 1 << 63

    /// An identity no document model gives out, for a row that is not part
    /// of the document yet (an editor's insertion slot).
    package static func provisional(_ number: UInt64) -> MarkdownBlockID {
        MarkdownBlockID(value: provisionalBit | number)
    }

    /// Whether this identity names a provisional insertion slot rather than a parsed block.
    public var isProvisional: Bool { value & Self.provisionalBit != 0 }
}

/// One top-level block of the current revision with its stable identity.
public struct MarkdownBlockRow: Identifiable, Sendable {
    public let id: MarkdownBlockID
    public let block: PreparedBlock
}

/// What one ``MarkdownDocumentModel/update(to:)`` changed, by stable identity.
public struct MarkdownDocumentChange: Sendable, Equatable {
    /// Rows that are new in this revision.
    public let inserted: [MarkdownBlockID]
    /// Rows of the previous revision that are gone.
    public let removed: [MarkdownBlockID]
    /// Rows that kept their identity but whose content key changed (for
    /// example the edited block).
    public let changed: [MarkdownBlockID]

    /// True when every row kept its identity and content.
    public var isEmpty: Bool { inserted.isEmpty && removed.isEmpty && changed.isEmpty }
}

/// Performance review P0-1: the prepared document plus a stable identity for
/// each top-level block.
///
/// A host prepares the document again after an edit (off the main actor)
/// and passes it to ``update(to:)``. The model matches the new blocks to the
/// previous ones by ``PreparedBlock/contentKey`` and position:
///
/// - the unchanged prefix and suffix keep their identities;
/// - in between, blocks with an equal content key keep their identity in
///   document order (a moved block keeps it too);
/// - the remaining new blocks take over the identities of the remaining old
///   blocks in the same gap, in order, so the block being edited keeps its
///   row; any extra blocks get new identities.
///
/// Render the rows with `ForEach(model.rows)` and
/// `MarkdownView(block: row.block, in: model.document, …)`. A row whose
/// block kept its content key then sees the same identity and content and
/// keeps its presentation without new work. Matching is linear in the
/// number of top-level blocks.
public struct MarkdownDocumentModel: Sendable {
    public private(set) var document: PreparedMarkdownDocument
    public private(set) var rows: [MarkdownBlockRow]
    private var indexByID: [MarkdownBlockID: Int]
    private var nextValue: UInt64
    /// Whether identities below ``hostNamespace`` were given by the host.
    private var hostIdentities = false

    public init(_ document: PreparedMarkdownDocument) {
        self.document = document
        var rows: [MarkdownBlockRow] = []
        rows.reserveCapacity(document.blocks.count)
        for (offset, block) in document.blocks.enumerated() {
            rows.append(MarkdownBlockRow(id: MarkdownBlockID(value: UInt64(offset)), block: block))
        }
        self.rows = rows
        self.nextValue = UInt64(rows.count)
        self.indexByID = Self.index(rows)
    }

    /// A model whose identities come from the host, such as an editing
    /// session that already reconciles blocks: `identities[i]` names the
    /// block at position `i`, nil for one the host does not track, which
    /// gets an identity of its own. Use ``update(to:identities:)`` for later
    /// revisions.
    package init(_ document: PreparedMarkdownDocument, identities: [UInt64?]) {
        self.document = document
        self.rows = []
        self.indexByID = [:]
        self.nextValue = Self.hostNamespace
        self.hostIdentities = true
        assign(document, identities: identities)
    }

    /// The host's identity of a row (see ``init(_:identities:)``), nil for
    /// a row the host does not track or a model without host identities.
    package func hostIdentity(of id: MarkdownBlockID) -> UInt64? {
        hostIdentities && !id.isProvisional && id.value < Self.hostNamespace ? id.value : nil
    }

    /// Identities the model invents next to host identities start here.
    private static let hostNamespace: UInt64 = 1 << 62

    /// Adopts a revision whose identities come from the host (see
    /// ``init(_:identities:)``). Identities absent from the previous
    /// revision are inserted, missing ones removed, and kept ones whose
    /// content key differs changed.
    @discardableResult
    package mutating func update(to newDocument: PreparedMarkdownDocument, identities: [UInt64?]) -> MarkdownDocumentChange {
        let old = rows
        let oldIndex = indexByID
        assign(newDocument, identities: identities)
        var inserted: [MarkdownBlockID] = []
        var changed: [MarkdownBlockID] = []
        for row in rows {
            if let index = oldIndex[row.id] {
                if old[index].block.contentKey != row.block.contentKey { changed.append(row.id) }
            } else {
                inserted.append(row.id)
            }
        }
        let removed = old.map(\.id).filter { indexByID[$0] == nil }
        return MarkdownDocumentChange(inserted: inserted, removed: removed, changed: changed)
    }

    private mutating func assign(_ document: PreparedMarkdownDocument, identities: [UInt64?]) {
        var result: [MarkdownBlockRow] = []
        result.reserveCapacity(document.blocks.count)
        var seen = Set<UInt64>()
        for (offset, block) in document.blocks.enumerated() {
            var value: UInt64
            if offset < identities.count, let given = identities[offset], given < Self.hostNamespace,
               seen.insert(given).inserted {
                value = given
            } else {
                value = nextValue
                nextValue += 1
            }
            result.append(MarkdownBlockRow(id: MarkdownBlockID(value: value), block: block))
        }
        self.document = document
        rows = result
        indexByID = Self.index(result)
    }

    /// The current row with `id`, if any.
    public func row(_ id: MarkdownBlockID) -> MarkdownBlockRow? {
        indexByID[id].map { rows[$0] }
    }

    /// The position of a row in ``rows``, if it is part of this revision.
    public func index(of id: MarkdownBlockID) -> Int? {
        indexByID[id]
    }

    /// The stable identity of a top-level block of the current revision.
    public func id(of block: PreparedNodeID) -> MarkdownBlockID? {
        guard block.revision == document.revision, block.path.count == 1, let index = block.path.first,
              rows.indices.contains(index) else { return nil }
        return rows[index].id
    }

    /// Adopts a newly prepared revision and keeps the identity of every row
    /// it can match. Returns what changed; an identical revision changes
    /// nothing.
    @discardableResult
    public mutating func update(to newDocument: PreparedMarkdownDocument) -> MarkdownDocumentChange {
        if newDocument.revision == document.revision {
            document = newDocument
            return MarkdownDocumentChange(inserted: [], removed: [], changed: [])
        }
        let old = rows
        let new = newDocument.blocks
        let ids = Self.match(old: old.map(\.block.contentKey), new: new.map(\.contentKey))

        var result: [MarkdownBlockRow] = []
        result.reserveCapacity(new.count)
        var used = Set<Int>()
        var inserted: [MarkdownBlockID] = []
        var changed: [MarkdownBlockID] = []
        for (offset, block) in new.enumerated() {
            let id: MarkdownBlockID
            if let oldIndex = ids[offset] {
                id = old[oldIndex].id
                used.insert(oldIndex)
                if old[oldIndex].block.contentKey != block.contentKey { changed.append(id) }
            } else {
                id = MarkdownBlockID(value: nextValue)
                nextValue += 1
                inserted.append(id)
            }
            result.append(MarkdownBlockRow(id: id, block: block))
        }
        let removed = old.indices.filter { !used.contains($0) }.map { old[$0].id }
        document = newDocument
        rows = result
        indexByID = Self.index(result)
        return MarkdownDocumentChange(inserted: inserted, removed: removed, changed: changed)
    }

    private static func index(_ rows: [MarkdownBlockRow]) -> [MarkdownBlockID: Int] {
        var result: [MarkdownBlockID: Int] = [:]
        result.reserveCapacity(rows.count)
        for (offset, row) in rows.enumerated() { result[row.id] = offset }
        return result
    }

    /// For each new position, the old position whose identity it takes, or
    /// nil for a new identity. Matches are strictly increasing in both
    /// sequences.
    static func match(old: [BlockContentKey], new: [BlockContentKey]) -> [Int?] {
        var result = [Int?](repeating: nil, count: new.count)
        // Unchanged prefix and suffix.
        var prefix = 0
        while prefix < old.count, prefix < new.count, old[prefix] == new[prefix] {
            result[prefix] = prefix
            prefix += 1
        }
        var suffix = 0
        while suffix < old.count - prefix, suffix < new.count - prefix,
              old[old.count - 1 - suffix] == new[new.count - 1 - suffix] {
            result[new.count - 1 - suffix] = old.count - 1 - suffix
            suffix += 1
        }
        let oldEnd = old.count - suffix, newEnd = new.count - suffix
        guard prefix < oldEnd || prefix < newEnd else { return result }

        // Equal content keys in document order (greedy, order-preserving).
        var positions: [BlockContentKey: [Int]] = [:]
        for index in prefix..<oldEnd { positions[old[index], default: []].append(index) }
        var cursor: [BlockContentKey: Int] = [:]
        var anchors: [(old: Int, new: Int)] = []
        var lastOld = prefix - 1
        for index in prefix..<newEnd {
            guard let candidates = positions[new[index]] else { continue }
            var next = cursor[new[index], default: 0]
            while next < candidates.count, candidates[next] <= lastOld { next += 1 }
            cursor[new[index]] = next
            guard next < candidates.count else { continue }
            let oldIndex = candidates[next]
            cursor[new[index]] = next + 1
            anchors.append((oldIndex, index))
            result[index] = oldIndex
            lastOld = oldIndex
        }

        // In each gap between anchors, the remaining new blocks take over the
        // remaining old identities in order (the edited block keeps its row).
        var gapOld = prefix, gapNew = prefix
        for anchor in anchors + [(old: oldEnd, new: newEnd)] {
            var oldIndex = gapOld
            for newIndex in gapNew..<anchor.new where oldIndex < anchor.old {
                result[newIndex] = oldIndex
                oldIndex += 1
            }
            gapOld = anchor.old + 1
            gapNew = anchor.new + 1
        }
        return result
    }
}
