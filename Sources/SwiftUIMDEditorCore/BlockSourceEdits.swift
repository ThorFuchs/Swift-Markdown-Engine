// SPDX-License-Identifier: Apache-2.0
import SwiftUIMDCore

/// The source edits of the structural commands (ADR ED-02, D03): each is
/// one explicit intention on whole top-level blocks. Unaffected bytes are
/// kept as they are, including the blank lines between blocks.
enum BlockSourceEdits {
    /// The UTF-8 range of a block, or nil when the producer reports none.
    static func range(_ block: PreparedBlock) -> Range<Int>? {
        block.utf8Range.map { $0.lowerBound..<$0.upperBound }
    }

    /// The source between two UTF-8 offsets.
    static func text(_ range: Range<Int>, in source: String) -> String {
        let utf8 = source.utf8
        let lower = utf8.index(utf8.startIndex, offsetBy: range.lowerBound)
        let upper = utf8.index(lower, offsetBy: range.count)
        return String(decoding: utf8[lower..<upper], as: UTF8.self)
    }

    static func isBlank(_ range: Range<Int>, in source: String) -> Bool {
        text(range, in: source).allSatisfy { $0 == "\n" || $0 == " " || $0 == "\t" || $0 == "\r" }
    }

    /// The source of the blocks at `positions`, from the first block's
    /// start to the last block's end.
    static func source(of positions: ClosedRange<Int>, in document: PreparedMarkdownDocument) -> String? {
        let blocks = document.blocks
        guard positions.upperBound < blocks.count, let first = range(blocks[positions.lowerBound]),
              let last = range(blocks[positions.upperBound]) else { return nil }
        return text(first.lowerBound..<last.upperBound, in: document.source)
    }

    /// Inserts `text` as new blocks after the block at `position` (nil: at
    /// the start of the document).
    static func insert(_ text: String, after position: Int?,
                       in document: PreparedMarkdownDocument) -> MarkdownSourceEdit? {
        let blocks = document.blocks
        let source = document.source
        if let position {
            guard blocks.indices.contains(position), let after = range(blocks[position]) else { return nil }
            return MarkdownSourceEdit(utf8Range: after.upperBound..<after.upperBound, replacement: "\n\n" + text)
        }
        if let first = blocks.first {
            guard let before = range(first) else { return nil }
            return MarkdownSourceEdit(utf8Range: before.lowerBound..<before.lowerBound, replacement: text + "\n\n")
        }
        let end = source.utf8.count
        let separator = source.isEmpty || source.hasSuffix("\n\n") ? "" : (source.hasSuffix("\n") ? "\n" : "\n\n")
        return MarkdownSourceEdit(utf8Range: end..<end, replacement: separator + text + "\n")
    }

    /// Removes the blocks at `positions` with one of the blank-line
    /// separators around them.
    static func delete(_ positions: ClosedRange<Int>, in document: PreparedMarkdownDocument) -> MarkdownSourceEdit? {
        let blocks = document.blocks
        let source = document.source
        guard positions.upperBound < blocks.count, let first = range(blocks[positions.lowerBound]),
              let last = range(blocks[positions.upperBound]) else { return nil }
        if positions.lowerBound > 0, let previous = range(blocks[positions.lowerBound - 1]),
           isBlank(previous.upperBound..<first.lowerBound, in: source) {
            return MarkdownSourceEdit(utf8Range: previous.upperBound..<last.upperBound, replacement: "")
        }
        if positions.upperBound + 1 < blocks.count, let next = range(blocks[positions.upperBound + 1]),
           isBlank(last.upperBound..<next.lowerBound, in: source) {
            return MarkdownSourceEdit(utf8Range: first.lowerBound..<next.lowerBound, replacement: "")
        }
        return MarkdownSourceEdit(utf8Range: first.lowerBound..<last.upperBound, replacement: "")
    }

    /// Swaps the blocks at `positions` with the block before (up) or after
    /// them, keeping the separator between them.
    static func move(_ positions: ClosedRange<Int>, up: Bool,
                     in document: PreparedMarkdownDocument) -> MarkdownSourceEdit? {
        if up {
            guard positions.lowerBound > 0 else { return nil }
            let other = positions.lowerBound - 1
            return swap(other...other, positions, in: document)
        }
        let other = positions.upperBound + 1
        guard other < document.blocks.count else { return nil }
        return swap(positions, other...other, in: document)
    }

    /// Swaps two adjacent runs of blocks (`second` starts right after
    /// `first`), keeping the separator between them.
    static func swap(_ first: ClosedRange<Int>, _ second: ClosedRange<Int>,
                     in document: PreparedMarkdownDocument) -> MarkdownSourceEdit? {
        let blocks = document.blocks
        let source = document.source
        guard second.lowerBound == first.upperBound + 1, second.upperBound < blocks.count,
              let a = range(blocks[first.lowerBound]), let aEnd = range(blocks[first.upperBound]),
              let b = range(blocks[second.lowerBound]), let bEnd = range(blocks[second.upperBound]) else { return nil }
        let gap = text(aEnd.upperBound..<b.lowerBound, in: source)
        return MarkdownSourceEdit(utf8Range: a.lowerBound..<bEnd.upperBound,
                                  replacement: text(b.lowerBound..<bEnd.upperBound, in: source) + gap
                                    + text(a.lowerBound..<aEnd.upperBound, in: source))
    }

    /// Inserts a copy of the blocks at `positions` after them.
    static func duplicate(_ positions: ClosedRange<Int>, in document: PreparedMarkdownDocument) -> MarkdownSourceEdit? {
        guard let copy = source(of: positions, in: document) else { return nil }
        return insert(copy, after: positions.upperBound, in: document)
    }
}
