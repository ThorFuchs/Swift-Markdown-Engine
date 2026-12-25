// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftGFM
import SwiftMD

/// Why an OpenDocument Text file could not be written.
public enum ODTError: Error, Sendable, Hashable {
    /// The options are outside their documented ranges.
    case invalidOptions
    /// The document nests deeper than the writer supports.
    case nestingTooDeep
    /// The package would exceed its size limit.
    case tooLarge
}

/// Page and type settings for an OpenDocument Text file.
public struct ODTOptions: Sendable, Hashable {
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
    public var pages: ODTPages?
    /// The look of the document, instead of the writer's own styles.
    public var theme: ODTTheme?
    /// The title block and the table of contents before the text. The contents are an index that LibreOffice can
    /// update; its page numbers are references. A ``theme`` needs the styles `Byline`, `TOCHeading` and `TOC1` to
    /// `TOC6` of Swift-Styles 0.5 or later.
    public var opening: DocumentOpening?

    /// Creates options.
    public init(
        paper: Paper = .a4, bodyFontSize: Int = 11, headingPageBreak: Bool = false, pages: ODTPages? = nil,
        theme: ODTTheme? = nil, opening: DocumentOpening? = nil
    ) {
        self.paper = paper
        self.bodyFontSize = bodyFontSize
        self.headingPageBreak = headingPageBreak
        self.pages = pages
        self.theme = theme
        self.opening = opening
    }
}

/// Writes a ``SemanticDocument`` as an OpenDocument Text (ODF 1.4) package.
///
/// The output is deterministic. Headings carry bookmarks for internal links,
/// footnotes are native ODF notes, alerts are titled paragraphs, and math,
/// diagrams and images are embedded from an ``ArtifactStore`` as PNG, JPEG or
/// sized SVG pictures. Missing artifacts and raw HTML fall back to text and
/// are reported in ``WriterOutput/diagnostics``. Only `http`, `https`,
/// `mailto` and in-document `#anchor` links are active.
public struct ODTWriter: Sendable {
    /// The settings used for every document.
    public let options: ODTOptions

    /// Finds the words of fenced code, which then get the text styles `CodeKeyword` and so on of the theme.
    /// It needs a theme from Swift-Styles 0.4 or later and does nothing without one.
    public let codeTokenizer: CodeTokenizer?

    /// Creates a writer.
    public init(options: ODTOptions = ODTOptions(), codeTokenizer: CodeTokenizer? = nil) {
        self.options = options
        self.codeTokenizer = options.theme == nil ? nil : codeTokenizer
    }

    /// Writes a document.
    ///
    /// - Parameters:
    ///   - document: The document.
    ///   - title: The document title stored in the package metadata.
    ///   - artifacts: Rendered math and diagrams and loaded images.
    /// - Returns: The `.odt` bytes and diagnostics.
    /// - Throws: ``ODTError``, or `CancellationError` if the task is cancelled.
    public func write(_ document: SemanticDocument, title: String, artifacts: ArtifactStore = .empty) throws
        -> WriterOutput<Data>
    {
        guard (8...24).contains(options.bodyFontSize), options.pages?.isValid ?? true,
            options.theme?.layout.isValid ?? true
        else {
            throw ODTError.invalidOptions
        }
        var renderer = ODTRenderer(
            document: document, artifacts: artifacts, theme: options.theme, codeTokenizer: codeTokenizer,
            headingPageBreak: options.headingPageBreak,
            textWidth: options.pages?.columnWidth ?? defaultTextWidth)
        let opening = options.opening.map { renderer.opening($0) } ?? ""
        let body =
            try (options.pages ?? ODF.partPages(options, for: document)).map { try renderer.pages($0, opening: opening) }
            ?? opening + renderer.blocks(document.blocks, context: renderer.text, depth: 0)
        let content =
            ODF.header + "<office:document-content \(ODF.namespaces)>" + renderer.automaticStyles()
            + "<office:body><office:text>" + (body.isEmpty ? "<text:p/>" : body)
            + "</office:text></office:body></office:document-content>"
        let meta =
            ODF.header + "<office:document-meta \(ODF.namespaces)><office:meta>"
            + "<dc:title>\(renderer.escape(title))</dc:title><meta:generator>Swift-MD</meta:generator>"
            + "</office:meta></office:document-meta>"
        let pagePictures = options.pages?.pictures ?? []
        let pictures =
            (renderer.pictures.map { ($0.path, $0.format.rawValue) } + pagePictures.map { ($0.path, $0.mediaType) })
            .map { "<manifest:file-entry manifest:full-path=\"\($0.0)\" manifest:media-type=\"\($0.1)\"/>" }
        let formulas = renderer.formulas.map { (formula: (directory: String, content: Data)) -> String in
            let object: String =
                "<manifest:file-entry manifest:full-path=\"\(formula.directory)/\" manifest:version=\"1.4\""
                + " manifest:media-type=\"\(ODF.formulaMediaType)\"/>"
            let content: String =
                "<manifest:file-entry manifest:full-path=\"\(formula.directory)/content.xml\" manifest:media-type=\"text/xml\"/>"
            return object + content
        }
        let manifest =
            ODF.header
            + "<manifest:manifest xmlns:manifest=\"urn:oasis:names:tc:opendocument:xmlns:manifest:1.0\" manifest:version=\"1.4\">"
            + "<manifest:file-entry manifest:full-path=\"/\" manifest:version=\"1.4\" manifest:media-type=\"\(ODF.mediaType)\"/>"
            + "<manifest:file-entry manifest:full-path=\"content.xml\" manifest:media-type=\"text/xml\"/>"
            + "<manifest:file-entry manifest:full-path=\"styles.xml\" manifest:media-type=\"text/xml\"/>"
            + "<manifest:file-entry manifest:full-path=\"meta.xml\" manifest:media-type=\"text/xml\"/>"
            + (options.theme == nil
                ? "" : "<manifest:file-entry manifest:full-path=\"settings.xml\" manifest:media-type=\"text/xml\"/>")
            + pictures.joined() + (formulas.joined() + "</manifest:manifest>")
        var entries: [(name: String, data: Data)] = [
            ("mimetype", Data(ODF.mediaType.utf8)), ("content.xml", Data(content.utf8)),
            ("styles.xml", Data(ODF.styles(options, parts: ODF.partPages(options, for: document)).utf8)), ("meta.xml", Data(meta.utf8)),
            ("META-INF/manifest.xml", Data(manifest.utf8)),
        ]
        if let theme = options.theme {
            let settings =
                ODF.header + "<office:document-settings \(ODF.namespaces)"
                + " xmlns:config=\"urn:oasis:names:tc:opendocument:xmlns:config:1.0\""
                + " xmlns:ooo=\"http://openoffice.org/2004/office\"><office:settings>"
                + "<config:config-item-set config:name=\"ooo:configuration-settings\">\(theme.settings)</config:config-item-set>"
                + "</office:settings></office:document-settings>"
            entries.append(("settings.xml", Data(settings.utf8)))
        }
        entries += renderer.pictures.map { ($0.path, $0.data) }
        entries += pagePictures.map { ($0.path, $0.data) }
        entries += renderer.formulas.map { ($0.directory + "/content.xml", $0.content) }
        let data: Data
        do {
            data = try StoredZIPArchive.encode(entries)
        } catch StoredZIPArchive.Failure.tooLarge {
            throw ODTError.tooLarge
        }
        return WriterOutput(value: data, diagnostics: document.diagnostics + renderer.diagnostics)
    }
}

