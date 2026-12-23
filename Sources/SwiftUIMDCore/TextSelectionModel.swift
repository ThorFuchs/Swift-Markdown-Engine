// SPDX-License-Identifier: Apache-2.0
import Foundation

// One text selection over several text containers. This is the portable part:
// it knows the shown texts, their reading order and where their glyphs are.
// The Apple layer supplies the geometry from the native text layout and draws
// the result. Offsets are UTF-16 units of the shown text.

/// Where a text container sits, as far as copied text needs to know.
package struct TextSelectionFlow: Hashable, Sendable {
    package struct Item: Hashable, Sendable {
        package let id: PreparedNodeID
        /// The marker as plain text, for example `•`, `2.` or `[x]`.
        package let marker: String
        /// 0 for the items of an outermost list.
        package let depth: Int

        package init(id: PreparedNodeID, marker: String, depth: Int) {
            self.id = id
            self.marker = marker
            self.depth = depth
        }
    }

    /// The outermost list around the container.
    package var list: PreparedNodeID?
    /// The innermost list item around the container.
    package var item: Item?
    /// The table and row of a cell.
    package var table: PreparedNodeID?
    package var row: PreparedNodeID?

    package init() {}
}

/// Glyphs that are selected together: a character, a ligature or one drawn
/// formula, which stands for its whole source.
package struct TextSelectionCluster: Hashable, Sendable {
    package let range: Range<Int>
    package let minX: Double
    package let maxX: Double
    package let isRightToLeft: Bool

    package init(range: Range<Int>, minX: Double, maxX: Double, isRightToLeft: Bool = false) {
        self.range = range
        self.minX = minX
        self.maxX = maxX
        self.isRightToLeft = isRightToLeft
    }
}

package struct TextSelectionLine: Hashable, Sendable {
    package let minY: Double
    package let maxY: Double
    /// From left to right.
    package let clusters: [TextSelectionCluster]

    package init(minY: Double, maxY: Double, clusters: [TextSelectionCluster]) {
        self.minY = minY
        self.maxY = maxY
        self.clusters = clusters.sorted { $0.minX < $1.minX }
    }

    package var minX: Double { clusters.first?.minX ?? 0 }
    package var maxX: Double { clusters.map(\.maxX).max() ?? 0 }
    fileprivate var range: Range<Int>? {
        guard let lower = clusters.map(\.range.lowerBound).min(),
              let upper = clusters.map(\.range.upperBound).max() else { return nil }
        return lower..<upper
    }
}

/// One shown text with its glyph geometry in the selection's coordinates.
package struct SelectableText: Sendable, Hashable {
    package struct Link: Sendable, Hashable {
        package let range: Range<Int>
        package let token: URL

        package init(range: Range<Int>, token: URL) {
            self.range = range
            self.token = token
        }
    }

    package let id: PreparedNodeID
    package let text: String
    package let flow: TextSelectionFlow
    package let links: [Link]
    package let lines: [TextSelectionLine]

    package init(id: PreparedNodeID, text: String, flow: TextSelectionFlow = .init(), links: [Link] = [],
                 lines: [TextSelectionLine]) {
        self.id = id
        self.text = text
        self.flow = flow
        self.links = links
        self.lines = lines.filter { !$0.clusters.isEmpty }
    }

    fileprivate var length: Int { text.utf16.count }
}

package struct TextSelectionPosition: Hashable, Sendable {
    package let id: PreparedNodeID
    package let offset: Int

    package init(id: PreparedNodeID, offset: Int) {
        self.id = id
        self.offset = offset
    }
}

/// The two ends of a selection. The anchor stays, the head moves.
package struct TextSelectionRange: Hashable, Sendable {
    package let anchor: TextSelectionPosition
    package let head: TextSelectionPosition

    package init(anchor: TextSelectionPosition, head: TextSelectionPosition) {
        self.anchor = anchor
        self.head = head
    }

    package var isEmpty: Bool { anchor == head }
}

package struct TextSelectionRect: Hashable, Sendable {
    package let minX: Double
    package let minY: Double
    package let maxX: Double
    package let maxY: Double
}

