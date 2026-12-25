// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftGFM
import SwiftMD

/// Errors that stop the plain-text writer.
public enum PlainTextError: Error, Sendable, Hashable {
    /// Blocks or inlines nest more than 64 levels deep.
    case nestingTooDeep
}

/// Line endings for text output.
public enum LineEndings: String, Sendable, Hashable, CaseIterable {
    /// `\n`, as on macOS, Linux and the web.
    case lf
    /// `\r\n`, as on Windows.
    case crlf

    /// Text with every line ending, whatever it was, replaced by this one.
    public func apply(to text: String) -> String {
        let lf = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        return self == .lf ? lf : lf.replacingOccurrences(of: "\n", with: "\r\n")
    }
}

/// Writes a ``SemanticDocument`` as readable plain text.
///
/// Headings are underlined, lists keep their markers, tables are aligned,
/// links show their address, formulas and diagrams show their source, and
/// footnotes are numbered and listed at the end. Paragraphs wrap at
/// ``width`` characters when it is greater than zero.
public struct PlainTextWriter: Sendable {
    /// The column paragraphs wrap at, or 0 for no wrapping.
    public let width: Int
    /// The line endings.
    public let lineEndings: LineEndings

    /// Creates a writer.
    public init(width: Int = 0, lineEndings: LineEndings = .lf) {
        self.width = max(0, width)
        self.lineEndings = lineEndings
    }

    /// Writes a document.
    ///
    /// - Throws: ``PlainTextError/nestingTooDeep``, or `CancellationError` if the task is cancelled.
    public func write(_ document: SemanticDocument) throws -> WriterOutput<String> {
        guard !document.nests(deeperThan: 64) else { throw PlainTextError.nestingTooDeep }
        var renderer = PlainTextRenderer(width: width)
        var parts = [try renderer.blocks(document.blocks)]
        let footnotes = document.referencedFootnotes.compactMap(document.footnote)
        if !footnotes.isEmpty {
            var notes: [String] = []
            for footnote in footnotes {
                let body = try renderer.blocks(footnote.blocks)
                notes.append(indent(body, first: "[\(footnote.number)] ", rest: "    "))
            }
            parts.append("---\n\n" + notes.joined(separator: "\n\n"))
        }
        let text = parts.filter { !$0.isEmpty }.joined(separator: "\n\n")
        return WriterOutput(
            value: lineEndings.apply(to: text.isEmpty ? "" : text + "\n"),
            diagnostics: document.diagnostics)
    }
}

/// Text with a prefix on its first line and another on the rest.
private func indent(_ text: String, first: String, rest: String) -> String {
    text.split(separator: "\n", omittingEmptySubsequences: false).enumerated().map { index, line in
        line.isEmpty ? "" : (index == 0 ? first : rest) + line
    }.joined(separator: "\n")
}

private struct PlainTextRenderer {
    let width: Int
    /// How far the current block is indented, which narrows the wrap width.
    private var indentation = 0

    init(width: Int) {
        self.width = width
    }

