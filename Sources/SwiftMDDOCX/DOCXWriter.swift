// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftGFM
import SwiftMD

/// Why a Word document could not be written.
public enum DOCXError: Error, Sendable, Hashable {
    /// The options are outside their documented ranges.
    case invalidOptions
    /// The document nests deeper than the writer supports.
    case nestingTooDeep
    /// The package would exceed its size limit.
    case tooLarge
}

/// Page and type settings for a Word document.
public struct DOCXOptions: Sendable, Hashable {
    /// The paper size.
    public enum Paper: Sendable, Hashable {
        /// ISO A4, 210 × 297 mm.
        case a4
        /// US Letter, 8.5 × 11 in.
        case letter
    }

    /// The paper size.
    public var paper: Paper
    /// The body font size in points, 8–24. A ``theme`` has its own.
    public var bodyFontSize: Int
    /// Whether every heading starts a new page.
    public var headingPageBreak: Bool
    /// The pages, instead of ``paper`` with one-inch margins.
    public var pages: DOCXPages?
    /// The look of the document, instead of the writer's own styles.
    public var theme: DOCXTheme?
    /// The title block and the table of contents before the text. The contents are a field without page numbers,
    /// which only Word knows: it asks whether to update fields when it opens the document. A ``theme`` needs the styles
    /// `Byline`, `TOCHeading` and `TOC1` to `TOC6` of Swift-Styles 0.5 or later.
    public var opening: DocumentOpening?

    /// Creates options.
    public init(
        paper: Paper = .a4, bodyFontSize: Int = 11, headingPageBreak: Bool = false, pages: DOCXPages? = nil,
        theme: DOCXTheme? = nil, opening: DocumentOpening? = nil
    ) {
        self.paper = paper
        self.bodyFontSize = bodyFontSize
        self.headingPageBreak = headingPageBreak
        self.pages = pages
        self.theme = theme
        self.opening = opening
    }
}

/// Writes a ``SemanticDocument`` as a WordprocessingML (`.docx`) package.
///
/// The output is deterministic. Headings carry bookmarks for internal links,
/// footnotes are native Word footnotes, alerts are titled paragraphs, and
/// math, diagrams and images are embedded from an ``ArtifactStore`` as PNG or
/// JPEG pictures. When the store also holds an SVG for the same request, the
/// SVG is added for editors that draw vector pictures and the raster stays as
/// the fallback every editor reads. Missing artifacts and raw HTML fall back to
/// text and are reported in ``WriterOutput/diagnostics``. Only `http`,
/// `https` and `mailto` links and `#anchor` links to a heading are active.
public struct DOCXWriter: Sendable {
    /// The settings used for every document.
    public let options: DOCXOptions

    /// Finds the words of fenced code, which then get the character styles `CodeKeyword` and so on of the theme.
    /// It needs a theme from Swift-Styles 0.4 or later and does nothing without one.
    public let codeTokenizer: CodeTokenizer?

    /// Creates a writer.
    public init(options: DOCXOptions = DOCXOptions(), codeTokenizer: CodeTokenizer? = nil) {
        self.options = options
        self.codeTokenizer = options.theme == nil ? nil : codeTokenizer
    }

