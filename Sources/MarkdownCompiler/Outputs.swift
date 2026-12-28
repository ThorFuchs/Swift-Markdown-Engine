// SPDX-License-Identifier: Apache-2.0
import DocumentStyles
import Foundation
import MarkdownSemantics
import SwiftGFM
import SwiftMD
import SwiftMDDOCX
import SwiftMDEPUB
import SwiftMDHTML
import SwiftMDODT
import SwiftMDText
import SwiftMDTypst

/// A file a build produces, relative to the publication directory.
public struct OutputFile: Sendable, Hashable {
    /// Relative path with `/` separators.
    public let path: String
    /// The bytes.
    public let data: [UInt8]
    /// Creates a file.
    public init(path: String, data: [UInt8]) {
        self.path = path
        self.data = data
    }
}

/// What a writer produced and every diagnostic with original locations.
public struct BuildOutput: Sendable {
    /// The files.
    public let files: [OutputFile]
    /// Build and writer diagnostics.
    public let diagnostics: [EngineDiagnostic]
}

/// The outputs a frozen build can write. New targets are added here.
public enum OutputTarget: String, Sendable, Hashable, CaseIterable {
    /// A standalone XHTML-compatible page with embedded artwork.
    case html
    /// An EPUB 3.3 publication with MathML and the Markdown source as a
    /// linked, non-reading resource.
    case epub
    /// A Typst project: `main.typ`, named assets and `theme.typ` if the request has a theme. With a supplement also
    /// `supplement.typ` and `fonts/`, which the Typst program reads with `--font-path fonts`.
    case typst
    /// A WordprocessingML document with native equations.
    case docx
    /// Plain text.
    case text
    /// The semantic trace.
    case trace
    /// The build manifest.
    case manifest
    /// A PDF typeset from the Typst project by the build's ``PDFRenderer``.
    case pdf
    /// An OpenDocument Text file (ODF 1.4) with MathML formula objects.
    case odt
    /// A complete LaTeX article; formulas stay TeX where every command is
    /// standard LaTeX or amsmath, diagrams and images are written as source.
    case latex
}

extension FrozenBuild {
    /// The resolved artifacts as the Swift-MD writers read them, bound to
    /// each occurrence; see ``ArtifactResolution/artifactStore()``.
    public func artifactStore() -> (store: ArtifactStore, diagnostics: [EngineDiagnostic]) {
        resolution.artifactStore()
    }

    /// Writer codes that mean content was lost or approximated. They block
    /// strict publication.
    static let lossCodes: Set<SemanticDiagnostic.Code> = [.mathApproximated, .mathConversionFailed]
    static let lossFallbacks: Set<SemanticDiagnostic.Fallback> = [.mathAsSource, .diagramAsSource, .imageAsText]

    /// Writer diagnostics mapped from parser offsets to original offsets.
    func engineDiagnostics(_ diagnostics: [SemanticDiagnostic]) -> [EngineDiagnostic] {
        diagnostics.map { diagnostic in
            let loss =
                Self.lossCodes.contains(diagnostic.code)
                || diagnostic.fallback.map { Self.lossFallbacks.contains($0) } ?? false
            return EngineDiagnostic(
                code: diagnostic.fallback.map { "\(diagnostic.code.rawValue):\($0.rawValue)" }
                    ?? diagnostic.code.rawValue,
                severity: loss && policy == .strict ? .error : .warning, message: diagnostic.message,
                span: diagnostic.byteRange.map {
                    snapshot.source.originalRange(ofParserRange: $0.lowerBound..<$0.upperBound)
                })
        }
    }

    /// Document metadata: the front matter's `title`, `subtitle`, `author`,
    /// `language` and `date`, overridden by the request's metadata.
    public var documentMetadata: [String: String] {
        var result = snapshot.frontMatter?.metadata ?? [:]
        for key in ["title", "subtitle", "author", "language", "date"] {
            if let value = metadata[key], !value.isEmpty { result[key] = value }
        }
        return result
    }

    /// The document title: metadata `title`, else the first heading's text,
    /// else `Document`.
    public var title: String {
        documentMetadata["title"] ?? snapshot.semantic.headings.first?.text ?? "Document"
    }

    /// The document language: metadata `language`, else `en`.
    public var language: String { documentMetadata["language"] ?? "en" }

    /// What stands before the text: the title block from the metadata and the table of contents.
    var opening: DocumentOpening? {
        guard titleBlock || contents != nil else { return nil }
        var opening = DocumentOpening(contents: contents)
        if titleBlock {
            let metadata = documentMetadata
            opening.title = metadata["title"]
            opening.subtitle = metadata["subtitle"]
            opening.byline = [metadata["author"], metadata["date"]].compactMap { $0 }.joined(separator: " · ")
        }
        return opening
    }