    mutating func blocks(_ blocks: [SemanticBlock], tight: Bool = false) throws -> String {
        var parts: [String] = []
        for block in blocks where !block.isPageMark {
            try Task.checkCancellation()
            switch block.content {
            case .paragraph(let inlines):
                parts.append(wrap(text(inlines)))
            case .heading(let level, _, let inlines):
                let level = level.clampedHeadingLevel
                let title = text(inlines).replacingOccurrences(of: "\n", with: " ")
                let rule = String(repeating: level == 1 ? "=" : "-", count: max(3, min(title.count, 72)))
                parts.append(title + "\n" + rule)
            case .quote(let children):
                parts.append(try nested(children, first: "> ", rest: "> ", width: 2))
            case .alert(let kind, let children):
                parts.append(kind.title + ":\n" + (try nested(children, first: "  ", rest: "  ", width: 2)))
            case .code(_, let literal):
                parts.append(indent(literal.droppingFinalLineEnding, first: "    ", rest: "    "))
            case .math(let tex):
                parts.append(indent(tex, first: "    ", rest: "    "))
            case .diagram(_, let source):
                parts.append(indent(source.droppingFinalLineEnding, first: "    ", rest: "    "))
            case .list(let marker, let tight, let items):
                var lines: [String] = []
                for (index, item) in items.enumerated() {
                    var label: String
                    switch marker {
                    case .bullet: label = "- "
                    case .ordered(let start, let delimiter):
                        label = "\(start.listNumber(offset: index))\(delimiter == .parenthesis ? ")" : ".") "
                    }
                    if let task = item.task { label += task ? "[x] " : "[ ] " }
                    let body = try nested(
                        item.blocks, first: label,
                        rest: String(repeating: " ", count: label.count), width: label.count,
                        tight: tight)
                    lines.append(body)
                }
                parts.append(lines.joined(separator: tight ? "\n" : "\n\n"))
            case .table(let alignments, let rows):
                parts.append(table(alignments, rows))
            case .rule:
                parts.append(String(repeating: "-", count: width > 0 ? max(3, min(72, width - indentation)) : 72))
            case .html(let literal):
                parts.append(literal.droppingFinalLineEnding)
            }
        }
        return parts.joined(separator: tight ? "\n" : "\n\n")
    }

    private mutating func nested(
        _ blocks: [SemanticBlock], first: String, rest: String, width: Int,
        tight: Bool = false
    ) throws
        -> String
    {
        indentation += width
        defer { indentation -= width }
        let body = try self.blocks(blocks, tight: tight)
        return body.isEmpty ? first.trimmingCharacters(in: .whitespaces) : indent(body, first: first, rest: rest)
    }

    private mutating func table(_ alignments: [MarkdownTableAlignment], _ rows: [SemanticTableRow]) -> String {
        let columns = max(1, alignments.count)
        let cells = rows.map { row in
            (0..<columns).map { column in
                column < row.cells.count ? text(row.cells[column]).replacingOccurrences(of: "\n", with: " ") : ""
            }
        }
        let widths = (0..<columns).map { column in max(3, cells.map { $0[column].count }.max() ?? 0) }
        func pad(_ value: String, _ column: Int) -> String {
            let space = widths[column] - value.count
            let alignment = column < alignments.count ? alignments[column] : .none
            switch alignment {
            case .right: return String(repeating: " ", count: space) + value
            case .center:
                return String(repeating: " ", count: space / 2) + value
                    + String(repeating: " ", count: space - space / 2)
            default: return value + String(repeating: " ", count: space)
            }
        }
        var lines: [String] = []
        for (index, row) in rows.enumerated() {
            let line = cells[index].enumerated().map { pad($1, $0) }.joined(separator: " | ")
            lines.append(line.replacingOccurrences(of: " +$", with: "", options: .regularExpression))
            if row.isHeader {
                lines.append(widths.map { String(repeating: "-", count: $0) }.joined(separator: "-+-"))
            }
        }
        return lines.joined(separator: "\n")
    }

    /// Inline content as text, with hard line breaks as `\n` and soft breaks as spaces.
    private mutating func text(_ inlines: [SemanticInline]) -> String {
        var result = ""
        for inline in inlines {
            switch inline {
            case .html(let value) where PageMark.isMark(value):
                break
            case .text(let value), .code(let value), .html(let value):
                result += value
            case .emphasis(let children), .strong(let children), .strikethrough(let children):
                result += text(children)
            case .link(let destination, _, let children):
                let label = text(children)
                result += label == destination || destination.hasPrefix("#") ? label : "\(label) <\(destination)>"
            case .image(let destination, _, let alt):
                result += "[\(alt.isEmpty ? destination : alt)]"
            case .math(let tex):
                result += tex
            case .footnoteReference(let number):
                result += "[\(number)]"
            case .softBreak:
                result += " "
            case .lineBreak:
                result += "\n"
            }
        }
        return result
    }

    /// Wraps each line greedily at the width, minus the current indentation.
    private func wrap(_ text: String) -> String {
        let limit = width - indentation
        guard width > 0, limit > 10 else { return text }
        return text.split(separator: "\n", omittingEmptySubsequences: false).map { line -> String in
            var lines: [String] = []
            var current = ""
            for word in line.split(separator: " ") {
                if !current.isEmpty, current.count + 1 + word.count > limit {
                    lines.append(current)
                    current = String(word)
                } else {
                    current += (current.isEmpty ? "" : " ") + word
                }
            }
            lines.append(current)
            return lines.joined(separator: "\n")
        }.joined(separator: "\n")
    }
}