    /// Writes a document.
    ///
    /// - Parameters:
    ///   - document: The document.
    ///   - title: The document title stored in the package properties.
    ///   - artifacts: Rendered math and diagrams and loaded images.
    /// - Returns: The `.docx` bytes and diagnostics.
    /// - Throws: ``DOCXError``, or `CancellationError` if the task is cancelled.
    public func write(_ document: SemanticDocument, title: String, artifacts: ArtifactStore = .empty) throws
        -> WriterOutput<Data>
    {
        guard (8...24).contains(options.bodyFontSize), options.pages?.isValid ?? true,
            options.theme?.isValid ?? true
        else {
            throw DOCXError.invalidOptions
        }
        let page = options.paper == .letter ? (width: 12240, height: 15840) : (width: 11906, height: 16838)
        var renderer = DOCXRenderer(
            document: document, artifacts: artifacts, theme: options.theme, codeTokenizer: codeTokenizer,
            headingPageBreak: options.headingPageBreak,
            textWidth: options.pages?.columnWidth ?? Double(page.width - 2 * OOXML.margin) / 20)
        func section(_ size: String, columns: String = "") -> String {
            "<w:sectPr><w:pgSz \(size)/><w:pgMar w:top=\"\(OOXML.margin)\""
                + " w:right=\"\(OOXML.margin)\" w:bottom=\"\(OOXML.margin)\" w:left=\"\(OOXML.margin)\" w:header=\"720\""
                + " w:footer=\"720\" w:gutter=\"0\"/>\(columns)</w:sectPr>"
        }
        let upright = section("w:w=\"\(page.width)\" w:h=\"\(page.height)\"")
        var pages = options.pages
        if pages == nil, !document.pageParts.isEmpty {
            func part(_ xml: String, _ width: Int) -> DOCXPages.Part {
                .init(section: .init(first: xml, following: xml), columnWidth: Double(width) / 20)
            }
            let gap = 360
            pages = DOCXPages(
                text: .init(first: upright, following: upright), columnWidth: Double(page.width - 2 * OOXML.margin) / 20,
                parts: [
                    .landscape: part(
                        section("w:w=\"\(page.height)\" w:h=\"\(page.width)\" w:orient=\"landscape\""), page.height - 2 * OOXML.margin),
                    .index: part(
                        section(
                            "w:w=\"\(page.width)\" w:h=\"\(page.height)\"", columns: "<w:cols w:num=\"2\" w:space=\"\(gap)\"/>"),
                        (page.width - 2 * OOXML.margin - gap) / 2),
                ])
        }
        let opening = options.opening.map { renderer.opening($0) } ?? ""
        let body =
            try pages.map { try renderer.sections($0, opening: opening) }
            ?? opening + renderer.blocks(document.blocks, context: .body, depth: 0) + upright
        let documentXML =
            OOXML.header
            + "<w:document \(OOXML.namespaces)>\(options.pages?.background ?? options.theme?.background ?? "")<w:body>"
            + body
            + "</w:body></w:document>"
        let hasFootnotes = !renderer.footnotes.isEmpty
        let hasNumbering = !renderer.lists.isEmpty

        var documentRelationships = [
            OOXML.relationship("rId1", "styles", "styles.xml"), OOXML.relationship("rId2", "settings", "settings.xml"),
        ]
        if hasNumbering { documentRelationships.append(OOXML.relationship("rId3", "numbering", "numbering.xml")) }
        if hasFootnotes { documentRelationships.append(OOXML.relationship("rId4", "footnotes", "footnotes.xml")) }
        documentRelationships += renderer.relationships[.document, default: []].map(\.xml)
        let pageFiles = options.pages?.files ?? []
        documentRelationships += pageFiles.map { OOXML.relationship($0.relationshipID, $0.kind.rawValue, $0.name) }

        var overrides = [
            ("/word/document.xml", "wordprocessingml.document.main"), ("/word/styles.xml", "wordprocessingml.styles"),
            ("/word/settings.xml", "wordprocessingml.settings"),
        ]
        if hasNumbering { overrides.append(("/word/numbering.xml", "wordprocessingml.numbering")) }
        if hasFootnotes { overrides.append(("/word/footnotes.xml", "wordprocessingml.footnotes")) }
        overrides += pageFiles.map { ("/word/\($0.name)", "wordprocessingml.\($0.kind.rawValue)") }
        var contentTypes =
            OOXML.header
            + "<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\">"
            + "<Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/>"
            + "<Default Extension=\"xml\" ContentType=\"application/xml\"/>"
        for format in [Artifact.Format.png, .jpeg, .svg] where renderer.media.contains(where: { $0.format == format }) {
            contentTypes += "<Default Extension=\"\(format.fileExtension)\" ContentType=\"\(format.rawValue)\"/>"
        }
        contentTypes +=
            overrides.map {
                "<Override PartName=\"\($0.0)\" ContentType=\"application/vnd.openxmlformats-officedocument.\($0.1)+xml\"/>"
            }.joined()
            + "<Override PartName=\"/docProps/core.xml\" ContentType=\"application/vnd.openxmlformats-package.core-properties+xml\"/>"
            + "<Override PartName=\"/docProps/app.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.extended-properties+xml\"/>"
            + "</Types>"
        let packageRelationships = OOXML.relationships([
            OOXML.relationship("rId1", "officeDocument", "word/document.xml"),
            "<Relationship Id=\"rId2\" Type=\"http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties\" Target=\"docProps/core.xml\"/>",
            OOXML.relationship("rId3", "extended-properties", "docProps/app.xml"),
        ])
        let core =
            OOXML.header
            + "<cp:coreProperties xmlns:cp=\"http://schemas.openxmlformats.org/package/2006/metadata/core-properties\""
            + " xmlns:dc=\"http://purl.org/dc/elements/1.1/\"><dc:title>\(renderer.escape(title))</dc:title></cp:coreProperties>"
        let app =
            OOXML.header
            + "<Properties xmlns=\"http://schemas.openxmlformats.org/officeDocument/2006/extended-properties\">"
            + "<Application>Swift-MD</Application></Properties>"
        // Word writes this compatibility mode; without it, it assumes Word 2007.
        let settings =
            OOXML.header + "<w:settings \(OOXML.namespaces)>"
            + (options.pages?.settings ?? options.theme?.settings ?? "")
            + (renderer.hasContents ? "<w:updateFields w:val=\"true\"/>" : "")
            + (hasFootnotes ? "<w:footnotePr><w:footnote w:id=\"-1\"/><w:footnote w:id=\"0\"/></w:footnotePr>" : "")
            + "<w:compat><w:compatSetting w:name=\"compatibilityMode\" w:uri=\"http://schemas.microsoft.com/office/word\""
            + " w:val=\"15\"/></w:compat></w:settings>"

        var entries: [(name: String, data: Data)] = [
            ("[Content_Types].xml", Data(contentTypes.utf8)), ("_rels/.rels", Data(packageRelationships.utf8)),
            ("docProps/core.xml", Data(core.utf8)), ("docProps/app.xml", Data(app.utf8)),
            ("word/document.xml", Data(documentXML.utf8)),
            ("word/_rels/document.xml.rels", Data(OOXML.relationships(documentRelationships).utf8)),
            ("word/styles.xml", Data((options.theme?.styles ?? OOXML.styles(options)).utf8)),
            ("word/settings.xml", Data(settings.utf8)),
        ]
        if hasNumbering { entries.append(("word/numbering.xml", Data(renderer.numbering().utf8))) }
        if hasFootnotes {
            let footnotes =
                OOXML.header + "<w:footnotes \(OOXML.namespaces)>"
                + "<w:footnote w:type=\"separator\" w:id=\"-1\"><w:p><w:pPr><w:spacing w:after=\"0\"/></w:pPr>"
                + "<w:r><w:separator/></w:r></w:p></w:footnote>"
                + "<w:footnote w:type=\"continuationSeparator\" w:id=\"0\"><w:p><w:pPr><w:spacing w:after=\"0\"/></w:pPr>"
                + "<w:r><w:continuationSeparator/></w:r></w:p></w:footnote>"
                + renderer.footnotes.joined() + "</w:footnotes>"
            entries.append(("word/footnotes.xml", Data(footnotes.utf8)))
            let relationships = renderer.relationships[.footnotes, default: []]
            if !relationships.isEmpty {
                entries.append(
                    ("word/_rels/footnotes.xml.rels", Data(OOXML.relationships(relationships.map(\.xml)).utf8)))
            }
        }
        entries += pageFiles.map { ("word/" + $0.name, Data($0.xml.utf8)) }
        entries += renderer.media.map { ("word/" + $0.path, $0.data) }
        let data: Data
        do {
            data = try StoredZIPArchive.encode(entries)
        } catch StoredZIPArchive.Failure.tooLarge {
            throw DOCXError.tooLarge
        }
        return WriterOutput(value: data, diagnostics: document.diagnostics + renderer.diagnostics)
    }
}

extension DOCXPages {
    /// Whether a block of the document starts a chapter with a section of its own.
    fileprivate func starts(_ block: SemanticBlock) -> Bool {
        guard chapter != nil, case .heading(let level, _, _) = block.content else { return false }
        return level.clampedHeadingLevel == chapterLevel
    }
}

/// The paragraph style and indentation a block is written with.
private struct ParagraphContext {
    var style: String
    /// The left indent in twips, for list continuation paragraphs.
    var indent = 0
    /// How far the first lines start before the indent, so that a box goes on around a list. A tab fills the gap.
    var hanging = 0
    /// What the blocks stand in.
    var place = WordProcessorLayout.ListPlace.text
    /// The space around all blocks of a box or list item.
    var edges = WordProcessorLayout.Edges()
    /// Whether the blocks belong to a list whose items stand close together.
    var isTight = false

    static let body = ParagraphContext(style: "Normal")
}

/// The package part whose relationships a reference is added to.
private enum Part: Hashable {
    case document, footnotes
}

private struct Relationship {
    let id: String
    let xml: String
}

/// Run properties, written in the order the schema requires.
extension CodeRun.Kind {
    /// The character style of a theme.
    fileprivate var styleName: String { "Code" + rawValue.capitalized }
}

private struct RunStyle {
    var characterStyle: String?
    var code = false
    var bold = false
    var italic = false
    var strike = false
    /// The baseline shift in half points; negative lowers the run.
    var position = 0
    var isLink = false

    /// A theme has one character style for each set of roles.
    func xml(_ theme: DOCXTheme?) -> String {
        guard let theme else { return xml }
        var id = characterStyle ?? ""
        if id.isEmpty {
            for (isSet, name) in [
                (bold, "Strong"), (italic, "Emphasis"), (strike, "Strikethrough"), (isLink, "Hyperlink"),
                (code, "InlineCode"),
            ] where isSet { id += name }
        }
        var content = id.isEmpty ? "" : "<w:rStyle w:val=\"\(id)\"/>" + (theme.directProperties[id] ?? "")
        if position != 0 { content += "<w:position w:val=\"\(position)\"/>" }
        return content.isEmpty ? "" : "<w:rPr>\(content)</w:rPr>"
    }

