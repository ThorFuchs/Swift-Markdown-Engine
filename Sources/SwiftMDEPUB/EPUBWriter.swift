// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftMD
import SwiftMDHTML

/// Why an EPUB could not be written.
public enum EPUBError: Error, Sendable, Hashable {
    /// The title is empty or the language is not a BCP 47 tag.
    case invalidMetadata
    /// The document nests deeper than the writer supports.
    case nestingTooDeep
    /// The package would exceed its size limit.
    case tooLarge
}

/// The publication's metadata.
public struct EPUBMetadata: Sendable, Hashable {
    /// The title.
    public var title: String
    /// The BCP 47 language of the text, such as `en` or `de-CH`.
    public var language: String
    /// A unique, stable identifier, such as `urn:uuid:…`; keep it across editions of the same document.
    public var identifier: String
    /// When the publication was last changed.
    public var modified: Date
    /// The author, if any.
    public var author: String?

    /// Creates metadata.
    public init(title: String, language: String, identifier: String, modified: Date, author: String? = nil) {
        self.title = title
        self.language = language
        self.identifier = identifier
        self.modified = modified
        self.author = author
    }
}

/// A file in the package beside the document, such as a font.
public struct EPUBFile: Sendable, Hashable {
    /// The folder of these files, seen from the style sheet.
    public static let folder = "fonts/"

    /// A unique file name without folders, in ASCII letters, digits, `.`, `-` and `_`.
    public var name: String
    /// The media type, such as `font/otf`.
    public var mediaType: String
    /// The bytes.
    public var data: Data

    /// Creates a file.
    public init(name: String, mediaType: String, data: Data) {
        self.name = name
        self.mediaType = mediaType
        self.data = data
    }
}

/// Settings for EPUB output.
public struct EPUBOptions: Sendable {
    /// Settings for the content document; resource linking is set by the writer.
    public var html: HTMLOptions
    /// Trusted CSS for the content.
    public var stylesheet: String
    /// Whether the Markdown source is added as a linked, non-reading resource.
    public var includesSource: Bool
    /// Files that the ``stylesheet`` names, such as fonts, at ``EPUBFile/folder`` and their name.
    public var files: [EPUBFile]

    /// Creates options.
    public init(
        html: HTMLOptions = HTMLOptions(), stylesheet: String = EPUBWriter.defaultStylesheet,
        includesSource: Bool = false, files: [EPUBFile] = []
    ) {
        self.html = html
        self.stylesheet = stylesheet
        self.includesSource = includesSource
        self.files = files
    }
}

/// Writes a ``SemanticDocument`` as an EPUB 3.3 publication.
///
/// The content is one XHTML document from ``HTMLWriter``, with a navigation
/// document built from the headings. Pictures from the ``ArtifactStore`` are
/// stored in the package; nothing refers to a remote resource. The output is
/// deterministic for the same metadata.
public struct EPUBWriter: Sendable {
    /// A reflowable stylesheet that leaves fonts and colors to the reading system.
    public static let defaultStylesheet = """
        body { line-height: 1.5; }
        h1, h2, h3, h4, h5, h6 { line-height: 1.2; margin-top: 1.4em; page-break-after: avoid; }
        pre { white-space: pre-wrap; overflow-wrap: break-word; padding: 0.6em; border: 1px solid #8888; }
        code { font-family: monospace; }
        blockquote { margin-left: 0; margin-right: 0; padding-left: 1em; border-left: 0.2em solid #8888; }
        table { border-collapse: collapse; } th, td { border: 1px solid #8888; padding: 0.3em 0.6em; }
        img { max-width: 100%; height: auto; }
        figure.diagram, .math.display { margin: 1em 0; text-align: center; }
        .markdown-alert { margin: 1em 0; padding-left: 1em; border-left: 0.25em solid #0969da; }
        .markdown-alert-title { font-weight: bold; }
        .contains-task-list { list-style: none; }
        .missing-image { font-style: italic; }
        img.appearance-dark { display: none; }
        @media (prefers-color-scheme: dark) { img.appearance-light { display: none; } img.appearance-dark { display: inline; } }
        .footnotes { margin-top: 2em; font-size: 0.9em; }
        """

