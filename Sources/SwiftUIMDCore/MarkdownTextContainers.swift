// SPDX-License-Identifier: Apache-2.0
import Foundation

/// One piece of text that a native view lays out as a whole: a paragraph, a
/// heading, a table cell or a code block. A search hit can span several
/// formatted runs, but never two containers.
///
/// `text` is the text the view shows, not a Markdown excerpt: list markers,
/// a code block's info string and other chrome are not part of it. All
/// offsets into it are UTF-8 bytes.
public struct MarkdownTextContainer: Sendable, Hashable, Identifiable {
    public enum Kind: Sendable, Hashable {
        case paragraph
        case heading(level: Int)
        case tableCell
        case code
        /// A display formula; `text` is its delimited source.
        case formula
        /// A raw HTML block, shown as its source.
        case rawHTML
        /// The text preview of a block the views do not render.
        case preview
    }

    /// The paragraph, heading, cell or code block. Valid for one revision.
    public let id: PreparedNodeID
    /// The nearest block that a view can scroll to: the table of a cell,
    /// otherwise the container itself.
    public let blockID: PreparedNodeID
    public let kind: Kind
    public let text: String
    /// UTF-8 ranges of `text` that stand for a formula or an image. The view
    /// may draw artwork there instead of the text.
    public let artworkRanges: [Range<Int>]
}

extension PreparedMarkdownDocument {
    /// The document's text containers in reading order, endnotes last.
    ///
    /// The result is derived from the prepared blocks without parsing. It
    /// grows with the document, so make it once per revision and off the
    /// main actor for long documents.
    public func textContainers() -> [MarkdownTextContainer] {
        let display = PreparedDisplayDocument(self)
        var collector = TextContainerCollector(endnotes: SemanticEndnoteIndex.prepare(display),
            rawHTML: RawHTMLHighlightInventory.prepare(display))
        for (block, shown) in zip(blocks, display.blocks) where !block.isPageMark { collector.collect(shown) }
        return collector.containers
    }
}

private struct TextContainerCollector {
    let endnotes: SemanticEndnoteIndex?
    let rawHTML: RawHTMLHighlightInventory?
    var containers: [MarkdownTextContainer] = []

    mutating func collect(_ block: BlockDisplayProjection) {
        switch block.content {
        case .paragraph(let text):
            add(text, id: block.id, blockID: block.id, kind: .paragraph)
        case .heading(let level, let text):
            add(text, id: block.id, blockID: block.id, kind: .heading(level: level))
        case .code(let code):
            add(codeDisplayText(code.literal), id: block.id, kind: .code)
        case .mathDisplay(let formula):
            add(formula.fallback, id: block.id, kind: .formula,
                artworkRanges: [0..<formula.fallback.utf8.count])
        case .thematicBreak:
            break
        case .quote(let children):
            for child in children { collect(child) }
        case .list(let list):
            for item in list.items {
                for child in item.blocks { collect(child) }
            }
        case .table(let table):
            for row in table.rows {
                for cell in row.cells {
                    add(cell.content, id: cell.id, blockID: block.id, kind: .tableCell)
                }
            }
        case .deferred(let preview):
            if preview.kind == .footnote, let note = endnotes?.notes.first(where: { $0.id == block.id }) {
                for child in note.blocks { collect(child) }
            } else if preview.kind == .rawHTML, let html = rawHTML?.source(for: block.id) {
                add(codeDisplayText(html.source), id: block.id, kind: .rawHTML)
            } else {
                add(preview.text, id: block.id, kind: .preview)
            }
        }
    }

    private mutating func add(_ projection: InlineTextProjection, id: PreparedNodeID,
                              blockID: PreparedNodeID, kind: MarkdownTextContainer.Kind) {
        var text = ""
        var length = 0
        var artwork: [Range<Int>] = []
        for run in projection.runs {
            // The views show a resolved endnote reference as its number.
            let value = endnotes?.reference(for: run.id).map { String($0.number) } ?? run.text
            let end = length + value.utf8.count
            if run.role == .mathInline || run.role == .imageFallback { artwork.append(length..<end) }
            text += value
            length = end
        }
        append(.init(id: id, blockID: blockID, kind: kind, text: text, artworkRanges: artwork))
    }

    private mutating func add(_ text: String, id: PreparedNodeID, kind: MarkdownTextContainer.Kind,
                              artworkRanges: [Range<Int>] = []) {
        append(.init(id: id, blockID: id, kind: kind, text: text, artworkRanges: artworkRanges))
    }

    private mutating func append(_ container: MarkdownTextContainer) {
        guard !container.text.isEmpty else { return }
        containers.append(container)
    }
}

/// NR09E: drops exactly one final line terminator for display only.
package func codeDisplayText(_ literal: String) -> String {
    // Swift treats "\r\n" as one character.
    guard let last = literal.last, last == "\n" || last == "\r" || last == "\r\n" else { return literal }
    return String(literal.dropLast())
}

/// One marked range in a text container, for example a search hit.
public struct MarkdownTextMark: Sendable, Hashable {
    public enum Role: Sendable, Hashable {
        case match
        /// The match the reader is at. It wins where marks overlap.
        case current
    }

    public let containerID: PreparedNodeID
    /// UTF-8 offsets into ``MarkdownTextContainer/text``.
    public let utf8Range: Range<Int>
    public let role: Role