    private var xml: String {
        var content = (characterStyle ?? (isLink ? "Hyperlink" : nil)).map { "<w:rStyle w:val=\"\($0)\"/>" } ?? ""
        if code {
            content +=
                "<w:rFonts w:ascii=\"\(OOXML.monoFont)\" w:hAnsi=\"\(OOXML.monoFont)\" w:cs=\"\(OOXML.monoFont)\"/>"
        }
        if bold { content += "<w:b/>" }
        if italic { content += "<w:i/>" }
        if strike { content += "<w:strike/>" }
        if position != 0 { content += "<w:position w:val=\"\(position)\"/>" }
        return content.isEmpty ? "" : "<w:rPr>\(content)</w:rPr>"
    }
}

private struct DOCXRenderer {
    let document: SemanticDocument
    let artifacts: ArtifactStore
    let theme: DOCXTheme?
    let codeTokenizer: CodeTokenizer?
    let headingPageBreak: Bool
    /// The width of a column of the pages being written.
    private var textWidth: Double
    private(set) var diagnostics: [SemanticDiagnostic] = []
    private(set) var media: [(path: String, format: Artifact.Format, data: Data)] = []
    private(set) var relationships: [Part: [Relationship]] = [:]
    private(set) var footnotes: [String] = []
    private(set) var lists: [(marker: SemanticListMarker, indent: Int, hanging: Int, isBoxed: Bool)] = []
    private var mediaPaths: [Data: String] = [:]
    private var relationshipIDs: [Part: [String: String]] = [:]
    private var footnoteIDs: [Int: Int] = [:]
    private var writtenFootnotes: Set<Int> = []
    private var insideNote = false
    /// Bookmark IDs by heading anchor.
    private var bookmarks: [String: Int] = [:]
    private var bookmarkCount = 0
    private var drawings = 0
    private var part = Part.document
    /// Whether the document has a table of contents, whose page numbers Word finds.
    private(set) var hasContents = false
    /// The widest picture allowed where the content is written, in points.
    private var maximumWidth: Double
    /// The block being written, for diagnostics.
    private var range: MarkdownByteRange?
    private var cursor = ArtifactCursor()

    init(
        document: SemanticDocument, artifacts: ArtifactStore, theme: DOCXTheme?, codeTokenizer: CodeTokenizer?, headingPageBreak: Bool,
        textWidth: Double
    ) {
        self.document = document
        self.artifacts = artifacts
        self.theme = theme
        self.codeTokenizer = codeTokenizer
        self.headingPageBreak = headingPageBreak
        self.textWidth = textWidth
        maximumWidth = textWidth
        // Links may point forward, so every heading's bookmark is named up front.
        for (index, heading) in document.headings.enumerated() where bookmarks[heading.anchor] == nil {
            bookmarks[heading.anchor] = index + 1
        }
        bookmarkCount = document.headings.count
    }

    // MARK: Opening

    mutating func opening(_ opening: DocumentOpening) -> String {
        var result = ""
        for (line, text) in opening.lines {
            result += paragraphXML(style: line.rawValue.capitalized, extra: "", runs: run(text, style: RunStyle()))
        }
        guard let contents = opening.contents else { return result }
        let headings = contents.headings(of: document)
        guard !headings.isEmpty else { return result }
        hasContents = true
        if !contents.title.isEmpty {
            result += paragraphXML(style: "TOCHeading", extra: "", runs: run(contents.title, style: RunStyle()))
        }
        func character(_ type: String) -> String { "<w:r><w:fldChar w:fldCharType=\"\(type)\"/></w:r>" }
        func field(_ instruction: String) -> String {
            character("begin") + "<w:r><w:instrText xml:space=\"preserve\"> \(instruction) </w:instrText></w:r>"
                + character("separate")
        }
        // The number at the end of a line stands at the edge of the text.
        let tab = "<w:tabs><w:tab w:val=\"right\" w:leader=\"dot\" w:pos=\"\(twips(textWidth))\"/></w:tabs>"
        for (index, heading) in headings.enumerated() {
            let name = bookmarkName(bookmarks[heading.anchor] ?? 0)
            let number = field("PAGEREF \(name) \\h") + character("end")
            let entry =
                "<w:hyperlink w:anchor=\"\(name)\" w:history=\"1\">\(run(heading.entryText, style: RunStyle()))"
                + "<w:r><w:tab/></w:r>\(number)</w:hyperlink>"
            result += paragraphXML(
                style: "TOC\(heading.level.clampedHeadingLevel)", extra: tab,
                runs: (index == 0 ? field("TOC \\o &quot;1-\(contents.depth)&quot; \\h \\z \\u") : "") + entry
                    + (index == headings.count - 1 ? character("end") : ""))
        }
        return result
    }

    // MARK: Sections

    /// The document's runs. A part for which there are no pages belongs to the text around it.
    private mutating func pageRuns(_ pages: DOCXPages) -> [SemanticDocument.PageRun] {
        var result: [SemanticDocument.PageRun] = []
        for run in document.pageRuns {
            let isPart = run.kind.map { pages.parts[$0] != nil } ?? false
            if let kind = run.kind, !isPart {
                range = document.blocks[run.blocks.lowerBound].byteRange
                report(.pagePartAsText, "There are no pages for “page: \(kind.rawValue)”; the part stands on the pages of the text.")
            }
            if !isPart, let last = result.last, last.kind == nil {
                result[result.count - 1] = .init(kind: nil, blocks: last.blocks.lowerBound..<run.blocks.upperBound)
            } else {
                result.append(.init(kind: isPart ? run.kind : nil, blocks: run.blocks))
            }
        }
        return result
    }

    /// The document's blocks in sections: the cover, the text before the first chapter, and the chapters.
    mutating func sections(_ pages: DOCXPages, opening: String) throws -> String {
        var parts: [(section: DOCXPages.Section, body: String)] = []
        if let cover = pages.cover {
            let color = cover.textColor.map { "<w:color w:val=\"\($0)\"/>" } ?? ""
            let body = cover.lines.enumerated().map { index, line in
                paragraphXML(
                    style: index == 0 ? "Title" : "Subtitle", extra: "",
                    runs: "<w:r><w:rPr>\(color)</w:rPr><w:t xml:space=\"preserve\">\(escape(line))</w:t></w:r>")
            }.joined()
            parts.append((cover.section, body))
        }
        // The opening stands before the text, or on pages of its own before a chapter.
        var opening = opening
        let runs = pageRuns(pages)
        if !opening.isEmpty, let first = runs.first, first.kind != nil || pages.starts(document.blocks[first.blocks.lowerBound]) {
            parts.append((pages.text, opening))
            opening = ""
        }
        let base = textWidth
        for (position, run) in runs.enumerated() {
            if let kind = run.kind, let part = pages.parts[kind] {
                (textWidth, maximumWidth) = (part.columnWidth, part.columnWidth)
                defer { (textWidth, maximumWidth) = (base, base) }
                let isChapter = pages.chapter != nil && document.starts(run, withHeadingOf: pages.chapterLevel)
                let body = try blocks(Array(document.blocks[run.blocks]), context: .body, depth: 0)
                parts.append((isChapter ? part.chapter ?? part.section : part.section, body))
                continue
            }
            let first = document.blocks[run.blocks].firstIndex { !$0.isPageMark } ?? run.blocks.lowerBound
            var start = first
            while start < run.blocks.upperBound {
                let isChapter = pages.starts(document.blocks[start])
                let next = (start + 1..<run.blocks.upperBound).first { pages.starts(document.blocks[$0]) }
                let end = next ?? run.blocks.upperBound
                let body = opening + (try blocks(Array(document.blocks[start..<end]), context: .body, depth: 0))
                opening = ""
                let text = position > 0 && start == first ? pages.continuation ?? pages.text : pages.text
                parts.append((isChapter ? pages.chapter ?? pages.text : text, body))
                start = end
            }
        }
        if parts.count == (pages.cover == nil ? 0 : 1) { parts.append((pages.text, opening)) }
        return parts.enumerated().map { index, part in
            let properties = index == 0 ? part.section.first : part.section.following
            // The last section's properties end the body, the others' stand in their last paragraph.
            guard index < parts.count - 1 else { return part.body + properties }
            if part.body.hasSuffix("</w:p>"), let paragraph = part.body.range(of: "<w:p><w:pPr>", options: .backwards),
                let end = part.body.range(of: "</w:pPr>", range: paragraph.upperBound..<part.body.endIndex)
            {
                return part.body[..<end.lowerBound] + properties + part.body[end.lowerBound...]
            }
            return part.body
                + "<w:p><w:pPr><w:spacing w:before=\"0\" w:after=\"0\" w:line=\"20\" w:lineRule=\"exact\"/>"
                + properties + "</w:pPr></w:p>"
        }.joined()
    }

