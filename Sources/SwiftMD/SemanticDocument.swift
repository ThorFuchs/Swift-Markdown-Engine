// SPDX-License-Identifier: Apache-2.0
import SwiftGFM

/// A Markdown document projected once into the semantic model that every
/// Swift-MD writer reads.
///
/// The projection resolves what writers would otherwise each decide on their
/// own: GitHub alerts, display and inline math, diagram and math fences,
/// footnote numbering, heading anchors, image alternative text, and UTF-8 byte
/// ranges for every block. Rendering engines for math, diagrams and images are
/// not part of Swift-MD; see ``ArtifactRequest`` and ``ArtifactStore``.
public struct SemanticDocument: Sendable, Hashable {
    /// The Markdown source the document was parsed from.
    public let source: String
    /// The top-level blocks in document order.
    public let blocks: [SemanticBlock]
    /// Referenced footnotes, numbered by first reference.
    ///
    /// Definitions that are never referenced are omitted, as on GitHub.
    public let footnotes: [SemanticFootnote]
    /// Problems found while projecting the source: those with formulas, then those with ``PagePart`` marks.
    public let diagnostics: [SemanticDiagnostic]

    /// Creates a document from already projected parts.
    public init(
        source: String, blocks: [SemanticBlock], footnotes: [SemanticFootnote],
        diagnostics: [SemanticDiagnostic] = []
    ) {
        self.source = source
        self.blocks = blocks
        self.footnotes = footnotes
        self.diagnostics = diagnostics
        var index: [Int: Int] = [:]
        for (position, footnote) in footnotes.enumerated() where index[footnote.number] == nil {
            index[footnote.number] = position
        }
        footnoteIndex = index
    }

    /// Positions in ``footnotes`` by number.
    private let footnoteIndex: [Int: Int]

    /// The footnote with a number, if there is one.
    public func footnote(_ number: Int) -> SemanticFootnote? {
        footnoteIndex[number].map { footnotes[$0] }
    }

    /// Every artifact a writer may ask for, deduplicated, in document order.
    ///
    /// Hosts render these up front, for example with Swift-KaTeX and
    /// Swift-Mermaid, and hand the results to a writer in an ``ArtifactStore``.
    public var artifactRequests: [ArtifactRequest] {
        var seen = Set<ArtifactRequest>()
        var result: [ArtifactRequest] = []
        func add(_ request: ArtifactRequest) {
            if seen.insert(request).inserted { result.append(request) }
        }
        func visit(_ inlines: [SemanticInline]) {
            for inline in inlines {
                switch inline {
                case .math(let tex): add(.math(tex: tex, display: false))
                case .image(let destination, _, _): add(.image(destination: destination))
                case .emphasis(let children), .strong(let children), .strikethrough(let children):
                    visit(children)
                case .link(_, _, let children): visit(children)
                default: break
                }
            }
        }
        func visit(_ blocks: [SemanticBlock]) {
            for block in blocks {
                switch block.content {
                case .paragraph(let inlines), .heading(_, _, let inlines): visit(inlines)
                case .quote(let children), .alert(_, let children): visit(children)
                case .math(let tex): add(.math(tex: tex, display: true))
                case .diagram(let language, let source): add(.diagram(language: language, source: source))
                case .list(_, _, let items):
                    for item in items { visit(item.blocks) }
                case .table(_, let rows):
                    for row in rows { for cell in row.cells { visit(cell) } }
                case .code, .rule, .html: break
                }
            }
        }
        visit(blocks)
        for footnote in footnotes { visit(footnote.blocks) }
        return result
    }

    /// The headings in document order, for outlines and navigation.
    public var headings: [SemanticHeading] {
        var result: [SemanticHeading] = []
        func visit(_ blocks: [SemanticBlock]) {
            for block in blocks {
                switch block.content {
                case .heading(let level, let anchor, let inlines):
                    result.append(
                        SemanticHeading(level: level.clampedHeadingLevel, anchor: anchor, text: inlines.plainText))
                case .quote(let children), .alert(_, let children): visit(children)
                case .list(_, _, let items):
                    for item in items { visit(item.blocks) }
                default: break
                }
            }
        }
        visit(blocks)
        return result
    }
}

/// One block and, when the source supplied positions, its exact UTF-8 range.
public struct SemanticBlock: Sendable, Hashable {
    /// What the block contains.
    public let content: SemanticBlockContent
    /// The block's UTF-8 byte range in ``SemanticDocument/source``.
    public let byteRange: MarkdownByteRange?

