// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftGFM
import SwiftMD

/// Why Typst source could not be written.
public enum TypstError: Error, Sendable, Hashable {
    /// The document nests deeper than the writer supports.
    case nestingTooDeep
}

/// Typst source for a document and the files it reads.
public struct TypstDocument: Sendable {
    /// The document body. It calls the functions defined in ``prelude``.
    public let body: String
    /// Pictures the body reads, by path relative to the main file.
    public let files: [(path: String, data: Data)]
    /// The document's headings; each anchor is the heading's Typst label.
    public let headings: [SemanticHeading]
    /// Trusted host rules that ``source`` puts before ``prelude``, such as a
    /// math font; empty when the writer was given none.
    public let preamble: String

    /// The functions the body calls: `md-alert`, `md-task` and `md-image`.
    ///
    /// `md-alert` and `md-task` look up the Typst state `document-styles`,
    /// which the theme module of DocumentStyles fills. Without a theme they
    /// use the values written here. A host may also define the functions
    /// itself instead.
    public static let prelude = """
        #let md-alert-colors = (
          note: rgb("#0969da"), tip: rgb("#1a7f37"), important: rgb("#8250df"),
          warning: rgb("#9a6700"), caution: rgb("#d1242f"),
        )
        #let md-style(element) = state("document-styles", (:)).get().at(element, default: (:))
        #let md-alert(kind, title, body) = context {
          let color = md-alert-colors.at(kind, default: gray)
          let style = (block: (:), title: (:), text: (:)) + md-style("alert-" + kind)
          let look = (width: 100%, inset: (left: 10pt, y: 4pt), stroke: (left: 2pt + color)) + style.block
          block(..look)[#set text(..style.text); #text(..((weight: "bold", fill: color) + style.title), title)#parbreak()#body]
        }
        #let md-task(checked) = context {
          let style = (paint: text.fill, size: 0.75em, fill: none) + md-style(if checked { "task-checked" } else { "task-unchecked" })
          let mark = 0.9pt + style.paint
          box(width: style.size, height: style.size, fill: style.fill, stroke: 0.6pt + style.paint, baseline: (style.size - 0.65em) / 2, if checked {
            place(line(start: (15%, 55%), end: (40%, 80%), stroke: mark))
            place(line(start: (40%, 80%), end: (85%, 20%), stroke: mark))
          })
        }
        #let md-image(path, width, alt) = if width == auto { image(path, alt: alt) } else {
          layout(size => image(path, width: calc.min(width, size.width), alt: alt))
        }

        """

    /// The preamble, the prelude and the body: a complete main file.
    public var source: String {
        (preamble.isEmpty ? "" : preamble + "\n") + Self.prelude + "\n" + body
    }
}

/// Writes a ``SemanticDocument`` as Typst markup.
///
/// Text is escaped, so Markdown can never produce Typst code; code, HTML and
/// fallbacks are string literals. Headings are labelled with their anchors,
/// footnotes are native Typst footnotes, and alerts and task boxes call the
/// functions in ``TypstDocument/prelude``. Formulas use the trusted
/// ``MathRenderer`` when one is given, then a rendered artifact, then their
/// TeX as code. Diagrams and images are pictures from an ``ArtifactStore``.
/// Every fallback is reported in ``WriterOutput/diagnostics``.
public struct TypstWriter: Sendable {
    /// Converts TeX to Typst math, without the `$` delimiters.
    ///
    /// This is trusted application code: its result is inserted as Typst
    /// source. When it throws, the formula falls back to an artifact or code.
    public typealias MathConverter = @Sendable (_ tex: String, _ display: Bool) throws -> String

    /// Translates one formula to Typst math, such as with Swift-Math-Engine's
    /// `TypstMathEngine`.
    ///
    /// This is trusted application code: its ``TypstMath/body`` is inserted
    /// as Typst source. Formulas are requested in the order they appear in
    /// the Typst output, footnotes included. When it throws, the formula falls
    /// back to an artifact or code and the error is reported.
    public typealias MathRenderer = @Sendable (TypstMathRequest) throws -> TypstMath

    private let math: MathRenderer?
    private let macros: [String: String]
    private let preamble: String

    /// Whether to mark where each top-level block and each footnote starts
    /// and ends, for a host that locates them on the pages, such as to
    /// highlight the block being read aloud. Off by default.
    ///
    /// Marks are invisible `metadata` elements that do not change the
    /// layout: `#metadata((block: N, edge: "start"))<md-block>` before block
    /// `N` of ``SemanticDocument/blocks`` and `edge: "end"` after it, and
    /// `(footnote: K, edge: …)` with the label `md-footnote` inside the note
    /// of footnote `K`. Ask Typst for the positions of these two labels.
    public var marksBlocks = false

