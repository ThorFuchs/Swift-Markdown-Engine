// SPDX-License-Identifier: Apache-2.0
import SwiftUIMDCore

/// Where a block editor is zoomed: a section (a heading and the blocks up to
/// the next heading of the same or a higher level) or the whole document,
/// shown as its blocks or as the outline of its subsections.
///
/// Zooming changes only what is shown and navigated; it never edits source
/// and makes no history (ADR ED-02: structural zoom is an explicit
/// operation, distinct from selection and caret).
public struct BlockZoom: Sendable, Hashable {
    /// The heading of the section shown, or nil for the whole document.
    public var scope: MarkdownBlockID?
    /// Whether only the subsections' headings are shown, each standing for
    /// its whole section.
    public var outline: Bool

    public init(scope: MarkdownBlockID? = nil, outline: Bool = false) {
        self.scope = scope
        self.outline = outline
    }
}

/// The heading structure of one revision: levels, section ends and parents,
/// computed once in O(n).
struct SectionOutline: Sendable {
    /// The heading level of each block, 0 for other blocks.
    let levels: [Int]
    /// One past the last block of the section each heading starts.
    let ends: [Int]
    /// The enclosing heading of each heading, if any.
    let parents: [Int?]

    init(_ blocks: [PreparedBlock]) {
        var levels = [Int](repeating: 0, count: blocks.count)
        for (index, block) in blocks.enumerated() {
            if case .heading(let level, _) = block.content { levels[index] = level }
        }
        var ends = [Int](repeating: blocks.count, count: blocks.count)
        var parents = [Int?](repeating: nil, count: blocks.count)
        var open: [Int] = []
        for (index, level) in levels.enumerated() where level > 0 {
            while let last = open.last, levels[last] >= level {
                ends[last] = index
                open.removeLast()
            }
            parents[index] = open.last
            open.append(index)
        }
        self.levels = levels
        self.ends = ends
        self.parents = parents
    }

    func isHeading(_ index: Int) -> Bool { levels.indices.contains(index) && levels[index] > 0 }

    /// The blocks of the section of heading `index`, or every block.
    func range(of index: Int?) -> Range<Int> {
        guard let index, isHeading(index) else { return 0..<levels.count }
        return index..<ends[index]
    }

    /// The direct subsections' headings in a section (or the document).
    func children(of index: Int?) -> [Int] {
        let range = self.range(of: index)
        let inner = index.map { ($0 + 1)..<range.upperBound } ?? range
        var minimum = Int.max
        for position in inner where levels[position] > 0 { minimum = min(minimum, levels[position]) }
        guard minimum != .max else { return [] }
        return inner.filter { levels[$0] == minimum }
    }

    /// The section of the heading at `index` as a closed range of positions.
    func section(_ index: Int) -> ClosedRange<Int> {
        index...(isHeading(index) ? ends[index] - 1 : index)
    }

    /// The sibling section before or after the heading at `index`.
    func sibling(of index: Int, before: Bool) -> ClosedRange<Int>? {
        guard isHeading(index) else { return nil }
        let level = levels[index]
        if before {
            var position = index - 1
            while position >= 0 {
                if levels[position] > 0 {
                    if levels[position] < level { return nil }
                    if levels[position] == level { return section(position) }
                }
                position -= 1
            }
            return nil
        }
        let next = ends[index]
        guard next < levels.count, levels[next] == level else { return nil }
        return section(next)
    }
}