/// What a block is written in.
private struct ParagraphContext {
    /// The style of paragraphs.
    var style: String
    /// The indent of lists and boxes around the block, in points. Only a theme uses it.
    var indent = 0.0
    /// How far the marker of an item stands before its text.
    var hanging = 0.0
    /// Whether the block is an item of a list in a box, whose lines hang to the edge of the box.
    var isBoxed = false
    var place = WordProcessorLayout.ListPlace.text
    /// The space around all blocks of a box or list item.
    var edges = WordProcessorLayout.Edges()
    var isTight = false

    static let body = ParagraphContext(style: "Body")
    static let quote = ParagraphContext(style: "Quote")
    static let alert = ParagraphContext(style: "Alert")
}

/// The narrower text width of A4 and Letter with one-inch margins, in points.
private let defaultTextWidth = 451.0

private struct ODTRenderer {
    let document: SemanticDocument
    let artifacts: ArtifactStore
    let theme: ODTTheme?
    let codeTokenizer: CodeTokenizer?
    let headingPageBreak: Bool
    private(set) var diagnostics: [SemanticDiagnostic] = []
    private(set) var pictures: [(path: String, format: Artifact.Format, data: Data)] = []
    private var picturePaths: [Data: String] = [:]
    /// Embedded formula objects (ODF 1.4, 5.2): MathML sub-documents that
    /// office suites open as editable formulas.
    private(set) var formulas: [(directory: String, content: Data)] = []
    private var frames = 0
    private var tables = 0
    private var writtenFootnotes: Set<Int> = []
    /// Footnotes written as notes of their own, rather than inside another.
    private var nativeFootnotes: Set<Int> = []
    private var insideNote = false
    /// Heading anchors, which are bookmarks.
    private let anchors: Set<String>
    /// Inside a list item, where ODF allows no table.
    private var listDepth = 0
    private var usesInlineMath = false
    /// The widest picture allowed where the content is written, in points.
    private var maximumWidth: Double
    /// The width of a column of the pages being written.
    private var textWidth: Double
    /// Styles of paragraphs that start a master page, which stand in `content.xml`.
    private var pageStarts = ""
    /// Styles like a named one with other distances. An automatic style can't build on another automatic one.
    private var derived: [(parent: String, properties: String, tab: String?)] = []
    private var pageStartCount = 0
    /// The levels with an entry in the table of contents.
    private var contentsLevels: Set<Int> = []
    /// The block being written, for diagnostics.
    private var range: MarkdownByteRange?
    private var cursor = ArtifactCursor()

    init(
        document: SemanticDocument, artifacts: ArtifactStore, theme: ODTTheme?, codeTokenizer: CodeTokenizer?, headingPageBreak: Bool,
        textWidth: Double
    ) {
        self.document = document
        self.textWidth = textWidth
        maximumWidth = textWidth
        self.artifacts = artifacts
        self.theme = theme
        self.codeTokenizer = codeTokenizer
        self.headingPageBreak = headingPageBreak
        anchors = Set(document.headings.map(\.anchor).filter { !$0.isEmpty })
    }

    /// The context of the document's own blocks.
    var text: ParagraphContext { theme == nil ? .body : ParagraphContext(style: "Normal") }

    // MARK: Opening

    mutating func opening(_ opening: DocumentOpening) -> String {
        var result = ""
        for (line, text) in opening.lines {
            result += "<text:p text:style-name=\"\(line.rawValue.capitalized)\">\(self.text(text))</text:p>"
        }
        guard let contents = opening.contents else { return result }
        let headings = contents.headings(of: document)
        guard !headings.isEmpty else { return result }
        // An update of the index uses the templates. Until then its text is the one below.
        var source = "<text:index-title-template text:style-name=\"TOCHeading\">\(escape(contents.title))</text:index-title-template>"
        for level in 1...contents.depth {
            source +=
                "<text:table-of-content-entry-template text:outline-level=\"\(level)\" text:style-name=\"TOC\(level)\">"
                + "<text:index-entry-link-start text:style-name=\"IndexLink\"/><text:index-entry-text/>"
                + "<text:index-entry-tab-stop style:type=\"right\" style:leader-char=\".\"/><text:index-entry-page-number/>"
                + "<text:index-entry-link-end/></text:table-of-content-entry-template>"
        }
        var body = ""
        if !contents.title.isEmpty {
            body =
                "<text:index-title text:name=\"Contents_Head\"><text:p text:style-name=\"TOCHeading\">"
                + "\(self.text(contents.title))</text:p></text:index-title>"
        }
        for heading in headings {
            let level = heading.level.clampedHeadingLevel
            contentsLevels.insert(level)
            body +=
                "<text:p text:style-name=\"Entry\(level)\"><text:a xlink:type=\"simple\""
                + " xlink:href=\"\(escape(String.fragmentLink(heading.anchor)))\" text:style-name=\"IndexLink\""
                + " text:visited-style-name=\"IndexLink\">\(self.text(heading.entryText))<text:tab/>"
                + "<text:bookmark-ref text:reference-format=\"page\" text:ref-name=\"\(escape(heading.anchor))\">1</text:bookmark-ref>"
                + "</text:a></text:p>"
        }
        return result + "<text:table-of-content text:name=\"Contents\" text:style-name=\"Contents\">"
            + "<text:table-of-content-source text:outline-level=\"\(contents.depth)\">\(source)</text:table-of-content-source>"
            + "<text:index-body>\(body)</text:index-body></text:table-of-content>"
    }

    // MARK: Pages

