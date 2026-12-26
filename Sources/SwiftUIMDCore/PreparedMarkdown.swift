// SPDX-License-Identifier: Apache-2.0
import Foundation
import MarkdownPageMarks
import SwiftGFM

/// Snapshot-local identity, not a persistent document anchor or an edit grant.
public struct PreparedNodeID: Sendable, Hashable {
    public let revision: UUID
    public let path: [Int]
}

/// Explicit parser profile, separate from ordinary GFM configuration.
public enum MarkdownMathRecognition: Sendable, Equatable {
    case disabled, enabled
    /// Explicitly allow inline math in the producer's decoded GFM cell content.
    case enabledIncludingTableCells
}

/// Captured by SwiftGFM before Markdown inline interpretation. The literal
/// and fallback retain producer spelling; origin identifies its authority.
/// Decoded cell spelling is not an exact document byte range.
/// The index is document-local.
/// PreparedNodeID remains the separate revision-scoped occurrence identity.
public struct PreparedFormula: Sendable {
    public let index: Int
    public let literal: String
    public let fallback: String
    public let origin: MarkdownMathOrigin
    /// 0.2.0: exact UTF-8 bytes of the formula's spelling in the source
    /// (Swift-GFM 1.3.0): a display formula covers both fences, an inline
    /// formula its verified `$…$` spelling. Nil for decoded table-cell
    /// formulas, which have no exact source bytes.
    public let utf8Range: MarkdownByteRange?

    init(_ occurrence: MarkdownMathOccurrence, utf8Range: MarkdownByteRange?, indexOffset: Int = 0) {
        index = occurrence.index + indexOffset
        literal = occurrence.literal
        fallback = occurrence.source
        origin = occurrence.origin
        self.utf8Range = utf8Range
    }

    /// 0.2.0 (P1-3): the same formula at another document position.
    init(relocating formula: PreparedFormula, indexShift: Int, byteShift: Int) {
        index = formula.index + indexShift
        literal = formula.literal
        fallback = formula.fallback
        origin = formula.origin
        utf8Range = formula.utf8Range.map {
            MarkdownByteRange(lowerBound: $0.lowerBound + byteShift, upperBound: $0.upperBound + byteShift)
        }
    }
}

/// A read-only render projection; the original source remains available.
public struct PreparedMarkdownDocument: Sendable {
    /// NR10.5 R2a: derived from the exact source bytes, configuration, math
    /// profile and preparer profile. Identical input gives the identical
    /// revision within one process; different input a different one.
    public let revision: UUID
    public let source: String
    public let configuration: MarkdownConfiguration
    public let mathRecognition: MarkdownMathRecognition
    public let containsTablesWithoutMath: Bool
    public let blocks: [PreparedBlock]
    public let diagnostics: [RenderDiagnostic]
    /// 0.2.0 (P1-3): one entry per top-level block, or nil when unknown (a
    /// scoped document); windowed re-preparation then parses everything.
    let facts: [TopLevelFacts]?

    init(revision: UUID, source: String, configuration: MarkdownConfiguration,
         mathRecognition: MarkdownMathRecognition, containsTablesWithoutMath: Bool,
         blocks: [PreparedBlock], diagnostics: [RenderDiagnostic], facts: [TopLevelFacts]? = nil) {
        self.revision = revision
        self.source = source
        self.configuration = configuration
        self.mathRecognition = mathRecognition
        self.containsTablesWithoutMath = containsTablesWithoutMath
        self.blocks = blocks
        self.diagnostics = diagnostics
        self.facts = facts
    }
}

public struct RenderDiagnostic: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        case rawHTML
        case customNode
        case deferredFootnote
    }

    public let kind: Kind
    public let nodeID: PreparedNodeID
    public let sourceRange: MarkdownSourceRange?
}

public struct PreparedBlock: Sendable, Identifiable {
    public enum Content: Sendable {
        case paragraph([PreparedInline])
        case heading(level: Int, content: [PreparedInline])
        case quote([PreparedBlock])
        case list(PreparedList)
        case table(PreparedTable)
        case code(PreparedCode)
        case mathDisplay(PreparedFormula)
        case thematicBreak
        case opaque(OpaqueContent)
        case footnoteDefinition(literal: String, blocks: [PreparedBlock])
    }

