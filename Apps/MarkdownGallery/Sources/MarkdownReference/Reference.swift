// SPDX-License-Identifier: Apache-2.0
import Foundation

/// The reference: chapters of entries, each with examples to read and change.
///
/// The content lies in `Resources/Reference`: `reference.json` names the entries, and every example is a
/// Markdown file of its own.
public struct Reference: Sendable, Hashable {
    /// The chapters in reading order.
    public let chapters: [Chapter]

    public struct Chapter: Sendable, Hashable, Identifiable {
        public let id: String
        public let title: String
        /// The name of an SF Symbol.
        public let symbol: String
        public let summary: String
        public let entries: [Entry]
    }

    /// One thing Markdown can do.
    public struct Entry: Sendable, Hashable, Identifiable {
        public let id: String
        public let title: String
        /// The shortest form to remember, such as `**bold**`.
        public let syntax: String
        public let summary: String
        public let origin: Origin
        /// What often goes wrong.
        public let pitfall: String?
        /// Other words people search for.
        public let keywords: [String]
        /// Entries that serve a similar purpose.
        public let related: [Entry.ID]
        public let examples: [Example]
        private let exceptions: [Program: Support]

        /// How a program handles this entry. Without a note of its own, a program supports it.
        public func support(in program: Program) -> Support {
            exceptions[program] ?? Support(level: .yes, note: nil)
        }

        init(_ file: ReferenceFile.Entry, exceptions: [Program: Support], examples: [Example]) {
            id = file.id
            title = file.title
            syntax = file.syntax
            summary = file.summary
            origin = file.origin
            pitfall = file.pitfall
            keywords = file.keywords
            related = file.related ?? []
            self.exceptions = exceptions
            self.examples = examples
        }
    }

    public struct Example: Sendable, Hashable, Identifiable {
        /// The name of the file without its extension.
        public let id: String
        public let title: String
        public let note: String?
        public let source: String
    }

    /// A reference without content.
    public static let empty = Reference(chapters: [])

    private init(chapters: [Chapter]) { self.chapters = chapters }

    /// Every entry in reading order.
    public var entries: [Entry] { chapters.flatMap(\.entries) }

    public func entry(_ id: Entry.ID) -> Entry? { entries.first { $0.id == id } }

    public func chapter(of entry: Entry.ID) -> Chapter? {
        chapters.first { $0.entries.contains { $0.id == entry } }
    }
}

/// Where a piece of syntax comes from, and so how far it carries.
public enum Origin: String, Sendable, Hashable, CaseIterable, Decodable {
    /// In the CommonMark specification, so nearly everywhere.
    case commonmark
    /// In the specification of GitHub Flavored Markdown.
    case gfm
    /// In no specification, but understood by several programs.
    case common
    /// Drawn by this engine and by few others.
    case here
    /// Belongs to other programs. This engine shows it as text.
    case dialect

    public var title: String {
        switch self {
        case .commonmark: "Standard"
        case .gfm: "GitHub standard"
        case .common: "Common extension"
        case .here: "Rare extension"
        case .dialect: "Other dialect"
        }
    }

    public var explanation: String {
        switch self {
        case .commonmark: "Part of CommonMark, the specification that most programs follow."
        case .gfm: "Part of GitHub Flavored Markdown, which many programs follow."
        case .common: "In no specification, but several programs understand it."
        case .here: "This engine draws it. Few other programs do."
        case .dialect: "Belongs to other programs. Here it stays text."
        }
    }
}

/// The programs the reference compares.
public enum Program: String, Sendable, Hashable, CaseIterable, Decodable {
    /// This engine.
    case engine
    case github
    case gitlab
    case obsidian
    case pandoc

    public var title: String {
        switch self {
        case .engine: "This app"
        case .github: "GitHub"
        case .gitlab: "GitLab"
        case .obsidian: "Obsidian"
        case .pandoc: "Pandoc"
        }
    }
}

/// How a program handles a piece of syntax.
public struct Support: Sendable, Hashable, Decodable {
    public enum Level: String, Sendable, Hashable, Decodable {
        case yes, partly, no

        public var title: String {
            switch self {
            case .yes: "Yes"
            case .partly: "Partly"
            case .no: "No"
            }
        }
    }

    public let level: Level
    public let note: String?
}
