// SPDX-License-Identifier: Apache-2.0
import SwiftGFM
import SwiftMD

/// A block identity that survives edits. Fresh documents number their blocks
/// from 1; a reconciled snapshot keeps the identity of every untouched block
/// and of a block edited in place.
public struct BlockID: Sendable, Hashable, Comparable, CustomStringConvertible {
    /// The raw value, unique within one document history.
    public let rawValue: UInt64
    /// Creates an identity.
    public init(_ rawValue: UInt64) { self.rawValue = rawValue }
    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
    public var description: String { "b\(rawValue)" }
}

/// A source revision. Numbers increase with every accepted change.
public struct DocumentRevision: Sendable, Hashable, Comparable, CustomStringConvertible {
    /// The revision number, starting at 1.
    public let number: Int
    /// Creates a revision.
    public init(_ number: Int) { self.number = number }
    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.number < rhs.number }
    public var description: String { "r\(number)" }
}

/// Identity of one occurrence: the revision it was read from, its block and
/// its position among that block's occurrences.
public struct OccurrenceID: Sendable, Hashable, CustomStringConvertible {
    /// The revision of the snapshot.
    public let revision: DocumentRevision
    /// The block the occurrence belongs to.
    public let block: BlockID
    /// Zero-based position among the block's occurrences, in source order.
    public let ordinal: Int

    package init(revision: DocumentRevision, block: BlockID, ordinal: Int) {
        self.revision = revision
        self.block = block
        self.ordinal = ordinal
    }

    public var description: String { "\(revision)/\(block)#\(ordinal)" }
}

/// The kind of a top-level block, decided once for every consumer.
public enum BlockKind: String, Sendable, Hashable {
    case heading, paragraph, quote, alert, code, math, diagram, list, table, rule, html
    case footnoteDefinition = "footnote-definition"
}

/// A cheap description of one top-level block: enough to lay out a lazy
/// reader, reconcile identities and key cached work.
public struct BlockDescriptor: Sendable, Hashable {
    /// The block's stable identity.
    public let id: BlockID
    /// Position among the snapshot's blocks, in source order.
    public let index: Int
    /// What the block is.
    public let kind: BlockKind
    /// Exact original byte range, from the first syntax byte to the last
    /// content byte (no trailing line ending).
    public let span: Range<Int>
    /// SHA-256 of the kind and the block's normalized text. Equal content
    /// gives equal digests in LF, CRLF and BOM variants.
    public let contentDigest: String
    /// Number of occurrences in the block.
    public let occurrenceCount: Int
    /// Number of lines in the block, a layout estimate for lazy readers.
    public let lineCount: Int
    /// Index into ``DocumentSnapshot/semantic`` blocks, nil for footnote definitions.
    public let semanticIndex: Int?
    /// The level of a heading, 1 to 6; nil for every other kind. Sections
    /// for zoom and outlines are derived from it.
    public let headingLevel: Int?
}

/// One use of semantically relevant content, in source order.
public struct Occurrence: Sendable, Hashable {
    /// What the occurrence is.
    public enum Kind: Sendable, Hashable {
        /// Inline math, `$…$`.
        case inlineMath
        /// Display math, `$$…$$` or a math fence.
        case displayMath
        /// A fenced diagram in a diagram language.
        case diagram(language: String)
        /// A fenced or indented code block; math and diagrams inside stay literal.
        case code(language: String?)
        /// An image.
        case image
        /// A link, its destination resolved from inline or reference syntax.
        case link
        /// A footnote reference, with the number readers see.
        case footnoteReference(number: Int)
        /// A heading and its document-wide unique anchor.
        case heading(level: Int, anchor: String)

        /// Short, stable name used in traces.
        public var name: String {
            switch self {
            case .inlineMath: "math.inline"
            case .displayMath: "math.display"
            case .diagram(let language): "diagram.\(language)"
            case .code(let language): "code" + (language.map { ".\($0)" } ?? "")
            case .image: "image"
            case .link: "link"
            case .footnoteReference: "footnote-ref"
            case .heading: "heading"
            }
        }