    /// The settings used for every publication.
    public let options: EPUBOptions

    /// Creates a writer.
    public init(options: EPUBOptions = EPUBOptions()) {
        self.options = options
    }

    /// Writes a publication.
    ///
    /// - Parameters:
    ///   - document: The document.
    ///   - metadata: The title, language, identifier and dates.
    ///   - artifacts: Rendered math and diagrams and loaded images.
    /// - Returns: The `.epub` bytes and diagnostics.
    /// - Throws: ``EPUBError``, or `CancellationError` if the task is cancelled.
    public func write(_ document: SemanticDocument, metadata: EPUBMetadata, artifacts: ArtifactStore = .empty) throws
        -> WriterOutput<Data>
    {
        let title = metadata.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, XMLText.isValid(title), XMLText.isValid(metadata.identifier),
            !metadata.identifier.isEmpty, metadata.author.map(XMLText.isValid) ?? true,
            Self.isLanguageTag(metadata.language)
        else { throw EPUBError.invalidMetadata }

        var html = options.html
        html.resourceLinking = .files(prefix: "images/")
        // Reading systems show the navigation document.
        html.opening?.contents = nil
        let body: WriterOutput<HTMLBody>
        do {
            body = try HTMLWriter(options: html).body(document, artifacts: artifacts)
        } catch HTMLError.nestingTooDeep {
            throw EPUBError.nestingTooDeep
        }
        let language = XMLText.escape(metadata.language)
        let escapedTitle = XMLText.escape(title)
        let content =
            Self.header + "<!DOCTYPE html>\n<html xmlns=\"http://www.w3.org/1999/xhtml\""
            + " xmlns:epub=\"http://www.idpf.org/2007/ops\" lang=\"\(language)\" xml:lang=\"\(language)\">\n"
            + "<head>\n<meta charset=\"utf-8\"/>\n<title>\(escapedTitle)</title>\n"
            + "<link rel=\"stylesheet\" type=\"text/css\" href=\"style.css\"/>\n</head>\n<body>\n"
            + body.value.html + "\n</body>\n</html>\n"

        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = TimeZone(identifier: "UTC")
        let modified = formatter.string(from: metadata.modified)
        // Text escaped by the writer can never contain `<math`, so only MathML artifacts can.
        let mathML = content.contains("<math") ? " properties=\"mathml\"" : ""
        var manifest =
            "<item id=\"nav\" href=\"nav.xhtml\" media-type=\"application/xhtml+xml\" properties=\"nav\"/>"
            + "<item id=\"content\" href=\"content.xhtml\" media-type=\"application/xhtml+xml\"\(mathML)/>"
            + "<item id=\"style\" href=\"style.css\" media-type=\"text/css\"/>"
        for (index, resource) in body.value.resources.enumerated() {
            manifest +=
                "<item id=\"image-\(index + 1)\" href=\"images/\(resource.name)\""
                + " media-type=\"\(resource.format.rawValue)\"/>"
        }
        for (index, file) in options.files.enumerated() {
            manifest +=
                "<item id=\"file-\(index + 1)\" href=\"\(XMLText.escape(EPUBFile.folder + file.name))\""
                + " media-type=\"\(XMLText.escape(file.mediaType))\"/>"
        }
        var metadataXML =
            "<dc:identifier id=\"publication-id\">\(XMLText.escape(metadata.identifier))</dc:identifier>"
            + "<dc:title>\(escapedTitle)</dc:title><dc:language>\(language)</dc:language>"
            + (metadata.author.map { "<dc:creator>\(XMLText.escape($0))</dc:creator>" } ?? "")
            + "<meta property=\"dcterms:modified\">\(modified)</meta>"
            + "<meta name=\"generator\" content=\"Swift-MD\"/>"
        if options.includesSource {
            // A linked resource is part of the package but not of the reading order.
            metadataXML += "<link rel=\"alternate\" href=\"source.md\" media-type=\"text/markdown\"/>"
        }
        let package =
            Self.header + "<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\""
            + " unique-identifier=\"publication-id\" xml:lang=\"\(language)\">"
            + "<metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\">\(metadataXML)</metadata>"
            + "<manifest>\(manifest)</manifest><spine><itemref idref=\"content\"/></spine></package>\n"
        let navigation =
            Self.header + "<!DOCTYPE html>\n<html xmlns=\"http://www.w3.org/1999/xhtml\""
            + " xmlns:epub=\"http://www.idpf.org/2007/ops\" lang=\"\(language)\" xml:lang=\"\(language)\">\n"
            + "<head>\n<meta charset=\"utf-8\"/>\n<title>\(escapedTitle)</title>\n</head>\n<body>\n"
            + "<nav epub:type=\"toc\" id=\"toc\">\n<h1>\(escapedTitle)</h1>\n"
            + Self.outline(document.headings, title: escapedTitle) + "\n</nav>\n</body>\n</html>\n"
        let container =
            Self.header
            + "<container version=\"1.0\" xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\"><rootfiles>"
            + "<rootfile full-path=\"EPUB/package.opf\" media-type=\"application/oebps-package+xml\"/>"
            + "</rootfiles></container>\n"

        var entries: [(name: String, data: Data)] = [
            ("mimetype", Data("application/epub+zip".utf8)), ("META-INF/container.xml", Data(container.utf8)),
            ("EPUB/package.opf", Data(package.utf8)), ("EPUB/nav.xhtml", Data(navigation.utf8)),
            ("EPUB/content.xhtml", Data(content.utf8)), ("EPUB/style.css", Data((HTMLWriter.openingStylesheet(for: html.opening) + options.stylesheet).utf8)),
        ]
        entries += body.value.resources.map {
            ("EPUB/images/" + $0.name, $0.format == .svg ? EPUBDrawing.conforming($0.data) : $0.data)
        }
        entries += options.files.map { ("EPUB/" + EPUBFile.folder + $0.name, $0.data) }
        if options.includesSource { entries.append(("EPUB/source.md", Data(document.source.utf8))) }
        let data: Data
        do {
            data = try StoredZIPArchive.encode(entries)
        } catch StoredZIPArchive.Failure.tooLarge {
            throw EPUBError.tooLarge
        }
        return WriterOutput(value: data, diagnostics: body.diagnostics)
    }

