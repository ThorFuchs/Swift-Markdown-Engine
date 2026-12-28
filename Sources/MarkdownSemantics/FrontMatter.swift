// SPDX-License-Identifier: Apache-2.0
import JSON
import YAML

/// A YAML front matter block at the very start of a document, as Pandoc,
/// Jekyll and most static site generators write it:
///
/// ```markdown
/// ---
/// title: Wärmeleitung
/// author: Labor für Werkstoffe
/// lang: de
/// ---
/// ```
///
/// Only the opening line `---` on the first line (after a byte order mark)
/// starts front matter, and the block must close with `---` or `...` on its
/// own line. Its first non-blank line must be a `key: value` mapping entry,
/// and no paragraph may follow a blank line in it, so text between two
/// thematic breaks is never taken for metadata.
///
/// Swift-YAML reads the block as YAML 1.2. ``data`` has every value, nested ones too, and ``fields`` has the
/// ones that can be shown as text. An entry that is not valid YAML is left out and named in ``problems``; the
/// others are still read. The block is never handed to the Markdown parser, so no heading or rule appears
/// for it.
public struct FrontMatter: Sendable, Hashable {
    /// Original byte range from the opening `---` to the end of the closing
    /// delimiter line, line ending included.
    public let span: Range<Int>
    /// The YAML text between the delimiters, LF line endings.
    public let raw: String
    /// The entries that can be shown as text, in source order.
    public let fields: [Field]
    /// Every entry with its exact value, as one object.
    public let data: JSON
    /// The entries that are not valid YAML and therefore missing.
    public let problems: [Problem]

    /// One entry as text.
    public struct Field: Sendable, Hashable {
        /// The key.
        public let key: String
        /// The scalar as the author spelled it (`1.10` stays `1.10`), or the
        /// items of a sequence joined with `", "`. An `author` that is a
        /// mapping, as Pandoc allows, gives its `name`.
        public let value: String
    }

    /// Why an entry is missing.
    public struct Problem: Sendable, Hashable {
        /// What is wrong.
        public let message: String
        /// The line in the document, from 1.
        public let line: Int
    }

    /// The value of the first entry whose key matches case-insensitively.
    public subscript(key: String) -> String? {
        let wanted = key.lowercased()
        return fields.first { $0.key.lowercased() == wanted }?.value
    }

    /// `title`.
    public var title: String? { nonEmpty(self["title"]) }
    /// `subtitle`.
    public var subtitle: String? { nonEmpty(self["subtitle"]) }
    /// `author` or `authors`.
    public var author: String? { nonEmpty(self["author"] ?? self["authors"]) }
    /// `lang` or `language`, a BCP 47 tag such as `de` or `en-GB`.
    public var language: String? { nonEmpty(self["lang"] ?? self["language"]) }
    /// `date`, as written.
    public var date: String? { nonEmpty(self["date"]) }

    /// The metadata a writer needs: `title`, `subtitle`, `author`, `language` and
    /// `date` where present.
    public var metadata: [String: String] {
        var result: [String: String] = [:]
        result["title"] = title
        result["subtitle"] = subtitle
        result["author"] = author
        result["language"] = language
        result["date"] = date
        return result
    }

    /// Metadata is one line of text: line breaks and control characters,
    /// which YAML escapes can produce, become spaces.
    private func nonEmpty(_ value: String?) -> String? {
        guard let value else { return nil }
        var line = String.UnicodeScalarView()
        for scalar in value.unicodeScalars {
            switch scalar.value {
            case 0x00...0x20, 0x7F...0x9F, 0x2028, 0x2029, 0xFFFE, 0xFFFF:
                if !line.isEmpty, line.last != " " { line.append(" ") }
            default: line.append(scalar)
            }
        }
        if line.last == " " { line.removeLast() }
        return line.isEmpty ? nil : String(line)
    }

    /// Reads the front matter at the start of a source.
    ///
    /// - Returns: The front matter, or nil when the source does not start with one.
    /// - Throws: ``SnapshotError/cancelled`` when the task is cancelled.
    public static func read(_ source: SourceText) throws(SnapshotError) -> FrontMatter? {
        guard let found = detect(parserText: source.parserText) else { return nil }
        return try read(found, of: source)
    }

    static func read(
        _ found: (parserRange: Range<Int>, raw: String), of source: SourceText
    ) throws(SnapshotError) -> FrontMatter {
        let span = source.originalRange(ofParserRange: found.parserRange)
        do throws(YAMLError) {
            let read = try YAMLParser(limits: limits).parseEntries(found.raw + "\n")
            return FrontMatter(
                span: span, raw: found.raw,
                fields: read.entries.compactMap { entry in text(of: entry).map { Field(key: entry.key, value: $0) } },
                data: read.value, problems: read.errors.map(Problem.init))
        } catch {
            guard error.code != .cancelled else { throw .cancelled }
            return FrontMatter(span: span, raw: found.raw, fields: [], problems: [Problem(error)])
        }
    }

    /// Metadata is short, and a session reads it again with every edit.
    private static let limits = YAMLLimits(
        maxInputBytes: 256 * 1024, maxDepth: 64, maxNodes: 10_000, maxAliasExpansion: 1_000)

