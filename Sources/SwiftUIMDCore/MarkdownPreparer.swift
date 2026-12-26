// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftGFM

public enum MarkdownPreparationError: Error, Sendable, Equatable {
    case inputLimit
    case nodeLimit
    case depthLimit
    case invalidStructure(path: [Int], expected: String)
    /// 0.2.0 (P1-3): the edit's byte range is outside the source or splits a
    /// UTF-8 scalar.
    case invalidEdit
}

/// Bounded, synchronous preparation. Consumers schedule it outside SwiftUI body.
/// The limits bound input and Swift projection, not cmark's runtime/allocations.
public struct MarkdownPreparer: Sendable {
    public static let maximumInputBytes = 2 * 1024 * 1024
    public static let maximumNodes = 100_000
    public static let maximumDepth = 64

    public init() {}

    /// Parses the whole source once. Request backend positions and preserve
    /// any stricter caller-supplied resource limits.
    public func prepare(
        _ source: String,
        configuration: MarkdownConfiguration = .gfm,
        mathRecognition: MarkdownMathRecognition = .disabled
    ) throws -> PreparedMarkdownDocument {
        guard source.utf8.count <= Self.maximumInputBytes else {
            throw MarkdownPreparationError.inputLimit
        }
        var configuration = configuration
        configuration.options.insert(.sourcePositions)
        let limits = configuration.limits
        configuration.limits = .init(
            maximumInputUTF8Bytes: min(limits.maximumInputUTF8Bytes ?? Self.maximumInputBytes, Self.maximumInputBytes),
            maximumASTNodes: min(limits.maximumASTNodes ?? Self.maximumNodes, Self.maximumNodes),
            maximumASTDepth: min(limits.maximumASTDepth ?? Self.maximumDepth, Self.maximumDepth)
        )
        let engine = MarkdownEngine(configuration: configuration)
        let parsed: MarkdownDocument
        switch mathRecognition {
        case .disabled: parsed = try engine.parse(source)
        case .enabled: parsed = try engine.parseRecognizingMath(source)
        case .enabledIncludingTableCells:
            parsed = try engine.parseRecognizingMath(source, tableCells: .decodedCellContent)
        }
        return try prepare(parsed: parsed)
    }

    /// Consumes a genuine existing parse without parsing a second time.
    /// Independently bounds its shape before recursive projection.
    public func prepare(parsed: MarkdownDocument) throws -> PreparedMarkdownDocument {
        guard parsed.source.utf8.count <= Self.maximumInputBytes else {
            throw MarkdownPreparationError.inputLimit
        }
        let bounded = try Self.bound(parsed)
        var projection = Projection(revision: Self.revision(for: parsed), parsed: parsed,
            keys: BlockKeyContext(profile: Self.profile(of: parsed), referenceCounts: bounded.referenceCounts))
        guard case .document(let blocks) = try projection.project(parsed.root, path: []) else {
            throw MarkdownPreparationError.invalidStructure(path: [], expected: "document")
        }
        let facts = Self.facts(nodes: bounded.nodes, projection: projection)
        let recognition: MarkdownMathRecognition
        if !parsed.mathRecognitionEnabled {
            recognition = .disabled
        } else {
            recognition = parsed.tableMathPolicy == .decodedCellContent ? .enabledIncludingTableCells : .enabled
        }
        return PreparedMarkdownDocument(
            revision: projection.revision,
            source: parsed.source,
            configuration: parsed.configuration,
            mathRecognition: recognition,
            containsTablesWithoutMath: parsed.containsTablesWithoutMath,
            blocks: blocks,
            diagnostics: projection.diagnostics,
            facts: facts
        )
    }

    /// Bounds the parse's shape before recursive projection and counts the
    /// backend nodes of each top-level block (for windowed re-preparation).
    static func bound(_ parsed: MarkdownDocument) throws
        -> (nodes: [Int], referenceCounts: [String: Int]) {
        // (node, depth, top-level index; -1 for the root)
        var pending: [(MarkdownNode, Int, Int)] = [(parsed.root, 1, -1)]
        var visited = 0
        var nodes: [Int] = []
        // 0.2.0: footnote reference counts feed endnote content keys.
        var referenceCounts: [String: Int] = [:]
        while let (node, depth, top) = pending.popLast() {
            guard depth <= Self.maximumDepth else { throw MarkdownPreparationError.depthLimit }
            visited += 1
            guard visited <= Self.maximumNodes else { throw MarkdownPreparationError.nodeLimit }
            if top >= 0 { nodes[top] += 1 }
            if case .footnoteReference(let literal) = node.kind { referenceCounts[literal, default: 0] += 1 }
            let children = node.children
            guard children.count <= Self.maximumNodes - visited - pending.count else {
                throw MarkdownPreparationError.nodeLimit
            }
            if top < 0 {
                nodes = Array(repeating: 0, count: children.count)
                for (index, child) in children.enumerated().reversed() { pending.append((child, depth + 1, index)) }
            } else {
                for child in children.reversed() { pending.append((child, depth + 1, top)) }
            }
        }
        return (nodes, referenceCounts)
    }

