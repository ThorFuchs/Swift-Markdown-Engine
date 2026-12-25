// SPDX-License-Identifier: Apache-2.0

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
/// so a thematic break followed by text is never taken for metadata.
///
/// The engine reads a deliberately small YAML subset: top-level scalar
/// entries (plain, single- or double-quoted) and block or flow sequences of
/// scalars, which are joined with `", "`. Nested mappings and block scalars are
/// kept in ``raw`` but produce no field. The block is never handed to the
/// Markdown parser, so no heading or rule appears for it.
public struct FrontMatter: Sendable, Hashable {
    /// Original byte range from the opening `---` to the end of the closing
    /// delimiter line, line ending included.
    public let span: Range<Int>
    /// The YAML text between the delimiters, LF line endings.
    public let raw: String
    /// Recognized entries in source order. Keys are kept as written.
    public let fields: [Field]

    /// One recognized entry.
    public struct Field: Sendable, Hashable {
        /// The key as written.
        public let key: String
        /// The scalar value, or the sequence items joined with `", "`.
        public let value: String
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

    private func nonEmpty(_ value: String?) -> String? {
        guard let value, !value.isEmpty else { return nil }
        return value
    }

    /// Finds front matter at the start of LF parser text.
    ///
    /// - Returns: The parser byte range of the whole block and its parsed
    ///   content, or nil when the text does not start with front matter.
    public static func detect(parserText: String) -> (parserRange: Range<Int>, raw: String, fields: [Field])? {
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
                let raw = lines.joined(separator: "\n")
                guard let fields = parse(lines) else { return nil }
                return (0..<blockEnd, raw, fields)
            }
            lines.append(String(decoding: line, as: UTF8.self))
            lineStart = end + 1
        }
        return nil
    }

    /// Creates front matter from detected parts.
    public init(span: Range<Int>, raw: String, fields: [Field]) {
        self.span = span
        self.raw = raw
        self.fields = fields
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

    // MARK: - YAML subset

    /// Parses the mapping; nil when the block does not start with a
    /// `key: value` entry and therefore is no front matter.
    private static func parse(_ lines: [String]) -> [Field]? {
        var fields: [Field] = []
        var sawEntry = false
        var pendingKey: String?
        var pendingItems: [String] = []

        func flush() {
            if let key = pendingKey, !pendingItems.isEmpty {
                fields.append(Field(key: key, value: pendingItems.joined(separator: ", ")))
            }
            pendingKey = nil
            pendingItems = []
        }

        for line in lines {
            let trimmed = line.trimmingWhitespace()
            if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }
            let indented = line.first == " " || line.first == "\t"
            if indented || trimmed.hasPrefix("- ") || trimmed == "-" {
                // Continuation: a sequence item of the pending key, or nested content.
                if pendingKey != nil, trimmed.hasPrefix("-") {
                    let item = scalar(String(trimmed.dropFirst()).trimmingWhitespace())
                    if !item.isEmpty { pendingItems.append(item) }
                }
                guard sawEntry else { return nil }
                continue
            }
            guard let colon = keyColon(trimmed) else {
                guard sawEntry else { return nil }
                continue
            }
            flush()
            sawEntry = true
            let key = String(trimmed[..<colon]).trimmingWhitespace()
            let rest = String(trimmed[trimmed.index(after: colon)...]).trimmingWhitespace()
            if rest.isEmpty {
                pendingKey = key
            } else if rest.hasPrefix("[") && rest.hasSuffix("]") {
                let items = splitFlow(String(rest.dropFirst().dropLast())).map(scalar).filter { !$0.isEmpty }
                fields.append(Field(key: unquote(key), value: items.joined(separator: ", ")))
            } else if rest == "|" || rest == ">" || rest.hasPrefix("|") || rest.hasPrefix(">") || rest.hasPrefix("{") {
                continue  // Block scalars and flow mappings stay in `raw`.
            } else {
                fields.append(Field(key: unquote(key), value: scalar(rest)))
            }
        }
        flush()
        return sawEntry ? fields : nil
    }

    /// The colon that ends a plain mapping key, followed by a space or the
    /// end of the line.
    private static func keyColon(_ line: String) -> String.Index? {
        var index = line.startIndex
        var quote: Character?
        if let first = line.first, first == "\"" || first == "'" { quote = first; index = line.index(after: index) }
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

    private static func splitFlow(_ text: String) -> [String] {
        var items: [String] = []
        var current = ""
        var quote: Character?
        for character in text {
            if let open = quote {
                current.append(character)
                if character == open { quote = nil }
            } else if character == "\"" || character == "'" {
                quote = character
                current.append(character)
            } else if character == "," {
                items.append(current.trimmingWhitespace())
                current = ""
            } else {
                current.append(character)
            }
        }
        if !current.trimmingWhitespace().isEmpty { items.append(current.trimmingWhitespace()) }
        return items
    }

    /// A scalar value: quotes removed, a trailing ` # comment` dropped from
    /// plain scalars.
    private static func scalar(_ text: String) -> String {
        if text.count >= 2, let first = text.first, first == "\"" || first == "'" {
            if let close = text.dropFirst().lastIndex(of: first) {
                let inner = String(text[text.index(after: text.startIndex)..<close])
                return first == "\"" ? unescapeDouble(inner) : unescapeSingle(inner)
            }
        }
        var previous: Character?
        for index in text.indices {
            if text[index] == "#", previous == " " || previous == "\t" {
                return String(text[..<index]).trimmingWhitespace()
            }
            previous = text[index]
        }
        return text
    }

    private static func unquote(_ key: String) -> String { scalar(key) }

    private static func unescapeSingle(_ text: String) -> String {
        var result = ""
        var skipNext = false
        let characters = Array(text)
        for (index, character) in characters.enumerated() {
            if skipNext { skipNext = false; continue }
            result.append(character)
            if character == "'", index + 1 < characters.count, characters[index + 1] == "'" { skipNext = true }
        }
        return result
    }

    private static func unescapeDouble(_ text: String) -> String {
        var result = ""
        var escaping = false
        for character in text {
            if escaping {
                switch character {
                case "n": result.append("\n")
                case "t": result.append("\t")
                default: result.append(character)
                }
                escaping = false
            } else if character == "\\" {
                escaping = true
            } else {
                result.append(character)
            }
        }
        return result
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
