// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftMD

/// The pages of a Word document: paper, margins, columns, headers, footers and backgrounds.
///
/// The writer decides where sections start and puts the parts into the package.
/// What they contain comes from the caller, for example from a page style in
/// Swift-Styles. The markup is written as it is, so it must be well-formed.
public struct DOCXPages: Sendable, Hashable {
    /// A header or footer file.
    public struct File: Sendable, Hashable {
        public enum Kind: String, Sendable, Hashable { case header, footer }

        public var kind: Kind
        /// The file name in the folder `word`: letters, digits, `-`, `_` and `.xml`.
        public var name: String
        /// The ID that `w:headerReference` and `w:footerReference` name. IDs of
        /// the form `rId1` belong to the writer.
        public var relationshipID: String
        public var xml: String

        public init(kind: Kind, name: String, relationshipID: String, xml: String) {
            self.kind = kind
            self.name = name
            self.relationshipID = relationshipID
            self.xml = xml
        }
    }

    /// The `w:sectPr` element of a kind of section.
    public struct Section: Sendable, Hashable {
        /// The element if the document starts with the section.
        public var first: String
        /// The element if other sections come before.
        public var following: String

        public init(first: String, following: String) {
            self.first = first
            self.following = following
        }
    }

    /// A page before the text.
    public struct Cover: Sendable, Hashable {
        public var section: Section
        /// The title and the lines below it.
        public var lines: [String]
        /// The color of the text as `RRGGBB`, or `nil` for the document's.
        public var textColor: String?

        public init(section: Section, lines: [String], textColor: String? = nil) {
            self.section = section
            self.lines = lines
            self.textColor = textColor
        }
    }

    /// The sections of a kind of ``PagePart``.
    public struct Part: Sendable, Hashable {
        public var section: Section
        /// The section if the part begins with the heading of a chapter, or `nil` if that makes no difference.
        public var chapter: Section?
        /// The width of a column of text, in points.
        public var columnWidth: Double

        public init(section: Section, chapter: Section? = nil, columnWidth: Double) {
            self.section = section
            self.chapter = chapter
            self.columnWidth = columnWidth
        }
    }

    public var files: [File]
    /// The element `w:background`, or empty.
    public var background: String
    /// Elements that come first in `w:settings`, or empty.
    public var settings: String
    public var cover: Cover?
    /// The section of text outside chapters.
    public var text: Section
    /// The section of each chapter, or `nil` if chapters run on.
    public var chapter: Section?
    /// The level of the headings that start chapters, 1–6.
    public var chapterLevel: Int
    /// The width of a column of text, in points. Pictures and tables fit into it.
    public var columnWidth: Double
    /// The sections of parts with pages of their own. A part without an entry stands on the pages of the text.
    public var parts: [PagePart.Kind: Part]
    /// The section of text that goes on after such a part, or `nil` for ``text``.
    public var continuation: Section?

    public init(
        files: [File] = [], background: String = "", settings: String = "", cover: Cover? = nil, text: Section,
        chapter: Section? = nil, chapterLevel: Int = 1, columnWidth: Double,
        parts: [PagePart.Kind: Part] = [:], continuation: Section? = nil
    ) {
        self.files = files
        self.background = background
        self.settings = settings
        self.cover = cover
        self.text = text
        self.chapter = chapter
        self.chapterLevel = chapterLevel
        self.columnWidth = columnWidth
        self.parts = parts
        self.continuation = continuation
    }

    /// Whether the parts fit into a package beside the writer's own.
    var isValid: Bool {
        let reserved = ["document", "styles", "settings", "numbering", "footnotes"].map { $0 + ".xml" }
        let names = files.map { $0.name.lowercased() }
        let ids = files.map(\.relationshipID)
        return (1...6).contains(chapterLevel) && ([columnWidth] + parts.values.map(\.columnWidth)).allSatisfy { $0.isFinite && $0 >= 1 }
            && Set(names).count == names.count && Set(ids).count == ids.count
            && names.allSatisfy { $0.wholeMatch(of: /[a-z0-9_-]+\.xml/) != nil && !reserved.contains($0) }
            && ids.allSatisfy {
                $0.wholeMatch(of: /[A-Za-z_][A-Za-z0-9_-]*/) != nil && $0.wholeMatch(of: /rId[0-9]+/) == nil
            }
            && cover?.textColor.map { $0.wholeMatch(of: /[0-9A-Fa-f]{6}/) != nil } ?? true
    }
}
