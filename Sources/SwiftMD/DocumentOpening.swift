// SPDX-License-Identifier: Apache-2.0

/// A table of contents that a writer makes from the headings of a document.
public struct TableOfContents: Sendable, Hashable {
    /// The title above the entries, or empty for none.
    public var title: String
    /// The deepest level of headings with an entry, 1–6.
    public var levels: Int

    /// Creates a table of contents.
    public init(title: String = "Contents", levels: Int = 3) {
        self.title = title
        self.levels = levels
    }

    /// The deepest level, limited to those that exist.
    package var depth: Int { min(max(levels, 1), 6) }

    /// The headings with an entry: those that links can reach, down to the deepest level.
    package func headings(of document: SemanticDocument) -> [SemanticHeading] {
        var seen: Set<String> = []
        return document.headings.filter {
            !$0.anchor.isEmpty && $0.level.clampedHeadingLevel <= depth && seen.insert($0.anchor).inserted
        }
    }
}

/// What stands before the text of a document: a title block and a table of contents.
///
/// The writers use the styles that Swift-Styles 0.5 has for these elements, if there is a theme.
public struct DocumentOpening: Sendable, Hashable {
    /// The title of the document.
    public var title: String?
    /// The line below the title.
    public var subtitle: String?
    /// Author and date.
    public var byline: String?
    /// The table of contents. An e-book has one of its own, so the EPUB writer leaves it out.
    public var contents: TableOfContents?

    /// Creates an opening. An empty text is the same as none.
    public init(title: String? = nil, subtitle: String? = nil, byline: String? = nil, contents: TableOfContents? = nil) {
        self.title = title
        self.subtitle = subtitle
        self.byline = byline
        self.contents = contents
    }

    /// A line of the title block.
    package enum Line: String, Sendable, Hashable, CaseIterable {
        case title, subtitle, byline
    }

    /// The lines with a text, in their order.
    package var lines: [(line: Line, text: String)] {
        [(.title, title), (.subtitle, subtitle), (.byline, byline)].compactMap { line, text in
            text.flatMap { $0.allSatisfy(\.isWhitespace) ? nil : (line, $0) }
        }
    }
}

extension SemanticHeading {
    /// The words of an entry in a list of headings.
    package var entryText: String { text.allSatisfy(\.isWhitespace) ? anchor : text }

    /// Headings as nested `ol` elements. A deeper heading opens a list inside the entry before it.
    package static func nestedList(_ headings: [SemanticHeading], entry: (SemanticHeading) -> String) -> String {
        guard !headings.isEmpty else { return "" }
        var result = ""
        // The levels of the open lists.
        var levels: [Int] = []
        for heading in headings {
            if let last = levels.last, heading.level > last {
                result += "\n<ol>"
                levels.append(heading.level)
            } else if levels.isEmpty {
                result += "<ol>"
                levels.append(heading.level)
            } else {
                // Close the lists whose parent entry is at this heading's level or deeper.
                while levels.count > 1, heading.level <= levels[levels.count - 2] {
                    result += "</li>\n</ol>"
                    levels.removeLast()
                }
                result += "</li>"
            }
            result += "\n<li>" + entry(heading)
        }
        result += "</li>"
        for _ in levels.dropFirst() { result += "\n</ol></li>" }
        return result + "\n</ol>"
    }
}
