// SPDX-License-Identifier: Apache-2.0
import SwiftGFM

/// Errors that stop a projection.
public enum SemanticProjectionError: Error, Sendable, Hashable {
    /// The tree nests deeper than ``SemanticDocument/Options/maximumDepth``.
    case nestingTooDeep
    /// The tree contains a node the model cannot represent, such as a custom node.
    case unsupportedNode(String)
}

extension SemanticDocument {
    /// Projection settings.
    public struct Options: Sendable, Hashable {
        /// Fence languages read as display math. Compared case-insensitively.
        public var mathLanguages: Set<String>
        /// Fence languages read as diagrams. Compared case-insensitively.
        public var diagramLanguages: Set<String>
        /// The deepest block or inline nesting accepted.
        public var maximumDepth: Int

        /// Creates options. The defaults follow GitHub: `math` fences are math and
        /// `mermaid` fences are diagrams.
        public init(
            mathLanguages: Set<String> = ["math"], diagramLanguages: Set<String> = ["mermaid"],
            maximumDepth: Int = 128
        ) {
            self.mathLanguages = Set(mathLanguages.map { $0.lowercased() })
            self.diagramLanguages = Set(diagramLanguages.map { $0.lowercased() })
            self.maximumDepth = maximumDepth
        }
    }

    /// Parses Markdown with a Swift-GFM profile and projects it.
    ///
    /// - Parameters:
    ///   - markdown: The Markdown source.
    ///   - profile: The parse profile. The default is the profile ViewMarkdown uses:
    ///     GFM, footnotes, source positions, and math with per-formula recovery.
    ///   - options: Projection settings.
    /// - Throws: `MarkdownEngineError`, `MarkdownMathError` or ``SemanticProjectionError``.
    public init(
        markdown: String, profile: MarkdownParseProfile = .viewMarkdownV1,
        options: Options = Options()
    ) throws {
        try self.init(try profile.parse(markdown), options: options)
    }

    /// Projects an already parsed Swift-GFM document.
    ///
    /// Footnotes are present only if the document was parsed with the
    /// `.footnotes` option, math only if it was parsed with math recognition,
    /// and byte ranges only with `.sourcePositions`.
    /// - Throws: ``SemanticProjectionError``.
    public init(_ document: MarkdownDocument, options: Options = Options()) throws {
        var projector = Projector(options: options)
        let blocks = try projector.blocks(document.root.children, depth: 0)
        let footnotes = try projector.footnotes()
        self.init(
            source: document.source, blocks: blocks, footnotes: footnotes,
            diagnostics: document.mathDiagnostics.map(SemanticDiagnostic.init(math:))
                + PageMarkCheck(blocks: blocks, footnotes: footnotes).diagnostics)
    }
}

extension SemanticDiagnostic {
    init(math diagnostic: MarkdownMathDiagnostic) {
        let code: Code
        let message: String
        switch diagnostic.code {
        case .unclosedDisplay:
            code = .unclosedDisplayMath
            message = "A $$ block has no closing $$; it is shown as text."
        case .multilineDisplayStopped:
            code = .displayMathStopped
            message = "Too many unclosed $$ blocks; later multi-line formulas are shown as text."
        case .nulInSource:
            code = .nulInSource
            message = "The source contains a NUL character."
        default:
            code = Code(rawValue: "math-" + diagnostic.code.rawValue)
            message = "Math recognition reported \(diagnostic.code.rawValue)."
        }
        self.init(code: code, message: message, byteRange: diagnostic.byteRange)
    }
}

private struct Projector {
    let options: Options
    typealias Options = SemanticDocument.Options

    /// Footnote definitions. cmark keeps only referenced definitions, orders
    /// them by first reference and gives each reference its 1-based number.
    private var definitions: [MarkdownNode] = []
    private var anchors = HeadingAnchors()

    init(options: Options) {
        self.options = options
    }

    mutating func blocks(_ nodes: [MarkdownNode], depth: Int) throws -> [SemanticBlock] {
        guard depth <= options.maximumDepth else { throw SemanticProjectionError.nestingTooDeep }
        var result: [SemanticBlock] = []
        for node in nodes {
            if let block = try block(node, depth: depth) { result.append(block) }
        }
        return result
    }

    /// Projects the definitions collected by ``blocks(_:depth:)``, in number order.
    mutating func footnotes() throws -> [SemanticFootnote] {
        var result: [SemanticFootnote] = []
        for (index, definition) in definitions.enumerated() {
            guard case .footnoteDefinition(let label) = definition.kind else { continue }
            let blocks = try blocks(definition.children, depth: 1)
            result.append(SemanticFootnote(number: index + 1, label: label, blocks: blocks))
        }
        return result
    }

