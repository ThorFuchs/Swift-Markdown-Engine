// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftGFM
import SwiftMD

/// Why HTML could not be written.
public enum HTMLError: Error, Sendable, Hashable {
    /// The document nests deeper than the writer supports.
    case nestingTooDeep
    /// The output would exceed its size limit.
    case tooLarge
}

/// What happens to raw HTML in the Markdown source.
public enum HTMLRawPolicy: Sendable, Hashable {
    /// Raw HTML is shown as code.
    case escape
    /// Raw HTML is left out.
    case omit
    /// Raw HTML is passed through a host filter, such as an HTML sanitizer,
    /// and its result is inserted as markup.
    case filter(HTMLRawFilter)
}

/// A host function that turns untrusted raw HTML into markup that is safe to insert.
///
/// Swift-MD calls it once for each raw HTML block and each inline HTML tag, so
/// a filter sees single tags such as `<kbd>` and `</kbd>` and must not balance
/// them. Its result is inserted as HTML without further checks: the filter is
/// the trust boundary. Return nil to leave the raw HTML out. For XHTML output,
/// such as EPUB, the result must be well-formed XML.
public struct HTMLRawFilter: Sendable, Hashable {
    /// Where the raw HTML stands.
    public enum Placement: Sendable, Hashable {
        /// A raw HTML block.
        case block
        /// Raw inline HTML, usually one tag.
        case inline
    }

    /// A name that identifies the filter's behavior. Filters with the same
    /// identifier are equal.
    public let identifier: String
    /// The filter function.
    public let transform: @Sendable (_ html: String, _ placement: Placement) -> String?

    /// Creates a filter.
    public init(
        identifier: String,
        transform: @escaping @Sendable (_ html: String, _ placement: Placement) -> String?
    ) {
        self.identifier = identifier
        self.transform = transform
    }

    public static func == (lhs: Self, rhs: Self) -> Bool { lhs.identifier == rhs.identifier }
    public func hash(into hasher: inout Hasher) { hasher.combine(identifier) }
}

/// How pictures are referenced from the HTML.
public enum HTMLResourceLinking: Sendable, Hashable {
    /// Pictures are `data:` URLs inside the HTML.
    case embedded
    /// Pictures are files, referenced by a path or URL that starts with a prefix, such as `assets/`.
    case files(prefix: String)
}

/// Settings for HTML output.
public struct HTMLOptions: Sendable {
    /// Turns code into highlighted HTML for the inside of a `<code>` element.
    ///
    /// This is trusted application code: its result is inserted as HTML. Return
    /// nil to write the code as plain text.
    public typealias CodeHighlighter = @Sendable (_ code: String, _ language: String?) -> String?

    /// What happens to raw HTML.
    public var rawHTML: HTMLRawPolicy
    /// How pictures are referenced.
    public var resourceLinking: HTMLResourceLinking
    /// The formula formats to use, most preferred first.
    ///
    /// MathML artifacts are trusted application output and are inserted as markup.
    public var mathFormats: [Artifact.Format]
    /// Highlights fenced code.
    public var codeHighlighter: CodeHighlighter?
    /// Marks the words of fenced code with `<span class="code-keyword">` and so on, the classes of a Swift-Styles
    /// theme. ``codeHighlighter`` comes first.
    public var codeTokenizer: CodeTokenizer?
    /// The title block and the table of contents before the text. The elements have the classes of a Swift-Styles
    /// theme: `document-title`, `document-subtitle`, `document-byline` and `contents`.
    public var opening: DocumentOpening?

    /// Creates options.
    public init(
        rawHTML: HTMLRawPolicy = .escape, resourceLinking: HTMLResourceLinking = .files(prefix: "assets/"),
        mathFormats: [Artifact.Format] = [.svg, .mathML, .png, .jpeg],
        codeHighlighter: CodeHighlighter? = nil, codeTokenizer: CodeTokenizer? = nil,
        opening: DocumentOpening? = nil
    ) {
        self.rawHTML = rawHTML
        self.resourceLinking = resourceLinking
        self.mathFormats = mathFormats
        self.codeHighlighter = codeHighlighter
        self.codeTokenizer = codeTokenizer
        self.opening = opening
    }
}