        /// Whether an artifact provider renders this occurrence.
        public var isRich: Bool {
            switch self {
            case .inlineMath, .displayMath, .diagram, .image: true
            default: false
            }
        }
    }

    /// How exactly ``span`` is known.
    public enum SpanPrecision: String, Sendable, Hashable {
        /// Verified UTF-8 byte range of the delimited spelling.
        case exact
        /// Derived from backend line and column positions.
        case backend
        /// Not available, for example decoded table-cell math.
        case unavailable
    }

    /// The occurrence's identity.
    public let id: OccurrenceID
    /// What it is.
    public let kind: Kind
    /// Original byte range, when known.
    public let span: Range<Int>?
    /// How exactly the span is known.
    public let precision: SpanPrecision
    /// TeX for math, source for diagrams and code, destination for links
    /// and images, the label for footnote references, text for headings.
    public let payload: String
}

/// A problem found while reading the source, with its original location.
public struct EngineDiagnostic: Sendable, Hashable, CustomStringConvertible {
    /// Severity of a diagnostic.
    public enum Severity: String, Sendable, Hashable { case note, warning, error }
    /// Stable identifier, such as `unclosed-display-math`.
    public let code: String
    /// Severity.
    public let severity: Severity
    /// Explanation.
    public let message: String
    /// Original byte range, when known.
    public let span: Range<Int>?
    /// The occurrence concerned, when there is one.
    public let occurrence: OccurrenceID?

    /// Creates a diagnostic.
    public init(
        code: String, severity: Severity, message: String, span: Range<Int>? = nil, occurrence: OccurrenceID? = nil
    ) {
        self.code = code
        self.severity = severity
        self.message = message
        self.span = span
        self.occurrence = occurrence
    }

    public var description: String {
        let location = span.map { " @\($0.lowerBound)..\($0.upperBound)" } ?? ""
        return "\(severity.rawValue) \(code)\(location): \(message)"
    }
}

/// Settings that decide meaning, shared by every execution path.
public struct SemanticOptions: Sendable, Hashable {
    /// Fence languages read as display math, lowercased.
    public var mathLanguages: Set<String>
    /// Fence languages read as diagrams, lowercased.
    public var diagramLanguages: Set<String>
    /// Deepest nesting accepted.
    public var maximumDepth: Int
    /// Whether a leading YAML block (``FrontMatter``) is read as metadata
    /// instead of Markdown. Off in ``standard`` so interactive paths keep
    /// every byte in a block; on in ``publication``.
    public var frontMatter: Bool

    /// The diagram languages of Swift-Diagram-Engine and GitHub's math fence. `diagram` is that engine's own diagram
    /// document: JSON with data and how to show it.
    public static let standard = SemanticOptions(
        mathLanguages: ["math"],
        diagramLanguages: [
            "mermaid", "plantuml", "dot", "graphviz", "vega-lite", "echarts", "g2", "observable-plot",
            "diagram",
        ],
        maximumDepth: 64)

    /// ``standard`` with YAML front matter read as metadata: the compiler's
    /// default for publishing documents.
    public static let publication: SemanticOptions = {
        var options = SemanticOptions.standard
        options.frontMatter = true
        return options
    }()

    /// Creates options.
    public init(
        mathLanguages: Set<String>, diagramLanguages: Set<String>, maximumDepth: Int = 64, frontMatter: Bool = false
    ) {
        self.mathLanguages = Set(mathLanguages.map { $0.lowercased() })
        self.diagramLanguages = Set(diagramLanguages.map { $0.lowercased() })
        self.maximumDepth = maximumDepth
        self.frontMatter = frontMatter
    }

    /// The equivalent Swift-MD projection settings.
    public var projection: SemanticDocument.Options {
        SemanticDocument.Options(
            mathLanguages: mathLanguages, diagramLanguages: diagramLanguages, maximumDepth: maximumDepth * 2)
    }