    static func facts(nodes: [Int], projection: Projection) -> [TopLevelFacts]? {
        guard nodes.count == projection.topLevel.count else { return nil }
        return zip(nodes, projection.topLevel).map { .init(nodes: $0, formulas: $1.formulas, tables: $1.tables) }
    }
}

/// 0.2.0 (P1-3): what windowed re-preparation needs to know about each
/// top-level block without walking it again.
struct TopLevelFacts: Sendable, Equatable {
    /// Backend nodes in the block's subtree, the block included.
    let nodes: Int
    /// Formulas (inline and display) in the block, in document order.
    let formulas: Int
    /// Whether the block is or contains a table.
    let tables: Bool
}

struct InlineContext {
    var traits: InlineTraits = []
    var roles: [SemanticStyleContract.DocumentStyleRole] = []
    var link: LinkReference?
}

enum ProjectedNode {
    case document([PreparedBlock])
    case block(PreparedBlock)
    case inline([PreparedInline])
    case item(PreparedListItem)
    case row(PreparedTableRow)
    case cell(PreparedTableCell)
}

struct Projection {
    let revision: UUID
    let parsed: MarkdownDocument
    let keys: BlockKeyContext
    /// 0.2.0 (P1-3): a windowed parse projects into a whole document: its
    /// top-level blocks start at `topLevelOffset`, its byte ranges are moved
    /// by `byteOffset` and its formula indices by `formulaOffset`.
    var topLevelOffset = 0
    var byteOffset = 0
    var formulaOffset = 0
    var diagnostics: [RenderDiagnostic] = []
    /// Top-level endnote definitions seen so far (their numbers).
    var definitions = 0
    /// Formulas and tables seen so far, and per top-level block.
    private(set) var formulas = 0
    private(set) var tables = 0
    private(set) var topLevel: [(formulas: Int, tables: Bool)] = []

    init(revision: UUID, parsed: MarkdownDocument, keys: BlockKeyContext) {
        self.revision = revision
        self.parsed = parsed
        self.keys = keys
    }