    private static let header = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"

    /// The headings as nested lists; a reader needs at least one entry.
    /// Whether a language has the shape of a BCP 47 tag: letters, then subtags of letters and digits.
    private static func isLanguageTag(_ language: String) -> Bool {
        let parts = language.split(separator: "-", omittingEmptySubsequences: false)
        guard let first = parts.first, (2...8).contains(first.count),
            first.unicodeScalars.allSatisfy({ ("a"..."z").contains($0) || ("A"..."Z").contains($0) })
        else { return false }
        return parts.dropFirst().allSatisfy { part in
            (1...8).contains(part.count)
                && part.unicodeScalars.allSatisfy {
                    ("a"..."z").contains($0) || ("A"..."Z").contains($0) || ("0"..."9").contains($0)
                }
        }
    }

    private static func outline(_ headings: [SemanticHeading], title: String) -> String {
        let entries = headings.filter { !$0.anchor.isEmpty }
        guard !entries.isEmpty else { return "<ol><li><a href=\"content.xhtml\">\(title)</a></li></ol>" }
        return SemanticHeading.nestedList(entries) { heading in
            "<a href=\"content.xhtml\(XMLText.escape(String.fragmentLink(heading.anchor)))\">"
                + "\(XMLText.escape(XMLText.sanitize(heading.entryText).text))</a>"
        }
    }
}