    /// Stable identity for cache keys.
    public var identity: String {
        "math[\(mathLanguages.sorted().joined(separator: ","))]"
            + "-diagram[\(diagramLanguages.sorted().joined(separator: ","))]-depth\(maximumDepth)"
            + (frontMatter ? "-frontmatter" : "")
    }

    /// The fence classification every path uses.
    public func classify(info: String) -> Occurrence.Kind {
        let language = info.split(whereSeparator: \.isWhitespace).first.map(String.init)
        let key = language?.lowercased() ?? ""
        if mathLanguages.contains(key) { return .displayMath }
        if diagramLanguages.contains(key) { return .diagram(language: key) }
        return .code(language: language)
    }
}

/// Errors that stop a snapshot.
public enum SnapshotError: Error, Sendable, Hashable {
    /// SwiftGFM refused the source.
    case parser(String)
    /// The semantic projection refused the tree.
    case projection(String)
    /// The task was cancelled while the source was read.
    case cancelled
}

/// One immutable reading of one revision: original bytes, parse identity,
/// semantic model, block descriptors and ordered occurrences.
///
/// Built from exactly one SwiftGFM parse. The compiler freezes a snapshot;
/// the interactive session replaces it on every accepted change.
public struct DocumentSnapshot: Sendable {
    /// The original source.
    public let source: SourceText
    /// The revision this snapshot reads.
    public let revision: DocumentRevision
    /// SwiftGFM's identity of the parse profile.
    public let profileIdentity: String
    /// The semantic settings.
    public let options: SemanticOptions
    /// The single SwiftGFM parse of ``SourceText/parserText``. Native
    /// preparation (`MarkdownPreparer.prepare(parsed:)`) consumes it instead
    /// of parsing again; its offsets are parser offsets.
    public let parse: MarkdownDocument
    /// The model every Swift-MD writer reads.
    public let semantic: SemanticDocument
    /// Top-level blocks, footnote definitions included, in source order.
    public let blocks: [BlockDescriptor]
    /// Every occurrence in source order.
    public let occurrences: [Occurrence]
    /// Reading problems with original locations.
    public let diagnostics: [EngineDiagnostic]
    /// The next unused block identity of this document history.
    public let nextBlockID: UInt64
    /// Leading YAML metadata, read only when
    /// ``SemanticOptions/frontMatter`` is on. Its bytes belong to no block
    /// and no occurrence.
    public let frontMatter: FrontMatter?
    /// Whether the last block may still grow: a stream that has not
    /// finished. A provisional snapshot is fine for a preview; strict
    /// publication refuses it.
    public let isProvisional: Bool
    /// Parser-text range of each block, parallel to ``blocks``. The next
    /// reading reuses a block digest when its bytes are provably unchanged.
    let parserSpans: [Range<Int>]

    /// Identity of everything that decides the parse: profile, semantic
    /// options and the original source digest.
    public var parseIdentity: String {
        ContentDigest.sha256Hex(fields: [profileIdentity, options.identity, source.sha256])
    }

    /// The occurrences of one block.
    public func occurrences(in block: BlockID) -> [Occurrence] {
        // Occurrences are listed block by block in block order.
        var start = 0
        for descriptor in blocks {
            if descriptor.id == block { return Array(occurrences[start..<(start + descriptor.occurrenceCount)]) }
            start += descriptor.occurrenceCount
        }
        return []
    }

    /// The descriptor of a block.
    public func block(_ id: BlockID) -> BlockDescriptor? { blocks.first { $0.id == id } }