    mutating func project(
        _ node: MarkdownNode,
        path: [Int],
        context: InlineContext = .init()
    ) throws -> ProjectedNode {
        let id = PreparedNodeID(revision: revision, path: path)
        let range = node.range
        let local = node.byteRange
        let byteOffset = self.byteOffset
        let bytes = local.map {
            MarkdownByteRange(lowerBound: $0.lowerBound + byteOffset, upperBound: $0.upperBound + byteOffset)
        }
        func block(_ content: PreparedBlock.Content) -> ProjectedNode {
            var number: Int?
            if path.count == 1, case .footnoteDefinition = content {
                definitions += 1
                number = definitions
            }
            let key = Self.contentKey(content, bytes: local.flatMap { parsed.bytes(in: $0) },
                keys: keys, definitionNumber: number)
            let alert = path.count == 1 ? node.alert : nil
            return .block(.init(id: id, sourceRange: range, content: content, utf8Range: bytes,
                contentKey: key, alert: alert?.kind,
                alertMarkerCount: alert?.markerInlineCount ?? 0))
        }
        func inline(_ content: PreparedInline.Content) -> ProjectedNode {
            let leaf: SemanticStyleContract.DocumentStyleRole?
            switch content {
            case .text, .softBreak, .hardBreak: leaf = nil
            case .code: leaf = .inlineCode
            case .mathInline: leaf = .inlineMath
            case .image: leaf = .image
            case .opaque: leaf = .unsupportedContent
            case .footnoteReference: leaf = .footnoteReference
            }
            var roles = context.roles
            if let leaf { roles.append(leaf) }
            return .inline([.init(id: id, sourceRange: range, utf8Range: bytes, traits: context.traits,
                                  semanticRolePath: roles, link: context.link, content: content)])
        }
        // The typed producer view is the authority; never interpret a custom
        // node's enter text, HTML marker, source range or dollar substring.
        switch node.semanticKind {
        case .inlineMath(let formula):
            formulas += 1
            return inline(.mathInline(.init(formula, utf8Range: bytes, indexOffset: formulaOffset)))
        case .displayMath(let formula):
            formulas += 1
            return block(.mathDisplay(.init(formula, utf8Range: bytes, indexOffset: formulaOffset)))
        case .markdown: break
        }
        // Exhaustive over the pinned upstream node catalogue. Adding an AST
        // case is an intentional compile-time review, not a silent fallback.
        switch node.kind {
        case .document:
            return .document(try blocks(node, path: path))
        case .blockQuote:
            return block(.quote(try blocks(node, path: path)))
        case .list(let style, let tight):
            var items: [PreparedListItem] = []
            for (index, child) in node.children.enumerated() {
                let childPath = path + [index]
                guard case .item(let item) = try project(child, path: childPath) else {
                    throw invalid(childPath, "list item")
                }
                items.append(item)
            }
            return block(.list(.init(style: style, tight: tight, items: items)))
        case .listItem(let index):
            return .item(.init(id: id, sourceRange: range, backendIndex: index, checked: nil,
                               blocks: try blocks(node, path: path)))
        case .taskListItem(let index, let checked):
            return .item(.init(id: id, sourceRange: range, backendIndex: index, checked: checked,
                               blocks: try blocks(node, path: path)))
        case .codeBlock(let literal, let info, let fence):
            return block(.code(.init(literal: literal, info: info, fence: fence)))
        case .htmlBlock(let literal):
            diagnose(.rawHTML, id, range)
            return block(.opaque(.html(literal)))
        case .customBlock(let onEnter, let onExit):
            diagnose(.customNode, id, range)
            return block(.opaque(.custom(onEnter: onEnter, onExit: onExit, hasChildren: !node.children.isEmpty)))
        case .paragraph:
            return block(.paragraph(try inlines(node, path: path, context: .init())))
        case .heading(let level):
            guard (1...6).contains(level) else { throw invalid(path, "heading level 1...6") }
            return block(.heading(level: level, content: try inlines(node, path: path, context: .init())))
        case .thematicBreak:
            return block(.thematicBreak)
        case .text(let literal):
            return inline(.text(literal))
        case .softBreak:
            return inline(.softBreak)
        case .lineBreak:
            return inline(.hardBreak)
        case .code(let literal):
            return inline(.code(literal))
        case .htmlInline(let literal):
            diagnose(.rawHTML, id, range)
            return inline(.opaque(.html(literal)))
        case .customInline(let onEnter, let onExit):
            diagnose(.customNode, id, range)
            return inline(.opaque(.custom(onEnter: onEnter, onExit: onExit, hasChildren: !node.children.isEmpty)))
        case .emphasis, .strong, .strikethrough:
            var nested = context
            switch node.kind {
            case .emphasis:
                nested.traits.insert(.emphasis)
                nested.roles.append(.emphasis)
            case .strong:
                nested.traits.insert(.strong)
                nested.roles.append(.strong)
            case .strikethrough:
                nested.traits.insert(.strikethrough)
                nested.roles.append(.strikethrough)
            default: throw invalid(path, "inline trait")
            }
            return .inline(try inlines(node, path: path, context: nested))
        case .link(let destination, let title):
            var nested = context
            nested.link = .init(destination: destination, title: title)
            nested.roles.append(.link)
            return .inline(try inlines(node, path: path, context: nested))
        case .image(let destination, let title):
            let alt = try inlines(node, path: path, context: .init())
            return inline(.image(.init(destination: destination, title: title, alt: alt)))
        case .table(let alignments):
            tables += 1
            var rows: [PreparedTableRow] = []
            for (index, child) in node.children.enumerated() {
                let childPath = path + [index]
                guard case .row(let row) = try project(child, path: childPath) else {
                    throw invalid(childPath, "table row")
                }
                rows.append(row)
            }
            return block(.table(.init(alignments: alignments, rows: rows)))
        case .tableRow(let isHeader):
            var cells: [PreparedTableCell] = []
            for (index, child) in node.children.enumerated() {
                let childPath = path + [index]
                guard case .cell(let cell) = try project(child, path: childPath) else {
                    throw invalid(childPath, "table cell")
                }
                cells.append(cell)
            }
            return .row(.init(id: id, sourceRange: range, isHeader: isHeader, cells: cells))
        case .tableCell:
            return .cell(.init(id: id, sourceRange: range,
                               content: try inlines(node, path: path, context: .init())))
        case .footnoteDefinition(let literal):
            diagnose(.deferredFootnote, id, range)
            return block(.footnoteDefinition(literal: literal, blocks: try blocks(node, path: path)))
        case .footnoteReference(let literal):
            diagnose(.deferredFootnote, id, range)
            return inline(.footnoteReference(literal: literal))
        }
    }

