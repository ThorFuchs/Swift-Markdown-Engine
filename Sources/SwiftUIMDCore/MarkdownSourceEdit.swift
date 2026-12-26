// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftGFM

/// 0.2.0 (P1-3): one replacement in a document's source, in UTF-8 bytes of
/// the source before the edit.
public struct MarkdownSourceEdit: Sendable, Hashable {
    /// The replaced bytes of the old source.
    public let utf8Range: Range<Int>
    /// The text that replaces them.
    public let replacement: String

    public init(utf8Range: Range<Int>, replacement: String) {
        self.utf8Range = utf8Range
        self.replacement = replacement
    }

    /// The edited source, or nil when the range is outside `source` or splits
    /// a UTF-8 scalar.
    public func applied(to source: String) -> String? {
        let bytes = source.utf8
        guard utf8Range.lowerBound >= 0, utf8Range.upperBound <= bytes.count else { return nil }
        let lower = bytes.index(bytes.startIndex, offsetBy: utf8Range.lowerBound)
        let upper = bytes.index(lower, offsetBy: utf8Range.count)
        guard let start = lower.samePosition(in: source.unicodeScalars),
              let end = upper.samePosition(in: source.unicodeScalars) else { return nil }
        var result = String(source.unicodeScalars[..<start])
        result.reserveCapacity(bytes.count - utf8Range.count + replacement.utf8.count)
        result += replacement
        result += String(source.unicodeScalars[end...])
        return result
    }
}

extension MarkdownPreparer {
    /// 0.2.0 (P1-3): the document after `edit`, identical to preparing the
    /// edited source from scratch with the document's configuration and math
    /// profile.
    ///
    /// Where it is provably equivalent, only a window of top-level blocks
    /// around the edit is parsed again and the rest of the document is moved
    /// into the new revision without parsing. Otherwise (link reference
    /// definitions, footnotes, edits that change the number of lines, or a
    /// window whose neighbours do not parse back unchanged) the whole edited
    /// source is parsed.
    public func prepare(_ edit: MarkdownSourceEdit,
                        applyingTo document: PreparedMarkdownDocument) throws -> PreparedMarkdownDocument {
        guard let source = edit.applied(to: document.source) else {
            throw MarkdownPreparationError.invalidEdit
        }
        if let windowed = windowed(edit, source: source, document: document) {
            return windowed
        }
        return try prepare(source, configuration: document.configuration,
                           mathRecognition: document.mathRecognition)
    }

    /// The windowed re-preparation, or nil when only a whole-document parse
    /// is known to give the right result. Never throws: any refusal or error
    /// falls back to the whole-document parse, which reports it.
    package func windowed(_ edit: MarkdownSourceEdit, source: String,
                          document: PreparedMarkdownDocument) -> PreparedMarkdownDocument? {
        do {
            return try IncrementalWindow(edit: edit, source: source, document: document)?.prepare()
        } catch {
            return nil
        }
    }
}

private struct IncrementalWindow {
    let edit: MarkdownSourceEdit
    let source: String
    let document: PreparedMarkdownDocument
    let facts: [TopLevelFacts]
    let old: [UInt8]
    let new: [UInt8]
    /// Bytes added by the edit (negative when removed).
    let delta: Int
    /// The first edited block and one past the last; equal for an edit
    /// between blocks (then the index of the block after the edit).
    let first: Int
    let last: Int
    /// Window of top-level blocks `start...end` and its old bytes.
    var start: Int
    var end: Int
    var windowStart = 0
    var windowEnd = 0

