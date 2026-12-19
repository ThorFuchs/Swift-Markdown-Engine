// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftGFM
import SwiftMD

/// Errors that stop the XML writer.
public enum SemanticXMLError: Error, Sendable, Hashable {
    /// Blocks or inlines nest more than 64 levels deep.
    case nestingTooDeep
}

/// Writes a ``SemanticDocument`` as XML, one element per block and inline.
///
/// The elements mirror ``SemanticBlockContent`` and ``SemanticInline`` in
/// the namespace ``namespace``: `document` holds blocks, then `footnote`
/// elements, then `diagnostic` elements. Blocks with source positions have
/// `source-start` and `source-end` attributes, their UTF-8 byte offsets. Characters XML
/// cannot carry are replaced with U+FFFD and reported.
public struct SemanticXMLWriter: Sendable {
    /// The XML namespace of every element.
    public static let namespace = "urn:swift-md:semantic-document:2"

    /// Creates a writer.
    public init() {}

    /// Writes a document.
    ///
    /// - Throws: ``SemanticXMLError/nestingTooDeep``, or `CancellationError` if the task is cancelled.
    public func write(_ document: SemanticDocument) throws -> WriterOutput<String> {
        guard !document.nests(deeperThan: 64) else { throw SemanticXMLError.nestingTooDeep }
        var renderer = XMLRenderer()
        var result = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<document xmlns=\"\(Self.namespace)\">\n"
        result += try renderer.blocks(document.blocks, indent: "  ")
        for footnote in document.footnotes {
            result +=
                "  <footnote number=\"\(footnote.number)\" label=\"\(renderer.escape(footnote.label))\">\n"
                + (try renderer.blocks(footnote.blocks, indent: "    ")) + "  </footnote>\n"
        }
        for diagnostic in document.diagnostics {
            result +=
                "  <diagnostic code=\"\(diagnostic.code.rawValue)\"\(renderer.range(diagnostic.byteRange))>"
                + renderer.escape(diagnostic.message) + "</diagnostic>\n"
        }
        result += "</document>\n"
        var diagnostics = document.diagnostics
        if renderer.replaced {
            diagnostics.append(
                SemanticDiagnostic(
                    code: .invalidCharacter,
                    message: "A character XML cannot contain was replaced.", byteRange: nil))
        }
        return WriterOutput(value: result, diagnostics: diagnostics)
    }
}

private struct XMLRenderer {
    private(set) var replaced = false

    mutating func blocks(_ blocks: [SemanticBlock], indent: String) throws -> String {
        var result = ""
        for block in blocks {
            try Task.checkCancellation()
            let position = range(block.byteRange)
            let inner = indent + "  "
            switch block.content {
            case .paragraph(let inlines):
                result += "\(indent)<paragraph\(position)>\(self.inlines(inlines))</paragraph>\n"
            case .heading(let level, let anchor, let inlines):
                result +=
                    "\(indent)<heading level=\"\(level)\" anchor=\"\(escape(anchor))\"\(position)>"
                    + "\(self.inlines(inlines))</heading>\n"
            case .quote(let children):
                result += "\(indent)<quote\(position)>\n\(try self.blocks(children, indent: inner))\(indent)</quote>\n"
            case .alert(let kind, let children):
                result +=
                    "\(indent)<alert kind=\"\(escape(kind.rawValue))\"\(position)>\n"
                    + "\(try self.blocks(children, indent: inner))\(indent)</alert>\n"
            case .code(let language, let literal):
                let attribute = language.map { " language=\"\(escape($0))\"" } ?? ""
                result += "\(indent)<code\(attribute)\(position)>\(escape(literal))</code>\n"
            case .math(let tex):
                result += "\(indent)<math display=\"true\"\(position)>\(escape(tex))</math>\n"
            case .diagram(let language, let source):
                result += "\(indent)<diagram language=\"\(escape(language))\"\(position)>\(escape(source))</diagram>\n"
            case .list(let marker, let tight, let items):
                var attributes: String
                switch marker {
                case .bullet:
                    attributes = "type=\"bullet\""
                case .ordered(let start, let delimiter):
                    attributes =
                        "type=\"ordered\" start=\"\(start)\" delimiter=\"\(delimiter == .parenthesis ? ")" : ".")\""
                }
                result += "\(indent)<list \(attributes) tight=\"\(tight)\"\(position)>\n"
                for item in items {
                    let task = item.task.map { " task=\"\($0 ? "checked" : "unchecked")\"" } ?? ""
                    result +=
                        "\(inner)<item\(task)>\n\(try self.blocks(item.blocks, indent: inner + "  "))\(inner)</item>\n"
                }
                result += "\(indent)</list>\n"
            case .table(let alignments, let rows):
                result += "\(indent)<table\(position)>\n"
                for alignment in alignments {
                    let value: String
                    switch alignment {
                    case .left: value = "left"
                    case .center: value = "center"
                    case .right: value = "right"
                    default: value = "none"
                    }
                    result += "\(inner)<column align=\"\(value)\"/>\n"
                }
                for row in rows {
                    result +=
                        "\(inner)<row\(row.isHeader ? " header=\"true\"" : "")>"
                        + row.cells.map { "<cell>\(self.inlines($0))</cell>" }.joined() + "</row>\n"
                }
                result += "\(indent)</table>\n"
            case .rule:
                result += "\(indent)<rule\(position)/>\n"
            case .html(let literal):
                result += "\(indent)<html\(position)>\(escape(literal))</html>\n"
            }
        }
        return result
    }

    private mutating func inlines(_ inlines: [SemanticInline]) -> String {
        var result = ""
        for inline in inlines {
            switch inline {
            case .text(let value):
                result += "<text>\(escape(value))</text>"
            case .code(let value):
                result += "<code>\(escape(value))</code>"
            case .emphasis(let children):
                result += "<emphasis>\(self.inlines(children))</emphasis>"
            case .strong(let children):
                result += "<strong>\(self.inlines(children))</strong>"
            case .strikethrough(let children):
                result += "<strikethrough>\(self.inlines(children))</strikethrough>"
            case .link(let destination, let title, let children):
                result +=
                    "<link destination=\"\(escape(destination))\" title=\"\(escape(title))\">"
                    + "\(self.inlines(children))</link>"
            case .image(let destination, let title, let alt):
                result +=
                    "<image destination=\"\(escape(destination))\" title=\"\(escape(title))\">"
                    + "\(escape(alt))</image>"
            case .math(let tex):
                result += "<math>\(escape(tex))</math>"
            case .footnoteReference(let number):
                result += "<footnote-reference number=\"\(number)\"/>"
            case .softBreak:
                result += "<softbreak/>"
            case .lineBreak:
                result += "<linebreak/>"
            case .html(let literal):
                result += "<html>\(escape(literal))</html>"
            }
        }
        return result
    }

    func range(_ range: MarkdownByteRange?) -> String {
        range.map { " source-start=\"\($0.lowerBound)\" source-end=\"\($0.upperBound)\"" } ?? ""
    }

    mutating func escape(_ value: String) -> String {
        let (clean, wasReplaced) = XMLText.sanitize(value)
        if wasReplaced { replaced = true }
        return XMLText.escape(clean)
    }
}
