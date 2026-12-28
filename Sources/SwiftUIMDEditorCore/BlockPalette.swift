// SPDX-License-Identifier: Apache-2.0
import Foundation

/// A kind of block the launcher and the slash palette can insert: the
/// Markdown source it starts with and where the caret goes.
public struct BlockTemplate: Sendable, Hashable, Identifiable {
    public let id: String
    /// The name shown in the palette.
    public let title: String
    /// The launcher letter (T, L, A, C, I, P, H, D), if any.
    public let mnemonic: Character?
    /// Further words the palette matches.
    public let keywords: [String]
    /// The source the new block starts with.
    public let source: String
    /// The caret's UTF-16 offset in ``source``.
    public let caret: Int

    public init(id: String, title: String, mnemonic: Character? = nil, keywords: [String] = [],
                source: String, caret: Int? = nil) {
        self.id = id
        self.title = title
        self.mnemonic = mnemonic
        self.keywords = keywords
        self.source = source
        self.caret = caret ?? source.utf16.count
    }

    /// The GFM blocks of the launcher, mnemonics first (RhoeDoc UX02:
    /// T Table, L List, A Admonition, C Code, I Image, P Paragraph,
    /// H Heading, D Diagram).
    public static let standard: [BlockTemplate] = [
        BlockTemplate(id: "paragraph", title: "Paragraph", mnemonic: "P", keywords: ["text"], source: ""),
        BlockTemplate(id: "heading", title: "Heading", mnemonic: "H", keywords: ["title", "section", "h2"],
                      source: "## "),
        BlockTemplate(id: "list", title: "List", mnemonic: "L", keywords: ["bullet", "unordered"], source: "- "),
        BlockTemplate(id: "table", title: "Table", mnemonic: "T", keywords: ["grid"],
                      source: "| Column | Column |\n| --- | --- |\n|  |  |", caret: 2),
        BlockTemplate(id: "code", title: "Code", mnemonic: "C", keywords: ["fence", "snippet"],
                      source: "```\n\n```", caret: 3),
        BlockTemplate(id: "admonition", title: "Admonition", mnemonic: "A",
                      keywords: ["note", "tip", "warning", "callout", "alert"],
                      source: "> [!NOTE]\n> "),
        BlockTemplate(id: "image", title: "Image", mnemonic: "I", keywords: ["picture", "figure"],
                      source: "![](image.png)", caret: 2),
        BlockTemplate(id: "diagram", title: "Diagram", mnemonic: "D",
                      keywords: ["mermaid", "flowchart"],
                      source: "```mermaid\nflowchart LR\n  A --> B\n```", caret: 11),
        BlockTemplate(id: "chart", title: "Chart", keywords: ["data", "bar", "column", "json"],
                      source: chartSource, caret: 11),
        BlockTemplate(id: "heading1", title: "Heading 1", keywords: ["title", "h1"], source: "# "),
        BlockTemplate(id: "heading3", title: "Heading 3", keywords: ["h3"], source: "### "),
        BlockTemplate(id: "numbered", title: "Numbered List", keywords: ["ordered", "list"], source: "1. "),
        BlockTemplate(id: "tasks", title: "Task List", keywords: ["todo", "checkbox", "list"], source: "- [ ] "),
        BlockTemplate(id: "quote", title: "Quote", keywords: ["blockquote", "citation"], source: "> "),
        BlockTemplate(id: "math", title: "Math", keywords: ["formula", "equation", "latex"],
                      source: "$$\n\n$$", caret: 3),
        BlockTemplate(id: "divider", title: "Divider", keywords: ["rule", "line", "separator"], source: "---"),
    ]

    /// A small diagram document of Swift-Diagram-Engine: the rows, what is known about the columns, and the diagram type.
    private static let chartSource = """
        ```diagram
        {
          "version": 1,
          "source": {
            "columns": {
              "region": { "order": ["North", "South"] },
              "sales": { "unit": "items" }
            },
            "rows": [
              { "region": "North", "sales": 12 },
              { "region": "South", "sales": 18 }
            ]
          },
          "projection": {
            "type": "keyed-measures/bar/vertical-category-column",
            "roles": { "category": "region", "value": "sales" }
          }
        }
        ```
        """
}

/// The launcher and slash palette of an insertion slot: the templates that
/// match what was typed, and the selected one.
///
/// A single letter matches a mnemonic first; otherwise titles and keywords
/// that start with the query come before those that contain it (the latter
/// only in the slash palette, so prose typed into a new slot closes the
/// launcher quickly).
public struct BlockPalette: Sendable, Hashable {
    /// What was typed, without a leading `/`.
    public private(set) var query: String
    public private(set) var matches: [BlockTemplate]
    /// The index of the selected match.
    public private(set) var selection: Int
    /// Whether it was opened with `/` (the slash palette) rather than as the
    /// launcher of a new slot.
    public let isSlash: Bool
    private let templates: [BlockTemplate]

    public init(query: String = "", isSlash: Bool, templates: [BlockTemplate] = BlockTemplate.standard) {
        self.templates = templates
        self.isSlash = isSlash
        self.query = ""
        self.matches = templates
        self.selection = 0
        update(query: query)
    }

    /// The selected template, if any matches.
    public var selected: BlockTemplate? { matches.indices.contains(selection) ? matches[selection] : nil }

    /// Filters the templates for a new query; the first match is selected.
    public mutating func update(query: String) {
        self.query = query
        selection = 0
        let needle = query.lowercased().trimmingCharacters(in: .whitespaces)
        guard !needle.isEmpty else {
            matches = templates
            return
        }
        var mnemonic: [BlockTemplate] = [], prefix: [BlockTemplate] = [], contains: [BlockTemplate] = []
        for template in templates {
            let words = [template.title.lowercased()] + template.keywords
            if needle.count == 1, let letter = template.mnemonic, String(letter).lowercased() == needle {
                mnemonic.append(template)
            } else if words.contains(where: { $0.hasPrefix(needle) }) {
                prefix.append(template)
            } else if isSlash, words.contains(where: { $0.contains(needle) }) {
                contains.append(template)
            }
        }
        matches = mnemonic + prefix + contains
    }

    /// Moves the selection, wrapping around.
    public mutating func move(by delta: Int) {
        guard !matches.isEmpty else { return }
        selection = ((selection + delta) % matches.count + matches.count) % matches.count
    }
}