    init?(edit: MarkdownSourceEdit, source: String, document: PreparedMarkdownDocument) {
        let blocks = document.blocks
        guard let facts = document.facts, facts.count == blocks.count, !blocks.isEmpty,
              blocks.allSatisfy({ $0.utf8Range != nil && $0.sourceRange != nil }),
              // Footnote numbers and backlinks are whole-document facts.
              !document.diagnostics.contains(where: { $0.kind == .deferredFootnote }),
              source.utf8.count <= MarkdownPreparer.maximumInputBytes,
              source.utf8.count <= document.configuration.limits.maximumInputUTF8Bytes ?? Int.max
        else { return nil }
        self.edit = edit
        self.source = source
        self.document = document
        self.facts = facts
        old = Array(document.source.utf8)
        new = Array(source.utf8)
        delta = new.count - old.count
        guard edit.utf8Range.lowerBound >= 0, edit.utf8Range.upperBound <= old.count else { return nil }
        // Link reference definitions resolve links anywhere in the document,
        // and a carriage return makes line counting depend on its neighbour.
        guard !Self.contains(new, [0x5D, 0x3A]), !new.contains(0x0D), !old.contains(0x0D) else { return nil }
        // Until backend coordinates can be moved, lines after the edit must
        // stay where they are.
        let removed = old[edit.utf8Range].reduce(0) { $1 == 0x0A ? $0 + 1 : $0 }
        let added = edit.replacement.utf8.reduce(0) { $1 == 0x0A ? $0 + 1 : $0 }
        guard removed == added else { return nil }

        let a = edit.utf8Range.lowerBound, b = edit.utf8Range.upperBound
        // Blocks the edit touches; ranges exclude trailing blank lines.
        let touched = blocks.indices.filter {
            let range = blocks[$0].utf8Range!
            return range.lowerBound <= b && range.upperBound >= a
        }
        if let lower = touched.first, let upper = touched.last {
            first = lower
            last = upper + 1
        } else {
            let next = blocks.firstIndex { $0.utf8Range!.lowerBound >= b } ?? blocks.count
            first = next
            last = next
        }
        // One unchanged neighbour on each side, where there is one.
        start = max(0, first - 1)
        end = min(blocks.count - 1, last)
        guard expand() else { return nil }
        guard windowStart <= a, windowEnd >= b else { return nil }
    }

    /// Grows the window until a blank line (or the document's edge) separates
    /// it from the blocks outside on both sides.
    private mutating func expand() -> Bool {
        let blocks = document.blocks
        for _ in 0..<4 {
            windowStart = start == 0 ? 0 : Self.lineStart(old, blocks[start].utf8Range!.lowerBound)
            if start == 0 || Self.blankLineBefore(old, windowStart) { break }
            start -= 1
        }
        if start == 0 { windowStart = 0 }
        for _ in 0..<4 {
            windowEnd = end == blocks.count - 1 ? old.count : Self.lineStart(old, blocks[end + 1].utf8Range!.lowerBound)
            if end == blocks.count - 1 || Self.blankLineBefore(old, windowEnd) { break }
            end += 1
        }
        if end == blocks.count - 1 { windowEnd = old.count }
        return (start == 0 || Self.blankLineBefore(old, windowStart))
            && (end == blocks.count - 1 || Self.blankLineBefore(old, windowEnd))
    }