    private mutating func block(_ node: MarkdownNode, depth: Int) throws -> SemanticBlock? {
        let content: SemanticBlockContent
        switch node.semanticKind {
        case .displayMath(let formula):
            content = .math(tex: formula.literal.droppingFinalLineEnding)
        case .inlineMath:
            throw SemanticProjectionError.unsupportedNode("inline math at block level")
        case .markdown(let kind):
            switch kind {
            case .paragraph:
                content = .paragraph(try inlines(node.children, depth: depth + 1))
            case .heading(let level):
                let children = try inlines(node.children, depth: depth + 1)
                content = .heading(level: level, anchor: anchors.make(children.plainText), children)
            case .blockQuote:
                if let alert = node.alert {
                    content = .alert(alert.kind, try alertBlocks(node, alert: alert, depth: depth))
                } else {
                    content = .quote(try blocks(node.children, depth: depth + 1))
                }
            case .codeBlock(let literal, let info, _):
                let language = info.split(whereSeparator: \.isWhitespace).first.map(String.init)
                let key = language?.lowercased() ?? ""
                if options.mathLanguages.contains(key) {
                    content = .math(tex: literal.droppingFinalLineEnding)
                } else if options.diagramLanguages.contains(key) {
                    content = .diagram(language: key, source: literal)
                } else {
                    content = .code(language: language, literal: literal)
                }
            case .list(let style, let tight):
                let marker: SemanticListMarker
                switch style {
                case .bullet: marker = .bullet
                case .ordered(let start, let delimiter): marker = .ordered(start: start, delimiter: delimiter)
                }
                let items = try node.children.map { item -> SemanticListItem in
                    let task: Bool?
                    switch item.kind {
                    case .listItem: task = nil
                    case .taskListItem(_, let checked): task = checked
                    default: throw SemanticProjectionError.unsupportedNode("list child \(item.kind)")
                    }
                    return SemanticListItem(task: task, blocks: try blocks(item.children, depth: depth + 1))
                }
                content = .list(marker, tight: tight, items)
            case .table(let alignments):
                let rows = try node.children.map { row -> SemanticTableRow in
                    guard case .tableRow(let isHeader) = row.kind else {
                        throw SemanticProjectionError.unsupportedNode("table child \(row.kind)")
                    }
                    let cells = try row.children.map { cell -> [SemanticInline] in
                        guard case .tableCell = cell.kind else {
                            throw SemanticProjectionError.unsupportedNode("table row child \(cell.kind)")
                        }
                        return try inlines(cell.children, depth: depth + 1)
                    }
                    return SemanticTableRow(isHeader: isHeader, cells: cells)
                }
                content = .table(alignments, rows)
            case .thematicBreak:
                content = .rule
            case .htmlBlock(let literal):
                content = .html(literal)
            case .footnoteDefinition:
                // Projected by ``footnotes()``.
                definitions.append(node)
                return nil
            default:
                throw SemanticProjectionError.unsupportedNode("block \(kind)")
            }
        }
        return SemanticBlock(content, byteRange: node.byteRange)
    }

    /// The alert's blocks without the `[!TYPE]` marker and the line break after it.
    private mutating func alertBlocks(_ node: MarkdownNode, alert: MarkdownAlert, depth: Int) throws
        -> [SemanticBlock]
    {
        let children = node.children
        guard let first = children.first else { return [] }
        let rest = try blocks(Array(children.dropFirst()), depth: depth + 1)
        let remaining = Array(first.children.dropFirst(alert.markerInlineCount))
        guard !remaining.isEmpty else { return rest }
        let paragraph = SemanticBlock(.paragraph(try inlines(remaining, depth: depth + 2)), byteRange: first.byteRange)
        return [paragraph] + rest
    }

    private mutating func inlines(_ nodes: [MarkdownNode], depth: Int) throws -> [SemanticInline] {
        guard depth <= options.maximumDepth else { throw SemanticProjectionError.nestingTooDeep }
        var result: [SemanticInline] = []
        for node in nodes {
            switch node.semanticKind {
            case .inlineMath(let formula):
                result.append(.math(tex: formula.literal))
            case .displayMath:
                throw SemanticProjectionError.unsupportedNode("display math inside a paragraph")
            case .markdown(let kind):
                switch kind {
                case .text(let value):
                    // Adjacent text nodes come from cmark's delimiter handling; join them.
                    if case .text(let previous) = result.last {
                        result[result.count - 1] = .text(previous + value)
                    } else {
                        result.append(.text(value))
                    }
                case .code(let value): result.append(.code(value))
                case .emphasis: result.append(.emphasis(try inlines(node.children, depth: depth + 1)))
                case .strong: result.append(.strong(try inlines(node.children, depth: depth + 1)))
                case .strikethrough: result.append(.strikethrough(try inlines(node.children, depth: depth + 1)))
                case .link(let destination, let title):
                    result.append(
                        .link(
                            destination: destination, title: title,
                            try inlines(node.children, depth: depth + 1)))
                case .image(let destination, let title):
                    let alt = try inlines(node.children, depth: depth + 1).plainText
                    result.append(.image(destination: destination, title: title, alt: alt))
                case .footnoteReference(let literal):
                    // cmark replaces the label with the footnote's number.
                    guard let number = Int(literal), number > 0 else {
                        throw SemanticProjectionError.unsupportedNode("footnote reference \(literal)")
                    }
                    result.append(.footnoteReference(number))
                case .softBreak: result.append(.softBreak)
                case .lineBreak: result.append(.lineBreak)
                case .htmlInline(let literal): result.append(.html(literal))
                default:
                    throw SemanticProjectionError.unsupportedNode("inline \(kind)")
                }
            }
        }
        return result
    }
}

/// GitHub-style heading anchors: lowercase, punctuation removed, spaces as
/// hyphens, and `-1`, `-2`, … appended to repeats.
struct HeadingAnchors {
    private var taken: Set<String> = []
    private var repeats: [String: Int] = [:]

    static func slug(_ text: String) -> String {
        var result = ""
        for scalar in text.lowercased().unicodeScalars {
            if scalar == " " {
                result.unicodeScalars.append("-")
            } else if scalar == "-" || scalar == "_" || scalar.properties.isAlphabetic
                || scalar.properties.numericType != nil || scalar.properties.generalCategory == .nonspacingMark
            {
                result.unicodeScalars.append(scalar)
            }
        }
        return result
    }

    mutating func make(_ text: String) -> String {
        let base = Self.slug(text)
        var result = base
        if taken.contains(base) {
            var count = repeats[base, default: 0]
            repeat {
                count += 1
                result = "\(base)-\(count)"
            } while taken.contains(result)
            repeats[base] = count
        }
        taken.insert(result)
        return result
    }
}