    /// Reads a source.
    ///
    /// - Parameters:
    ///   - source: The original bytes.
    ///   - revision: The revision to stamp on every identity.
    ///   - profile: The SwiftGFM parse profile, chosen explicitly.
    ///   - options: Semantic settings.
    ///   - previous: An earlier snapshot of the same document; its block
    ///     identities are reconciled with the new blocks.
    ///   - counters: Receives one `parse` and one `projection`.
    ///   - expectedOrder: The identity of `previous` expected at each new
    ///     block position, nil for a new block, when the caller knows the
    ///     intent of the change (a structural edit). A hint is used only
    ///     where the block at that position has the same kind and content
    ///     as the hinted block; otherwise identities are reconciled as usual.
    public static func read(
        _ source: SourceText, revision: DocumentRevision, profile: MarkdownParseProfile,
        options: SemanticOptions = .standard, previous: DocumentSnapshot? = nil, counters: EngineCounters? = nil,
        expectedOrder: [BlockID?]? = nil, provisional: Bool = false
    ) throws(SnapshotError) -> DocumentSnapshot {
        // Front matter is blanked byte for byte (line endings kept), so the
        // parser sees blank lines and every later offset is unchanged.
        var parserText = source.parserText
        var frontMatter: FrontMatter?
        if options.frontMatter, let found = FrontMatter.detect(parserText: parserText) {
            frontMatter = try FrontMatter.read(found, of: source)
            var bytes = Array(parserText.utf8)
            for index in found.parserRange where bytes[index] != 0x0A { bytes[index] = 0x20 }
            parserText = String(decoding: bytes, as: UTF8.self)
        }
        let parsed: MarkdownDocument
        do {
            var profile = profile
            profile.configuration.options.insert(.sourcePositions)
            parsed = try profile.parse(parserText)
        } catch {
            throw .parser(String(describing: error))
        }
        counters?.record(.parse)
        let semantic: SemanticDocument
        do {
            semantic = try SemanticDocument(parsed, options: options.projection)
        } catch {
            throw .projection(String(describing: error))
        }
        counters?.record(.projection)
        var reader = Reader(source: source, parsed: parsed, semantic: semantic, options: options, revision: revision)
        return reader.snapshot(
            profileIdentity: profile.identity, previous: previous, expectedOrder: expectedOrder,
            frontMatter: frontMatter, provisional: provisional, counters: counters)
    }

    /// Why this snapshot does not answer a request for `source` read with
    /// `profile` and `options`; empty when it does. The snapshot stays
    /// authoritative: it is what was parsed and what its identities and
    /// spans refer to.
    public func mismatches(source: SourceText, profile: MarkdownParseProfile, options: SemanticOptions) -> [String] {
        var result: [String] = []
        if source.sha256 != self.source.sha256 {
            result.append("source digest \(source.sha256.prefix(12)) differs from the snapshot's \(self.source.sha256.prefix(12))")
        }
        var profile = profile
        profile.configuration.options.insert(.sourcePositions)
        if profile.identity != profileIdentity {
            result.append("parse profile \(profile.identity) differs from the snapshot's \(profileIdentity)")
        }
        if options != self.options {
            result.append("semantic options \(options.identity) differ from the snapshot's \(self.options.identity)")
        }
        return result
    }
}

/// The single binding pass over one parse.
/// Block digests of a previous reading whose bytes are provably unchanged.
///
/// The parser texts are compared once: a block that lies entirely inside
/// the common prefix, or entirely inside the common suffix, has the same
/// bytes as the previous block of the same kind at the same (or shifted)
/// range, so its digest is the same. Everything else is hashed again. The
/// parse itself is never reused.
struct DigestReuse {
    private let prefix: Int
    private let suffixStart: Int
    private let shift: Int
    private let previous: [SpanKey: String]
    private(set) var reused = 0

    private struct SpanKey: Hashable {
        let kind: BlockKind
        let lower: Int
        let upper: Int
    }

    init(previous snapshot: DocumentSnapshot, current: [UInt8]) {
        var table: [SpanKey: String] = [:]
        table.reserveCapacity(snapshot.blocks.count)
        for (block, span) in zip(snapshot.blocks, snapshot.parserSpans) {
            table[SpanKey(kind: block.kind, lower: span.lowerBound, upper: span.upperBound)] = block.contentDigest
        }
        previous = table
        let old = Array(snapshot.source.parserText.utf8)
        let limit = min(old.count, current.count)
        var prefix = 0
        old.withUnsafeBufferPointer { old in
            current.withUnsafeBufferPointer { new in
                while prefix < limit, old[prefix] == new[prefix] { prefix += 1 }
            }
        }
        var suffix = 0
        old.withUnsafeBufferPointer { old in
            current.withUnsafeBufferPointer { new in
                while suffix < limit - prefix, old[old.count - 1 - suffix] == new[new.count - 1 - suffix] { suffix += 1 }
            }
        }
        self.prefix = prefix
        suffixStart = current.count - suffix
        shift = old.count - current.count
    }