    /// The title block and the table of contents before the text. The lines of the title block look up
    /// `document-title`, `document-subtitle` and `document-byline` in the Typst state of the theme. The contents
    /// are Typst's own `outline`.
    public var opening: DocumentOpening?

    /// The macros in effect at a formula in source order, for a host that knows them, such as a compiler.
    ///
    /// Typst has a footnote at its first reference, but its text may stand after definitions that follow
    /// the reference. At a formula listed here these macros come before those of the formulas written
    /// earlier; the other formulas see only the latter.
    public var macroContexts: [ArtifactOccurrence: [String: String]] = [:]

    /// How a ``PagePart`` starts: with `#page` and its arguments, or with `page-landscape` and `page-index` of a page
    /// style's module, which the host imports. Such a document must not stand in a block or box.
    public var pageParts = PagePartCommands.plain

    /// Creates a writer with a simple converter.
    ///
    /// - Parameter mathConverter: Converts TeX to native Typst math.
    public init(mathConverter: MathConverter? = nil) {
        if let mathConverter {
            self.math = { request in TypstMath(body: try mathConverter(request.tex, request.display)) }
        } else {
            self.math = nil
        }
        self.macros = [:]
        self.preamble = ""
    }

    /// Creates a writer with a math renderer, document macros and a preamble.
    ///
    /// - Parameters:
    ///   - math: Translates formulas to native Typst math.
    ///   - macros: The macros the first formula sees. Each ``TypstMath/macros``
    ///     result replaces them for the formulas after it.
    ///   - preamble: Trusted Typst rules put before ``TypstDocument/prelude``,
    ///     such as `TypstFontPreset.ibmPlex.preamble` from Swift-Math-Engine.
    public init(math: MathRenderer?, macros: [String: String] = [:], preamble: String? = nil) {
        self.math = math
        self.macros = macros
        self.preamble = preamble ?? ""
    }

    /// Writes a document.
    ///
    /// - Parameters:
    ///   - document: The document.
    ///   - artifacts: Rendered math and diagrams and loaded images.
    /// - Returns: The Typst source and diagnostics.
    /// - Throws: ``TypstError``, or `CancellationError` if the task is cancelled.
    public func write(_ document: SemanticDocument, artifacts: ArtifactStore = .empty) throws
        -> WriterOutput<TypstDocument>
    {
        var renderer = TypstRenderer(
            document: document, artifacts: artifacts, math: math, macros: macros, macroContexts: macroContexts,
            marksBlocks: marksBlocks, hasContents: opening?.contents != nil)
        let body = try renderer.runs(pageParts)
        let parts = [opening.map { renderer.opening($0) } ?? "", body].filter { !$0.isEmpty }
        let value = TypstDocument(
            body: parts.isEmpty ? "" : parts.joined(separator: "\n\n") + "\n", files: renderer.files,
            headings: document.headings, preamble: preamble)
        return WriterOutput(value: value, diagnostics: document.diagnostics + renderer.diagnostics)
    }
}

private struct TypstRenderer {
    let document: SemanticDocument
    let artifacts: ArtifactStore
    let math: TypstWriter.MathRenderer?
    let marksBlocks: Bool
    /// The macros the next formula sees.
    private var macros: [String: String]
    /// The macros in effect at single formulas in source order.
    private let macroContexts: [ArtifactOccurrence: [String: String]]
    private(set) var diagnostics: [SemanticDiagnostic] = []
    private(set) var files: [(path: String, data: Data)] = []
    private var filePaths: [Data: String] = [:]
    private var writtenFootnotes: Set<Int> = []
    /// Footnotes written as notes of their own, rather than inside another.
    private var nativeFootnotes: Set<Int> = []
    private var insideNote = false
    /// Whether the document has a table of contents.
    private let hasContents: Bool
    private var isInListedHeading = false
    private let anchors: Set<String>
    /// The block being written, for diagnostics.
    private var range: MarkdownByteRange?
    private var cursor = ArtifactCursor()