    // MARK: Blocks

    mutating func blocks(
        _ blocks: [SemanticBlock], context: ParagraphContext, depth: Int,
        lead: (properties: String, runs: String)? = nil
    ) throws -> String {
        guard depth <= 64 else { throw DOCXError.nestingTooDeep }
        var result = ""
        var lead = lead
        if let first = lead, !(blocks.first.map { if case .paragraph = $0.content { true } else { false } } ?? false) {
            // The first block is not a paragraph, so the marker gets its own.
            result += paragraphXML(
                style: context.style,
                extra: first.properties
                    + (theme == nil
                        ? "" : spacing(.init(before: context.edges.before, after: 0), in: context) + indent(context)),
                runs: first.runs)
            lead = nil
        }
        let outer = cursor.block
        defer { cursor.restore(outer) }
        for (index, block) in blocks.enumerated() where !block.isPageMark {
            try Task.checkCancellation()
            let edges =
                context.place == .text
                ? context.edges
                : theme?.layout.edges(of: index, in: blocks, whole: context.edges, isTight: context.isTight) ?? .init()
            if let blockRange = block.byteRange { range = blockRange }
            cursor.enter(block)
            switch block.content {
            case .paragraph(let inlines):
                if theme != nil, lead == nil, let drawing = picture(inlines) {
                    result += paragraphXML(style: "Image", extra: indent(context, style: "Image"), runs: drawing)
                    continue
                }
                let runs = try self.inlines(inlines, style: RunStyle(), depth: depth + 1)
                result += paragraphXML(
                    style: context.style,
                    extra: theme == nil
                        ? lead?.properties ?? indent(context)
                        : (lead?.properties ?? "") + spacing(edges, in: context) + indent(context),
                    runs: (context.hanging > 0 && lead?.properties.isEmpty ?? true ? "<w:r><w:tab/></w:r>" : "")
                        + (lead?.runs ?? "") + runs)
                lead = nil
            case .heading(let level, let anchor, let inlines):
                let level = level.clampedHeadingLevel
                let id: Int
                if let existing = bookmarks[anchor] {
                    id = existing
                } else {
                    // A heading inside a footnote.
                    bookmarkCount += 1
                    id = bookmarkCount
                }
                result += paragraphXML(
                    style: "Heading\(level)",
                    extra: (theme != nil && headingPageBreak ? "<w:pageBreakBefore/>" : "")
                        + indent(context, style: "Heading\(level)"),
                    runs: "<w:bookmarkStart w:id=\"\(id)\" w:name=\"\(bookmarkName(id))\"/>"
                        + (try self.inlines(inlines, style: RunStyle(), depth: depth + 1))
                        + "<w:bookmarkEnd w:id=\"\(id)\"/>")
            case .quote(let children):
                result += try self.blocks(
                    children, context: ParagraphContext(style: "Quote", indent: innerIndent(context), place: .box),
                    depth: depth + 1)
            case .alert(let kind, let children):
                let style = theme == nil ? "Alert" : "Alert" + kind.rawValue.capitalized
                var alert = ParagraphContext(style: style, indent: innerIndent(context), place: .box)
                alert.edges.before = 0
                let title = style + "Title"
                result += paragraphXML(
                    style: title,
                    extra: spacing(.init(after: children.isEmpty ? nil : theme?.layout.paragraphGap), in: alert)
                        + indent(context, style: title),
                    runs: run(kind.title, style: RunStyle()))
                result += try self.blocks(children, context: alert, depth: depth + 1)
            case .code(let language, let literal):
                result += code(literal.droppingFinalLineEnding, language: language, context: context)
            case .math(let tex):
                let request = ArtifactRequest.math(tex: tex, display: true)
                let occurrence = cursor.next(request)
                if let equation = nativeEquation(request, at: occurrence) {
                    let style = figureStyle(request)
                    let alignment =
                        theme.map { "<m:oMathParaPr><m:jc m:val=\"\($0.mathAlignment)\"/></m:oMathParaPr>" } ?? ""
                    result += paragraphXML(
                        style: style, extra: indent(context, style: style),
                        runs: "<m:oMathPara>\(alignment)\(styled(equation, as: "DisplayMath"))</m:oMathPara>")
                } else {
                    result += figure(
                        request, at: occurrence, fallback: tex, as: .mathAsSource, label: "math", context: context)
                }
            case .diagram(let language, let source):
                let request = ArtifactRequest.diagram(language: language, source: source)
                result += figure(
                    request, at: cursor.next(request), fallback: source.droppingFinalLineEnding,
                    as: .diagramAsSource, label: language, context: context)
            case .list(let marker, let tight, let items):
                result += try list(marker, tight: tight, items, context: context, edges: edges, depth: depth)
            case .table(let alignments, let rows):
                result += try table(alignments, rows, depth: depth)
            case .rule:
                result += paragraphXML(style: "Rule", extra: indent(context, style: "Rule"), runs: "")
            case .html(let literal):
                report(.htmlAsText, "Raw HTML is written as text.")
                result += code(literal.droppingFinalLineEnding, context: context)
            }
        }
        return result
    }

    /// A paragraph with properties in schema order: style, then the caller's numbering, spacing and indent.
    private func paragraphXML(style: String, extra: String, runs: String) -> String {
        "<w:p><w:pPr><w:pStyle w:val=\"\(style)\"/>\(extra)</w:pPr>\(runs)</w:p>"
    }

    /// A hidden bookmark name; Word allows only letters, digits and underscores.
    private func bookmarkName(_ id: Int) -> String {
        "_md_heading_\(id)"
    }

    /// The indent of a paragraph with a style, where lists or boxes around it add to that of the style.
    private func indent(_ context: ParagraphContext, style: String? = nil) -> String {
        guard let layout = theme?.layout else {
            return context.indent == 0 ? "" : "<w:ind w:left=\"\(context.indent)\"/>"
        }
        // Another style than the context's own stands inside the context's box.
        let outer = style == nil ? context.indent : innerIndent(context)
        guard outer != 0 else { return "" }
        return "<w:ind w:left=\"\(outer + twips(layout.boxes[style ?? context.style]?.indent ?? 0))\""
            + (style == nil && context.hanging > 0 ? " w:hanging=\"\(context.hanging)\"/>" : "/>")
    }