    /// The previous digest of a block whose bytes are unchanged, or nil.
    mutating func digest(kind: BlockKind, span: Range<Int>) -> String? {
        let key: SpanKey
        if span.upperBound <= prefix {
            key = SpanKey(kind: kind, lower: span.lowerBound, upper: span.upperBound)
        } else if span.lowerBound >= suffixStart {
            key = SpanKey(kind: kind, lower: span.lowerBound + shift, upper: span.upperBound + shift)
        } else {
            return nil
        }
        guard let digest = previous[key] else { return nil }
        reused += 1
        return digest
    }
}

private struct Reader {
    let source: SourceText
    let parsed: MarkdownDocument
    let semantic: SemanticDocument
    let options: SemanticOptions
    let revision: DocumentRevision

    init(
        source: SourceText, parsed: MarkdownDocument, semantic: SemanticDocument, options: SemanticOptions,
        revision: DocumentRevision
    ) {
        self.source = source
        self.parsed = parsed
        self.semantic = semantic
        self.options = options
        self.revision = revision
    }

    private struct PendingBlock {
        let kind: BlockKind
        let parserSpan: Range<Int>
        let semanticIndex: Int?
        let node: MarkdownNode
    }

    private struct PendingOccurrence {
        let kind: Occurrence.Kind
        let span: Range<Int>?
        let precision: Occurrence.SpanPrecision
        let payload: String
    }