/// Answers every question about a selection over `texts`, which are in
/// reading order. A value of one layout; positions survive a new layout.
package struct TextSelectionModel: Sendable {
    package enum Step: Sendable { case character, word, line, container, document }

    package let texts: [SelectableText]
    private let indices: [PreparedNodeID: Int]

    package init(texts: [SelectableText]) {
        var seen: [PreparedNodeID: Int] = [:]
        var kept: [SelectableText] = []
        for text in texts where !text.text.isEmpty && seen[text.id] == nil {
            seen[text.id] = kept.count
            kept.append(text)
        }
        self.texts = kept
        indices = seen
    }

    // MARK: Points

    /// The position nearest to a point: vertical distance counts first, so a
    /// point beside a line selects in that line.
    package func position(x: Double, y: Double) -> TextSelectionPosition? {
        nearestLine(x: x, y: y).map { position(in: $0.line, of: texts[$0.text], x: x) }
    }

    /// The glyphs at a point, nil beside the text.
    package func cluster(x: Double, y: Double) -> (id: PreparedNodeID, range: Range<Int>)? {
        guard let hit = nearestLine(x: x, y: y), y >= hit.line.minY, y <= hit.line.maxY,
              let cluster = hit.line.clusters.first(where: { x >= $0.minX && x <= $0.maxX }) else { return nil }
        return (texts[hit.text].id, cluster.range)
    }

    package func link(x: Double, y: Double) -> URL? {
        guard let hit = cluster(x: x, y: y), let index = indices[hit.id] else { return nil }
        return texts[index].links.first { $0.range.overlaps(hit.range) }?.token
    }

    private func nearestLine(x: Double, y: Double) -> (text: Int, line: TextSelectionLine)? {
        var best: (text: Int, line: TextSelectionLine, dy: Double, dx: Double)?
        for (index, text) in texts.enumerated() {
            for line in text.lines {
                let dy = max(line.minY - y, y - line.maxY, 0), dx = max(line.minX - x, x - line.maxX, 0)
                if let best, (best.dy, best.dx) <= (dy, dx) { continue }
                best = (index, line, dy, dx)
            }
        }
        return best.map { ($0.text, $0.line) }
    }

    private func position(in line: TextSelectionLine, of text: SelectableText, x: Double) -> TextSelectionPosition {
        let cluster = line.clusters.first { x <= $0.maxX } ?? line.clusters[line.clusters.count - 1]
        let leftHalf = x < (cluster.minX + cluster.maxX) / 2
        let offset = leftHalf != cluster.isRightToLeft ? cluster.range.lowerBound : cluster.range.upperBound
        return .init(id: text.id, offset: offset)
    }

    // MARK: Ranges

    /// The lower and upper end in reading order. Nil if a text is gone.
    private func ordered(_ range: TextSelectionRange) -> (lower: (text: Int, offset: Int), upper: (text: Int, offset: Int))? {
        guard let anchor = located(range.anchor), let head = located(range.head) else { return nil }
        return anchor <= head ? (anchor, head) : (head, anchor)
    }

    private func located(_ position: TextSelectionPosition) -> (text: Int, offset: Int)? {
        guard let index = indices[position.id], (0...texts[index].length).contains(position.offset) else { return nil }
        return (index, position.offset)
    }

    /// The selected offsets of each touched text, in reading order.
    private func parts(_ range: TextSelectionRange) -> [(text: Int, range: Range<Int>)] {
        guard let (lower, upper) = ordered(range) else { return [] }
        return (lower.text...upper.text).compactMap { index in
            let start = index == lower.text ? lower.offset : 0
            let end = index == upper.text ? upper.offset : texts[index].length
            return start < end ? (index, start..<end) : nil
        }
    }

    package func selectedRanges(_ range: TextSelectionRange) -> [PreparedNodeID: Range<Int>] {
        Dictionary(uniqueKeysWithValues: parts(range).map { (texts[$0.text].id, $0.range) })
    }

    /// Whether every end of the selection still exists.
    package func contains(_ range: TextSelectionRange) -> Bool { ordered(range) != nil }

    package func contains(_ id: PreparedNodeID, _ part: Range<Int>, in range: TextSelectionRange) -> Bool {
        selectedRanges(range)[id].map { $0.overlaps(part) } ?? false
    }

    package var all: TextSelectionRange? {
        guard let first = texts.first, let last = texts.last else { return nil }
        return .init(anchor: .init(id: first.id, offset: 0), head: .init(id: last.id, offset: last.length))
    }

    /// The word at a point; the glyph itself where there is no word.
    package func word(x: Double, y: Double) -> TextSelectionRange? {
        guard let position = position(x: x, y: y), let index = indices[position.id] else { return nil }
        let text = texts[index]
        let hit = cluster(x: x, y: y)?.range ?? max(0, position.offset - 1)..<position.offset
        let range = Self.words(text.text).first { $0.overlaps(hit) || $0.contains(hit.lowerBound) } ?? hit
        return .init(anchor: .init(id: text.id, offset: range.lowerBound), head: .init(id: text.id, offset: range.upperBound))
    }

    package func container(x: Double, y: Double) -> TextSelectionRange? {
        guard let position = position(x: x, y: y), let index = indices[position.id] else { return nil }
        return .init(anchor: .init(id: position.id, offset: 0),
                     head: .init(id: position.id, offset: texts[index].length))
    }

    /// The smallest range with the ends of both, for dragging by whole words
    /// or containers. The first one holds the anchor.
    package func union(_ first: TextSelectionRange, _ second: TextSelectionRange) -> TextSelectionRange? {
        guard let a = ordered(first), let b = ordered(second) else { return nil }
        func position(_ value: (text: Int, offset: Int)) -> TextSelectionPosition {
            .init(id: texts[value.text].id, offset: value.offset)
        }
        return b.lower < a.lower
            ? .init(anchor: position(a.upper), head: position(b.lower))
            : .init(anchor: position(a.lower), head: position(a.upper < b.upper ? b.upper : a.upper))
    }

    // MARK: Keyboard

    /// The position one step before or after `position`.
    package func moved(_ position: TextSelectionPosition, by step: Step, forward: Bool) -> TextSelectionPosition? {
        guard let (index, offset) = located(position) else { return nil }
        let text = texts[index]
        let atEdge = forward ? offset == text.length : offset == 0
        switch step {
        case .document:
            return forward ? all?.head : all?.anchor
        case .line:
            return vertical(from: (index, offset), forward: forward)
        case .container, .word, .character:
            if atEdge {
                let next = index + (forward ? 1 : -1)
                guard texts.indices.contains(next) else { return position }
                let edge = TextSelectionPosition(id: texts[next].id, offset: forward ? 0 : texts[next].length)
                // Stepping into the next text already takes the character step.
                return step == .character ? edge : moved(edge, by: step, forward: forward)
            }
        }
        let target: Int
        switch step {
        case .container:
            target = forward ? text.length : 0
        case .word:
            let words = Self.words(text.text)
            target = forward ? words.first { $0.upperBound > offset }?.upperBound ?? text.length
                : words.last { $0.lowerBound < offset }?.lowerBound ?? 0
        default:
            // A drawn formula is one step, like any other glyph.
            let clusters = text.lines.flatMap(\.clusters).map(\.range)
            if let whole = clusters.first(where: { forward ? $0.contains(offset) : $0.contains(offset - 1) }) {
                target = forward ? whole.upperBound : whole.lowerBound
            } else {
                target = Self.character(in: text.text, from: offset, forward: forward)
            }
        }
        return .init(id: text.id, offset: target)
    }

    private func vertical(from location: (text: Int, offset: Int), forward: Bool) -> TextSelectionPosition? {
        let text = texts[location.text]
        guard let line = line(of: location.offset, in: text) else { return nil }
        let x = caretX(location.offset, in: line)
        let middle = (line.minY + line.maxY) / 2
        var best: (text: Int, line: TextSelectionLine, dy: Double, dx: Double)?
        for (index, candidate) in texts.enumerated() {
            for other in candidate.lines {
                // Lines beside this one overlap its middle and are no step.
                guard forward ? other.minY > middle : other.maxY < middle else { continue }
                let dy = forward ? other.minY - middle : middle - other.maxY
                let dx = max(other.minX - x, x - other.maxX, 0)
                if let best, (best.dy, best.dx) <= (dy, dx) { continue }
                best = (index, other, dy, dx)
            }
        }
        guard let best else { return forward ? all?.head : all?.anchor }
        return position(in: best.line, of: texts[best.text], x: x)
    }

    private func line(of offset: Int, in text: SelectableText) -> TextSelectionLine? {
        text.lines.first { $0.range.map { $0.contains(offset) } ?? false }
            ?? text.lines.last { $0.range.map { $0.lowerBound <= offset } ?? false } ?? text.lines.first
    }

    private func caretX(_ offset: Int, in line: TextSelectionLine) -> Double {
        if let cluster = line.clusters.first(where: { $0.range.contains(offset) }) {
            return cluster.isRightToLeft ? cluster.maxX : cluster.minX
        }
        guard let last = line.clusters.max(by: { $0.range.upperBound < $1.range.upperBound }) else { return line.minX }
        return last.isRightToLeft ? last.minX : last.maxX
    }

    /// The line around a position, to keep the moving end visible.
    package func caret(_ position: TextSelectionPosition) -> TextSelectionRect? {
        guard let (index, offset) = located(position), let line = line(of: offset, in: texts[index]) else { return nil }
        let x = caretX(offset, in: line)
        return .init(minX: x, minY: line.minY, maxX: x + 1, maxY: line.maxY)
    }

    // MARK: Drawing

    /// The highlight of `range` in one text. Neighbouring glyphs share one
    /// rectangle, so a translucent colour does not add up.
    package static func rects(_ range: Range<Int>, lines: [TextSelectionLine]) -> [TextSelectionRect] {
        lines.flatMap { line -> [TextSelectionRect] in
            var result: [TextSelectionRect] = []
            for cluster in line.clusters where cluster.range.overlaps(range) {
                if let last = result.last, cluster.minX - last.maxX < 1 {
                    result[result.count - 1] = .init(minX: last.minX, minY: line.minY,
                        maxX: max(last.maxX, cluster.maxX), maxY: line.maxY)
                } else {
                    result.append(.init(minX: cluster.minX, minY: line.minY, maxX: cluster.maxX, maxY: line.maxY))
                }
            }
            return result
        }
    }

    // MARK: Copying

    /// The selected text. Blocks are separated by an empty line, list items
    /// and table rows by a line break, cells by a tab. A formula or image is
    /// its text in the document.
    package func string(_ range: TextSelectionRange) -> String {
        let parts = parts(range)
        var result = ""
        var previous: SelectableText?
        for part in parts {
            let text = texts[part.text]
            if let previous { result += Self.separator(previous.flow, text.flow) }
            if parts.count > 1, part.range.lowerBound == 0, let item = text.flow.item, startsItem(part.text) {
                result += String(repeating: "  ", count: item.depth) + item.marker + " "
            }
            result += Self.substring(text.text, part.range)
            previous = text
        }
        return result
    }

    private func startsItem(_ index: Int) -> Bool {
        guard let item = texts[index].flow.item else { return false }
        // The text before may belong to an item nested in the same one.
        return !texts[..<index].contains { $0.flow.item?.id == item.id }
    }

    private static func separator(_ first: TextSelectionFlow, _ second: TextSelectionFlow) -> String {
        if let table = first.table, table == second.table { return first.row == second.row ? "\t" : "\n" }
        if let list = first.list, list == second.list { return "\n" }
        return "\n\n"
    }

    // MARK: Text

    private static func substring(_ text: String, _ range: Range<Int>) -> String {
        let units = text.utf16
        let lower = units.index(units.startIndex, offsetBy: range.lowerBound)
        return String(text[lower..<units.index(lower, offsetBy: range.count)])
    }

    private static func words(_ text: String) -> [Range<Int>] {
        var words: [Range<Int>] = []
        func add(_ range: Range<String.Index>) {
            let found = NSRange(range, in: text)
            words.append(found.location..<(found.location + found.length))
        }
        #if canImport(Darwin)
        // The system's word breaks, also for languages without spaces.
        text.enumerateSubstrings(in: text.startIndex..., options: [.byWords, .substringNotRequired]) { _, range, _, _ in
            add(range)
        }
        #else
        for match in text.matches(of: /\w+(?:['’]\w+)*/) { add(match.range) }
        #endif
        return words
    }

    private static func character(in text: String, from offset: Int, forward: Bool) -> Int {
        let range = (text as NSString).rangeOfComposedCharacterSequence(at: forward ? offset : offset - 1)
        return forward ? range.location + range.length : range.location
    }
}

/// Maps the characters of a native text layout to the shown text. They differ
/// where a layout reserves room for artwork: one placeholder character stands
/// for the formula's or image's whole text.
package struct TextSelectionLayoutMap: Sendable, Hashable {
    package enum Piece: Sendable, Hashable {
        /// UTF-16 length, the same in both.
        case text(Int)
        /// One layout character for this many UTF-16 units; 0 for pure room.
        case artwork(Int)
    }

    package let pieces: [Piece]

    package init(_ pieces: [Piece]) { self.pieces = pieces }

    /// A plain text without artwork.
    package init(text: String) { pieces = [.text(text.utf16.count)] }

    /// The shown range of layout characters, nil for pure room.
    package func range(_ layout: Range<Int>) -> Range<Int>? {
        var layoutStart = 0, textStart = 0
        var result: Range<Int>?
        for piece in pieces {
            let (layoutLength, textLength): (Int, Int) = switch piece {
            case .text(let count): (count, count)
            case .artwork(let count): (1, count)
            }
            let part = layout.clamped(to: layoutStart..<(layoutStart + layoutLength))
            if !part.isEmpty {
                let mapped: Range<Int> = switch piece {
                case .text: (part.lowerBound - layoutStart + textStart)..<(part.upperBound - layoutStart + textStart)
                case .artwork: textStart..<(textStart + textLength)
                }
                if !mapped.isEmpty { result = result.map { $0.lowerBound..<mapped.upperBound } ?? mapped }
            }
            layoutStart += layoutLength
            textStart += textLength
        }
        return result
    }

    /// The layout's characters: `units` of the shown text with one object
    /// replacement character for each artwork.
    private func layoutUnits(_ units: [UInt16]) -> [UInt16] {
        var result: [UInt16] = []
        var offset = 0
        for piece in pieces {
            switch piece {
            case .text(let count):
                result += units[min(offset, units.count)..<min(offset + count, units.count)]
                offset += count
            case .artwork(let count):
                result.append(0xFFFC)
                offset += count
            }
        }
        return result
    }

    /// The lines of a native layout by the characters they show.
    ///
    /// A layout counts its characters from every hard line break anew, and it
    /// has a line without glyphs for an empty one. The count therefore starts
    /// again after an empty line and wherever it does not go on.
    package func lines(_ native: [NativeLine], text: String) -> [TextSelectionLine] {
        let units = Array(text.utf16)
        let layout = layoutUnits(units)
        var paragraphs: [Range<Int>] = []
        var start = 0
        for index in layout.indices where Self.isBreak(layout[index]) {
            // CR LF is one break.
            if layout[index] == 0x0D, index + 1 < layout.count, layout[index + 1] == 0x0A { continue }
            let hasReturn = layout[index] == 0x0A && index > start && layout[index - 1] == 0x0D
            paragraphs.append(start..<(hasReturn ? index - 1 : index))
            start = index + 1
        }
        paragraphs.append(start..<layout.count)

        // Lines of one paragraph, then the end of each glyph is the next start.
        var groups: [[Int]] = []
        var last: Int?
        for (index, line) in native.enumerated() {
            let lowest = line.glyphs.map(\.start).min()
            if let last, let lowest, lowest > last {
                groups[groups.count - 1].append(index)
            } else {
                groups.append([index])
            }
            last = line.glyphs.map(\.start).max()
        }
        // An unknown structure selects nothing rather than the wrong text.
        guard groups.count <= paragraphs.count else { return [] }

        var result: [TextSelectionLine] = []
        var bottom: Double?
        for (group, paragraph) in zip(groups, paragraphs) {
            let starts = Set(group.flatMap { native[$0].glyphs.map(\.start) }).sorted()
            var ends: [Int: Int] = [:]
            for (index, start) in starts.enumerated() {
                ends[start] = index + 1 < starts.count ? starts[index + 1] : paragraph.count
            }
            for index in group {
                let line = native[index]
                var clusters: [Range<Int>: TextSelectionCluster] = [:]
                for glyph in line.glyphs {
                    guard let end = ends[glyph.start], glyph.start < end, end <= paragraph.count,
                          let range = range((paragraph.lowerBound + glyph.start)..<(paragraph.lowerBound + end))
                    else { continue }
                    let known = clusters[range]
                    clusters[range] = .init(range: range, minX: min(glyph.minX, known?.minX ?? glyph.minX),
                        maxX: max(glyph.maxX, known?.maxX ?? glyph.maxX), isRightToLeft: glyph.isRightToLeft)
                }
                // Line spacing belongs to the lower line, so a highlight has no gaps.
                result.append(.init(minY: min(line.minY, bottom ?? line.minY), maxY: line.maxY,
                                    clusters: Array(clusters.values)))
                bottom = line.maxY
            }
        }
        return result
    }

    private static func isBreak(_ unit: UInt16) -> Bool { [0x0A, 0x0D, 0x85, 0x2029].contains(unit) }

    /// One line of a native text layout.
    package struct NativeLine: Sendable {
        package struct Glyph: Sendable {
            /// Counted from the layout's lowest character index.
            package let start: Int
            package let minX: Double
            package let maxX: Double
            package let isRightToLeft: Bool

            package init(start: Int, minX: Double, maxX: Double, isRightToLeft: Bool = false) {
                self.start = start
                self.minX = minX
                self.maxX = maxX
                self.isRightToLeft = isRightToLeft
            }
        }

        package let minY: Double
        package let maxY: Double
        package let glyphs: [Glyph]

        package init(minY: Double, maxY: Double, glyphs: [Glyph]) {
            self.minY = minY
            self.maxY = maxY
            self.glyphs = glyphs
        }
    }
}