    /// The indent of what stands inside a paragraph's box.
    private func innerIndent(_ context: ParagraphContext) -> Int {
        context.indent + twips(theme?.layout.boxes[context.style]?.indent ?? 0)
    }

    /// The space around a paragraph where it isn't that of its style. Without a theme there is only one.
    private func spacing(_ edges: WordProcessorLayout.Edges, in context: ParagraphContext) -> String {
        guard theme != nil, edges.before != nil || edges.after != nil else { return "" }
        return "<w:spacing" + (edges.before.map { " w:before=\"\(twips($0))\"" } ?? "")
            + (edges.after.map { " w:after=\"\(twips($0))\"" } ?? "") + "/>"
    }

    private func twips(_ points: Double) -> Int { Int((points * 20).rounded()) }

    /// The drawing of a paragraph that is only a picture.
    private mutating func picture(_ inlines: [SemanticInline]) -> String? {
        guard inlines.count == 1, case .image(let destination, let title, let alt) = inlines[0] else { return nil }
        let request = ArtifactRequest.image(destination: destination)
        let saved = cursor
        let width = maximumWidth
        maximumWidth = min(width, theme?.layout.figureWidths["Image"] ?? width)
        defer { maximumWidth = width }
        let drawing = picture(request, at: cursor.next(request), description: alt, title: title, style: RunStyle())
        // Without a picture the words are written as in any paragraph.
        if drawing == nil { cursor = saved }
        return drawing
    }

    private func figureStyle(_ request: ArtifactRequest) -> String {
        guard theme != nil else { return "Figure" }
        if case .math = request { return "DisplayMath" }
        return "Diagram"
    }

    /// An equation whose runs have the theme's color and size. They can't take a style.
    private func styled(_ equation: String, as id: String) -> String {
        guard let properties = theme?.mathProperties[id] else { return equation }
        let run = "<w:rPr><w:rFonts w:ascii=\"Cambria Math\" w:hAnsi=\"Cambria Math\"/>\(properties)</w:rPr>"
        return equation.replacing(/<m:r>(<m:rPr>.*?<\/m:rPr>)?/) { "<m:r>\($0.output.1 ?? "")\(run)" }
    }

    private mutating func code(_ literal: String, language: String? = nil, context: ParagraphContext) -> String {
        let runs = CodeRun.runs(of: literal, language: language, tokenizer: codeTokenizer) ?? [CodeRun(literal)]
        return paragraphXML(
            style: "Code", extra: indent(context, style: "Code"),
            runs: runs.map { run($0.text, style: RunStyle(characterStyle: $0.kind?.styleName)) }.joined())
    }

