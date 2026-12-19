// SPDX-License-Identifier: Apache-2.0
import MarkdownSemantics

/// The original bytes of a revision as top-level block bodies and the
/// separators between them: `leading body₀ gap₀ body₁ gap₁ … bodyₙ gapₙ`.
/// Structural edits rearrange bodies and keep separators in place, so no
/// byte outside the affected blocks changes.
struct BlockLayout {
    let bytes: [UInt8]
    let ids: [BlockID]
    let leading: ArraySlice<UInt8>
    let bodies: [ArraySlice<UInt8>]
    let gaps: [ArraySlice<UInt8>]
    /// A blank-line separator in the document's line-ending style.
    let separator: [UInt8]

    init(_ snapshot: DocumentSnapshot) {
        let bytes = snapshot.source.bytes
        let blocks = snapshot.blocks
        self.bytes = bytes
        ids = blocks.map(\.id)
        leading = bytes[0..<(blocks.first?.span.lowerBound ?? bytes.count)]
        bodies = blocks.map { bytes[$0.span] }
        gaps = blocks.indices.map { index in
            let end = index + 1 < blocks.count ? blocks[index + 1].span.lowerBound : bytes.count
            return bytes[blocks[index].span.upperBound..<end]
        }
        let newline: [UInt8] =
            switch snapshot.source.lineEndings {
            case .crlf: [0x0D, 0x0A]
            case .cr: [0x0D]
            default: [0x0A]
            }
        separator = newline + newline
    }

    /// The positions of a contiguous run of identities, in order.
    func run(_ blocks: [BlockID]) -> ClosedRange<Int>? {
        let positions = blocks.compactMap { ids.firstIndex(of: $0) }.sorted()
        guard !positions.isEmpty, positions.count == blocks.count, Set(positions).count == positions.count,
            positions.last! - positions.first! == positions.count - 1
        else { return nil }
        return positions.first!...positions.last!
    }

    /// The new bytes and the identity expected at each new position.
    func apply(_ edit: StructuralEdit) -> (bytes: [UInt8], expected: [BlockID?]?)? {
        switch edit {
        case .move(let blocks, let before):
            guard let run = run(blocks) else { return nil }
            let target: Int
            if let before {
                guard let position = ids.firstIndex(of: before), !run.contains(position) else { return nil }
                target = position
            } else {
                target = ids.count
            }
            var order = Array(ids.indices)
            order.removeSubrange(run)
            let insertAt = target < run.lowerBound ? target : target - run.count
            order.insert(contentsOf: run, at: insertAt)
            var result = Array(leading)
            for (slot, source) in order.enumerated() {
                result += bodies[source]
                result += gaps[slot]
            }
            // The last slot keeps the document's trailing bytes, whichever
            // body ends up there.
            return (result, order.map { ids[$0] })
        case .duplicate(let blocks):
            guard let run = run(blocks) else { return nil }
            var copy: [UInt8] = []
            for position in run {
                copy += bodies[position]
                if position != run.upperBound { copy += gaps[position] }
            }
            let end = bodies[run.upperBound].endIndex
            let result = Array(bytes[..<end]) + separator + copy + Array(bytes[end...])
            var expected: [BlockID?] = Array(ids[...run.upperBound])
            expected += Array(repeating: nil, count: run.count)
            expected += Array(ids[(run.upperBound + 1)...])
            return (result, expected)
        case .delete(let blocks):
            guard let run = run(blocks) else { return nil }
            let cut: Range<Int>
            if run.upperBound + 1 < ids.count {
                cut = bodies[run.lowerBound].startIndex..<bodies[run.upperBound + 1].startIndex
            } else if run.lowerBound > 0 {
                cut = bodies[run.lowerBound - 1].endIndex..<bodies[run.upperBound].endIndex
            } else {
                cut = bodies[run.lowerBound].startIndex..<bytes.count
            }
            var result = bytes
            result.removeSubrange(cut)
            return (result, ids.enumerated().filter { !run.contains($0.offset) }.map(\.element))
        case .insert(let text, let after):
            let inserted = Array(text.utf8)
            guard !inserted.isEmpty else { return nil }
            var result = bytes
            if let after {
                guard let position = ids.firstIndex(of: after) else { return nil }
                result.insert(contentsOf: separator + inserted, at: bodies[position].endIndex)
            } else if let first = bodies.first {
                result.insert(contentsOf: inserted + separator, at: first.startIndex)
            } else {
                let newline = Array(separator.prefix(separator.count / 2))
                var tail: [UInt8] = []
                if !bytes.isEmpty, !bytes.ends(with: separator) {
                    tail = bytes.ends(with: newline) ? newline : separator
                }
                result += tail + inserted + newline
            }
            // Positions of new blocks are unknown until parsed; the session
            // reconciles them, which keeps every untouched block.
            return (result, nil)
        }
    }
}

extension Array where Element == UInt8 {
    fileprivate func ends(with suffix: [UInt8]) -> Bool {
        count >= suffix.count && self[(count - suffix.count)...].elementsEqual(suffix)
    }
}
