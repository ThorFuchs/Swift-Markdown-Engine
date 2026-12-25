// SPDX-License-Identifier: Apache-2.0
import MarkdownPageMarks
import SwiftGFM

/// A part of a document with pages of its own.
///
/// The source marks it with HTML comments, each on a line of its own outside lists and quotes. Other Markdown
/// programs don't show them.
///
/// ```markdown
/// <!-- page: landscape -->
///
/// | A | wide | table |
///
/// <!-- page: end -->
/// ```
///
/// Writers with pages start and end the part on a new page. No writer shows the comments. A part ends at the next
/// mark or at the end of the document. If that isn't `<!-- page: end -->`, ``SemanticDocument/diagnostics`` say so.
public struct PagePart: Sendable, Hashable {
    /// What the pages are for.
    public enum Kind: String, Sendable, Hashable, CaseIterable {
        /// Wide pages, such as for a table.
        case landscape
        /// An index in narrow columns.
        case index
    }

    /// What the pages are for.
    public let kind: Kind
    /// The positions of its blocks in ``SemanticDocument/blocks``, without the marks around them.
    public let blocks: Range<Int>

    /// Creates a part.
    public init(kind: Kind, blocks: Range<Int>) {
        self.kind = kind
        self.blocks = blocks
    }

    /// Whether raw HTML of a block consists of comments with a mark for pages, also a misspelled one. For hosts that
    /// read Markdown in their own way and have to leave the marks out.
    public static func isMark(_ html: String) -> Bool { PageMark.isMark(html) }
}

/// How the Typst and LaTeX writers start a part with pages of its own.
public enum PagePartCommands: Sendable, Hashable {
    /// With what the language has: turned paper, or two columns.
    case plain
    /// With the functions or environments of a page style from Swift-Styles 0.6 or later, which the document must
    /// load. A part that begins with a heading of this level starts a chapter.
    case pageStyle(chapterLevel: Int)
}

extension SemanticDocument {
    /// The parts with pages of their own, in document order. A part without blocks is left out.
    public var pageParts: [PagePart] {
        pageRuns.compactMap { run in run.kind.map { PagePart(kind: $0, blocks: run.blocks) } }
    }

    /// Blocks that follow each other on the same kind of page. The kind is nil for the pages of the document.
    package struct PageRun: Sendable, Hashable {
        package let kind: PagePart.Kind?
        package let blocks: Range<Int>

        package init(kind: PagePart.Kind?, blocks: Range<Int>) {
            self.kind = kind
            self.blocks = blocks
        }
    }

    /// The blocks in runs. Marks are in none of them, unless a mark is unknown.
    package var pageRuns: [PageRun] {
        var runs: [PageRun] = []
        var kind: PagePart.Kind?
        var start = blocks.startIndex
        func close(at end: Int) {
            // Unknown marks alone fill no page.
            guard start < end, blocks[start..<end].contains(where: { !$0.isPageMark }) else { return }
            runs.append(PageRun(kind: kind, blocks: start..<end))
        }
        for (index, block) in blocks.enumerated() {
            guard case .html(let literal) = block.content else { continue }
            for mark in PageMark.marks(in: literal) {
                guard case .unknown = mark else {
                    close(at: index)
                    start = index + 1
                    if case .start(let next) = mark { kind = PagePart.Kind(next) } else { kind = nil }
                    continue
                }
            }
        }
        close(at: blocks.endIndex)
        return runs
    }

    /// Whether a run begins with a heading of a level.
    package func starts(_ run: PageRun, withHeadingOf level: Int) -> Bool {
        guard let block = blocks[run.blocks].first(where: { !$0.isPageMark }),
            case .heading(let found, _, _) = block.content
        else { return false }
        return found.clampedHeadingLevel == level
    }
}

/// The writers read marks through this module.
package typealias PageMark = MarkdownPageMarks.PageMark

extension PagePart.Kind {
    init(_ kind: PageMark.Kind) {
        switch kind {
        case .landscape: self = .landscape
        case .index: self = .index
        }
    }
}

extension SemanticBlock {
    /// Whether the block only holds marks for pages, which writers leave out.
    package var isPageMark: Bool {
        if case .html(let literal) = content { PageMark.isMark(literal) } else { false }
    }
}

/// Finds marks that don't work as their author meant them.
struct PageMarkCheck {
    private(set) var diagnostics: [SemanticDiagnostic] = []
    private var open: (kind: PageMark.Kind, range: MarkdownByteRange?)?

    init(blocks: [SemanticBlock], footnotes: [SemanticFootnote]) {
        for block in blocks {
            guard case .html(let literal) = block.content else {
                misplaced(in: [block])
                continue
            }
            for mark in PageMark.marks(in: literal) { read(mark, at: block.byteRange) }
        }
        reportOpen()
        for footnote in footnotes { misplaced(in: footnote.blocks, isNested: true) }
    }

    private mutating func read(_ mark: PageMark, at range: MarkdownByteRange?) {
        switch mark {
        case .start(let kind):
            reportOpen()
            open = (kind, range)
        case .end:
            if open == nil { report("“page: end” ends no part, because none has started.", range) }
            open = nil
        case .unknown(let words):
            report("“\(words)” is no mark for pages. The marks are “page: landscape”, “page: index” and “page: end”.", range)
        }
    }

    private mutating func reportOpen() {
        guard let open else { return }
        report("The part “page: \(open.kind.rawValue)” has no “page: end”. It goes on to the next mark or the end.", open.range)
    }

    private mutating func misplaced(in blocks: [SemanticBlock], isNested: Bool = false) {
        for block in blocks {
            switch block.content {
            case .html(let literal):
                if isNested, PageMark.isMark(literal) { reportMisplaced(block.byteRange) }
            case .paragraph(let inlines), .heading(_, _, let inlines):
                if Self.hasMark(inlines) { reportMisplaced(block.byteRange) }
            case .quote(let children), .alert(_, let children): misplaced(in: children, isNested: true)
            case .list(_, _, let items): for item in items { misplaced(in: item.blocks, isNested: true) }
            case .table(_, let rows):
                if rows.contains(where: { $0.cells.contains(where: Self.hasMark) }) { reportMisplaced(block.byteRange) }
            case .code, .math, .diagram, .rule: break
            }
        }
    }

    private static func hasMark(_ inlines: [SemanticInline]) -> Bool {
        inlines.contains { inline in
            switch inline {
            case .html(let literal): PageMark.isMark(literal)
            case .emphasis(let children), .strong(let children), .strikethrough(let children), .link(_, _, let children):
                hasMark(children)
            default: false
            }
        }
    }

    private mutating func reportMisplaced(_ range: MarkdownByteRange?) {
        report("A mark for pages needs a line of its own, outside lists, quotes and footnotes.", range)
    }

    private mutating func report(_ message: String, _ range: MarkdownByteRange?) {
        diagnostics.append(SemanticDiagnostic(code: .pageMark, message: message, byteRange: range))
    }
}