    /// A supplied Office Math element, written as a native equation. Only a
    /// single well-delimited `<m:oMath>` element is accepted.
    private func nativeEquation(_ request: ArtifactRequest, at occurrence: ArtifactOccurrence?) -> String? {
        guard let artifact = artifacts.artifact(for: request, at: occurrence, in: [.omml]),
            let markup = String(data: artifact.data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
            markup.hasPrefix("<m:oMath>"), markup.hasSuffix("</m:oMath>"), XMLText.isValid(markup)
        else { return nil }
        return markup
    }

    /// A display formula or diagram: a centered picture, or its source as code.
    private mutating func figure(
        _ request: ArtifactRequest, at occurrence: ArtifactOccurrence?, fallback: String,
        as kind: SemanticDiagnostic.Fallback, label: String, context: ParagraphContext
    ) -> String {
        let style = figureStyle(request)
        let width = maximumWidth
        maximumWidth = min(width, theme?.layout.figureWidths[style] ?? width)
        defer { maximumWidth = width }
        if let drawing = picture(request, at: occurrence, description: label, style: RunStyle()) {
            return paragraphXML(style: style, extra: indent(context, style: style), runs: drawing)
        }
        report(kind, "No rendered \(label) was supplied; its source is written as code.")
        return code(fallback, context: context)
    }

    private mutating func list(
        _ marker: SemanticListMarker, tight: Bool, _ items: [SemanticListItem],
        context: ParagraphContext, edges: WordProcessorLayout.Edges, depth: Int
    ) throws -> String {
        if let theme {
            return try list(marker, tight: tight, items, context: context, edges: edges, theme: theme, depth: depth)
        }
        let indent = context.indent + 720
        lists.append((marker, indent, 360, false))
        let number = lists.count
        let spacing = tight ? "<w:spacing w:after=\"40\"/>" : ""
        let numbering = "<w:numPr><w:ilvl w:val=\"0\"/><w:numId w:val=\"\(number)\"/></w:numPr>\(spacing)"
        let inner = ParagraphContext(style: context.style, indent: indent)
        var result = ""
        for item in items {
            let box = item.task.map { run($0 ? "☒ " : "☐ ", style: RunStyle()) } ?? ""
            result += try blocks(item.blocks, context: inner, depth: depth + 1, lead: (numbering, box))
        }
        return result
    }

    /// A list with the indents and distances of a theme.
    private mutating func list(
        _ marker: SemanticListMarker, tight: Bool, _ items: [SemanticListItem], context: ParagraphContext,
        edges: WordProcessorLayout.Edges, theme: DOCXTheme, depth: Int
    ) throws -> String {
        let layout = theme.layout
        let place = marker == .bullet ? layout.unorderedList : layout.orderedList
        var inner = context
        inner.indent += twips(place.indent)
        inner.place = .item
        inner.isTight = tight
        // Words in a box keep its style, so that the box goes on around the list.
        let hasOwnStyle = ["Normal", "ListItem", "TaskItem"].contains(context.style)
        // A box starts where the first line does, so the lines hang to its edge.
        inner.hanging = !hasOwnStyle && place.hanging > 0 ? twips(place.indent) : 0
        var numbering: String?
        var result = ""
        for (index, item) in items.enumerated() {
            if hasOwnStyle { inner.style = item.task == nil ? "ListItem" : "TaskItem" }
            inner.edges = layout.edges(
                ofItem: index, count: items.count, isTask: item.task != nil, isTight: tight, list: place,
                in: context.place, whole: edges)
            let lead: (properties: String, runs: String)
            if let task = item.task {
                // The box is the marker.
                var box = RunStyle()
                box.characterStyle = task ? "CheckedMarker" : "UncheckedMarker"
                lead = ("", run(task ? "☒" : "☐", style: box) + run(" ", style: RunStyle()))
            } else {
                if numbering == nil {
                    lists.append(
                        (
                            marker, inner.indent + twips(layout.boxes[inner.style]?.indent ?? 0),
                            inner.hanging > 0 ? inner.hanging : twips(place.hanging), inner.hanging > 0
                        ))
                    numbering = "<w:numPr><w:ilvl w:val=\"0\"/><w:numId w:val=\"\(lists.count)\"/></w:numPr>"
                }
                lead = (numbering ?? "", "")
            }
            result += try blocks(item.blocks, context: inner, depth: depth + 1, lead: lead)
        }
        return result
    }

    private mutating func table(_ alignments: [MarkdownTableAlignment], _ rows: [SemanticTableRow], depth: Int)
        throws -> String
    {
        let columns = max(1, alignments.count)
        let columnWidth = Int(maximumWidth * 20) / columns
        // Word has no space around a table, so an empty paragraph makes it.
        func space(_ points: Double) -> String {
            points < 1
                ? ""
                : "<w:p><w:pPr><w:spacing w:before=\"0\" w:after=\"0\" w:line=\"\(twips(points))\" w:lineRule=\"exact\"/></w:pPr></w:p>"
        }
        var result =
            space(theme.map { $0.layout.tableBefore - $0.layout.paragraphGap } ?? 0)
            + "<w:tbl><w:tblPr><w:tblStyle w:val=\"Grid\"/><w:tblW w:w=\"\(columnWidth * columns)\" w:type=\"dxa\"/>"
            + "<w:tblLayout w:type=\"fixed\"/><w:tblLook w:val=\"0020\" w:firstRow=\"1\" w:lastRow=\"0\""
            + " w:firstColumn=\"0\" w:lastColumn=\"0\" w:noHBand=\"1\" w:noVBand=\"1\"/></w:tblPr><w:tblGrid>"
            + String(repeating: "<w:gridCol w:w=\"\(columnWidth)\"/>", count: columns) + "</w:tblGrid>"
        let width = maximumWidth
        maximumWidth =
            theme.map { max(Double(columnWidth) / 20 - $0.layout.cellPadding, 1) } ?? Double(columnWidth) / 20 * 0.9
        defer { maximumWidth = width }
        for row in rows {
            result += "<w:tr>" + (row.isHeader ? "<w:trPr><w:tblHeader/></w:trPr>" : "")
            for column in 0..<columns {
                let alignment = column < alignments.count ? alignments[column] : .none
                let justification: String
                switch alignment {
                case .center: justification = "<w:jc w:val=\"center\"/>"
                case .right: justification = "<w:jc w:val=\"right\"/>"
                case .left where theme != nil: justification = "<w:jc w:val=\"left\"/>"
                default: justification = ""
                }
                let cell = column < row.cells.count ? row.cells[column] : []
                let runs = try inlines(cell, style: RunStyle(), depth: depth + 1)
                result +=
                    "<w:tc><w:tcPr><w:tcW w:w=\"\(columnWidth)\" w:type=\"dxa\"/></w:tcPr>"
                    + paragraphXML(style: row.isHeader ? "TableHeader" : "TableText", extra: justification, runs: runs)
                    + "</w:tc>"
            }
            result += "</w:tr>"
        }
        return result + "</w:tbl>" + space(theme?.layout.tableAfter ?? 0)
    }

    func numbering() -> String {
        var result = OOXML.header + "<w:numbering \(OOXML.namespaces)>"
        for (index, list) in lists.enumerated() {
            let start: Int
            var format: String
            var text: String
            switch list.marker {
            case .bullet:
                start = 1
                format = "bullet"
                text = "•"
            case .ordered(let number, let delimiter):
                start = min(max(number, 0), 32_767)
                format = "decimal"
                text = delimiter == .parenthesis ? "%1)" : "%1."
            }
            var suffix = ""
            var justification = "left"
            var properties = ""
            if let theme {
                let marker = list.marker == .bullet ? theme.bullet : theme.number
                format = marker.format
                text = XMLText.escape(marker.text) + (list.marker == .bullet ? "" : String(text.last ?? "."))
                suffix = "<w:suff w:val=\"\(marker.suffix)\"/>"
                justification = list.isBoxed ? "left" : marker.justification
                properties = marker.runProperties
            }
            result +=
                "<w:abstractNum w:abstractNumId=\"\(index)\"><w:multiLevelType w:val=\"singleLevel\"/>"
                + "<w:lvl w:ilvl=\"0\"><w:start w:val=\"\(start)\"/><w:numFmt w:val=\"\(format)\"/>\(suffix)"
                + "<w:lvlText w:val=\"\(text)\"/><w:lvlJc w:val=\"\(justification)\"/><w:pPr>"
                + "<w:ind w:left=\"\(list.indent)\" w:hanging=\"\(list.hanging)\"/></w:pPr>\(properties)</w:lvl></w:abstractNum>"
        }
        for index in lists.indices {
            result += "<w:num w:numId=\"\(index + 1)\"><w:abstractNumId w:val=\"\(index)\"/></w:num>"
        }
        return result + "</w:numbering>"
    }

    // MARK: Inlines

    private mutating func inlines(_ inlines: [SemanticInline], style: RunStyle, depth: Int) throws -> String {
        guard depth <= 64 else { throw DOCXError.nestingTooDeep }
        var result = ""
        for inline in inlines {
            switch inline {
            case .text(let value):
                result += run(value, style: style)
            case .code(let value):
                var code = style
                code.code = true
                result += run(value, style: code)
            case .emphasis(let children):
                var italic = style
                italic.italic = true
                result += try self.inlines(children, style: italic, depth: depth + 1)
            case .strong(let children):
                var bold = style
                bold.bold = true
                result += try self.inlines(children, style: bold, depth: depth + 1)
            case .strikethrough(let children):
                var strike = style
                strike.strike = true
                result += try self.inlines(children, style: strike, depth: depth + 1)
            case .link(let destination, let title, let children):
                result += try link(destination, title: title, children, style: style, depth: depth)
            case .image(let destination, let title, let alt):
                let request = ArtifactRequest.image(destination: destination)
                if let drawing = picture(
                    request, at: cursor.next(request), description: alt, title: title, style: style)
                {
                    result += drawing
                } else {
                    report(.imageAsText, "No image was supplied for \(destination); its description is written.")
                    var italic = style
                    italic.italic = true
                    result += run("[\(alt.isEmpty ? destination : alt)]", style: italic)
                }
            case .math(let tex):
                let request = ArtifactRequest.math(tex: tex, display: false)
                let occurrence = cursor.next(request)
                if let equation = nativeEquation(request, at: occurrence) {
                    result += styled(equation, as: "InlineMath")
                } else if let drawing = picture(request, at: occurrence, description: tex, style: style) {
                    result += drawing
                } else {
                    report(.mathAsSource, "No rendered formula was supplied; its TeX is written.")
                    var code = style
                    code.code = true
                    result += run("$\(tex)$", style: code)
                }
            case .footnoteReference(let number):
                result += try footnote(number, depth: depth)
            case .softBreak:
                result += run(" ", style: style)
            case .lineBreak:
                result += "<w:r>\(style.xml(theme))<w:br/></w:r>"
            case .html(let literal) where PageMark.isMark(literal):
                break
            case .html(let literal):
                report(.htmlAsText, "Raw HTML is written as text.")
                var code = style
                code.code = true
                result += run(literal, style: code)
            }
        }
        return result
    }

    private mutating func link(
        _ destination: String, title: String, _ children: [SemanticInline], style: RunStyle,
        depth: Int
    ) throws -> String {
        var linked = style
        linked.isLink = true
        let tooltip = title.isEmpty ? "" : " w:tooltip=\"\(escape(title))\""
        if let id = destination.anchorCandidates.compactMap({ [bookmarks] in bookmarks[$0] }).first {
            return "<w:hyperlink w:anchor=\"\(bookmarkName(id))\"\(tooltip) w:history=\"1\">"
                + (try inlines(children, style: linked, depth: depth + 1)) + "</w:hyperlink>"
        } else if let target = destination.externalLink {
            let id = relationship(type: "hyperlink", target: target, external: true)
            return "<w:hyperlink r:id=\"\(id)\"\(tooltip) w:history=\"1\">"
                + (try inlines(children, style: linked, depth: depth + 1)) + "</w:hyperlink>"
        }
        report(.linkAsText, "A link to \(destination) is written as text.")
        return try inlines(children, style: style, depth: depth + 1) + run(" (\(destination))", style: style)
    }

    /// A native footnote at its first reference; later references repeat its number.
    private mutating func footnote(_ number: Int, depth: Int) throws -> String {
        var reference = RunStyle()
        reference.characterStyle = "FootnoteReference"
        guard document.footnote(number) != nil else { return "" }
        if insideNote || writtenFootnotes.contains(number) {
            // Notes can't nest, and a repeated reference repeats the number.
            return run(footnoteIDs[number].map(String.init) ?? String(number), style: reference)
        }
        let id = footnoteIDs.count + 1
        footnoteIDs[number] = id
        let blocks = document.noteBlocks(number, written: &writtenFootnotes)
        insideNote = true
        defer { insideNote = false }
        let (width, savedPart, savedRange) = (maximumWidth, part, range)
        maximumWidth = textWidth
        part = .footnotes
        defer { (maximumWidth, part, range) = (width, savedPart, savedRange) }
        let mark = "<w:r>\(reference.xml(theme))<w:footnoteRef/></w:r>" + run(" ", style: RunStyle())
        let body = try self.blocks(
            blocks, context: ParagraphContext(style: "FootnoteText", place: .box), depth: depth + 1,
            lead: ("", mark))
        footnotes.append(
            "<w:footnote w:id=\"\(id)\">"
                + (blocks.isEmpty ? paragraphXML(style: "FootnoteText", extra: "", runs: mark) : body) + "</w:footnote>"
        )
        return "<w:r>\(reference.xml(theme))<w:footnoteReference w:id=\"\(id)\"/></w:r>"
    }

    // MARK: Pictures

    /// An inline drawing for an artifact, or nil if no PNG or JPEG was supplied.
    private mutating func picture(
        _ request: ArtifactRequest, at occurrence: ArtifactOccurrence?, description: String, title: String = "",
        style: RunStyle
    ) -> String? {
        guard let artifact = artifacts.artifact(for: request, at: occurrence, in: [.png, .jpeg]) else { return nil }
        var size = artifact.size
        if size == nil, let pixels = RasterDimensions(artifact.data, format: artifact.format) {
            // 96 pixels per inch, as browsers and office suites assume without metadata.
            size = ArtifactSize(width: Double(pixels.width) * 0.75, height: Double(pixels.height) * 0.75)
        }
        guard let size, size.width > 0, size.height > 0 else { return nil }
        let scale = min(1, maximumWidth / size.width)
        let width = emu(size.width * scale)
        let height = emu(size.height * scale)
        var extensions = ""
        if let vector = artifacts.artifact(for: request, at: occurrence, in: [.svg]) {
            extensions =
                "<a:extLst><a:ext uri=\"{96DAC541-7B7A-43D3-8B79-37D633B846F1}\"><asvg:svgBlip"
                + " xmlns:asvg=\"http://schemas.microsoft.com/office/drawing/2016/SVG/main\""
                + " r:embed=\"\(embed(vector))\"/></a:ext></a:extLst>"
        }
        let raster = embed(artifact)
        drawings += 1
        var runStyle = style
        if let baseline = artifact.baseline {
            // Lower the picture so its baseline sits on the text baseline.
            runStyle.position = -Int((baseline * scale * 2).rounded())
        }
        let titleAttribute = title.isEmpty ? "" : " title=\"\(escape(title))\""
        return "<w:r>\(runStyle.xml(theme))<w:drawing><wp:inline distT=\"0\" distB=\"0\" distL=\"0\" distR=\"0\">"
            + "<wp:extent cx=\"\(width)\" cy=\"\(height)\"/><wp:docPr id=\"\(drawings)\" name=\"Picture \(drawings)\""
            + " descr=\"\(escape(description))\"\(titleAttribute)/><wp:cNvGraphicFramePr>"
            + "<a:graphicFrameLocks noChangeAspect=\"1\"/></wp:cNvGraphicFramePr><a:graphic><a:graphicData"
            + " uri=\"http://schemas.openxmlformats.org/drawingml/2006/picture\"><pic:pic><pic:nvPicPr>"
            + "<pic:cNvPr id=\"\(drawings)\" name=\"Picture \(drawings)\"/><pic:cNvPicPr/></pic:nvPicPr><pic:blipFill>"
            + "<a:blip r:embed=\"\(raster)\">\(extensions)</a:blip><a:stretch><a:fillRect/></a:stretch></pic:blipFill>"
            + "<pic:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"\(width)\" cy=\"\(height)\"/></a:xfrm>"
            + "<a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom></pic:spPr></pic:pic></a:graphicData></a:graphic>"
            + "</wp:inline></w:drawing></w:r>"
    }

    /// The relationship ID of an artifact's media file in the current part.
    private mutating func embed(_ artifact: Artifact) -> String {
        let path: String
        if let existing = mediaPaths[artifact.data] {
            path = existing
        } else {
            path = "media/image-" + String(format: "%04d", media.count + 1) + "." + artifact.format.fileExtension
            mediaPaths[artifact.data] = path
            media.append((path, artifact.format, artifact.data))
        }
        return relationship(type: "image", target: path, external: false)
    }

    private mutating func relationship(type: String, target: String, external: Bool) -> String {
        if let id = relationshipIDs[part]?[target] { return id }
        // The document part's first four IDs are the fixed parts.
        let id = "rId\((relationships[part]?.count ?? 0) + (part == .document ? 5 : 1))"
        relationshipIDs[part, default: [:]][target] = id
        let xml = OOXML.relationship(id, type, escape(target), external: external)
        relationships[part, default: []].append(Relationship(id: id, xml: xml))
        return id
    }

    // MARK: Text

    /// A run with breaks and tabs as Word elements.
    private mutating func run(_ value: String, style: RunStyle) -> String {
        let clean = sanitized(value)
        var content = ""
        var chunk = ""
        func flush() {
            if !chunk.isEmpty {
                content += "<w:t xml:space=\"preserve\">\(XMLText.escape(chunk))</w:t>"
                chunk = ""
            }
        }
        for character in clean {
            switch character {
            case "\t":
                flush()
                content += "<w:tab/>"
            case "\n", "\r", "\r\n":
                flush()
                content += "<w:br/>"
            default:
                chunk.append(character)
            }
        }
        flush()
        return content.isEmpty ? "" : "<w:r>\(style.xml(theme))\(content)</w:r>"
    }

    mutating func escape(_ value: String) -> String {
        XMLText.escape(sanitized(value))
    }

    private mutating func sanitized(_ value: String) -> String {
        let (clean, replaced) = XMLText.sanitize(value)
        if replaced {
            diagnostics.append(
                SemanticDiagnostic(
                    code: .invalidCharacter,
                    message: "A character XML cannot contain was replaced.", byteRange: range))
        }
        return clean
    }

    private mutating func report(_ fallback: SemanticDiagnostic.Fallback, _ message: String) {
        diagnostics.append(.fallback(fallback, message, byteRange: range))
    }

    private func emu(_ points: Double) -> Int {
        Int((points * 12700).rounded())
    }
}

private enum OOXML {
    static let header = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>"
    static let margin = 1440
    static let bodyFont = "Calibri"
    static let monoFont = "Courier New"
    static let namespaces = """
        xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" \
        xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" \
        xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" \
        xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" \
        xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture" \
        xmlns:m="http://schemas.openxmlformats.org/officeDocument/2006/math"
        """