/// A picture the HTML refers to as a file.
public struct HTMLResource: Sendable, Hashable {
    /// The file name, such as `image-0001.svg`, after the linking prefix.
    public let name: String
    /// The picture format.
    public let format: Artifact.Format
    /// The picture bytes.
    public let data: Data
}

/// The HTML of one top-level block, for views that show blocks one by one.
public struct HTMLBlock: Sendable, Hashable {
    /// The block's HTML. It is empty for a comment that marks a ``PagePart``.
    public let html: String
    /// The block's UTF-8 byte range in ``SemanticDocument/source``.
    public let byteRange: MarkdownByteRange?
}

/// A document's HTML body, block by block.
public struct HTMLBody: Sendable {
    /// The title block and the table of contents, or an empty string without ``HTMLOptions/opening``.
    public let opening: String
    /// The top-level blocks in document order.
    public let blocks: [HTMLBlock]
    /// The footnotes section, or an empty string when there are no footnotes.
    public let footnotes: String
    /// The pictures referenced as files; empty with ``HTMLResourceLinking/embedded``.
    public let resources: [HTMLResource]
    /// The runs of blocks with and without pages of their own.
    let runs: [SemanticDocument.PageRun]

    /// The opening and the blocks, followed by the footnotes. The blocks of a ``PagePart`` stand in a `section` with
    /// the class `page-landscape` or `page-index`, the names that page styles from Swift-Styles use too.
    public var html: String {
        let text = runs.map { run in
            let content = blocks[run.blocks].map(\.html).filter { !$0.isEmpty }.joined(separator: "\n")
            return run.kind.map { "<section class=\"page-\($0.rawValue)\">\n\(content)\n</section>" } ?? content
        }
        return (opening.isEmpty ? "" : opening + "\n") + text.joined(separator: "\n") + (footnotes.isEmpty ? "" : "\n" + footnotes)
    }
}

/// Writes a ``SemanticDocument`` as HTML that is also well-formed XHTML.
///
/// Text is escaped and raw HTML is shown as code or left out, so the output
/// contains no markup from the source. Headings carry their anchors as IDs,
/// footnotes are linked notes at the end, and alerts use GitHub's class names.
/// Math, diagrams and images come from an ``ArtifactStore``. Missing artifacts
/// fall back to text and are reported in ``WriterOutput/diagnostics``. Only
/// `http`, `https` and `mailto` links and `#anchor` links to a heading are active.
public struct HTMLWriter: Sendable {
    /// The settings used for every document.
    public let options: HTMLOptions

    /// Creates a writer.
    public init(options: HTMLOptions = HTMLOptions()) {
        self.options = options
    }

    /// Writes a document's body.
    ///
    /// - Throws: ``HTMLError``, or `CancellationError` if the task is cancelled.
    public func body(_ document: SemanticDocument, artifacts: ArtifactStore = .empty) throws
        -> WriterOutput<HTMLBody>
    {
        var renderer = HTMLRenderer(document: document, artifacts: artifacts, options: options)
        let opening = options.opening.map { renderer.opening($0) } ?? ""
        var blocks: [HTMLBlock] = []
        for block in document.blocks {
            blocks.append(
                HTMLBlock(
                    html: try renderer.blocks([block], depth: 0, tight: false),
                    byteRange: block.byteRange))
        }
        let footnotes = try renderer.footnoteSection()
        let body = HTMLBody(
            opening: opening, blocks: blocks, footnotes: footnotes, resources: renderer.resources, runs: document.pageRuns)
        return WriterOutput(value: body, diagnostics: document.diagnostics + renderer.diagnostics)
    }
}