    mutating func snapshot(
        profileIdentity: String, previous: DocumentSnapshot?, expectedOrder: [BlockID?]?, frontMatter: FrontMatter?,
        provisional: Bool, counters: EngineCounters?
    ) -> DocumentSnapshot {
        // Top-level blocks; cmark moves referenced footnote definitions to the end.
        var semanticByRange: [MarkdownByteRange: Int] = [:]
        for (index, block) in semantic.blocks.enumerated() {
            if let range = block.byteRange, semanticByRange[range] == nil { semanticByRange[range] = index }
        }
        var pending: [PendingBlock] = []
        var unranged = 0
        for node in parsed.root.children {
            let range = node.byteRange.map { $0.lowerBound..<$0.upperBound } ?? (0..<0)
            if node.byteRange == nil { unranged += 1 }
            pending.append(
                PendingBlock(
                    kind: kind(of: node), parserSpan: range,
                    semanticIndex: node.byteRange.flatMap { semanticByRange[$0] }, node: node))
        }
        pending.sort { $0.parserSpan.lowerBound < $1.parserSpan.lowerBound }

        // Heading anchors come from the semantic model: one decision.
        var anchors = semantic.headings.map(\.anchor)[...]
        var blockOccurrences: [[PendingOccurrence]] = []
        for block in pending {
            var found: [PendingOccurrence] = []
            collect(block.node, into: &found, anchors: &anchors, inFootnote: block.kind == .footnoteDefinition, depth: 0)
            blockOccurrences.append(found)
        }

        // One copy of the parser text for every block: per-block copies and
        // String index walks made reading quadratic in the document size.
        let bytes = Array(source.parserText.utf8)
        var reusable = previous.map { DigestReuse(previous: $0, current: bytes) }
        let digests = pending.map { block -> String in
            let lower = min(block.parserSpan.lowerBound, bytes.count)
            let upper = min(block.parserSpan.upperBound, bytes.count)
            if let digest = reusable?.digest(kind: block.kind, span: lower..<upper) { return digest }
            return ContentDigest.sha256Hex(fields: [block.kind.rawValue, String(decoding: bytes[lower..<upper], as: UTF8.self)])
        }
        if let reused = reusable?.reused, reused > 0 { counters?.record(.blockDigestReused, count: reused) }
        let (ids, next) = BlockIdentity.reconcile(
            previous: previous.map { ($0.blocks.map { ($0.id, $0.kind, $0.contentDigest) }, $0.nextBlockID) },
            current: zip(pending, digests).map { ($0.kind, $1) }, expectedOrder: expectedOrder)

        var blocks: [BlockDescriptor] = []
        var occurrences: [Occurrence] = []
        for (index, block) in pending.enumerated() {
            let lower = min(block.parserSpan.lowerBound, bytes.count)
            let upper = min(block.parserSpan.upperBound, bytes.count)
            let lines = bytes[lower..<upper].reduce(1) { $0 + ($1 == 0x0A ? 1 : 0) }
            blocks.append(
                BlockDescriptor(
                    id: ids[index], index: index, kind: block.kind,
                    span: source.originalRange(ofParserRange: block.parserSpan),
                    contentDigest: digests[index], occurrenceCount: blockOccurrences[index].count,
                    lineCount: lines, semanticIndex: block.semanticIndex, headingLevel: headingLevel(of: block.node)))
            for (ordinal, found) in blockOccurrences[index].enumerated() {
                occurrences.append(
                    Occurrence(
                        id: OccurrenceID(revision: revision, block: ids[index], ordinal: ordinal),
                        kind: found.kind, span: found.span.map { source.originalRange(ofParserRange: $0) },
                        precision: found.precision, payload: found.payload))
            }
        }

        var diagnostics = parsed.mathDiagnostics.map { diagnostic in
            EngineDiagnostic(
                code: "math-" + diagnostic.code.rawValue, severity: .warning,
                message: "Math recognition degraded a formula to text (\(diagnostic.code.rawValue)).",
                span: diagnostic.byteRange.map {
                    source.originalRange(ofParserRange: $0.lowerBound..<$0.upperBound)
                })
        }
        for problem in frontMatter?.problems ?? [] {
            diagnostics.append(
                EngineDiagnostic(
                    code: "front-matter-invalid", severity: .warning,
                    message: "Front matter, line \(problem.line): \(problem.message). The entry is left out.",
                    span: source.originalRange(ofLine: problem.line)))
        }
        if unranged > 0 {
            diagnostics.append(
                EngineDiagnostic(
                    code: "missing-block-range", severity: .warning,
                    message: "\(unranged) top-level block(s) had no byte range."))
        }
        return DocumentSnapshot(
            source: source, revision: revision, profileIdentity: profileIdentity, options: options,
            parse: parsed, semantic: semantic, blocks: blocks, occurrences: occurrences, diagnostics: diagnostics, nextBlockID: next,
            frontMatter: frontMatter, isProvisional: provisional,
            parserSpans: pending.map { $0.parserSpan.clamped(to: 0..<bytes.count) })
    }

    private func headingLevel(of node: MarkdownNode) -> Int? {
        if case .markdown(.heading(let level)) = node.semanticKind { return level }
        return nil
    }

    private func kind(of node: MarkdownNode) -> BlockKind {
        switch node.semanticKind {
        case .displayMath: return .math
        case .inlineMath: return .paragraph
        case .markdown(let kind):
            switch kind {
            case .heading: return .heading
            case .paragraph: return .paragraph
            case .blockQuote: return node.alert == nil ? .quote : .alert
            case .codeBlock(_, let info, _):
                switch options.classify(info: info) {
                case .displayMath: return .math
                case .diagram: return .diagram
                default: return .code
                }
            case .list: return .list
            case .table: return .table
            case .thematicBreak: return .rule
            case .htmlBlock: return .html
            case .footnoteDefinition: return .footnoteDefinition
            default: return .paragraph
            }
        }
    }

    private func range(_ node: MarkdownNode) -> Range<Int>? {
        node.byteRange.map { $0.lowerBound..<$0.upperBound }
    }