    public init(containerID: PreparedNodeID, utf8Range: Range<Int>, role: Role = .match) {
        self.containerID = containerID
        self.utf8Range = utf8Range
        self.role = role
    }

    /// Marks a range that a search in `container.text` returned.
    public init(_ range: Range<String.Index>, in container: MarkdownTextContainer, role: Role = .match) {
        let utf8 = container.text.utf8
        let lower = utf8.distance(from: utf8.startIndex, to: range.lowerBound)
        self.init(containerID: container.id,
            utf8Range: lower..<(lower + utf8.distance(from: range.lowerBound, to: range.upperBound)),
            role: role)
    }
}

/// The marks of one document revision. Views of another revision do not draw
/// them, and marks of another revision are dropped here.
public struct MarkdownTextMarks: Sendable, Equatable {
    public let revision: UUID
    private let byContainer: [PreparedNodeID: [MarkdownTextMark]]

    public init(revision: UUID, _ marks: [MarkdownTextMark]) {
        self.revision = revision
        byContainer = Dictionary(grouping: marks.filter {
            $0.containerID.revision == revision && !$0.utf8Range.isEmpty
        }, by: \.containerID)
    }

    public var isEmpty: Bool { byContainer.isEmpty }

    /// The marks inside `block`, addressed for a view that presents the same
    /// block content as `presented`. A block view keeps its presentation, and
    /// therefore its node identities, when only other blocks changed.
    package func segments(in block: PreparedNodeID?, presentedAs presented: PreparedNodeID?)
        -> [PreparedNodeID: [MarkdownTextMarkSegment]] {
        guard let block, let presented else { return byContainer.mapValues(MarkdownTextMarkSegment.flatten) }
        guard block.revision == revision else { return [:] }
        var result: [PreparedNodeID: [MarkdownTextMarkSegment]] = [:]
        for (id, marks) in byContainer where id.path.starts(with: block.path) {
            let target = PreparedNodeID(revision: presented.revision,
                path: presented.path + id.path.dropFirst(block.path.count))
            result[target] = MarkdownTextMarkSegment.flatten(marks)
        }
        return result
    }
}

/// Sorted, disjoint paint ranges of one container.
package struct MarkdownTextMarkSegment: Sendable, Equatable {
    package let utf8Range: Range<Int>
    package let role: MarkdownTextMark.Role

    package init(utf8Range: Range<Int>, role: MarkdownTextMark.Role) {
        self.utf8Range = utf8Range
        self.role = role
    }

    /// Adjacent ranges of one role merge; `.current` wins over `.match`.
    package static func flatten(_ marks: [MarkdownTextMark]) -> [Self] {
        var changes: [Int: (match: Int, current: Int)] = [:]
        for mark in marks where !mark.utf8Range.isEmpty {
            for (offset, step) in [(mark.utf8Range.lowerBound, 1), (mark.utf8Range.upperBound, -1)] {
                switch mark.role {
                case .match: changes[offset, default: (0, 0)].match += step
                case .current: changes[offset, default: (0, 0)].current += step
                }
            }
        }
        var result: [Self] = []
        var match = 0, current = 0
        var open: (start: Int, role: MarkdownTextMark.Role)?
        for offset in changes.keys.sorted() {
            guard let change = changes[offset] else { continue }
            match += change.match
            current += change.current
            let role: MarkdownTextMark.Role? = current > 0 ? .current : match > 0 ? .match : nil
            guard role != open?.role else { continue }
            if let open { result.append(.init(utf8Range: open.start..<offset, role: open.role)) }
            open = role.map { (offset, $0) }
        }
        return result
    }
}

extension [MarkdownTextMarkSegment] {
    /// `.current` if any segment has it; nil without segments.
    package var strongestRole: MarkdownTextMark.Role? {
        contains { $0.role == .current } ? .current : first?.role
    }

    /// The parts inside `range`, relative to its start.
    package func clipped(to range: Range<Int>) -> Self {
        compactMap { segment in
            let part = segment.utf8Range.clamped(to: range)
            guard !part.isEmpty else { return nil }
            return .init(utf8Range: (part.lowerBound - range.lowerBound)..<(part.upperBound - range.lowerBound),
                role: segment.role)
        }
    }
}

extension AttributedString {
    /// Consecutive ranges that cover the text, split at the segments' UTF-8
    /// offsets. A segment that ends beyond the text or inside a Unicode
    /// scalar is ignored.
    package func parts(at segments: [MarkdownTextMarkSegment])
        -> [(range: Range<AttributedString.Index>, role: MarkdownTextMark.Role?)] {
        let wanted = Set(segments.flatMap { [$0.utf8Range.lowerBound, $0.utf8Range.upperBound] })
        var indices: [Int: AttributedString.Index] = [:]
        let scalars = unicodeScalars
        var offset = 0
        for index in scalars.indices {
            if wanted.contains(offset) { indices[offset] = index }
            offset += UTF8.width(scalars[index])
        }
        if wanted.contains(offset) { indices[offset] = endIndex }

        var parts: [(range: Range<AttributedString.Index>, role: MarkdownTextMark.Role?)] = []
        var position = startIndex
        for segment in segments {
            guard let lower = indices[segment.utf8Range.lowerBound],
                  let upper = indices[segment.utf8Range.upperBound] else { continue }
            if position < lower { parts.append((position..<lower, nil)) }
            parts.append((lower..<upper, segment.role))
            position = upper
        }
        if position < endIndex { parts.append((position..<endIndex, nil)) }
        return parts
    }
}