    static func relationship(_ id: String, _ type: String, _ target: String, external: Bool = false) -> String {
        "<Relationship Id=\"\(id)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/\(type)\""
            + " Target=\"\(target)\"" + (external ? " TargetMode=\"External\"/>" : "/>")
    }

    static func relationships(_ items: [String]) -> String {
        header + "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">"
            + items.joined() + "</Relationships>"
    }

    static func styles(_ options: DOCXOptions) -> String {
        let size = options.bodyFontSize * 2
        func paragraph(
            _ id: String, _ name: String, basedOn: String? = "Normal", properties: String = "",
            run: String = ""
        ) -> String {
            "<w:style w:type=\"paragraph\" w:styleId=\"\(id)\"><w:name w:val=\"\(name)\"/>"
                + (basedOn.map { "<w:basedOn w:val=\"\($0)\"/>" } ?? "")
                + (properties.isEmpty ? "" : "<w:pPr>\(properties)</w:pPr>")
                + (run.isEmpty ? "" : "<w:rPr>\(run)</w:rPr>") + "</w:style>"
        }
        let mono = "<w:rFonts w:ascii=\"\(monoFont)\" w:hAnsi=\"\(monoFont)\" w:cs=\"\(monoFont)\"/>"
        let alertBorder = "<w:pBdr><w:left w:val=\"single\" w:sz=\"18\" w:space=\"8\" w:color=\"4078C0\"/></w:pBdr>"
        var xml =
            header + "<w:styles \(namespaces)><w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii=\"\(bodyFont)\""
            + " w:hAnsi=\"\(bodyFont)\" w:eastAsia=\"\(bodyFont)\" w:cs=\"\(bodyFont)\"/><w:sz w:val=\"\(size)\"/>"
            + "<w:szCs w:val=\"\(size)\"/></w:rPr></w:rPrDefault><w:pPrDefault><w:pPr><w:spacing w:after=\"120\"/>"
            + "</w:pPr></w:pPrDefault></w:docDefaults>"
        xml += "<w:style w:type=\"paragraph\" w:default=\"1\" w:styleId=\"Normal\"><w:name w:val=\"Normal\"/></w:style>"
        for level in 1...6 {
            let pointSize = ([20, 17, 15, 13, 12, 11][level - 1] + options.bodyFontSize - 11) * 2
            xml += paragraph(
                "Heading\(level)", "heading \(level)",
                properties: "<w:keepNext/>" + (options.headingPageBreak ? "<w:pageBreakBefore/>" : "")
                    + "<w:spacing w:before=\"240\" w:after=\"80\"/><w:outlineLvl w:val=\"\(level - 1)\"/>",
                run: "<w:b/><w:sz w:val=\"\(pointSize)\"/><w:szCs w:val=\"\(pointSize)\"/>")
        }
        if options.pages?.cover != nil || options.opening != nil {
            let title = (options.bodyFontSize + 17) * 2
            xml += paragraph(
                "Title", "Title", properties: "<w:spacing w:after=\"240\"/>",
                run: "<w:b/><w:sz w:val=\"\(title)\"/><w:szCs w:val=\"\(title)\"/>")
            xml += paragraph(
                "Subtitle", "Subtitle", run: "<w:sz w:val=\"\(size + 6)\"/><w:szCs w:val=\"\(size + 6)\"/>")
        }
        if options.opening != nil {
            xml += paragraph(
                "Byline", "Byline", properties: "<w:spacing w:after=\"360\"/>", run: "<w:color w:val=\"666666\"/>")
            xml += paragraph(
                "TOCHeading", "TOC Heading", properties: "<w:keepNext/><w:spacing w:before=\"240\" w:after=\"120\"/>",
                run: "<w:b/><w:sz w:val=\"\(size + 8)\"/><w:szCs w:val=\"\(size + 8)\"/>")
            for level in 1...6 {
                xml += paragraph(
                    "TOC\(level)", "toc \(level)",
                    properties: "<w:spacing w:after=\"60\"/>"
                        + (level == 1 ? "" : "<w:ind w:left=\"\(240 * (level - 1))\"/>"),
                    run: level == 1 ? "<w:b/>" : "")
            }
        }
        xml += paragraph("Quote", "Quote", properties: "<w:ind w:left=\"432\"/>", run: "<w:i/>")
        xml += paragraph("Alert", "Alert", properties: alertBorder + "<w:ind w:left=\"432\"/>")
        xml += paragraph("AlertTitle", "Alert Title", basedOn: "Alert", properties: "<w:keepNext/>", run: "<w:b/>")
        xml += paragraph(
            "Code", "Code", properties: "<w:spacing w:after=\"120\" w:line=\"240\" w:lineRule=\"auto\"/>",
            run: mono + "<w:sz w:val=\"\(size - 2)\"/><w:szCs w:val=\"\(size - 2)\"/>")
        xml += paragraph("Figure", "Figure", properties: "<w:jc w:val=\"center\"/>")
        xml += paragraph(
            "Rule", "Horizontal Rule",
            properties:
                "<w:pBdr><w:bottom w:val=\"single\" w:sz=\"4\" w:space=\"1\" w:color=\"888888\"/></w:pBdr>")
        xml += paragraph("TableText", "Table Text", properties: "<w:spacing w:after=\"0\"/>")
        xml += paragraph("TableHeader", "Table Header", basedOn: "TableText", run: "<w:b/>")
        xml += paragraph(
            "FootnoteText", "footnote text", properties: "<w:spacing w:after=\"0\"/>",
            run: "<w:sz w:val=\"\(size - 4)\"/><w:szCs w:val=\"\(size - 4)\"/>")
        xml +=
            "<w:style w:type=\"character\" w:styleId=\"FootnoteReference\"><w:name w:val=\"footnote reference\"/>"
            + "<w:rPr><w:vertAlign w:val=\"superscript\"/></w:rPr></w:style>"
        xml +=
            "<w:style w:type=\"character\" w:styleId=\"Hyperlink\"><w:name w:val=\"Hyperlink\"/>"
            + "<w:rPr><w:color w:val=\"0563C1\"/><w:u w:val=\"single\"/></w:rPr></w:style>"
        xml +=
            "<w:style w:type=\"table\" w:styleId=\"Grid\"><w:name w:val=\"Table Grid\"/><w:tblPr><w:tblBorders>"
            + ["top", "left", "bottom", "right", "insideH", "insideV"].map {
                "<w:\($0) w:val=\"single\" w:sz=\"4\" w:space=\"0\" w:color=\"AAAAAA\"/>"
            }.joined()
            + "</w:tblBorders><w:tblCellMar><w:top w:w=\"80\" w:type=\"dxa\"/><w:left w:w=\"100\" w:type=\"dxa\"/>"
            + "<w:bottom w:w=\"80\" w:type=\"dxa\"/><w:right w:w=\"100\" w:type=\"dxa\"/></w:tblCellMar></w:tblPr></w:style>"
        return xml + "</w:styles>"
    }
}