    /// The document's blocks with master pages at the cover, the first page of the text and the chapters.
    mutating func pages(_ pages: ODTPages, opening: String) throws -> String {
        var result = ""
        if let cover = pages.cover {
            for (index, line) in cover.lines.enumerated() {
                let style = index == 0 ? "Title" : "Subtitle"
                let name = pageStart(
                    parent: style, master: index == 0 ? cover.master : nil, number: pages.firstPageNumber,
                    color: cover.textColor)
                result += "<text:p text:style-name=\"\(name)\">\(text(line))</text:p>"
            }
        }
        var bodies: [(xml: String, master: String?)] = opening.isEmpty ? [] : [(opening, pages.textMaster)]
        let base = textWidth
        var isAfterPart = false
        for run in document.pageRuns {
            let part = run.kind.flatMap { pages.parts[$0] }
            if let kind = run.kind, part == nil {
                range = document.blocks[run.blocks.lowerBound].byteRange
                report(.pagePartAsText, "There are no pages for “page: \(kind.rawValue)”; the part stands on the pages of the text.")
            }
            var next: String?
            if let part {
                let isChapter = pages.chapterMaster != nil && document.starts(run, withHeadingOf: pages.chapterLevel)
                next = isChapter ? part.chapterMaster ?? part.master : part.master
            } else if isAfterPart {
                next = pages.continuationMaster ?? pages.textMaster
            } else if bodies.isEmpty {
                next = pages.textMaster
            }
            isAfterPart = part != nil
            (textWidth, maximumWidth) = (part?.columnWidth ?? base, part?.columnWidth ?? base)
            defer { (textWidth, maximumWidth) = (base, base) }
            for block in document.blocks[run.blocks] where !block.isPageMark {
                var master = next
                next = nil
                if part == nil, let chapter = pages.chapterMaster, case .heading(let level, _, _) = block.content,
                    level.clampedHeadingLevel == pages.chapterLevel
                {
                    master = chapter
                }
                bodies.append((try blocks([block], context: text, depth: 0), master))
            }
        }
        for (body, master) in bodies {
            guard let master else {
                result += body
                continue
            }
            let number = result.isEmpty ? pages.firstPageNumber : nil
            // The first paragraph starts the page, also inside a list. Before a table stands a paragraph without height.
            let attribute = "text:style-name=\""
            if !body.hasPrefix("<table:"),
                let paragraph = body.range(of: "<text:[ph] \(attribute)", options: .regularExpression),
                let end = body.range(of: "\"", range: paragraph.upperBound..<body.endIndex)
            {
                let name = pageStart(
                    parent: String(body[paragraph.upperBound..<end.lowerBound]), master: master, number: number)
                result += body[..<paragraph.upperBound] + name + body[end.lowerBound...]
            } else {
                let name = pageStart(parent: text.style, master: master, number: number, isEmpty: true)
                result += "<text:p text:style-name=\"\(name)\"/>" + body
            }
        }
        if bodies.isEmpty {
            let name = pageStart(
                parent: text.style, master: pages.textMaster, number: result.isEmpty ? pages.firstPageNumber : nil)
            result += "<text:p text:style-name=\"\(name)\"/>"
        }
        return result
    }

    /// The name of a style like another that starts a master page.
    private mutating func pageStart(
        parent: String, master: String?, number: Int? = nil, color: String? = nil, isEmpty: Bool = false
    ) -> String {
        pageStartCount += 1
        let name = "PageStart\(pageStartCount)"
        var parent = parent
        var properties = ""
        var tab: String?
        if let index = parent.wholeMatch(of: /Like([0-9]+)/).flatMap({ Int($0.output.1) }),
            derived.indices.contains(index - 1)
        {
            (parent, properties, tab) = derived[index - 1]
        }
        if master != nil, let number { properties += " style:page-number=\"\(number)\"" }
        if isEmpty { properties += " fo:margin-top=\"0pt\" fo:margin-bottom=\"0pt\" fo:line-height=\"1pt\"" }
        pageStarts +=
            "<style:style style:name=\"\(name)\" style:family=\"paragraph\" style:parent-style-name=\"\(parent)\""
            + (master.map { " style:master-page-name=\"\($0)\"" } ?? "") + ">"
            + (properties.isEmpty ? "" : Self.paragraphProperties(properties, tab: tab))
            + (color.map { "<style:text-properties fo:color=\"\($0)\"/>" } ?? "") + "</style:style>"
        return name
    }

    /// The attributes of a paragraph style and its only tab stop.
    private static func paragraphProperties(_ attributes: String, tab: String?) -> String {
        guard let tab else { return "<style:paragraph-properties\(attributes)/>" }
        return "<style:paragraph-properties\(attributes)><style:tab-stops><style:tab-stop style:position=\"\(tab)\"/>"
            + "</style:tab-stops></style:paragraph-properties>"
    }

    // MARK: Blocks