    private static func text(of entry: YAMLEntries.Entry) -> String? {
        switch entry.value {
        case .null: return nil
        case .string(let value): return trimmingFinalBreaks(value)
        case .number, .boolean: return entry.text
        case .array(let items):
            if let texts = entry.itemTexts {
                return zip(texts, items).compactMap { $1 == .null || $0.isEmpty ? nil : trimmingFinalBreaks($0) }
                    .joined(separator: ", ")
            }
            let names = items.compactMap { name(of: $0, key: entry.key) }
            return names.isEmpty ? nil : names.joined(separator: ", ")
        case .object: return name(of: entry.value, key: entry.key)
        }
    }

    private static func name(of value: JSON, key: String) -> String? {
        if case .string(let text) = value { return text }
        guard ["author", "authors"].contains(key.lowercased()), case .string(let name)? = value.objectValue?["name"] else {
            return nil
        }
        return name
    }

    /// Without the line breaks that end a block scalar.
    private static func trimmingFinalBreaks(_ text: String) -> String {
        var text = Substring(text)
        while text.last?.isNewline == true { text.removeLast() }
        return String(text)
    }

    /// Finds front matter at the start of LF parser text, without reading its values.
    ///
    /// - Returns: The parser byte range of the whole block and the YAML between the delimiters, or nil when
    ///   the text does not start with front matter.
    public static func detect(parserText: String) -> (parserRange: Range<Int>, raw: String)? {
        let bytes = Array(parserText.utf8)
        // Opening delimiter: exactly `---` (trailing spaces allowed) on line 1.
        guard let firstEnd = lineEnd(bytes, from: 0), isDelimiter(bytes[0..<firstEnd], allowDots: false) else {
            return nil
        }
        var lineStart = firstEnd + 1
        guard lineStart <= bytes.count else { return nil }
        var lines: [String] = []
        while lineStart < bytes.count {
            let end = lineEnd(bytes, from: lineStart) ?? bytes.count
            let line = bytes[lineStart..<end]
            if isDelimiter(line, allowDots: true) {
                let blockEnd = min(end + 1, bytes.count)
                return isMapping(lines) ? (0..<blockEnd, lines.joined(separator: "\n")) : nil
            }
            lines.append(String(decoding: line, as: UTF8.self))
            lineStart = end + 1
        }
        return nil
    }

    /// Creates front matter from detected parts.
    public init(
        span: Range<Int>, raw: String, fields: [Field], data: JSON = [:],
        problems: [Problem] = []
    ) {
        self.span = span
        self.raw = raw
        self.fields = fields
        self.data = data
        self.problems = problems
    }

    // MARK: - Lines

    private static func lineEnd(_ bytes: [UInt8], from start: Int) -> Int? {
        var index = start
        while index < bytes.count {
            if bytes[index] == 0x0A { return index }
            index += 1
        }
        return start < bytes.count ? bytes.count : nil
    }

    private static func isDelimiter(_ line: ArraySlice<UInt8>, allowDots: Bool) -> Bool {
        var trimmed = line
        while let last = trimmed.last, last == 0x20 || last == 0x09 { trimmed.removeLast() }
        let dashes: [UInt8] = [0x2D, 0x2D, 0x2D]
        let dots: [UInt8] = [0x2E, 0x2E, 0x2E]
        return Array(trimmed) == dashes || (allowDots && Array(trimmed) == dots)
    }

    // MARK: - Metadata or text

    /// Whether the lines between two delimiters are meant as a mapping: they
    /// start with a `key: value` entry, and no paragraph follows a blank line.
    /// Broken YAML is still a mapping, so its lines never show up as text.
    private static func isMapping(_ lines: [String]) -> Bool {
        var sawEntry = false
        var afterBlank = false
        for line in lines {
            let trimmed = line.trimmingWhitespace()
            if trimmed.isEmpty {
                afterBlank = true
                continue
            }
            defer { afterBlank = false }
            if trimmed.hasPrefix("#") { continue }
            let isEntry = keyColon(trimmed) != nil
            if !sawEntry {
                guard isEntry, line.first != " ", line.first != "\t", !trimmed.hasPrefix("- ") else { return false }
                sawEntry = true
            } else if afterBlank, !isEntry, let first = line.first, !" \t-]}".contains(first) {
                return false
            }
        }
        return sawEntry
    }

    /// The colon that ends a plain mapping key, followed by a space or the
    /// end of the line.
    private static func keyColon(_ line: String) -> String.Index? {
        var index = line.startIndex
        var quote: Character?
        if let first = line.first, first == "\"" || first == "'" {
            quote = first
            index = line.index(after: index)
        }
        while index < line.endIndex {
            let character = line[index]
            if let open = quote {
                if character == open { quote = nil }
            } else if character == ":" {
                let next = line.index(after: index)
                if next == line.endIndex || line[next] == " " || line[next] == "\t" {
                    return index == line.startIndex ? nil : index
                }
            } else if character == " " && index == line.startIndex {
                return nil
            }
            index = line.index(after: index)
        }
        return nil
    }
}

extension FrontMatter.Problem {
    /// The YAML starts on the document's second line.
    fileprivate init(_ error: YAMLError) {
        self.init(message: error.message, line: error.line + 1)
    }
}

extension String {
    fileprivate func trimmingWhitespace() -> String {
        var view = Substring(self)
        while let first = view.first, first == " " || first == "\t" { view.removeFirst() }
        while let last = view.last, last == " " || last == "\t" { view.removeLast() }
        return String(view)
    }
}