    /// Writes one target. Writing never parses or renders again.
    public func write(_ target: OutputTarget) throws -> BuildOutput {
        // Office Math is only for Word; no other writer reads it.
        let officeMath = "application/omml+xml"
        let formats = target == .docx ? nil : Set(converters.map(\.to)).subtracting([officeMath])
        let (store, bindingDiagnostics) = resolution.artifactStore(convertingTo: formats)
        let base = diagnostics + bindingDiagnostics + (try supplementDiagnostics(for: target))
        let mode: ThemeMode = parameters.appearance == .dark ? .dark : .light
        switch target {
        case .html:
            let options = HTMLOptions(mathFormats: [.mathML, .svg, .png, .jpeg], codeTokenizer: codeTokenizer, opening: opening)
            let themed = theme.map { [CSSThemeProjector.stylesheet(for: $0, mode: mode)] } ?? []
            // The page is one file, so it carries its fonts.
            let supplemented = [supplement?.text(for: .page(mode)) {
                "data:\($0.mediaType);base64,\($0.data.base64EncodedString())"
            }].compactMap { $0 }
            let page = try HTMLWriter(options: options).page(
                snapshot.semantic, title: title, language: language,
                stylesheet: ([HTMLWriter.defaultStylesheet] + themed + supplemented + stylesheets).joined(separator: "\n"),
                artifacts: store,
                container: .html, date: Date(timeIntervalSince1970: 0))
            return BuildOutput(
                files: [OutputFile(path: "index.html", data: Array(page.value))],
                diagnostics: base + engineDiagnostics(page.diagnostics))
        case .epub:
            let themed = theme.map { [CSSThemeProjector.epubStylesheet(for: $0)] } ?? []
            let supplemented = [supplement?.text(for: .book) { EPUBFile.folder + $0.name }].compactMap { $0 }
            let options = EPUBOptions(
                html: HTMLOptions(mathFormats: [.mathML, .svg, .png, .jpeg], codeTokenizer: codeTokenizer, opening: opening),
                stylesheet: ([EPUBWriter.defaultStylesheet] + themed + supplemented + stylesheets).joined(separator: "\n"),
                includesSource: true,
                files: supplement?.files(for: .book).map { EPUBFile(name: $0.name, mediaType: $0.mediaType, data: $0.data) } ?? [])
            let metadata = EPUBMetadata(
                title: title, language: language,
                identifier: "urn:sha256:\(snapshot.source.sha256)",
                modified: Date(timeIntervalSince1970: 0), author: documentMetadata["author"])
            let epub = try EPUBWriter(options: options).write(snapshot.semantic, metadata: metadata, artifacts: store)
            return BuildOutput(
                files: [OutputFile(path: "document.epub", data: Array(epub.value))],
                diagnostics: base + engineDiagnostics(epub.diagnostics))
        case .typst:
            let typst = try typstProject(store)
            var files = [OutputFile(path: "main.typ", data: Array(typst.main.utf8))]
            files += typst.files.map { OutputFile(path: $0.path, data: $0.data) }
            return BuildOutput(files: files, diagnostics: base + engineDiagnostics(typst.diagnostics))
        case .pdf:
            guard let pdf else { throw PDFRenderingError.unavailable }
            let typst = try typstProject(store)
            let rendering: PDFRendering
            do {
                rendering = try pdf.render(
                    typst.main,
                    Dictionary(typst.files.map { ($0.path, $0.data) }, uniquingKeysWith: { first, _ in first }))
            } catch let error as PDFRenderingError {
                throw error
            } catch {
                throw PDFRenderingError.failed(String(describing: error))
            }
            let warnings = rendering.warnings.map {
                EngineDiagnostic(code: "pdf-warning", severity: .warning, message: $0)
            }
            return BuildOutput(
                files: [OutputFile(path: "document.pdf", data: rendering.pdf)],
                diagnostics: base + engineDiagnostics(typst.diagnostics) + warnings)
        case .docx:
            let options = DOCXOptions(
                paper: pageSetup.paper == .letter ? .letter : .a4, bodyFontSize: pageSetup.bodyFontSize,
                headingPageBreak: pageSetup.headingPageBreak,
                theme: theme.map { DOCXTheme(DOCXThemeProjector.parts(for: $0, mode: mode)) }, opening: opening)
            let docx = try DOCXWriter(options: options, codeTokenizer: codeTokenizer).write(snapshot.semantic, title: title, artifacts: store)
            return BuildOutput(
                files: [OutputFile(path: "document.docx", data: Array(docx.value))],
                diagnostics: base + engineDiagnostics(docx.diagnostics))
        case .odt:
            let options = ODTOptions(
                paper: pageSetup.paper == .letter ? .letter : .a4, bodyFontSize: pageSetup.bodyFontSize,
                headingPageBreak: pageSetup.headingPageBreak,
                theme: theme.map { ODTTheme(ODTThemeProjector.parts(for: $0, mode: mode)) }, opening: opening)
            let odt = try ODTWriter(options: options, codeTokenizer: codeTokenizer).write(snapshot.semantic, title: title, artifacts: store)
            return BuildOutput(
                files: [OutputFile(path: "document.odt", data: Array(odt.value))],
                diagnostics: base + engineDiagnostics(odt.diagnostics))
        case .latex:
            let package = theme.map { LaTeXThemeProjector.package(for: $0) }
            let latex = try LaTeXWriter(elements: package == nil ? .plain : .themed, codeTokenizer: codeTokenizer, opening: opening)
                .write(snapshot.semantic, artifacts: store)
            let article = latex.value.article(
                title: title, paper: pageSetup.paper == .letter ? .letter : .a4,
                preamble: package == nil ? "" : LaTeXThemeProjector.importLines(mode: mode))
            var files = [OutputFile(path: "document.tex", data: Array(article.utf8))]
            if let package { files.append(OutputFile(path: "theme.sty", data: Array(package.source.utf8))) }
            files += latex.value.files.map { OutputFile(path: $0.path, data: Array($0.data)) }
            return BuildOutput(
                files: files,
                diagnostics: base + engineDiagnostics(latex.diagnostics))
        case .text:
            let text = try PlainTextWriter().write(snapshot.semantic)
            return BuildOutput(
                files: [OutputFile(path: "document.txt", data: Array(text.value.utf8))],
                diagnostics: base + engineDiagnostics(text.diagnostics))
        case .trace:
            return BuildOutput(
                files: [OutputFile(path: "trace.txt", data: Array(SemanticTrace.render(snapshot).utf8))],
                diagnostics: base)
        case .manifest:
            return BuildOutput(
                files: [OutputFile(path: "build-manifest.json", data: try manifestJSON(diagnostics: base))],
                diagnostics: base)
        }
    }