    /// Creates a block.
    public init(_ content: SemanticBlockContent, byteRange: MarkdownByteRange? = nil) {
        self.content = content
        self.byteRange = byteRange
    }
}

/// The kinds of block content. New cases are a major version change.
public indirect enum SemanticBlockContent: Sendable, Hashable {
    /// A paragraph.
    case paragraph([SemanticInline])
    /// A heading with its level (1–6) and a unique, GitHub-style anchor.
    case heading(level: Int, anchor: String, [SemanticInline])
    /// A block quote that is not an alert.
    case quote([SemanticBlock])
    /// A GitHub alert, such as `> [!NOTE]`, without its marker.
    case alert(MarkdownAlert.Kind, [SemanticBlock])
    /// A code block. `language` is the first word of the info string, if any.
    case code(language: String?, literal: String)
    /// Display math: a `$$` block or a fenced block whose language is a math language.
    case math(tex: String)
    /// A fenced block whose language names a diagram language, such as `mermaid`.
    case diagram(language: String, source: String)
    /// A list.
    case list(SemanticListMarker, tight: Bool, [SemanticListItem])
    /// A table. The first row is the header row.
    case table([MarkdownTableAlignment], [SemanticTableRow])
    /// A thematic break.
    case rule
    /// A raw HTML block, unprocessed. Writers decide how to treat it.
    case html(String)
}

/// Inline content. New cases are a major version change.
public indirect enum SemanticInline: Sendable, Hashable {
    /// Text.
    case text(String)
    /// Inline code.
    case code(String)
    /// Emphasis.
    case emphasis([SemanticInline])
    /// Strong emphasis.
    case strong([SemanticInline])
    /// Strikethrough.
    case strikethrough([SemanticInline])
    /// A link.
    case link(destination: String, title: String, [SemanticInline])
    /// An image with its plain-text alternative.
    case image(destination: String, title: String, alt: String)
    /// Inline math.
    case math(tex: String)
    /// A reference to ``SemanticDocument/footnotes`` by 1-based number.
    case footnoteReference(Int)
    /// A soft line break.
    case softBreak
    /// A hard line break.
    case lineBreak
    /// Raw inline HTML, unprocessed.
    case html(String)
}

/// A list marker.
public enum SemanticListMarker: Sendable, Hashable {
    /// A bullet list.
    case bullet
    /// A numbered list with its start number and delimiter.
    case ordered(start: Int, delimiter: MarkdownListDelimiter)
}

/// A list item. `task` is `nil` for an ordinary item and the checked state for a task item.
public struct SemanticListItem: Sendable, Hashable {
    /// The task state, or `nil` for an ordinary item.
    public let task: Bool?
    /// The item's blocks.
    public let blocks: [SemanticBlock]

    /// Creates a list item.
    public init(task: Bool?, blocks: [SemanticBlock]) {
        self.task = task
        self.blocks = blocks
    }
}

/// A table row and its cells.
public struct SemanticTableRow: Sendable, Hashable {
    /// Whether this is the header row.
    public let isHeader: Bool
    /// The cells, each a sequence of inlines.
    public let cells: [[SemanticInline]]

    /// Creates a table row.
    public init(isHeader: Bool, cells: [[SemanticInline]]) {
        self.isHeader = isHeader
        self.cells = cells
    }
}

/// A footnote definition and the number readers see.
public struct SemanticFootnote: Sendable, Hashable {
    /// The 1-based number, in order of first reference.
    public let number: Int
    /// The label as written in the source.
    public let label: String
    /// The definition's blocks.
    public let blocks: [SemanticBlock]

    /// Creates a footnote.
    public init(number: Int, label: String, blocks: [SemanticBlock]) {
        self.number = number
        self.label = label
        self.blocks = blocks
    }
}

/// A heading for outlines and navigation.
public struct SemanticHeading: Sendable, Hashable {
    /// The level, 1–6.
    public let level: Int
    /// The unique anchor used by every writer.
    public let anchor: String
    /// The heading's plain text.
    public let text: String
}

extension Array where Element == SemanticInline {
    /// The plain text of these inlines: markup removed, math as TeX, breaks as spaces.
    public var plainText: String {
        var result = ""
        for inline in self {
            switch inline {
            case .text(let value), .code(let value): result += value
            case .math(let tex): result += tex
            case .emphasis(let children), .strong(let children), .strikethrough(let children):
                result += children.plainText
            case .link(_, _, let children): result += children.plainText
            case .image(_, _, let alt): result += alt
            case .softBreak, .lineBreak: result += " "
            case .footnoteReference, .html: break
            }
        }
        return result
    }
}