    func prepare() throws -> PreparedMarkdownDocument? {
        let blocks = document.blocks
        // Leading newlines give the window's blocks their document lines.
        let lines = start == 0 ? 0 : blocks[start].sourceRange!.start.line - 1
        guard lines >= 0 else { return nil }
        let a = edit.utf8Range.lowerBound, b = edit.utf8Range.upperBound
        var text = [UInt8](repeating: 0x0A, count: lines)
        text.reserveCapacity(lines + windowEnd - windowStart + delta)
        text += old[windowStart..<a]
        text += edit.replacement.utf8
        text += old[b..<windowEnd]
        // The edit is on scalar boundaries (checked by `applied(to:)`).
        let windowSource = String(decoding: text, as: UTF8.self)

        var configuration = document.configuration
        configuration.options.insert(.sourcePositions)
        let engine = MarkdownEngine(configuration: configuration)
        let parsed: MarkdownDocument
        switch document.mathRecognition {
        case .disabled: parsed = try engine.parse(windowSource)
        case .enabled: parsed = try engine.parseRecognizingMath(windowSource)
        case .enabledIncludingTableCells:
            parsed = try engine.parseRecognizingMath(windowSource, tableCells: .decodedCellContent)
        }
        let bounded = try MarkdownPreparer.bound(parsed)
        guard bounded.referenceCounts.isEmpty else { return nil }

        // Whole-document facts of the edited source.
        let outside = facts[..<start] + facts[(end + 1)...]
        let nodes = 1 + outside.reduce(0) { $0 + $1.nodes } + bounded.nodes.reduce(0, +)
        guard nodes <= MarkdownPreparer.maximumNodes,
              nodes <= document.configuration.limits.maximumASTNodes ?? Int.max else { return nil }
        let tables = parsed.containsTablesWithoutMath
            || (document.containsTablesWithoutMath && outside.contains { $0.tables })
        let profile = MarkdownPreparer.profile(of: parsed)
        let revision = MarkdownPreparer.revision(source: source, profile: profile, containsTablesWithoutMath: tables)
        let prefixFormulas = facts[..<start].reduce(0) { $0 + $1.formulas }

        var projection = Projection(revision: revision, parsed: parsed,
            keys: BlockKeyContext(profile: profile, referenceCounts: [:]))
        projection.topLevelOffset = start
        projection.byteOffset = windowStart - lines
        projection.formulaOffset = prefixFormulas
        guard case .document(let window) = try projection.project(parsed.root, path: []),
              let windowFacts = MarkdownPreparer.facts(nodes: bounded.nodes, projection: projection),
              !projection.diagnostics.contains(where: { $0.kind == .deferredFootnote }) else { return nil }

        // The unchanged blocks inside the window must parse back unchanged:
        // then the edit did not reach across the window's edges.
        let leading = first - start, trailing = end + 1 - last
        guard window.count >= leading + trailing else { return nil }
        for offset in 0..<leading where !Self.same(window[offset], blocks[start + offset], shift: 0) {
            return nil
        }
        for offset in 0..<trailing
        where !Self.same(window[window.count - 1 - offset], blocks[end - offset], shift: delta) {
            return nil
        }

        let windowFormulas = windowFacts.reduce(0) { $0 + $1.formulas }
        let oldWindowFormulas = facts[start...end].reduce(0) { $0 + $1.formulas }
        let before = Relocation(revision: revision, topLevelShift: 0, byteShift: 0, formulaShift: 0)
        let after = Relocation(revision: revision, topLevelShift: window.count - (end + 1 - start),
                               byteShift: delta, formulaShift: windowFormulas - oldWindowFormulas)
        var result: [PreparedBlock] = []
        result.reserveCapacity(blocks.count + after.topLevelShift)
        result += blocks[..<start].map(before.block)
        result += window
        result += blocks[(end + 1)...].map(after.block)

        var diagnostics: [RenderDiagnostic] = []
        for diagnostic in document.diagnostics where diagnostic.nodeID.path.first.map({ $0 < start }) ?? false {
            diagnostics.append(before.diagnostic(diagnostic))
        }
        diagnostics += projection.diagnostics
        for diagnostic in document.diagnostics where diagnostic.nodeID.path.first.map({ $0 > end }) ?? false {
            diagnostics.append(after.diagnostic(diagnostic))
        }
        let resultFacts = Array(facts[..<start]) + windowFacts + Array(facts[(end + 1)...])
        return PreparedMarkdownDocument(revision: revision, source: source,
            configuration: parsed.configuration, mathRecognition: document.mathRecognition,
            containsTablesWithoutMath: tables, blocks: result, diagnostics: diagnostics, facts: resultFacts)
    }

    private static func same(_ new: PreparedBlock, _ old: PreparedBlock, shift: Int) -> Bool {
        guard new.contentKey == old.contentKey, let lhs = new.utf8Range, let rhs = old.utf8Range else { return false }
        return lhs.lowerBound == rhs.lowerBound + shift && lhs.upperBound == rhs.upperBound + shift
    }

    private static func lineStart(_ bytes: [UInt8], _ offset: Int) -> Int {
        var index = offset
        while index > 0 && bytes[index - 1] != 0x0A { index -= 1 }
        return index
    }