    /// Checks that the supplement belongs to the theme, and says what the target leaves out.
    func supplementDiagnostics(for target: OutputTarget) throws -> [EngineDiagnostic] {
        guard let supplement else { return [] }
        guard let theme else {
            throw ThemeSupplementError.themeMismatch(expected: supplement.styleIdentity, found: "")
        }
        try supplement.validate(for: theme)
        let language: ThemeTarget
        switch target {
        case .html, .epub: language = .css
        case .typst, .pdf: language = .typst
        case .docx: language = .docx
        case .odt: language = .odt
        case .latex: language = .latex
        case .text, .trace, .manifest: return []
        }
        return supplement.losses(in: language).map {
            EngineDiagnostic(
                code: "theme-loss:\($0.property.rawValue)", severity: .warning, message: "\($0.role.rawValue): \($0.reason)")
        }
    }

    /// The Typst project: `main.typ` with document metadata set rules, and
    /// its assets, and the theme as the module `theme.typ`.
    func typstProject(_ store: ArtifactStore) throws -> (
        main: String, files: [(path: String, data: [UInt8])], diagnostics: [SemanticDiagnostic]
    ) {
        var writer = TypstWriter(math: typstMath)
        writer.opening = opening
        writer.macroContexts = resolution.mathContexts()
        let typst = try writer.write(snapshot.semantic, artifacts: store)
        var preamble: [String] = []
        let meta = documentMetadata
        var documentFields = ["title: \(Self.typstString(title))"]
        if let author = meta["author"] { documentFields.append("author: \(Self.typstString(author))") }
        preamble.append("#set document(\(documentFields.joined(separator: ", ")))")
        if let language = meta["language"] {
            let parts = language.split(whereSeparator: { $0 == "-" || $0 == "_" })
            if let primary = parts.first, (2...3).contains(primary.count), primary.allSatisfy(\.isLetter) {
                var rule = "#set text(lang: \(Self.typstString(primary.lowercased()))"
                if parts.count > 1, parts[1].count == 2, parts[1].allSatisfy(\.isLetter) {
                    rule += ", region: \(Self.typstString(parts[1].lowercased()))"
                }
                preamble.append(rule + ")")
            }
        }
        var files = typst.value.files.map { (path: $0.path, data: Array($0.data)) }
        if let theme {
            let mode: ThemeMode = parameters.appearance == .dark ? .dark : .light
            let options = TypstThemeOptions(generator: "Swift-Markdown-Engine")
            // The colors Typst gives words of code are made for white paper. A theme with its own replaces this rule.
            if Self.hasDarkCode(theme.mode(mode)) { preamble.append("#set raw(theme: none)") }
            preamble.append(TypstThemeProjector.importLines(path: options.path, mode: mode).trimmingCharacters(in: .newlines))
            files.append((options.path, Array(TypstThemeProjector.module(for: theme, options: options).source.utf8)))
            if let module = supplement?.texts[.typst] {
                let path = "supplement.typ"
                preamble.append(ThemeSupplement.typstImportLines(path: path, mode: mode).trimmingCharacters(in: .newlines))
                files.append((path, Array(module.utf8)))
            }
            files += (supplement?.files ?? []).map { (PDFRenderer.fontFolder + $0.name, Array($0.data)) }
        }
        return (preamble.joined(separator: "\n") + "\n\n" + typst.value.source, files, typst.diagnostics)
    }