    mutating func blocks(_ blocks: [SemanticBlock], context: ParagraphContext, depth: Int) throws -> String {
        guard depth <= 64 else { throw ODTError.nestingTooDeep }
        var result = ""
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
                if theme != nil, let frame = picture(inlines) {
                    result += "<text:p text:style-name=\"\(style("Image", in: context))\">\(frame)</text:p>"
                    continue
                }
                result += try paragraph(
                    inlines, style: style(in: context, edges: edges),
                    lead: context.isBoxed ? "<text:tab/>" : "", depth: depth)
            case .heading(let level, let anchor, let inlines):
                let level = level.clampedHeadingLevel
                result +=
                    "<text:h text:style-name=\"\(style("Heading\(level)", in: context, breaksPage: headingPageBreak))\" text:outline-level=\"\(level)\">"
                    + (anchor.isEmpty ? "" : "<text:bookmark text:name=\"\(escape(anchor))\"/>")
                    + (try self.inlines(inlines, depth: depth + 1)) + "</text:h>"
            case .quote(let children):
                let quote =
                    theme == nil ? .quote : ParagraphContext(style: "Quote", indent: innerIndent(context), place: .box)
                result += try self.blocks(children, context: quote, depth: depth + 1)
            case .alert(let kind, let children):
                var alert = ParagraphContext.alert
                var title = "AlertTitle"
                if let theme {
                    alert = ParagraphContext(
                        style: "Alert" + kind.rawValue.capitalized, indent: innerIndent(context), place: .box)
                    title = alert.style + "Title"
                    var first = alert
                    first.style = title
                    title = style(in: first, edges: .init(after: children.isEmpty ? nil : theme.layout.paragraphGap))
                    alert.edges.before = 0
                }
                result += "<text:p text:style-name=\"\(title)\">\(escape(kind.title))</text:p>"
                result += try self.blocks(children, context: alert, depth: depth + 1)
            case .code(let language, let literal):
                result +=
                    "<text:p text:style-name=\"\(style("Code", in: context))\">\(code(literal.droppingFinalLineEnding, language: language))</text:p>"
            case .math(let tex):
                result += figure(
                    .math(tex: tex, display: true), fallback: tex, as: .mathAsSource, label: "math", context: context)
            case .diagram(let language, let source):
                result += figure(
                    .diagram(language: language, source: source),
                    fallback: source.droppingFinalLineEnding, as: .diagramAsSource, label: language, context: context)
            case .list(let marker, let tight, let items):
                result +=
                    theme == nil
                    ? try list(marker, items, context: context, depth: depth)
                    : try themedList(marker, tight: tight, items, context: context, edges: edges, depth: depth)
            case .table(let alignments, let rows):
                let table = try self.table(alignments, rows, depth: depth)
                // A list item cannot hold a table: each enclosing list ends before it, as
                // LibreOffice does, so it is marked for them. XML text never holds U+0001 or U+0002.
                result += listDepth > 0 ? "\u{1}" + table + "\u{2}" : table
            case .rule:
                result += "<text:p text:style-name=\"\(style("Rule", in: context))\"/>"
            case .html(let literal):
                report(.htmlAsText, "Raw HTML is written as text.")
                result +=
                    "<text:p text:style-name=\"\(style("Code", in: context))\">\(text(literal.droppingFinalLineEnding))</text:p>"
            }
        }
        return result
    }

    private mutating func paragraph(
        _ inlines: [SemanticInline], style: String, lead: String = "", depth: Int
    ) throws -> String {
        "<text:p text:style-name=\"\(style)\">\(lead)" + (try self.inlines(inlines, depth: depth + 1)) + "</text:p>"
    }

    /// The style of a paragraph of the context, with the space around it.
    private mutating func style(in context: ParagraphContext, edges: WordProcessorLayout.Edges) -> String {
        guard let layout = theme?.layout else { return context.style }
        var properties = ""
        if edges.before != nil || edges.after != nil {
            // LibreOffice takes a missing side as 0, so both are written.
            let own = layout.boxes[context.style]
            properties +=
                " fo:margin-top=\"\(points(edges.before ?? own?.before ?? 0))\""
                + " fo:margin-bottom=\"\(points(edges.after ?? own?.after ?? 0))\""
        }
        // The paragraphs of a list take the indent of the list, unless they have a box, which has margins of its own.
        if context.indent > 0, !["ListItem", "TaskItem"].contains(context.style) {
            properties += " fo:margin-left=\"\(points(context.indent))\" fo:text-indent=\"\(points(-context.hanging))\""
        }
        // LibreOffice starts a hanging line at the margin of a box, and the text stands behind its padding.
        let tab = context.isBoxed ? points(layout.boxes[context.style]?.indent ?? 0) : nil
        return like(context.style, properties, tab: tab)
    }

    /// Another style than the context's own, which stands inside the context's box.
    private mutating func style(_ name: String, in context: ParagraphContext, breaksPage: Bool = false) -> String {
        guard theme != nil else { return name }
        let indent = innerIndent(context)
        return like(
            name,
            (indent > 0 ? " fo:margin-left=\"\(points(indent))\" fo:text-indent=\"0pt\"" : "")
                + (breaksPage ? " fo:break-before=\"page\"" : ""))
    }

    /// The indent of what stands inside a paragraph's box.
    private func innerIndent(_ context: ParagraphContext) -> Double {
        context.indent + (theme?.layout.boxes[context.style]?.indent ?? 0)
    }

    private mutating func like(_ parent: String, _ properties: String, tab: String? = nil) -> String {
        guard !properties.isEmpty else { return parent }
        let index = derived.firstIndex { $0 == (parent, properties, tab) } ?? derived.count
        if index == derived.count { derived.append((parent, properties, tab)) }
        return "Like\(index + 1)"
    }

    /// The frame of a paragraph that is only a picture.
    private mutating func picture(_ inlines: [SemanticInline]) -> String? {
        guard inlines.count == 1, case .image(let destination, let title, let alt) = inlines[0] else { return nil }
        let request = ArtifactRequest.image(destination: destination)
        let saved = cursor
        let width = maximumWidth
        maximumWidth = min(width, theme?.layout.figureWidths["Image"] ?? width)
        defer { maximumWidth = width }
        let frame = picture(request, at: cursor.next(request), description: alt, title: title, inline: true)
        // Without a picture the words are written as in any paragraph.
        if frame == nil { cursor = saved }
        return frame
    }

    /// A display formula or diagram: a centered picture, or its source as code.
    private mutating func figure(
        _ request: ArtifactRequest, fallback: String,
        as kind: SemanticDiagnostic.Fallback, label: String, context: ParagraphContext
    ) -> String {
        let occurrence = cursor.next(request)
        var name = "Figure"
        if theme != nil { if case .math = request { name = "DisplayMath" } else { name = "Diagram" } }
        let width = maximumWidth
        maximumWidth = min(width, theme?.layout.figureWidths[name] ?? width)
        defer { maximumWidth = width }
        if let frame = formula(request, at: occurrence, description: label, inline: false)
            ?? picture(request, at: occurrence, description: label, inline: false)
        {
            return "<text:p text:style-name=\"\(style(name, in: context))\">\(frame)</text:p>"
        }
        report(kind, "No rendered \(label) was supplied; its source is written as code.")
        return "<text:p text:style-name=\"\(style("Code", in: context))\">\(text(fallback))</text:p>"
    }

    /// A list with the distances of a theme. Tasks stand in lists of their own, whose items have no marker.
    private mutating func themedList(
        _ marker: SemanticListMarker, tight: Bool, _ items: [SemanticListItem], context: ParagraphContext,
        edges: WordProcessorLayout.Edges, depth: Int
    ) throws -> String {
        guard let layout = theme?.layout else { return "" }
        let place = marker == .bullet ? layout.unorderedList : layout.orderedList
        let hasOwnStyle = ["Normal", "ListItem", "TaskItem"].contains(context.style)
        var result = ""
        var start = 0
        while start < items.count {
            let isTask = items[start].task != nil
            let end = items[start...].firstIndex { ($0.task != nil) != isTask } ?? items.count
            var marker = marker
            if case .ordered(let number, let delimiter) = marker {
                let before = items[..<start].count { $0.task == nil }
                marker = .ordered(start: min(max(number, 1), 99_999) + before, delimiter: delimiter)
            }
            let contexts = (start..<end).map { index in
                var inner = context
                // Words in a box keep its style, so that the box goes on around the list.
                if hasOwnStyle { inner.style = isTask ? "TaskItem" : "ListItem" }
                inner.indent += isTask ? layout.unorderedList.indent : place.indent
                // A box starts where the first line does, so the lines hang to its edge.
                let isBoxed = !hasOwnStyle && place.hanging > 0
                inner.hanging = isBoxed ? inner.indent - context.indent : isTask ? 0 : place.hanging
                inner.isBoxed = isBoxed
                inner.place = .item
                inner.isTight = tight
                inner.edges = layout.edges(
                    ofItem: index, count: items.count, isTask: isTask, isTight: tight, list: place, in: context.place,
                    whole: edges)
                return inner
            }
            result += try list(
                marker, Array(items[start..<end]), context: context, itemContexts: contexts, isTask: isTask,
                depth: depth)
            start = end
        }
        return result
    }

    private mutating func list(
        _ marker: SemanticListMarker, _ items: [SemanticListItem],
        context: ParagraphContext, itemContexts: [ParagraphContext]? = nil, isTask: Bool = false, depth: Int
    ) throws -> String {
        var name: String
        var start = ""
        switch marker {
        case .bullet:
            name = "Bullet"
        case .ordered(let number, let delimiter):
            name = delimiter == .parenthesis ? "NumberParen" : "NumberDot"
            // ODF numbers lists from 1; office suites show at most five digits.
            start = " text:start-value=\"\(min(max(number, 1), 99_999))\""
        }
        if isTask { (name, start) = ("Task", "") } else if itemContexts?.first?.isBoxed == true { name = "Box" + name }
        let opening = "<text:list text:style-name=\"\(name)\">"
        let continuation = "<text:list text:style-name=\"\(name)\" text:continue-numbering=\"true\">"
        var result = opening
        for (index, item) in items.enumerated() {
            result += "<text:list-item\(index == 0 ? start : "")>"
            var blocks = item.blocks
            if let task = item.task {
                let box = SemanticInline.text(task ? "☒ " : "☐ ")
                if case .paragraph(let first)? = blocks.first?.content {
                    blocks[0] = SemanticBlock(.paragraph([box] + first), byteRange: blocks[0].byteRange)
                } else {
                    blocks.insert(SemanticBlock(.paragraph([box])), at: 0)
                }
            }
            listDepth += 1
            defer { listDepth -= 1 }
            let context = itemContexts?[index] ?? context
            var body = try self.blocks(blocks, context: context, depth: depth + 1)
            if theme != nil, let task = item.task, let box = body.range(of: task ? "☒" : "☐") {
                // The box is the item's first character.
                body.replaceSubrange(box, with: span(task ? "CheckedMarker" : "UncheckedMarker", String(body[box])))
            }
            guard !body.isEmpty else {
                result += "<text:p text:style-name=\"\(context.style)\"/></text:list-item>"
                continue
            }
            // The element open in the list: the item, an unnumbered header continuing it after a table, or none.
            var element: String? = "text:list-item"
            for (position, part) in body.split(separator: "\u{1}", omittingEmptySubsequences: false).enumerated() {
                var text = Substring(part)
                if position > 0, let end = part.firstIndex(of: "\u{2}") {
                    if let open = element { result += "</\(open)>" }
                    result += "</text:list>\u{1}\(part[..<end])\u{2}" + continuation
                    element = nil
                    text = part[part.index(after: end)...]
                }
                guard !text.isEmpty else { continue }
                if element == nil {
                    result += "<text:list-header>"
                    element = "text:list-header"
                }
                result += text
            }
            if let open = element { result += "</\(open)>" }
        }
        result = (result + "</text:list>").replacingOccurrences(of: continuation + "</text:list>", with: "")
        // The outermost list writes the tables it ended for.
        return listDepth == 0
            ? result.replacingOccurrences(of: "\u{1}", with: "").replacingOccurrences(of: "\u{2}", with: "") : result
    }

    private mutating func table(_ alignments: [MarkdownTableAlignment], _ rows: [SemanticTableRow], depth: Int)
        throws -> String
    {
        tables += 1
        let columns = max(1, alignments.count)
        var result =
            "<table:table table:name=\"Table\(tables)\" table:style-name=\"Table\">"
            + "<table:table-column table:number-columns-repeated=\"\(columns)\"/>"
        let width = maximumWidth
        maximumWidth =
            theme.map { max(width / Double(columns) - $0.layout.cellPadding, 1) } ?? width / Double(columns) * 0.9
        defer { maximumWidth = width }
        for row in rows {
            if row.isHeader { result += "<table:table-header-rows>" }
            result += "<table:table-row>"
            for column in 0..<columns {
                let alignment = column < alignments.count ? alignments[column] : .none
                let suffix: String
                switch alignment {
                case .center: suffix = "Center"
                case .right: suffix = "Right"
                default: suffix = "Left"
                }
                let cell = column < row.cells.count ? row.cells[column] : []
                var cellStyle = "GridCell"
                var style = (row.isHeader ? "Header" : "Cell") + suffix
                if theme != nil {
                    cellStyle = row.isHeader ? "HeaderCell" : "BodyCell"
                    let direction = alignment == .right ? "end" : alignment == .center ? "center" : "start"
                    style = like(
                        row.isHeader ? "TableHeader" : "TableText",
                        alignment == .none ? "" : " fo:text-align=\"\(direction)\"")
                }
                result +=
                    "<table:table-cell table:style-name=\"\(cellStyle)\" office:value-type=\"string\">"
                    + (try paragraph(cell, style: style, depth: depth))
                    + "</table:table-cell>"
            }
            result += "</table:table-row>"
            if row.isHeader { result += "</table:table-header-rows>" }
        }
        return result + "</table:table>"
    }

    // MARK: Inlines

    private mutating func inlines(_ inlines: [SemanticInline], depth: Int) throws -> String {
        guard depth <= 64 else { throw ODTError.nestingTooDeep }
        var result = ""
        for inline in inlines {
            switch inline {
            case .text(let value):
                result += text(value)
            case .code(let value):
                result += span("InlineCode", text(value))
            case .emphasis(let children):
                result += span(theme == nil ? "Italic" : "Emphasis", try self.inlines(children, depth: depth + 1))
            case .strong(let children):
                result += span(theme == nil ? "Bold" : "Strong", try self.inlines(children, depth: depth + 1))
            case .strikethrough(let children):
                result += span(theme == nil ? "Strike" : "Strikethrough", try self.inlines(children, depth: depth + 1))
            case .link(let destination, let title, let children):
                let label = try self.inlines(children, depth: depth + 1)
                let target =
                    destination.anchorCandidates.first(where: anchors.contains).map { "#" + $0 }
                    ?? destination.externalLink
                if let target {
                    let titleAttribute = title.isEmpty ? "" : " office:title=\"\(escape(title))\""
                    let style =
                        theme == nil
                        ? "" : " text:style-name=\"Hyperlink\" text:visited-style-name=\"Hyperlink\""
                    result +=
                        "<text:a xlink:type=\"simple\" xlink:href=\"\(escape(target))\"\(titleAttribute)\(style)>"
                        + label + "</text:a>"
                } else {
                    report(.linkAsText, "A link to \(destination) is written as text.")
                    result += label + text(" (\(destination))")
                }
            case .image(let destination, let title, let alt):
                let request = ArtifactRequest.image(destination: destination)
                if let frame = picture(
                    request, at: cursor.next(request), description: alt, title: title, inline: true)
                {
                    result += frame
                } else {
                    report(.imageAsText, "No image was supplied for \(destination); its description is written.")
                    result += span(theme == nil ? "Italic" : "Emphasis", text("[\(alt.isEmpty ? destination : alt)]"))
                }
            case .math(let tex):
                let request = ArtifactRequest.math(tex: tex, display: false)
                let occurrence = cursor.next(request)
                if let frame = formula(request, at: occurrence, description: tex, inline: true)
                    ?? picture(request, at: occurrence, description: tex, inline: true)
                {
                    result += frame
                } else {
                    report(.mathAsSource, "No rendered formula was supplied; its TeX is written.")
                    result += span("InlineCode", text("$\(tex)$"))
                }
            case .footnoteReference(let number):
                result += try footnote(number)
            case .softBreak:
                result += " "
            case .lineBreak:
                result += "<text:line-break/>"
            case .html(let literal) where PageMark.isMark(literal):
                break
            case .html(let literal):
                report(.htmlAsText, "Raw HTML is written as text.")
                result += span("InlineCode", text(literal))
            }
        }
        return result
    }

    /// A native note at its first reference; later references cite it.
    private mutating func footnote(_ number: Int) throws -> String {
        guard document.footnote(number) != nil else { return "" }
        // Notes cannot nest: inside one, a reference is its number, and
        // footnotes first referenced there are part of the note.
        if insideNote || writtenFootnotes.contains(number) {
            guard !insideNote, nativeFootnotes.contains(number) else {
                return span(theme == nil ? "Superscript" : "FootnoteReference", "\(number)")
            }
            return "<text:note-ref text:note-class=\"footnote\" text:reference-format=\"text\" "
                + "text:ref-name=\"ftn\(number)\">\(number)</text:note-ref>"
        }
        let blocks = document.noteBlocks(number, written: &writtenFootnotes)
        nativeFootnotes.insert(number)
        let (width, savedInside, savedListDepth) = (maximumWidth, insideNote, listDepth)
        (maximumWidth, insideNote, listDepth) = (textWidth, true, 0)
        defer { (maximumWidth, insideNote, listDepth) = (width, savedInside, savedListDepth) }
        let body = try self.blocks(
            blocks, context: theme == nil ? .body : ParagraphContext(style: "FootnoteText", place: .box), depth: 1)
        return "<text:note text:id=\"ftn\(number)\" text:note-class=\"footnote\">"
            + "<text:note-citation>\(number)</text:note-citation><text:note-body>"
            + (body.isEmpty ? "<text:p text:style-name=\"\(theme == nil ? "Footnote" : "FootnoteText")\"/>" : body)
            + "</text:note-body></text:note>"
    }

    // MARK: Formulas

    /// An embedded formula object for MathML, or nil if no MathML was
    /// supplied. Office suites lay the formula out themselves and keep it
    /// editable; the TeX stays as the MathML annotation and frame description.
    private mutating func formula(
        _ request: ArtifactRequest, at occurrence: ArtifactOccurrence?, description: String, inline: Bool
    ) -> String? {
        guard case .math = request,
            let artifact = artifacts.artifact(for: request, at: occurrence, in: [.mathML]),
            let markup = String(data: artifact.data, encoding: .utf8),
            let start = markup.range(of: "<math"), markup.contains("</math>")
        else { return nil }
        let directory = "Object" + String(formulas.count + 1)
        var math = String(markup[start.lowerBound...])
        if !math.hasPrefix("<math xmlns=") {
            math = "<math xmlns=\"http://www.w3.org/1998/Math/MathML\"" + math.dropFirst("<math".count)
        }
        math = OfficeMathML.complete(math)
        if let look = theme?.mathProperties[inline ? "InlineMath" : "DisplayMath"], !look.isEmpty {
            math = Self.styled(math, look)
        }
        formulas.append((directory, Data((ODF.header + math).utf8)))
        frames += 1
        // No frame size: office suites format the object and size the frame
        // from its layout. A guessed size would be stretched to fit.
        return "<draw:frame draw:style-name=\"\(inline ? "Formula" : "Picture")\" draw:name=\"Formula\(frames)\""
            + " text:anchor-type=\"as-char\" draw:z-index=\"0\"><draw:object xlink:href=\"./\(directory)\""
            + " xlink:type=\"simple\" xlink:show=\"embed\" xlink:actuate=\"onLoad\"/>"
            + "<svg:desc>\(escape(description))</svg:desc></draw:frame>"
    }

    /// MathML whose content, without its annotations, has the attributes of an `mstyle` element.
    private static func styled(_ math: String, _ attributes: String) -> String {
        let element = math.range(of: "<semantics") ?? math.startIndex..<math.startIndex
        guard let open = math.range(of: ">", range: element.upperBound..<math.endIndex),
            let close = ["<annotation", "</semantics>", "</math>"].lazy.compactMap({
                math.range(of: $0, range: open.upperBound..<math.endIndex)
            }).first
        else { return math }
        return math[..<open.upperBound] + "<mstyle\(attributes)>" + math[open.upperBound..<close.lowerBound]
            + "</mstyle>"
            + math[close.lowerBound...]
    }

    // MARK: Pictures

    /// A frame for an artifact, or nil if none in a format ODF can embed was supplied.
    private mutating func picture(
        _ request: ArtifactRequest, at occurrence: ArtifactOccurrence?, description: String, title: String = "",
        inline: Bool
    ) -> String? {
        guard let artifact = artifacts.artifact(for: request, at: occurrence, in: [.png, .jpeg, .svg]) else {
            return nil
        }
        var size = artifact.size
        if size == nil, let pixels = RasterDimensions(artifact.data, format: artifact.format) {
            // 96 pixels per inch, as browsers and office suites assume without metadata.
            size = ArtifactSize(width: Double(pixels.width) * 0.75, height: Double(pixels.height) * 0.75)
        }
        guard let size, size.width > 0, size.height > 0 else { return nil }
        let path: String
        if let existing = picturePaths[artifact.data] {
            path = existing
        } else {
            path = "Pictures/image-" + String(format: "%04d", pictures.count + 1) + "." + artifact.format.fileExtension
            picturePaths[artifact.data] = path
            pictures.append((path, artifact.format, artifact.data))
        }
        let scale = min(1, maximumWidth / size.width)
        let width = size.width * scale
        let height = size.height * scale
        frames += 1
        var style = "Picture"
        var offset = ""
        if inline, let baseline = artifact.baseline {
            // Raise the frame so its baseline sits on the text baseline.
            style = "InlineMath"
            usesInlineMath = true
            offset = " svg:y=\"-\(points(height - baseline * scale))\""
        }
        let titleElement = title.isEmpty ? "" : "<svg:title>\(escape(title))</svg:title>"
        return "<draw:frame draw:style-name=\"\(style)\" draw:name=\"Picture\(frames)\" text:anchor-type=\"as-char\""
            + " svg:width=\"\(points(width))\" svg:height=\"\(points(height))\"\(offset) draw:z-index=\"0\">"
            + "<draw:image xlink:href=\"\(path)\" xlink:type=\"simple\" xlink:show=\"embed\" xlink:actuate=\"onLoad\""
            + " draw:mime-type=\"\(artifact.format.rawValue)\"/>"
            + titleElement + "<svg:desc>\(escape(description))</svg:desc></draw:frame>"
    }

    func automaticStyles() -> String {
        var result =
            "<office:automatic-styles>"
            + "<style:style style:name=\"Picture\" style:family=\"graphic\"><style:graphic-properties"
            + " style:vertical-pos=\"middle\" style:vertical-rel=\"text\" fo:border=\"none\"/></style:style>"
        result +=
            "<style:style style:name=\"Formula\" style:family=\"graphic\"><style:graphic-properties"
            + " style:vertical-pos=\"middle\" style:vertical-rel=\"text\" fo:border=\"none\"/></style:style>"
        if usesInlineMath {
            result +=
                "<style:style style:name=\"InlineMath\" style:family=\"graphic\"><style:graphic-properties"
                + " style:vertical-pos=\"from-top\" style:vertical-rel=\"baseline\" fo:border=\"none\"/></style:style>"
        }
        for (index, style) in derived.enumerated() {
            result +=
                "<style:style style:name=\"Like\(index + 1)\" style:family=\"paragraph\""
                + " style:parent-style-name=\"\(style.parent)\">"
                + Self.paragraphProperties(style.properties, tab: style.tab) + "</style:style>"
        }
        if !contentsLevels.isEmpty {
            result += "<style:style style:name=\"Contents\" style:family=\"section\"><style:section-properties/></style:style>"
        }
        for level in contentsLevels.sorted() {
            // The number at the end of a line stands at the edge of the text.
            result +=
                "<style:style style:name=\"Entry\(level)\" style:family=\"paragraph\" style:parent-style-name=\"TOC\(level)\">"
                + "<style:paragraph-properties><style:tab-stops><style:tab-stop style:position=\"\(points(textWidth))\""
                + " style:type=\"right\" style:leader-style=\"dotted\" style:leader-text=\".\"/></style:tab-stops>"
                + "</style:paragraph-properties></style:style>"
        }
        return result + (theme?.tableStyles ?? "") + pageStarts + "</office:automatic-styles>"
    }

    // MARK: Text

    private func span(_ style: String, _ content: String) -> String {
        "<text:span text:style-name=\"\(style)\">\(content)</text:span>"
    }

    private mutating func code(_ literal: String, language: String?) -> String {
        guard let runs = CodeRun.runs(of: literal, language: language, tokenizer: codeTokenizer) else {
            return text(literal)
        }
        return runs.map { run in
            let content = text(run.text, isContinued: true)
            return run.kind.map { span("Code" + $0.rawValue.capitalized, content) } ?? content
        }.joined()
    }

    /// Escaped text with ODF whitespace elements, so readers keep spaces, tabs and breaks.
    ///
    /// - Parameter isContinued: Whether other text may stand before the value. Readers join a space at its start
    ///   with one before it, so it becomes an element.
    private mutating func text(_ value: String, isContinued: Bool = false) -> String {
        let clean = sanitized(value)
        var result = ""
        var chunk = ""
        var spaces = 0
        func flush() {
            if !chunk.isEmpty {
                result += XMLText.escape(chunk)
                chunk = ""
            }
            if spaces > 0 {
                // A single space between words stays plain text.
                result += spaces == 1 && !(isContinued && result.isEmpty) ? " " : "<text:s text:c=\"\(spaces)\"/>"
                spaces = 0
            }
        }
        for character in clean {
            switch character {
            case " ":
                if !chunk.isEmpty {
                    result += XMLText.escape(chunk)
                    chunk = ""
                }
                spaces += 1
            case "\t":
                flush()
                result += "<text:tab/>"
            case "\n", "\r", "\r\n":
                flush()
                result += "<text:line-break/>"
            default:
                if spaces > 0 { flush() }
                chunk.append(character)
            }
        }
        flush()
        return result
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

    private func points(_ value: Double) -> String {
        String(format: "%.2fpt", locale: Locale(identifier: "en_US_POSIX"), value)
    }
}