    /// Converts backend positions (1-based line, 1-based byte column,
    /// inclusive end) to a parser-text byte range.
    private func backendRange(_ node: MarkdownNode) -> Range<Int>? {
        guard let range = node.range,
            let start = parsed.lineIndex.byteOffset(line: range.start.line, column: range.start.column),
            let end = parsed.lineIndex.byteOffset(line: range.end.line, column: range.end.column),
            end >= start
        else { return nil }
        return start..<(end + 1)
    }

    private func collect(
        _ node: MarkdownNode, into found: inout [PendingOccurrence], anchors: inout ArraySlice<String>,
        inFootnote: Bool, depth: Int
    ) {
        guard depth <= options.maximumDepth * 2 else { return }
        switch node.semanticKind {
        case .inlineMath(let formula):
            let span = range(node)
            found.append(
                PendingOccurrence(
                    kind: .inlineMath, span: span, precision: span == nil ? .unavailable : .exact,
                    payload: formula.literal))
            return
        case .displayMath(let formula):
            found.append(
                PendingOccurrence(
                    kind: .displayMath, span: range(node), precision: node.byteRange == nil ? .unavailable : .exact,
                    payload: formula.literal.droppingFinalLineEnding))
            return
        case .markdown(let kind):
            switch kind {
            case .codeBlock(let literal, let info, _):
                let classified = options.classify(info: info)
                let payload: String
                if case .displayMath = classified { payload = literal.droppingFinalLineEnding } else { payload = literal }
                found.append(
                    PendingOccurrence(
                        kind: classified, span: range(node), precision: node.byteRange == nil ? .unavailable : .exact,
                        payload: payload))
                return
            case .heading(let level):
                if !inFootnote, let anchor = anchors.popFirst() {
                    found.append(
                        PendingOccurrence(
                            kind: .heading(level: level, anchor: anchor), span: range(node),
                            precision: node.byteRange == nil ? .unavailable : .exact, payload: anchor))
                }
            case .image(let destination, _):
                let span = backendRange(node)
                found.append(
                    PendingOccurrence(
                        kind: .image, span: span, precision: span == nil ? .unavailable : .backend,
                        payload: destination))
            case .link(let destination, _):
                let span = backendRange(node)
                found.append(
                    PendingOccurrence(
                        kind: .link, span: span, precision: span == nil ? .unavailable : .backend,
                        payload: destination))
            case .footnoteReference(let literal):
                let span = backendRange(node)
                found.append(
                    PendingOccurrence(
                        kind: .footnoteReference(number: Int(literal) ?? 0), span: span,
                        precision: span == nil ? .unavailable : .backend,
                        payload: Int(literal).flatMap { semantic.footnote($0)?.label } ?? literal))
            default: break
            }
        }
        for child in node.children {
            collect(child, into: &found, anchors: &anchors, inFootnote: inFootnote, depth: depth + 1)
        }
    }
}