    /// 0.2.0: see `BlockContentKey`. Children contribute their own keys, so
    /// the structural part is linear in the document size.
    static func contentKey(_ content: PreparedBlock.Content, bytes: ArraySlice<UInt8>?,
        keys: BlockKeyContext, definitionNumber: Int?) -> BlockContentKey {
        func children(_ blocks: [PreparedBlock], into encoder: inout BlockContentEncoder) {
            encoder.integer(blocks.count)
            for child in blocks { encoder.key(child.contentKey) }
        }
        var encoder: BlockContentEncoder
        switch content {
        case .paragraph(let runs):
            encoder = .init(context: keys, tag: "paragraph", bytes: bytes)
            encoder.inlines(runs, context: keys)
        case .heading(let level, let runs):
            encoder = .init(context: keys, tag: "heading", bytes: bytes)
            encoder.integer(level)
            encoder.inlines(runs, context: keys)
        case .quote(let blocks):
            encoder = .init(context: keys, tag: "quote", bytes: bytes)
            children(blocks, into: &encoder)
        case .list(let list):
            encoder = .init(context: keys, tag: "list", bytes: bytes)
            encoder.text(String(describing: list.style))
            encoder.integer(list.tight ? 1 : 0)
            encoder.integer(list.items.count)
            for item in list.items {
                encoder.integer(item.backendIndex)
                encoder.integer(item.checked.map { $0 ? 2 : 1 } ?? 0)
                children(item.blocks, into: &encoder)
            }
        case .table(let table):
            encoder = .init(context: keys, tag: "table", bytes: bytes)
            encoder.integer(table.alignments.count)
            for alignment in table.alignments { encoder.text(String(describing: alignment)) }
            encoder.integer(table.rows.count)
            for row in table.rows {
                encoder.integer(row.isHeader ? 1 : 0)
                encoder.integer(row.cells.count)
                for cell in row.cells { encoder.inlines(cell.content, context: keys) }
            }
        case .code(let code):
            encoder = .init(context: keys, tag: "code", bytes: bytes)
            encoder.text(code.literal)
            encoder.text(code.info)
            encoder.text(code.fence.map { String(describing: $0) } ?? "indented")
        case .mathDisplay(let formula):
            encoder = .init(context: keys, tag: "math", bytes: bytes)
            encoder.formula(formula)
        case .thematicBreak:
            encoder = .init(context: keys, tag: "rule", bytes: bytes)
        case .opaque(.html(let value)):
            encoder = .init(context: keys, tag: "html", bytes: bytes)
            encoder.text(value)
        case .opaque(.custom(let enter, let exit, let hasChildren)):
            encoder = .init(context: keys, tag: "custom", bytes: bytes)
            encoder.text(enter)
            encoder.text(exit)
            encoder.integer(hasChildren ? 1 : 0)
        case .footnoteDefinition(let literal, let blocks):
            encoder = .init(context: keys, tag: "endnote", bytes: bytes)
            encoder.text(literal)
            // Its number is its position among the root's definitions; its
            // backlinks are the references carrying that number.
            if let number = definitionNumber {
                encoder.integer(number)
                encoder.integer(keys.referenceCounts[String(number)] ?? 0)
            } else {
                encoder.integer(0)
            }
            children(blocks, into: &encoder)
        }
        return encoder.key
    }

    private mutating func blocks(_ node: MarkdownNode, path: [Int]) throws -> [PreparedBlock] {
        var result: [PreparedBlock] = []
        let root = path.isEmpty
        for (index, child) in node.children.enumerated() {
            let childPath = path + [root ? index + topLevelOffset : index]
            let before = (formulas, tables)
            guard case .block(let block) = try project(child, path: childPath) else {
                throw invalid(childPath, "block")
            }
            if root { topLevel.append((formulas - before.0, tables > before.1)) }
            result.append(block)
        }
        return result
    }

    private mutating func inlines(
        _ node: MarkdownNode, path: [Int], context: InlineContext
    ) throws -> [PreparedInline] {
        var result: [PreparedInline] = []
        for (index, child) in node.children.enumerated() {
            let childPath = path + [index]
            guard case .inline(let values) = try project(child, path: childPath, context: context) else {
                throw invalid(childPath, "inline")
            }
            result.append(contentsOf: values)
        }
        return result
    }

    private mutating func diagnose(
        _ kind: RenderDiagnostic.Kind, _ id: PreparedNodeID, _ range: MarkdownSourceRange?
    ) {
        diagnostics.append(.init(kind: kind, nodeID: id, sourceRange: range))
    }

    private func invalid(_ path: [Int], _ expected: String) -> MarkdownPreparationError {
        .invalidStructure(path: path, expected: expected)
    }
}
