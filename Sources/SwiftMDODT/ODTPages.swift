// SPDX-License-Identifier: Apache-2.0
import Foundation

/// The pages of an OpenDocument text: paper, margins, columns, headers, footers and backgrounds.
///
/// The writer decides where a master page starts and puts the parts into the
/// package. What they contain comes from the caller, for example from a page
/// style in Swift-Styles. The markup is written as it is, so it must be
/// well-formed.
public struct ODTPages: Sendable, Hashable {
    /// A picture that a page layout or header refers to.
    public struct Picture: Sendable, Hashable {
        /// The path in the package, `Pictures/` and a file name. Names of the
        /// form `image-0001` belong to the writer.
        public var path: String
        public var mediaType: String
        public var data: Data

        public init(path: String, mediaType: String, data: Data) {
            self.path = path
            self.mediaType = mediaType
            self.data = data
        }
    }

    /// A page before the text.
    public struct Cover: Sendable, Hashable {
        /// The name of its master page.
        public var master: String
        /// The title and the lines below it.
        public var lines: [String]
        /// The color of the text as `#RRGGBB`, or `nil` for the document's.
        public var textColor: String?

        public init(master: String, lines: [String], textColor: String? = nil) {
            self.master = master
            self.lines = lines
            self.textColor = textColor
        }
    }

    /// Elements for `office:automatic-styles` in `styles.xml`, with the page layouts.
    public var automaticStyles: String
    /// Elements for `office:master-styles`.
    public var masterStyles: String
    public var pictures: [Picture]
    public var cover: Cover?
    /// The master page of the text's first page, unless a chapter starts there.
    public var textMaster: String
    /// The master page a chapter starts with, or `nil` if chapters run on.
    public var chapterMaster: String?
    /// The level of the headings that start chapters, 1–6.
    public var chapterLevel: Int
    /// The number of the document's first page, or `nil` for 1.
    public var firstPageNumber: Int?
    /// The width of a column of text, in points. Pictures fit into it.
    public var columnWidth: Double

    public init(
        automaticStyles: String, masterStyles: String, pictures: [Picture] = [], cover: Cover? = nil,
        textMaster: String, chapterMaster: String? = nil, chapterLevel: Int = 1, firstPageNumber: Int? = nil,
        columnWidth: Double
    ) {
        self.automaticStyles = automaticStyles
        self.masterStyles = masterStyles
        self.pictures = pictures
        self.cover = cover
        self.textMaster = textMaster
        self.chapterMaster = chapterMaster
        self.chapterLevel = chapterLevel
        self.firstPageNumber = firstPageNumber
        self.columnWidth = columnWidth
    }

    /// Whether the parts fit into a package beside the writer's own.
    var isValid: Bool {
        let paths = pictures.map { $0.path.lowercased() }
        let masters = [textMaster] + [chapterMaster, cover?.master].compactMap { $0 }
        return (1...6).contains(chapterLevel) && columnWidth.isFinite && columnWidth >= 1
            && (firstPageNumber ?? 1) >= 1 && Set(paths).count == paths.count
            && paths.allSatisfy {
                $0.wholeMatch(of: /pictures\/[a-z0-9_-]+\.[a-z0-9]+/) != nil && !$0.hasPrefix("pictures/image-")
            }
            && pictures.allSatisfy { $0.mediaType.wholeMatch(of: /[a-z]+\/[a-z0-9.+-]+/) != nil }
            && masters.allSatisfy { $0.wholeMatch(of: /[A-Za-z_][A-Za-z0-9_.-]*/) != nil }
            && cover?.textColor.map { $0.wholeMatch(of: /#[0-9A-Fa-f]{6}/) != nil } ?? true
    }
}