private struct HTMLRenderer {
    let document: SemanticDocument
    let artifacts: ArtifactStore
    let options: HTMLOptions
    private(set) var diagnostics: [SemanticDiagnostic] = []
    private(set) var resources: [HTMLResource] = []
    private var resourceNames: [Data: String] = [:]
    private var referenceCounts: [Int: Int] = [:]
    private let anchors: Set<String>
    private var range: MarkdownByteRange?
    private var cursor = ArtifactCursor()

    init(document: SemanticDocument, artifacts: ArtifactStore, options: HTMLOptions) {
        self.document = document
        self.artifacts = artifacts
        self.options = options
        anchors = Set(document.headings.map(\.anchor))
    }

    // MARK: Opening

    mutating func opening(_ opening: DocumentOpening) -> String {
        var parts = opening.lines.map { "<p class=\"document-\($0.line.rawValue)\">\(escape($0.text))</p>" }
        if let contents = opening.contents {
            let headings = contents.headings(of: document)
            if !headings.isEmpty {
                let title = contents.title.isEmpty ? "" : "<p class=\"contents-title\">\(escape(contents.title))</p>\n"
                let list = SemanticHeading.nestedList(headings) { heading in
                    // The class stands on the link, so that the style of an entry doesn't reach those inside it.
                    "<a class=\"\(heading.level <= 1 ? "contents-chapter" : "contents-entry")\""
                        + " href=\"\(XMLText.escape(String.fragmentLink(heading.anchor)))\">"
                        + "\(XMLText.escape(XMLText.sanitize(heading.entryText).text))</a>"
                }
                parts.append("<nav class=\"contents\">\n\(title)\(list)\n</nav>")
            }
        }
        return parts.joined(separator: "\n")
    }

    // MARK: Blocks

    /// Blocks; in a tight list item, paragraphs are written without `<p>`.
    mutating func blocks(_ blocks: [SemanticBlock], depth: Int, tight: Bool) throws -> String {
        guard depth <= 64 else { throw HTMLError.nestingTooDeep }
        var parts: [String] = []
        let outer = cursor.block
        defer { cursor.restore(outer) }
        for block in blocks where !block.isPageMark {
            try Task.checkCancellation()
            if let blockRange = block.byteRange { range = blockRange }
            cursor.enter(block)
            switch block.content {
            case .paragraph(let inlines):
                let content = try self.inlines(inlines, depth: depth + 1)
                parts.append(tight ? content : "<p>\(content)</p>")
            case .heading(let level, let anchor, let inlines):
                let level = level.clampedHeadingLevel
                let id = anchor.isEmpty ? "" : " id=\"\(escape(anchor))\""
                parts.append("<h\(level)\(id)>\(try self.inlines(inlines, depth: depth + 1))</h\(level)>")
            case .quote(let children):
                parts.append(
                    "<blockquote>\n\(try self.blocks(children, depth: depth + 1, tight: false))\n</blockquote>")
            case .alert(let kind, let children):
                let name = escape(kind.rawValue)
                parts.append(
                    "<div class=\"markdown-alert markdown-alert-\(name)\">\n"
                        + "<p class=\"markdown-alert-title\">\(escape(kind.title))</p>\n"
                        + (try self.blocks(children, depth: depth + 1, tight: false)) + "\n</div>")
            case .code(let language, let literal):
                parts.append(code(literal, language: language))
            case .math(let tex):
                if let math = formula(tex, display: true) {
                    parts.append("<div class=\"math display\">\(math)</div>")
                } else {
                    report(.mathAsSource, "No rendered formula was supplied; its TeX is written.")
                    parts.append("<pre class=\"math\"><code>\(escape(tex))</code></pre>")
                }
            case .diagram(let language, let source):
                let request = ArtifactRequest.diagram(language: language, source: source)
                if let picture = picture(
                    request, at: cursor.next(request), formats: [.svg, .png, .jpeg], alt: language,
                    className: "diagram")
                {
                    parts.append("<figure class=\"diagram\">\(picture)</figure>")
                } else {
                    report(.diagramAsSource, "No rendered \(language) was supplied; its source is written as code.")
                    parts.append(code(source, language: language))
                }
            case .list(let marker, let tight, let items):
                parts.append(try list(marker, tight: tight, items, depth: depth))
            case .table(let alignments, let rows):
                parts.append(try table(alignments, rows, depth: depth))
            case .rule:
                parts.append("<hr/>")
            case .html(let literal):
                if let html = rawHTML(literal.droppingFinalLineEnding, block: true) { parts.append(html) }
            }
        }
        return parts.joined(separator: "\n")
    }