    init(
        document: SemanticDocument, artifacts: ArtifactStore, math: TypstWriter.MathRenderer?,
        macros: [String: String], macroContexts: [ArtifactOccurrence: [String: String]], marksBlocks: Bool,
        hasContents: Bool
    ) {
        self.hasContents = hasContents
        self.marksBlocks = marksBlocks
        self.document = document
        self.artifacts = artifacts
        self.math = math
        self.macros = macros
        self.macroContexts = macroContexts
        anchors = Set(document.headings.map(\.anchor))
    }

    // MARK: Opening

    mutating func opening(_ opening: DocumentOpening) -> String {
        var parts: [String] = []
        let looks: [DocumentOpening.Line: (text: String, below: String)] = [
            .title: ("size: 2em, weight: \"bold\"", "1em"), .subtitle: ("size: 1.25em", "1em"), .byline: (":", "2em"),
        ]
        let lines = opening.lines
        if !lines.isEmpty {
            parts.append(
                """
                #let md-title-line(element, look, below, body) = context {
                  let style = (block: (:), text: (:), par: (:), align: start) + md-style(element)
                  block(..((width: 100%, below: below) + style.block), {
                    set text(..(look + style.text))
                    set par(..style.par)
                    align(style.align, body)
                  })
                }
                """)
        }
        for (line, text) in lines {
            let look = looks[line] ?? (":", "1em")
            parts.append(
                "#md-title-line(\"document-\(line.rawValue)\", (\(look.text)), \(look.below), \(literal(text)))")
        }
        if let contents = opening.contents, !contents.headings(of: document).isEmpty {
            let title = contents.title.isEmpty ? "none" : literal(contents.title)
            // Typst repeats the content of a heading in its entry. The state tells the footnotes there to stay out.
            parts.append(
                """
                #{
                  state("md-outline", false).update(true)
                  outline(title: \(title), depth: \(contents.depth))
                  state("md-outline", false).update(false)
                }
                """)
        }
        return parts.joined(separator: "\n\n")
    }

    // MARK: Pages

    /// The document's blocks, with a function around each part that has pages of its own.
    mutating func runs(_ commands: PagePartCommands) throws -> String {
        try document.pageRuns.map { run in
            let body = try blocks(Array(document.blocks[run.blocks]), depth: 0, offset: run.blocks.lowerBound)
            guard let kind = run.kind else { return body }
            let function =
                switch (commands, kind) {
                case (.plain, .landscape): "page(flipped: true)"
                case (.plain, .index): "page(columns: 2)"
                case (.pageStyle(let level), _):
                    "page-\(kind.rawValue)" + (document.starts(run, withHeadingOf: level) ? "(chapter: true)" : "")
                }
            return "#\(function)[\n\(body)\n]"
        }.joined(separator: "\n\n")
    }

    // MARK: Blocks

    /// - Parameter offset: The position of the first block in the document.
    mutating func blocks(_ blocks: [SemanticBlock], depth: Int, offset: Int = 0) throws -> String {
        guard depth <= 64 else { throw TypstError.nestingTooDeep }
        var parts: [String] = []
        let outer = cursor.block
        defer { cursor.restore(outer) }
        for (index, block) in zip(offset..., blocks) where !block.isPageMark {
            try Task.checkCancellation()
            let marked = marksBlocks && depth == 0 && !insideNote
            if marked { parts.append(Self.mark("block", index, edge: "start")) }
            defer { if marked { parts.append(Self.mark("block", index, edge: "end")) } }
            if let blockRange = block.byteRange { range = blockRange }
            cursor.enter(block)
            switch block.content {
            case .paragraph(let inlines):
                parts.append(try self.inlines(inlines, depth: depth + 1))
            case .heading(let level, let anchor, let inlines):
                let level = level.clampedHeadingLevel
                isInListedHeading = hasContents && !insideNote
                let content = try self.inlines(inlines, depth: depth + 1)
                isInListedHeading = false
                if anchor.isEmpty {
                    parts.append(String(repeating: "=", count: level) + " " + content)
                } else if anchor.utf8.allSatisfy(isPlainLabelByte) {
                    parts.append(String(repeating: "=", count: level) + " " + content + " <\(anchor)>")
                } else {
                    parts.append("#heading(level: \(level))[\(content)] #label(\(literal(anchor)))")
                }
            case .quote(let children):
                parts.append("#quote(block: true)[\n\(try self.blocks(children, depth: depth + 1))\n]")
            case .alert(let kind, let children):
                parts.append(
                    "#md-alert(\(literal(kind.rawValue)), \(literal(kind.title)))[\n"
                        + (try self.blocks(children, depth: depth + 1)) + "\n]")
            case .code(let language, let literal):
                let lang = language.map { ", lang: \(self.literal($0))" } ?? ""
                parts.append("#raw(\(self.literal(literal.droppingFinalLineEnding)), block: true\(lang))")
            case .math(let tex):
                let occurrence = cursor.next(.math(tex: tex, display: true))
                if let math = convert(tex, display: true, at: occurrence) {
                    if let tag = math.tag {
                        parts.append("#math.equation(block: true, numbering: _ => \(literal(tag)), $ \(math.body) $)")
                    } else {
                        parts.append("$ \(math.body) $")
                    }
                } else {
                    parts.append(
                        figure(
                            .math(tex: tex, display: true), at: occurrence, fallback: tex, as: .mathAsSource,
                            label: "math"))
                }
            case .diagram(let language, let source):
                let request = ArtifactRequest.diagram(language: language, source: source)
                parts.append(
                    figure(
                        request, at: cursor.next(request), fallback: source.droppingFinalLineEnding,
                        as: .diagramAsSource, label: language))
            case .list(let marker, let tight, let items):
                parts.append(try list(marker, tight: tight, items, depth: depth))
            case .table(let alignments, let rows):
                parts.append(try table(alignments, rows, depth: depth))
            case .rule:
                parts.append("#line(length: 100%)")
            case .html(let literal):
                report(.htmlAsText, "Raw HTML is written as code.")
                parts.append("#raw(\(self.literal(literal.droppingFinalLineEnding)), block: true)")
            }
        }
        return parts.joined(separator: "\n\n")
    }