    /// Whether code stands on a background too dark for Typst's own colors for words. Black text has a contrast
    /// of 21 to 1 on white; below 13 to 1 Typst's gray comments fall under 3 to 1, and its blue on dark paper too.
    static func hasDarkCode(_ mode: ResolvedThemeMode) -> Bool {
        let background =
            switch mode.style(for: .code).surface {
            case .solid(let color)?: [color]
            case .linear(let first, let last, _)?: [first, last]
            case nil: [mode.paper]
            }
        return background.contains { color in
            ThemeHex.contrast("#000000", color.hex).map { $0 < 13 } ?? false
        }
    }

    /// A Typst string literal.
    static func typstString(_ value: String) -> String {
        var result = "\""
        for character in value {
            switch character {
            case "\\": result += "\\\\"
            case "\"": result += "\\\""
            case "\n": result += "\\n"
            case "\r": result += "\\r"
            case "\t": result += "\\t"
            default: result.append(character)
            }
        }
        return result + "\""
    }

    /// The build manifest: source, profile, providers, bindings and counts.
    public func manifestJSON(diagnostics: [EngineDiagnostic]) throws -> [UInt8] {
        let manifest = BuildManifest(
            sourceSHA256: snapshot.source.sha256, sourceBytes: snapshot.source.bytes.count,
            byteOrderMark: snapshot.source.hasByteOrderMark, lineEndings: snapshot.source.lineEndings.rawValue,
            profile: snapshot.profileIdentity, semanticOptions: snapshot.options.identity,
            parseIdentity: snapshot.parseIdentity, policy: policy.rawValue,
            parameters: [
                "width": parameters.width.map { "\($0)" } ?? "auto", "scale": "\(parameters.scale)",
                "theme": parameters.themeIdentity, "fonts": parameters.fontsDigest,
                "appearance": parameters.appearance.rawValue,
            ].merging(supplement.map { ["supplement": $0.digest] } ?? [:]) { first, _ in first },
            providers: providers.map {
                .init(name: $0.name, version: $0.version, testDouble: $0.isTestDouble)
            },
            mathContextProvider: mathContextProvider.map {
                .init(name: $0.name, version: $0.version, testDouble: $0.isTestDouble)
            },
            occurrences: snapshot.occurrences.filter(\.kind.isRich).map { occurrence in
                let key = plan.keys[occurrence.id]
                let status: String
                switch key.flatMap({ results[$0] }) {
                case .success(let artifact)?:
                    if case .degraded = artifact.fidelity { status = "degraded" } else { status = "rendered" }
                case .failure(let failure)?: status = failure.category
                case nil: status = "unplanned"
                }
                return .init(
                    id: occurrence.id.description, kind: occurrence.kind.name,
                    span: occurrence.span.map { [$0.lowerBound, $0.upperBound] }, key: key?.description ?? "none",
                    status: status)
            },
            pdfRenderer: pdf.map { .init(name: $0.name, version: $0.version, testDouble: false) },
            frontMatter: snapshot.frontMatter.map { [$0.span.lowerBound, $0.span.upperBound] },
            renderJobs: plan.entries.count,
            counters: Dictionary(uniqueKeysWithValues: counters.map { ($0.key.rawValue, $0.value) }),
            diagnostics: diagnostics.map(\.description), metadata: metadata)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return Array(try encoder.encode(manifest)) + [0x0A]
    }
}

struct BuildManifest: Codable {
    struct Provider: Codable {
        let name: String
        let version: String
        let testDouble: Bool
    }
    struct Binding: Codable {
        let id: String
        let kind: String
        let span: [Int]?
        let key: String
        let status: String
    }
    let sourceSHA256: String
    let sourceBytes: Int
    let byteOrderMark: Bool
    let lineEndings: String
    let profile: String
    let semanticOptions: String
    let parseIdentity: String
    let policy: String
    let parameters: [String: String]
    let providers: [Provider]
    let mathContextProvider: Provider?
    let occurrences: [Binding]
    let pdfRenderer: Provider?
    let frontMatter: [Int]?
    let renderJobs: Int
    let counters: [String: Int]
    let diagnostics: [String]
    let metadata: [String: String]
}