/// Reconciles block identities across revisions.
///
/// With an expected order (a structural edit whose intent is known), every
/// hinted position whose block has the hinted block's kind and content
/// takes that identity first. Otherwise an unchanged prefix and suffix keep
/// their identities. Among the remaining blocks an identity follows its
/// content: a block whose content digest matches a remaining old block
/// takes its identity, the k-th new use of a digest the k-th old one, so
/// moved blocks and whole sections keep their identities. Blocks still
/// unmatched pair with the unmatched old blocks in order when their kind is
/// unchanged (an edited block keeps its identity); the rest are new.
enum BlockIdentity {
    static func reconcile(
        previous: (blocks: [(BlockID, BlockKind, String)], next: UInt64)?, current: [(BlockKind, String)],
        expectedOrder: [BlockID?]? = nil
    ) -> (ids: [BlockID], next: UInt64) {
        guard let previous else {
            let ids = current.indices.map { BlockID(UInt64($0) + 1) }
            return (ids, UInt64(current.count) + 1)
        }
        var next = previous.next
        func fresh() -> BlockID {
            defer { next += 1 }
            return BlockID(next)
        }
        let old = previous.blocks
        var ids = [BlockID?](repeating: nil, count: current.count)
        var used = Set<Int>()

        if let expectedOrder {
            var oldIndex: [BlockID: Int] = [:]
            for (index, block) in old.enumerated() { oldIndex[block.0] = index }
            for (index, hint) in zip(current.indices, expectedOrder) {
                guard let hint, let candidate = oldIndex[hint], !used.contains(candidate),
                    old[candidate].1 == current[index].0, old[candidate].2 == current[index].1
                else { continue }
                ids[index] = hint
                used.insert(candidate)
            }
        } else {
            var prefix = 0
            while prefix < old.count, prefix < current.count, old[prefix].1 == current[prefix].0,
                old[prefix].2 == current[prefix].1
            {
                ids[prefix] = old[prefix].0
                used.insert(prefix)
                prefix += 1
            }
            var suffix = 0
            while suffix < old.count - prefix, suffix < current.count - prefix,
                old[old.count - 1 - suffix].1 == current[current.count - 1 - suffix].0,
                old[old.count - 1 - suffix].2 == current[current.count - 1 - suffix].1
            {
                ids[current.count - 1 - suffix] = old[old.count - 1 - suffix].0
                used.insert(old.count - 1 - suffix)
                suffix += 1
            }
        }

        // Identity follows content.
        var byDigest: [String: [Int]] = [:]
        for index in old.indices where !used.contains(index) {
            byDigest[old[index].1.rawValue + "|" + old[index].2, default: []].append(index)
        }
        var cursor: [String: Int] = [:]
        for index in current.indices where ids[index] == nil {
            let digest = current[index].0.rawValue + "|" + current[index].1
            guard let candidates = byDigest[digest] else { continue }
            let position = cursor[digest, default: 0]
            guard position < candidates.count else { continue }
            cursor[digest] = position + 1
            ids[index] = old[candidates[position]].0
            used.insert(candidates[position])
        }

        // Edited blocks keep the identity of the old block in their place.
        var remainingOld = old.indices.filter { !used.contains($0) }[...]
        for index in current.indices where ids[index] == nil {
            if let candidate = remainingOld.first, old[candidate].1 == current[index].0 {
                ids[index] = old[candidate].0
                remainingOld.removeFirst()
            } else {
                ids[index] = fresh()
            }
        }
        return (ids.map { $0! }, next)
    }
}

/// Order of blocks across revisions.
public enum BlockOrder {
    /// Blocks present in both orders whose relative position changed: the
    /// fewest blocks that, taken out and put back, turn the old order into
    /// the new one (the complement of a longest increasing subsequence).
    public static func moved(from old: [BlockID], to new: [BlockID]) -> [BlockID] {
        var oldIndex: [BlockID: Int] = [:]
        for (index, id) in old.enumerated() { oldIndex[id] = index }
        let kept = new.filter { oldIndex[$0] != nil }
        let sequence = kept.map { oldIndex[$0]! }
        // Patience sorting with back pointers.
        var tails: [Int] = []
        var predecessor = [Int](repeating: -1, count: sequence.count)
        for (position, value) in sequence.enumerated() {
            var low = 0
            var high = tails.count
            while low < high {
                let middle = (low + high) / 2
                if sequence[tails[middle]] < value { low = middle + 1 } else { high = middle }
            }
            if low > 0 { predecessor[position] = tails[low - 1] }
            if low == tails.count { tails.append(position) } else { tails[low] = position }
        }
        var stay = Set<Int>()
        var position = tails.last ?? -1
        while position >= 0 {
            stay.insert(position)
            position = predecessor[position]
        }
        return kept.indices.filter { !stay.contains($0) }.map { kept[$0] }
    }
}

extension String {
    var droppingFinalLineEnding: String {
        if hasSuffix("\r\n") { return String(dropLast(2)) }
        if hasSuffix("\n") || hasSuffix("\r") { return String(dropLast()) }
        return self
    }
}