    private mutating func code(_ literal: String, language: String?) -> String {
        let code = literal.droppingFinalLineEnding
        let className = language.map { " class=\"language-\(escape($0))\"" } ?? ""
        let content = options.codeHighlighter?(code, language) ?? marked(code, language: language) ?? escape(code)
        return "<pre><code\(className)>\(content)</code></pre>"
    }

    private mutating func marked(_ code: String, language: String?) -> String? {
        CodeRun.runs(of: code, language: language, tokenizer: options.codeTokenizer)?.map { run in
            let text = escape(run.text)
            return run.kind.map { "<span class=\"code-\($0.rawValue)\">\(text)</span>" } ?? text
        }.joined()
    }

    private mutating func list(_ marker: SemanticListMarker, tight: Bool, _ items: [SemanticListItem], depth: Int)
        throws -> String
    {
        let tag: String
        var start = ""
        switch marker {
        case .bullet:
            tag = "ul"
        case .ordered(let number, _):
            tag = "ol"
            if number != 1 { start = " start=\"\(number)\"" }
        }
        let isTaskList = items.contains { $0.task != nil }
        var result = "<\(tag)\(start)\(isTaskList ? " class=\"contains-task-list\"" : "")>"
        for item in items {
            var content = try blocks(item.blocks, depth: depth + 1, tight: tight)
            var attributes = ""
            if let task = item.task {
                attributes = " class=\"task-list-item\""
                let box =
                    "<input type=\"checkbox\" class=\"task-list-item-checkbox\" disabled=\"disabled\""
                    + (task ? " checked=\"checked\"" : "") + "/> "
                if content.hasPrefix("<p>") {
                    content = "<p>" + box + content.dropFirst(3)
                } else {
                    content = box + content
                }
            }
            // As cmark writes them: loose items and items with several blocks on their own lines.
            let wrapped = !content.isEmpty && (!tight || content.contains("\n"))
            result += "\n<li\(attributes)>" + (wrapped ? "\n\(content)\n" : content) + "</li>"
        }
        return result + "\n</\(tag)>"
    }

    private mutating func table(_ alignments: [MarkdownTableAlignment], _ rows: [SemanticTableRow], depth: Int)
        throws -> String
    {
        let columns = max(1, alignments.count)
        var result = "<table>"
        var inBody = false
        for row in rows {
            if row.isHeader {
                result += "\n<thead>"
            } else if !inBody {
                inBody = true
                result += "\n<tbody>"
            }
            result += "\n<tr>"
            for column in 0..<columns {
                let alignment = column < alignments.count ? alignments[column] : .none
                let style: String
                switch alignment {
                case .left: style = " style=\"text-align: left\""
                case .center: style = " style=\"text-align: center\""
                case .right: style = " style=\"text-align: right\""
                default: style = ""
                }
                let tag = row.isHeader ? "th" : "td"
                let cell = column < row.cells.count ? row.cells[column] : []
                result += "<\(tag)\(style)>\(try inlines(cell, depth: depth + 1))</\(tag)>"
            }
            result += "</tr>"
            if row.isHeader { result += "\n</thead>" }
        }
        return result + (inBody ? "\n</tbody>" : "") + "\n</table>"
    }

    // MARK: Inlines

    private mutating func inlines(_ inlines: [SemanticInline], depth: Int) throws -> String {
        guard depth <= 64 else { throw HTMLError.nestingTooDeep }
        var result = ""
        for inline in inlines {
            switch inline {
            case .text(let value):
                result += escape(value)
            case .code(let value):
                result += "<code>\(escape(value))</code>"
            case .emphasis(let children):
                result += "<em>\(try self.inlines(children, depth: depth + 1))</em>"
            case .strong(let children):
                result += "<strong>\(try self.inlines(children, depth: depth + 1))</strong>"
            case .strikethrough(let children):
                result += "<del>\(try self.inlines(children, depth: depth + 1))</del>"
            case .link(let destination, let title, let children):
                let label = try self.inlines(children, depth: depth + 1)
                let titleAttribute = title.isEmpty ? "" : " title=\"\(escape(title))\""
                if let target = destination.anchorCandidates.first(where: anchors.contains) {
                    result += "<a href=\"\(escape(String.fragmentLink(target)))\"\(titleAttribute)>\(label)</a>"
                    continue
                } else if let url = destination.externalLink {
                    result += "<a href=\"\(escape(url))\"\(titleAttribute)>\(label)</a>"
                    continue
                }
                report(.linkAsText, "A link to \(destination) is written as text.")
                result += label + escape(" (\(destination))")
            case .image(let destination, let title, let alt):
                let request = ArtifactRequest.image(destination: destination)
                if let picture = picture(
                    request, at: cursor.next(request), formats: [.svg, .png, .jpeg], alt: alt, title: title,
                    className: nil)
                {
                    result += picture
                } else {
                    report(.imageAsText, "No image was supplied for \(destination); its description is written.")
                    result += "<span class=\"missing-image\">[\(escape(alt.isEmpty ? destination : alt))]</span>"
                }
            case .math(let tex):
                if let math = formula(tex, display: false) {
                    result += "<span class=\"math inline\">\(math)</span>"
                } else {
                    report(.mathAsSource, "No rendered formula was supplied; its TeX is written.")
                    result += "<code class=\"math\">$\(escape(tex))$</code>"
                }
            case .footnoteReference(let number):
                let count = referenceCounts[number, default: 0] + 1
                referenceCounts[number] = count
                let id = count == 1 ? "fnref:\(number)" : "fnref:\(number):\(count)"
                result += "<sup class=\"footnote-ref\"><a href=\"#fn:\(number)\" id=\"\(id)\">\(number)</a></sup>"
            case .softBreak:
                result += "\n"
            case .lineBreak:
                result += "<br/>\n"
            case .html(let literal) where PageMark.isMark(literal):
                break
            case .html(let literal):
                result += rawHTML(literal, block: false) ?? ""
            }
        }
        return result
    }

    /// The footnotes, each with links back to its references.
    mutating func footnoteSection() throws -> String {
        // Footnotes may reference other footnotes, so render every body before counting backlinks.
        let referenced = document.referencedFootnotes.compactMap(document.footnote)
        guard !referenced.isEmpty else { return "" }
        var contents: [Int: String] = [:]
        for footnote in referenced {
            contents[footnote.number] = try blocks(footnote.blocks, depth: 1, tight: false)
        }
        var result = "<section class=\"footnotes\">\n<ol>"
        for footnote in referenced {
            let count = referenceCounts[footnote.number] ?? 1
            let backlinks = (1...count).map { index in
                let id = index == 1 ? "fnref:\(footnote.number)" : "fnref:\(footnote.number):\(index)"
                return "<a href=\"#\(id)\" class=\"footnote-backref\">↩\(index == 1 ? "" : "<sup>\(index)</sup>")</a>"
            }.joined(separator: " ")
            var content = contents[footnote.number] ?? ""
            if content.hasSuffix("</p>") {
                content = content.dropLast(4) + " " + backlinks + "</p>"
            } else {
                content += "\n<p>\(backlinks)</p>"
            }
            result += "\n<li id=\"fn:\(footnote.number)\" value=\"\(footnote.number)\">\n\(content)\n</li>"
        }
        return result + "\n</ol>\n</section>"
    }

    // MARK: Pictures

    private mutating func formula(_ tex: String, display: Bool) -> String? {
        let request = ArtifactRequest.math(tex: tex, display: display)
        let occurrence = cursor.next(request)
        guard let artifact = artifacts.artifact(for: request, at: occurrence, in: options.mathFormats) else {
            return nil
        }
        if artifact.format == .mathML {
            // Trusted application output; it must still be text XML can carry.
            let markup = String(decoding: artifact.data, as: UTF8.self)
            return XMLText.isValid(markup) ? markup : nil
        }
        return picture(request, at: occurrence, formats: [artifact.format], alt: tex, className: "math")
    }

    /// An `<img>` for an artifact, or nil if none in the given formats was supplied.
    ///
    /// When the store also holds a dark variant, both are written: the light
    /// one with class `appearance-light` and the dark one with class
    /// `appearance-dark`. The page's stylesheet shows one of them.
    private mutating func picture(
        _ request: ArtifactRequest, at occurrence: ArtifactOccurrence?, formats: [Artifact.Format], alt: String,
        title: String = "", className: String?
    ) -> String? {
        guard let artifact = artifacts.artifact(for: request, at: occurrence, in: formats), artifact.format != .mathML
        else {
            return nil
        }
        guard let dark = artifacts.artifact(for: request, at: occurrence, in: formats, appearance: .dark),
            dark.format != .mathML
        else {
            return image(artifact, alt: alt, title: title, classes: className.map { [$0] } ?? [])
        }
        let base = className.map { [$0] } ?? []
        return image(artifact, alt: alt, title: title, classes: base + ["appearance-light"])
            + image(dark, alt: alt, title: title, classes: base + ["appearance-dark"])
    }

    private mutating func image(_ artifact: Artifact, alt: String, title: String, classes: [String]) -> String {
        let source: String
        switch options.resourceLinking {
        case .embedded:
            source = "data:\(artifact.format.rawValue);base64,\(artifact.data.base64EncodedString())"
        case .files(let prefix):
            let name: String
            if let existing = resourceNames[artifact.data] {
                name = existing
            } else {
                name = "image-" + String(format: "%04d", resources.count + 1) + "." + artifact.format.fileExtension
                resourceNames[artifact.data] = name
                resources.append(HTMLResource(name: name, format: artifact.format, data: artifact.data))
            }
            source = prefix + name
        }
        var style: [String] = []
        if let size = artifact.size, size.width > 0 { style.append("width: \(points(size.width))") }
        if let baseline = artifact.baseline { style.append("vertical-align: -\(points(baseline))") }
        return "<img src=\"\(escape(source))\" alt=\"\(escape(alt))\""
            + (title.isEmpty ? "" : " title=\"\(escape(title))\"")
            + (classes.isEmpty ? "" : " class=\"\(classes.joined(separator: " "))\"")
            + (style.isEmpty ? "" : " style=\"\(style.joined(separator: "; "))\"") + "/>"
    }

    // MARK: Text

    private mutating func rawHTML(_ literal: String, block: Bool) -> String? {
        switch options.rawHTML {
        case .escape:
            report(.htmlAsText, "Raw HTML is written as code.")
            return block
                ? "<pre class=\"html\"><code>\(escape(literal))</code></pre>" : "<code>\(escape(literal))</code>"
        case .omit:
            report(.htmlOmitted, "Raw HTML is left out.")
            return nil
        case .filter(let filter):
            let (clean, _) = XMLText.sanitize(literal)
            guard let html = filter.transform(clean, block ? .block : .inline) else {
                report(.htmlOmitted, "Raw HTML is left out.")
                return nil
            }
            return html
        }
    }

    private mutating func escape(_ value: String) -> String {
        let (clean, replaced) = XMLText.sanitize(value)
        if replaced {
            diagnostics.append(
                SemanticDiagnostic(
                    code: .invalidCharacter,
                    message: "A character XML cannot contain was replaced.", byteRange: range))
        }
        return XMLText.escape(clean)
    }

    private mutating func report(_ fallback: SemanticDiagnostic.Fallback, _ message: String) {
        diagnostics.append(.fallback(fallback, message, byteRange: range))
    }

    private func points(_ value: Double) -> String {
        String(format: "%.2fpt", locale: Locale(identifier: "en_US_POSIX"), value)
    }
}
