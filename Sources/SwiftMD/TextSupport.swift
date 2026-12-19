// SPDX-License-Identifier: Apache-2.0
import Foundation

extension String {
    /// The text without the line ending that ends a code block's last line.
    package var droppingFinalLineEnding: String {
        // "\r\n" is a single Character.
        guard let last, last == "\n" || last == "\r\n" || last == "\r" else { return self }
        return String(dropLast())
    }

    /// The destination as an `http`, `https` or `mailto` URL that every
    /// format accepts, or nil if it is not one.
    ///
    /// `http` and `https` need a host after `//`, and `mailto` an address.
    /// Characters a URL cannot contain, such as spaces, brackets, quotes and
    /// non-ASCII letters, are percent-encoded as UTF-8, and so is a `%` that
    /// does not start an escape.
    package var externalLink: String? {
        let scalars = Array(unicodeScalars)
        guard let colon = scalars.firstIndex(of: ":") else { return nil }
        let scheme = String(String.UnicodeScalarView(scalars[..<colon])).lowercased()
        let rest = Array(scalars[(colon + 1)...])
        switch scheme {
        case "http", "https":
            guard rest.count > 2, rest[0] == "/", rest[1] == "/", rest[2] != "/", rest[2] != "?", rest[2] != "#"
            else { return nil }
        case "mailto":
            guard !rest.isEmpty else { return nil }
        default:
            return nil
        }
        return scheme + ":" + Self.percentEncoded(rest)
    }

    /// A `#fragment` link to an anchor, percent-encoded like ``externalLink``.
    package static func fragmentLink(_ anchor: String) -> String {
        "#" + percentEncoded(Array(anchor.unicodeScalars))
    }

    /// The scalars with every one a URL cannot contain percent-encoded as UTF-8.
    private static func percentEncoded(_ scalars: [Unicode.Scalar]) -> String {
        func isHex(_ scalar: Unicode.Scalar) -> Bool { scalar.properties.isASCIIHexDigit }
        var result = ""
        for (index, scalar) in scalars.enumerated() {
            let allowed: Bool
            switch scalar {
            case "a"..."z", "A"..."Z", "0"..."9", "-", ".", "_", "~", "!", "$", "&", "'", "(", ")", "*", "+", ",",
                ";", "=", ":", "@", "/", "?", "#":
                allowed = true
            case "%":
                allowed = index + 2 < scalars.count && isHex(scalars[index + 1]) && isHex(scalars[index + 2])
            default:
                allowed = false
            }
            if allowed {
                result.unicodeScalars.append(scalar)
            } else {
                for byte in String(scalar).utf8 { result += String(format: "%%%02X", byte) }
            }
        }
        return result
    }

    /// The candidates for the heading anchor an `#anchor` link names: as written, and percent-decoded.
    package var anchorCandidates: [String] {
        guard hasPrefix("#"), count > 1 else { return [] }
        let anchor = String(dropFirst())
        return [anchor, anchor.removingPercentEncoding].compactMap { $0 }
    }
}

extension Int {
    /// The number of the list item `offset` places after one numbered `self`, without overflow.
    package func listNumber(offset: Int) -> Int {
        let (sum, overflow) = addingReportingOverflow(offset)
        return overflow ? Int.max : sum
    }
}

extension SemanticDocument {
    /// Footnote numbers in the order a reader meets them: first those the
    /// blocks reference, then those referenced only from other footnotes,
    /// each after the footnote that references it. Each number appears once.
    package var referencedFootnotes: [Int] {
        var order: [Int] = []
        var seen = Set<Int>()
        for number in footnoteReferences(in: blocks) where seen.insert(number).inserted { order.append(number) }
        var index = 0
        while index < order.count {
            for number in footnoteReferences(in: footnote(order[index])?.blocks ?? [])
            where seen.insert(number).inserted {
                order.append(number)
            }
            index += 1
        }
        return order
    }