    /// An invisible mark that a host can locate on the pages.
    private static func mark(_ kind: String, _ number: Int, edge: String) -> String {
        "#metadata((\(kind): \(number), edge: \"\(edge)\"))<md-\(kind)>"
    }

    /// A display formula or diagram: a picture in a figure of kind
    /// `md-math` or `md-diagram`, unnumbered and outside the outline, so a
    /// theme can style it with `show figure.where(kind: …)`; or its source
    /// as code.
    private mutating func figure(
        _ request: ArtifactRequest, at occurrence: ArtifactOccurrence?, fallback: String,
        as kind: SemanticDiagnostic.Fallback, label: String
    ) -> String {
        if let picture = picture(request, at: occurrence, alt: label) {
            let figureKind = if case .math = request { "md-math" } else { "md-diagram" }
            return "#figure(kind: \"\(figureKind)\", supplement: none, numbering: none, outlined: false, \(picture))"
        }
        report(kind, "No rendered \(label) was supplied; its source is written as code.")
        return "#raw(\(literal(fallback)), block: true)"
    }

    private mutating func list(_ marker: SemanticListMarker, tight: Bool, _ items: [SemanticListItem], depth: Int)
        throws -> String
    {
        var head: String
        switch marker {
        case .bullet:
            head = "#list(tight: \(tight)"
        case .ordered(let start, let delimiter):
            head = "#enum(start: \(start), numbering: \"\(delimiter == .parenthesis ? "1)" : "1.")\", tight: \(tight)"
        }
        for item in items {
            var body = try blocks(item.blocks, depth: depth + 1)
            if let task = item.task {
                body = "#md-task(\(task)) " + body
            }
            head += ",\n  [\(body)]"
        }
        return head + ",\n)"
    }

    private mutating func table(_ alignments: [MarkdownTableAlignment], _ rows: [SemanticTableRow], depth: Int)
        throws -> String
    {
        let columns = max(1, alignments.count)
        let align = alignments.map { alignment -> String in
            switch alignment {
            case .center: "center"
            case .right: "right"
            default: "left"
            }
        }
        var result =
            "#table(\n  columns: \(columns),\n  align: (\(align.joined(separator: ", "))\(align.count == 1 ? "," : "")),"
        for row in rows {
            var cells: [String] = []
            for column in 0..<columns {
                let cell = column < row.cells.count ? row.cells[column] : []
                cells.append("[\(try inlines(cell, depth: depth + 1))]")
            }
            let joined = cells.joined(separator: ", ")
            result += row.isHeader ? "\n  table.header(\(joined))," : "\n  \(joined),"
        }
        return result + "\n)"
    }

    // MARK: Inlines

    private mutating func inlines(_ inlines: [SemanticInline], depth: Int) throws -> String {
        guard depth <= 64 else { throw TypstError.nestingTooDeep }
        var result = ""
        for inline in inlines {
            switch inline {
            case .text(let value):
                result += text(value)
            case .code(let value):
                result += "#raw(\(literal(value)));"
            case .emphasis(let children):
                result += "#emph[\(try self.inlines(children, depth: depth + 1))];"
            case .strong(let children):
                result += "#strong[\(try self.inlines(children, depth: depth + 1))];"
            case .strikethrough(let children):
                result += "#strike[\(try self.inlines(children, depth: depth + 1))];"
            case .link(let destination, _, let children):
                let label = try self.inlines(children, depth: depth + 1)
                if let target = destination.anchorCandidates.first(where: anchors.contains) {
                    result += "#link(label(\(literal(target))))[\(label)];"
                    continue
                } else if let url = destination.externalLink {
                    result += "#link(\(literal(url)))[\(label)];"
                    continue
                }
                report(.linkAsText, "A link to \(destination) is written as text.")
                result += label + text(" (\(destination))")
            case .image(let destination, _, let alt):
                let request = ArtifactRequest.image(destination: destination)
                if let picture = picture(request, at: cursor.next(request), alt: alt) {
                    result += "#box(\(picture));"
                } else {
                    report(.imageAsText, "No image was supplied for \(destination); its description is written.")
                    result += "#emph[\(text("[\(alt.isEmpty ? destination : alt)]"))];"
                }
            case .math(let tex):
                let request = ArtifactRequest.math(tex: tex, display: false)
                let occurrence = cursor.next(request)
                if let math = convert(tex, display: false, at: occurrence) {
                    if let tag = math.tag {
                        diagnostics.append(
                            SemanticDiagnostic(
                                code: .mathApproximated,
                                message: "The tag \(tag) of an inline formula was left out.", byteRange: range))
                    }
                    result += "$\(math.body)$"
                } else if let picture = picture(request, at: occurrence, alt: tex) {
                    let baseline = artifacts.artifact(for: request, at: occurrence, in: Self.formats)?.baseline
                    result += "#box(" + (baseline.map { "baseline: \(points($0)), " } ?? "") + picture + ");"
                } else {
                    report(.mathAsSource, "No rendered formula was supplied; its TeX is written.")
                    result += "#raw(\(literal("$\(tex)$")));"
                }
            case .footnoteReference(let number):
                result += try footnote(number, depth: depth)
            case .softBreak:
                result += " "
            case .lineBreak:
                result += "#linebreak();"
            case .html(let literal) where PageMark.isMark(literal):
                break
            case .html(let literal):
                report(.htmlAsText, "Raw HTML is written as code.")
                result += "#raw(\(self.literal(literal)));"
            }
        }
        return result
    }

    /// A native footnote at its first reference; later references cite it.
    private mutating func footnote(_ number: Int, depth: Int) throws -> String {
        guard document.footnote(number) != nil else { return "" }
        // Notes cannot nest: inside one, a reference is its number, and
        // footnotes first referenced there are part of the note.
        if insideNote || writtenFootnotes.contains(number) {
            return !insideNote && nativeFootnotes.contains(number)
                ? isInListedHeading
                    ? "#context if not state(\"md-outline\", false).get() { footnote(<md:footnote-\(number)>) };"
                    : "#footnote(<md:footnote-\(number)>);"
                : "#super[\(number)];"
        }
        let blocks = document.noteBlocks(number, written: &writtenFootnotes)
        nativeFootnotes.insert(number)
        let (savedRange, savedInside) = (range, insideNote)
        insideNote = true
        defer { (range, insideNote) = (savedRange, savedInside) }
        let content = try self.blocks(blocks, depth: 1)
        // Inside a note the marks stay on the note's first and last line: a
        // paragraph break would move the note's text below its number.
        let note =
            marksBlocks
            ? Self.mark("footnote", number, edge: "start") + "#[" + content + "]"
                + Self.mark("footnote", number, edge: "end")
            : content
        let footnote = "#footnote[\(note)]<md:footnote-\(number)>"
        return isInListedHeading ? "#context if not state(\"md-outline\", false).get() [\(footnote)];" : footnote
    }

    /// Typst math from the host, threading macros from formula to formula.
    private mutating func convert(_ tex: String, display: Bool, at occurrence: ArtifactOccurrence?) -> TypstMath? {
        guard let math else { return nil }
        let context = occurrence.flatMap { macroContexts[$0] } ?? [:]
        let macros = self.macros.merging(context) { _, inSource in inSource }
        let result: TypstMath
        do {
            result = try math(TypstMathRequest(tex: tex, display: display, macros: macros))
        } catch {
            diagnostics.append(
                SemanticDiagnostic(
                    code: .mathConversionFailed,
                    message: "The formula could not be translated to Typst math: \(describe(error))",
                    byteRange: range))
            return nil
        }
        if let next = result.macros { self.macros = next }
        if !result.isExact {
            let notes = result.notes.isEmpty ? "" : ": " + result.notes.joined(separator: "; ")
            diagnostics.append(
                SemanticDiagnostic(
                    code: .mathApproximated, message: "The formula is approximated in Typst math\(notes)",
                    byteRange: range))
        }
        return result
    }

    // MARK: Pictures

    private static let formats: [Artifact.Format] = [.svg, .pdf, .png, .jpeg]

    /// An `md-image` call for an artifact, or nil if none in a format Typst reads was supplied.
    private mutating func picture(_ request: ArtifactRequest, at occurrence: ArtifactOccurrence?, alt: String)
        -> String?
    {
        guard let artifact = artifacts.artifact(for: request, at: occurrence, in: Self.formats) else { return nil }
        var size = artifact.size
        if size == nil, let pixels = RasterDimensions(artifact.data, format: artifact.format) {
            // 96 pixels per inch, as browsers assume without metadata.
            size = ArtifactSize(width: Double(pixels.width) * 0.75, height: Double(pixels.height) * 0.75)
        }
        let path: String
        if let existing = filePaths[artifact.data] {
            path = existing
        } else {
            path = "assets/image-" + String(format: "%04d", files.count + 1) + "." + artifact.format.fileExtension
            filePaths[artifact.data] = path
            files.append((path, artifact.data))
        }
        // Without a size Typst reads the picture's own, fitted to the line.
        let width = size.flatMap { $0.width > 0 ? points($0.width) : nil } ?? "auto"
        return "md-image(\(literal(path)), \(width), \(literal(alt)))"
    }

    // MARK: Text

    /// Markup text with every character that could start Typst syntax escaped.
    private mutating func text(_ value: String) -> String {
        let characters = Array(sanitized(value).unicodeScalars)
        var result = ""
        for (index, scalar) in characters.enumerated() {
            let next = index + 1 < characters.count ? characters[index + 1] : nil
            let nextIsSpace = next.map { $0 == " " || $0 == "\t" } ?? true
            let escape: Bool
            switch scalar {
            case "\\", "*", "_", "`", "$", "#", "[", "]", "<", ">", "@", "~", "'", "\"":
                escape = true
            case "-":
                // Dashes, soft hyphens, minus signs and list markers.
                escape = index == 0 || nextIsSpace || next == "-" || next == "?" || next.map(isDigit) == true
            case "+", "=":
                escape = index == 0 || nextIsSpace || next == "="
            case "/":
                // Comments and term lists.
                escape = index == 0 || nextIsSpace || next == "/" || next == "*"
            case ".":
                // Ellipses and enumeration markers.
                escape = next == "." || (index > 0 && isDigit(characters[index - 1]) && nextIsSpace)
            case ":":
                // Automatic links.
                escape = next == "/"
            default:
                escape = false
            }
            if escape { result += "\\" }
            switch scalar {
            case "\n", "\r", "\t": result += " "
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result
    }

    /// A Typst string literal.
    private mutating func literal(_ value: String) -> String {
        var result = "\""
        for scalar in sanitized(value).unicodeScalars {
            switch scalar {
            case "\\": result += "\\\\"
            case "\"": result += "\\\""
            case "\n": result += "\\n"
            case "\r": result += "\\r"
            case "\t": result += "\\t"
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result + "\""
    }

    private mutating func sanitized(_ value: String) -> String {
        let (clean, replaced) = XMLText.sanitize(value)
        if replaced {
            diagnostics.append(
                SemanticDiagnostic(
                    code: .invalidCharacter,
                    message: "A control character was replaced.", byteRange: range))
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

/// A readable description of an error from a host function.
private func describe(_ error: any Error) -> String {
    if let error = error as? any LocalizedError, let description = error.errorDescription {
        return description
    }
    return String(describing: error)
}

/// Whether a byte may appear in `<label>` markup; other anchors use `label("…")`.
private func isPlainLabelByte(_ byte: UInt8) -> Bool {
    (0x61...0x7a).contains(byte) || (0x30...0x39).contains(byte) || byte == 0x2d || byte == 0x5f
}

private func isDigit(_ scalar: Unicode.Scalar) -> Bool {
    ("0"..."9").contains(scalar)
}