    /// Whether the line before the one starting at `offset` is blank.
    private static func blankLineBefore(_ bytes: [UInt8], _ offset: Int) -> Bool {
        guard offset >= 2, bytes[offset - 1] == 0x0A else { return false }
        var index = offset - 2
        while index >= 0 {
            switch bytes[index] {
            case 0x0A: return true
            case 0x20, 0x09: index -= 1
            default: return false
            }
        }
        return true
    }

    private static func contains(_ bytes: [UInt8], _ pair: [UInt8]) -> Bool {
        guard bytes.count >= 2 else { return false }
        for index in 0..<(bytes.count - 1) where bytes[index] == pair[0] && bytes[index + 1] == pair[1] {
            return true
        }
        return false
    }
}

/// Moves prepared values into another revision and document position
/// without changing what they render (their content keys stay).
private struct Relocation {
    let revision: UUID
    let topLevelShift: Int
    let byteShift: Int
    let formulaShift: Int

    func id(_ id: PreparedNodeID) -> PreparedNodeID {
        var path = id.path
        if !path.isEmpty { path[0] += topLevelShift }
        return PreparedNodeID(revision: revision, path: path)
    }

    func bytes(_ range: MarkdownByteRange?) -> MarkdownByteRange? {
        guard byteShift != 0 else { return range }
        return range.map { .init(lowerBound: $0.lowerBound + byteShift, upperBound: $0.upperBound + byteShift) }
    }

    func formula(_ value: PreparedFormula) -> PreparedFormula {
        PreparedFormula(relocating: value, indexShift: formulaShift, byteShift: byteShift)
    }

    func diagnostic(_ value: RenderDiagnostic) -> RenderDiagnostic {
        RenderDiagnostic(kind: value.kind, nodeID: id(value.nodeID), sourceRange: value.sourceRange)
    }

    func block(_ value: PreparedBlock) -> PreparedBlock {
        let content: PreparedBlock.Content
        switch value.content {
        case .paragraph(let runs): content = .paragraph(runs.map(inline))
        case .heading(let level, let runs): content = .heading(level: level, content: runs.map(inline))
        case .quote(let blocks): content = .quote(blocks.map(block))
        case .list(let list):
            content = .list(PreparedList(style: list.style, tight: list.tight, items: list.items.map {
                PreparedListItem(id: id($0.id), sourceRange: $0.sourceRange, backendIndex: $0.backendIndex,
                                 checked: $0.checked, blocks: $0.blocks.map(block))
            }))
        case .table(let table):
            content = .table(PreparedTable(alignments: table.alignments, rows: table.rows.map { row in
                PreparedTableRow(id: id(row.id), sourceRange: row.sourceRange, isHeader: row.isHeader,
                    cells: row.cells.map {
                        PreparedTableCell(id: id($0.id), sourceRange: $0.sourceRange, content: $0.content.map(inline))
                    })
            }))
        case .code, .thematicBreak, .opaque: content = value.content
        case .mathDisplay(let display): content = .mathDisplay(formula(display))
        case .footnoteDefinition(let literal, let blocks):
            content = .footnoteDefinition(literal: literal, blocks: blocks.map(block))
        }
        return PreparedBlock(id: id(value.id), sourceRange: value.sourceRange, content: content,
                             utf8Range: bytes(value.utf8Range), contentKey: value.contentKey, alert: value.alert,
                             alertMarkerCount: value.alertMarkerCount)
    }

    func inline(_ value: PreparedInline) -> PreparedInline {
        let content: PreparedInline.Content
        switch value.content {
        case .mathInline(let run): content = .mathInline(formula(run))
        case .image(let image):
            content = .image(PreparedImage(destination: image.destination, title: image.title,
                                           alt: image.alt.map(inline)))
        case .text, .softBreak, .hardBreak, .code, .opaque, .footnoteReference: content = value.content
        }
        return PreparedInline(id: id(value.id), sourceRange: value.sourceRange, utf8Range: bytes(value.utf8Range),
                              traits: value.traits, semanticRolePath: value.semanticRolePath,
                              link: value.link, content: content)
    }
}