private enum ODF {
    static let mediaType = "application/vnd.oasis.opendocument.text"
    static let formulaMediaType = "application/vnd.oasis.opendocument.formula"
    static let header = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>"
    static let namespaces = """
        xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" \
        xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0" \
        xmlns:style="urn:oasis:names:tc:opendocument:xmlns:style:1.0" \
        xmlns:fo="urn:oasis:names:tc:opendocument:xmlns:xsl-fo-compatible:1.0" \
        xmlns:table="urn:oasis:names:tc:opendocument:xmlns:table:1.0" \
        xmlns:meta="urn:oasis:names:tc:opendocument:xmlns:meta:1.0" \
        xmlns:dc="http://purl.org/dc/elements/1.1/" \
        xmlns:draw="urn:oasis:names:tc:opendocument:xmlns:drawing:1.0" \
        xmlns:svg="urn:oasis:names:tc:opendocument:xmlns:svg-compatible:1.0" \
        xmlns:xlink="http://www.w3.org/1999/xlink" office:version="1.4"
        """

    /// LibreOffice shows a link without a style of its own in blue.
    private static func indexLink(_ options: ODTOptions) -> String {
        options.opening?.contents == nil ? "" : "<style:style style:name=\"IndexLink\" style:family=\"text\"/>"
    }