    /// The content of a native note for a footnote, for formats that cannot
    /// nest notes: its blocks, followed by each footnote it references, directly
    /// or through another, that is not in `written` yet. Each appended
    /// footnote starts with a reference to its own number as its label.
    ///
    /// Every footnote included is added to `written`. Inside a note, writers
    /// write a footnote reference as its number, not as a new note.
    package func noteBlocks(_ number: Int, written: inout Set<Int>) -> [SemanticBlock] {
        guard let note = footnote(number) else { return [] }
        written.insert(number)
        var result = note.blocks
        var queue = [note]
        var index = 0
        while index < queue.count {
            for reference in footnoteReferences(in: queue[index].blocks) {
                guard let nested = footnote(reference), written.insert(reference).inserted else { continue }
                queue.append(nested)
                var blocks = nested.blocks
                if case .paragraph(let inlines) = blocks.first?.content {
                    blocks[0] = SemanticBlock(
                        .paragraph([.footnoteReference(reference), .text(" ")] + inlines),
                        byteRange: blocks[0].byteRange)
                } else {
                    blocks.insert(SemanticBlock(.paragraph([.footnoteReference(reference)])), at: 0)
                }
                result += blocks
            }
            index += 1
        }
        return result
    }

    /// The footnote numbers referenced in blocks, in order, with repeats, for footnotes that exist.
    private func footnoteReferences(in blocks: [SemanticBlock]) -> [Int] {
        var result: [Int] = []
        func visit(_ inlines: [SemanticInline]) {
            for inline in inlines {
                switch inline {
                case .footnoteReference(let number):
                    if footnote(number) != nil { result.append(number) }
                case .emphasis(let children), .strong(let children), .strikethrough(let children),
                    .link(_, _, let children):
                    visit(children)
                default: break
                }
            }
        }
        func visit(_ blocks: [SemanticBlock]) {
            for block in blocks {
                switch block.content {
                case .paragraph(let inlines), .heading(_, _, let inlines): visit(inlines)
                case .quote(let children), .alert(_, let children): visit(children)
                case .list(_, _, let items):
                    for item in items { visit(item.blocks) }
                case .table(_, let rows):
                    for row in rows { for cell in row.cells { visit(cell) } }
                case .code, .math, .diagram, .rule, .html: break
                }
            }
        }
        visit(blocks)
        return result
    }

    /// Whether blocks, or inlines within a block, nest deeper than `limit`,
    /// footnotes included. Block and inline nesting are counted separately, as
    /// the writers count them.
    ///
    /// The walk stops at the limit, so it is safe on any document.
    package func nests(deeperThan limit: Int) -> Bool {
        func walk(_ inlines: [SemanticInline], _ depth: Int) -> Bool {
            guard depth <= limit else { return true }
            for inline in inlines {
                switch inline {
                case .emphasis(let children), .strong(let children), .strikethrough(let children),
                    .link(_, _, let children):
                    if walk(children, depth + 1) { return true }
                default: break
                }
            }
            return false
        }
        func walk(_ blocks: [SemanticBlock], _ depth: Int) -> Bool {
            guard depth <= limit else { return true }
            for block in blocks {
                switch block.content {
                case .paragraph(let content), .heading(_, _, let content):
                    if walk(content, 0) { return true }
                case .quote(let children), .alert(_, let children):
                    if walk(children, depth + 1) { return true }
                case .list(_, _, let items):
                    for item in items where walk(item.blocks, depth + 1) { return true }
                case .table(_, let rows):
                    for row in rows { for cell in row.cells where walk(cell, 0) { return true } }
                case .code, .math, .diagram, .rule, .html: break
                }
            }
            return false
        }
        return walk(blocks, 0) || footnotes.contains { walk($0.blocks, 0) }
    }
}

extension Int {
    /// The value as a heading level from 1 to 6.
    package var clampedHeadingLevel: Int { Swift.min(Swift.max(self, 1), 6) }
}