    public let id: PreparedNodeID
    /// Raw inclusive backend coordinates, not a byte range.
    public let sourceRange: MarkdownSourceRange?
    public let content: Content
    /// 0.2.0: the exact UTF-8 byte range of this block in
    /// `PreparedMarkdownDocument.source`, from Swift-GFM 1.3.0. Trailing
    /// blank lines are excluded. Nil only when the producer reports none.
    public let utf8Range: MarkdownByteRange?
    /// 0.2.0: identity of what this block renders, stable across document
    /// revisions. See ``BlockContentKey``.
    public let contentKey: BlockContentKey
    /// 0.2.0: the GitHub alert of a top-level block quote (`> [!NOTE]`),
    /// recognized by Swift-GFM 1.3.0. The quote's content still begins with
    /// the marker; the views show the alert's title in its place.
    public let alert: MarkdownAlert.Kind?
    /// How many leading inlines of the alert's first paragraph are the
    /// marker and the line break after it. Zero without an alert.
    package let alertMarkerCount: Int

    /// Whether the block only holds the comments that mark pages for exports, such as
    /// `<!-- page: landscape -->`. Views of a whole document leave it out. A misspelled comment is no mark, so its
    /// author sees it.
    public var isPageMark: Bool {
        guard id.path.count == 1, case .opaque(.html(let literal)) = content else { return false }
        let marks = PageMark.marks(in: literal)
        return !marks.isEmpty && marks.allSatisfy { if case .unknown = $0 { false } else { true } }
    }
}

public struct PreparedList: Sendable {
    public let style: MarkdownListStyle
    public let tight: Bool
    public let items: [PreparedListItem]
}

public struct PreparedListItem: Sendable, Identifiable {
    public let id: PreparedNodeID
    public let sourceRange: MarkdownSourceRange?
    public let backendIndex: Int
    /// nil for an ordinary item; false/true for an unchecked/checked task.
    public let checked: Bool?
    public let blocks: [PreparedBlock]
}

public struct PreparedTable: Sendable {
    public let alignments: [MarkdownTableAlignment]
    public let rows: [PreparedTableRow]
}

public struct PreparedTableRow: Sendable, Identifiable {
    public let id: PreparedNodeID
    public let sourceRange: MarkdownSourceRange?
    public let isHeader: Bool
    public let cells: [PreparedTableCell]
}

public struct PreparedTableCell: Sendable, Identifiable {
    public let id: PreparedNodeID
    public let sourceRange: MarkdownSourceRange?
    public let content: [PreparedInline]
}

public struct PreparedCode: Sendable {
    public let literal: String
    public let info: String
    public let fence: MarkdownCodeFence?
}

/// Inert backend values, not necessarily exact excerpts of the original source.
public enum OpaqueContent: Sendable, Equatable {
    case html(String)
    case custom(onEnter: String, onExit: String, hasChildren: Bool)
}

public struct InlineTraits: OptionSet, Sendable, Hashable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }
    public static let emphasis = Self(rawValue: 1 << 0)
    public static let strong = Self(rawValue: 1 << 1)
    public static let strikethrough = Self(rawValue: 1 << 2)
}

/// Parsed destination metadata only. It grants no network or file access.
public struct LinkReference: Sendable, Equatable {
    public let destination: String
    public let title: String
}

public struct PreparedImage: Sendable {
    public let destination: String
    public let title: String
    public let alt: [PreparedInline]
}

public struct PreparedInline: Sendable, Identifiable {
    public enum Content: Sendable {
        case text(String)
        case softBreak
        case hardBreak
        case code(String)
        case mathInline(PreparedFormula)
        case image(PreparedImage)
        case opaque(OpaqueContent)
        case footnoteReference(literal: String)
    }

    public let id: PreparedNodeID
    public let sourceRange: MarkdownSourceRange?
    /// 0.2.0: exact UTF-8 source bytes of this run where Swift-GFM 1.3.0
    /// reports them: an inline formula's `$…$` spelling. Nil otherwise.
    public let utf8Range: MarkdownByteRange?
    public let traits: InlineTraits
    /// Actual outer-to-inner typed inline ancestry, including a semantic
    /// leaf role where applicable. Traits remain a compatibility summary.
    public let semanticRolePath: [SemanticStyleContract.DocumentStyleRole]
    public let link: LinkReference?
    public let content: Content
}