    static func styles(_ options: ODTOptions, parts: ODTPages?) -> String {
        if let theme = options.theme {
            return header + "<office:document-styles \(namespaces)><office:styles>" + theme.styles + indexLink(options)
                + "<text:notes-configuration text:note-class=\"footnote\" style:num-format=\"1\" style:num-suffix=\" \" text:start-value=\"0\""
                + " text:footnotes-position=\"page\" text:start-numbering-at=\"document\" text:default-style-name=\"FootnoteText\""
                + " text:citation-style-name=\"FootnoteReference\" text:citation-body-style-name=\"FootnoteReference\"/>"
                + pages(options, parts: parts)
        }
        let size = options.bodyFontSize
        var xml = header + "<office:document-styles \(namespaces)><office:styles>" + indexLink(options)
        xml += """
            <style:default-style style:family="paragraph"><style:paragraph-properties fo:margin-bottom="0.08in"/>\
            <style:text-properties fo:font-family="Liberation Serif" fo:font-size="\(size)pt"/></style:default-style>\
            <style:style style:name="Body" style:family="paragraph"/>\
            <style:style style:name="Quote" style:family="paragraph" style:parent-style-name="Body">\
            <style:paragraph-properties fo:margin-left="0.3in"/><style:text-properties fo:font-style="italic"/></style:style>\
            <style:style style:name="Alert" style:family="paragraph" style:parent-style-name="Body">\
            <style:paragraph-properties fo:margin-left="0.3in" fo:border-left="2pt solid #4078c0" fo:padding-left="0.1in"/></style:style>\
            <style:style style:name="AlertTitle" style:family="paragraph" style:parent-style-name="Alert">\
            <style:paragraph-properties fo:keep-with-next="always"/><style:text-properties fo:font-weight="bold"/></style:style>\
            <style:style style:name="Code" style:family="paragraph" style:parent-style-name="Body">\
            <style:text-properties fo:font-family="Liberation Mono" fo:font-size="\(max(6, size - 1))pt"/></style:style>\
            <style:style style:name="Figure" style:family="paragraph" style:parent-style-name="Body">\
            <style:paragraph-properties fo:text-align="center"/></style:style>\
            <style:style style:name="Footnote" style:family="paragraph" style:parent-style-name="Body">\
            <style:text-properties fo:font-size="\(max(6, size - 2))pt"/></style:style>\
            <style:style style:name="Rule" style:family="paragraph"><style:paragraph-properties \
            fo:border-bottom="0.5pt solid #888888" fo:padding-bottom="0.08in"/></style:style>\
            <style:style style:name="Bold" style:family="text"><style:text-properties fo:font-weight="bold"/></style:style>\
            <style:style style:name="Italic" style:family="text"><style:text-properties fo:font-style="italic"/></style:style>\
            <style:style style:name="Strike" style:family="text"><style:text-properties \
            style:text-line-through-style="solid"/></style:style>\
            <style:style style:name="Superscript" style:family="text"><style:text-properties \
            style:text-position="super 58%"/></style:style>\
            <style:style style:name="InlineCode" style:family="text"><style:text-properties \
            fo:font-family="Liberation Mono"/></style:style>\
            <style:style style:name="Table" style:family="table"><style:table-properties table:align="margins"/></style:style>\
            <style:style style:name="GridCell" style:family="table-cell"><style:table-cell-properties \
            fo:padding="0.07in" fo:border="0.5pt solid #aaaaaa"/></style:style>
            """
        for level in 1...6 {
            let pointSize = [20, 17, 15, 13, 12, 11][level - 1] + size - 11
            let pageBreak = options.headingPageBreak ? " fo:break-before=\"page\"" : ""
            xml +=
                "<style:style style:name=\"Heading\(level)\" style:family=\"paragraph\" style:parent-style-name=\"Body\""
                + " style:default-outline-level=\"\(level)\"><style:paragraph-properties fo:keep-with-next=\"always\""
                + " fo:margin-top=\"0.16in\"\(pageBreak)/><style:text-properties fo:font-weight=\"bold\""
                + " fo:font-size=\"\(pointSize)pt\"/></style:style>"
        }
        if options.pages?.cover != nil || options.opening != nil {
            xml +=
                "<style:style style:name=\"Title\" style:family=\"paragraph\" style:parent-style-name=\"Body\">"
                + "<style:paragraph-properties fo:margin-bottom=\"12pt\"/><style:text-properties fo:font-weight=\"bold\""
                + " fo:font-size=\"\(size + 17)pt\"/></style:style>"
                + "<style:style style:name=\"Subtitle\" style:family=\"paragraph\" style:parent-style-name=\"Body\">"
                + "<style:text-properties fo:font-size=\"\(size + 3)pt\"/></style:style>"
        }
        if options.opening != nil {
            xml +=
                "<style:style style:name=\"Byline\" style:family=\"paragraph\" style:parent-style-name=\"Body\">"
                + "<style:paragraph-properties fo:margin-bottom=\"18pt\"/><style:text-properties fo:color=\"#666666\"/></style:style>"
                + "<style:style style:name=\"TOCHeading\" style:family=\"paragraph\" style:parent-style-name=\"Body\">"
                + "<style:paragraph-properties fo:keep-with-next=\"always\" fo:margin-top=\"12pt\" fo:margin-bottom=\"6pt\"/>"
                + "<style:text-properties fo:font-weight=\"bold\" fo:font-size=\"\(size + 4)pt\"/></style:style>"
            for level in 1...6 {
                xml +=
                    "<style:style style:name=\"TOC\(level)\" style:family=\"paragraph\" style:parent-style-name=\"Body\">"
                    + "<style:paragraph-properties fo:margin-left=\"\(12 * (level - 1))pt\" fo:margin-bottom=\"3pt\"/>"
                    + (level == 1 ? "<style:text-properties fo:font-weight=\"bold\"/>" : "") + "</style:style>"
            }
        }
        for alignment in ["left", "center", "right"] {
            for header in [false, true] {
                let name = (header ? "Header" : "Cell") + alignment.capitalized
                xml +=
                    "<style:style style:name=\"\(name)\" style:family=\"paragraph\" style:parent-style-name=\"Body\">"
                    + "<style:paragraph-properties fo:text-align=\"\(alignment == "left" ? "start" : alignment == "right" ? "end" : "center")\"/>"
                    + (header ? "<style:text-properties fo:font-weight=\"bold\"/>" : "") + "</style:style>"
            }
        }
        for name in ["Bullet", "NumberDot", "NumberParen"] {
            xml += "<text:list-style style:name=\"\(name)\">"
            for level in 1...10 {
                let element = name == "Bullet" ? "bullet" : "number"
                let marker =
                    name == "Bullet"
                    ? "text:bullet-char=\"•\""
                    : "style:num-format=\"1\" style:num-suffix=\"\(name == "NumberParen" ? ")" : ".")\""
                xml +=
                    "<text:list-level-style-\(element) text:level=\"\(level)\" \(marker)><style:list-level-properties"
                    + " text:space-before=\"\(Double(level) * 0.25)in\" text:min-label-width=\"0.2in\"/>"
                    + "</text:list-level-style-\(element)>"
            }
            xml += "</text:list-style>"
        }
        xml +=
            "<text:notes-configuration text:note-class=\"footnote\" style:num-format=\"1\" text:start-value=\"0\""
            + " text:footnotes-position=\"page\" text:start-numbering-at=\"document\" text:default-style-name=\"Footnote\"/>"
        return xml + pages(options, parts: parts)
    }

    /// The rest of `styles.xml` after the named styles: page layouts and master pages.
    private static func pages(_ options: ODTOptions, parts: ODTPages?) -> String {
        if let pages = options.pages {
            return "</office:styles><office:automatic-styles>\(pages.automaticStyles)</office:automatic-styles>"
                + "<office:master-styles>\(pages.masterStyles)</office:master-styles></office:document-styles>"
        }
        return "</office:styles><office:automatic-styles>" + pageLayout("PageLayout", options) + (parts?.automaticStyles ?? "")
            + "</office:automatic-styles>"
            + "<office:master-styles><style:master-page style:name=\"Standard\" style:page-layout-name=\"PageLayout\"/>"
            + (parts?.masterStyles ?? "") + "</office:master-styles></office:document-styles>"
    }

    private static func pageLayout(
        _ name: String, _ options: ODTOptions, isLandscape: Bool = false, columns: String = ""
    ) -> String {
        let size = options.paper == .letter ? ["8.5in", "11in"] : ["21cm", "29.7cm"]
        let color = options.theme.map { $0.pageProperties.isEmpty ? "" : " " + $0.pageProperties } ?? ""
        return "<style:page-layout style:name=\"\(name)\">"
            + "<style:page-layout-properties fo:page-width=\"\(size[isLandscape ? 1 : 0])\" fo:page-height=\"\(size[isLandscape ? 0 : 1])\""
            + " style:print-orientation=\"\(isLandscape ? "landscape" : "portrait")\" fo:margin=\"1in\"\(color)"
            + (columns.isEmpty ? "/>" : ">\(columns)</style:page-layout-properties>") + "</style:page-layout>"
    }

    /// Pages for the parts of a document that have their own, beside the page of ``ODTOptions/paper``. Nil if the
    /// document has no such parts or the caller supplies the pages.
    static func partPages(_ options: ODTOptions, for document: SemanticDocument) -> ODTPages? {
        guard options.pages == nil, !document.pageParts.isEmpty else { return nil }
        let (width, height) = options.paper == .letter ? (612.0, 792.0) : (595.3, 841.9)
        let columns =
            "<style:columns fo:column-count=\"2\"><style:column style:rel-width=\"1*\" fo:end-indent=\"9pt\"/>"
            + "<style:column style:rel-width=\"1*\" fo:start-indent=\"9pt\"/></style:columns>"
        return ODTPages(
            automaticStyles: pageLayout("LandscapeLayout", options, isLandscape: true)
                + pageLayout("IndexLayout", options, columns: columns),
            masterStyles: ["Landscape", "Index"].map {
                "<style:master-page style:name=\"\($0)Pages\" style:page-layout-name=\"\($0)Layout\"/>"
            }.joined(),
            textMaster: "Standard", columnWidth: width - 144,
            parts: [
                .landscape: .init(master: "LandscapePages", columnWidth: height - 144),
                .index: .init(master: "IndexPages", columnWidth: (width - 144 - 18) / 2),
            ])
    }
}
