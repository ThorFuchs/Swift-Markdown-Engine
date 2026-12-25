// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftMD

/// The file a standalone page is written as.
public enum HTMLContainer: Sendable, Hashable {
    /// One HTML file with pictures as `data:` URLs.
    case html
    /// A Safari web archive: a binary property list with the page and its pictures.
    case webArchive
    /// MHTML (RFC 2557): a `multipart/related` message with the page and its pictures.
    case mhtml
    /// WARC 1.1: resource records for the page and its pictures.
    ///
    /// The records describe a generated page, not a capture of a website.
    case warc
}

extension HTMLWriter {
    /// The location archives give the page; pictures are under `assets/`.
    ///
    /// The `.invalid` domain can never resolve, so nothing is fetched from it.
    public static let archiveOrigin = "https://document.invalid/"

    /// A small reading stylesheet for standalone pages.
    public static let defaultStylesheet = """
        :root { color-scheme: light dark; }
        body { font: 16px/1.6 -apple-system, "Segoe UI", Helvetica, Arial, sans-serif; max-width: 46em; \
        margin: 2em auto; padding: 0 1em; }
        h1, h2, h3, h4, h5, h6 { line-height: 1.25; margin: 1.5em 0 0.5em; }
        pre { overflow-x: auto; padding: 0.8em; border-radius: 6px; background: rgba(127, 127, 127, 0.12); }
        code { font: 0.9em ui-monospace, Menlo, Consolas, monospace; }
        blockquote { margin: 1em 0; padding: 0 1em; border-left: 0.25em solid rgba(127, 127, 127, 0.4); }
        table { border-collapse: collapse; } th, td { border: 1px solid rgba(127, 127, 127, 0.4); padding: 0.3em 0.7em; }
        img { max-width: 100%; height: auto; }
        figure.diagram, .math.display { margin: 1em 0; text-align: center; overflow-x: auto; }
        .markdown-alert { margin: 1em 0; padding: 0.2em 1em; border-left: 0.25em solid #0969da; }
        .markdown-alert-title { font-weight: 600; color: #0969da; }
        .markdown-alert-tip { border-color: #1a7f37; } .markdown-alert-tip .markdown-alert-title { color: #1a7f37; }
        .markdown-alert-important { border-color: #8250df; } \
        .markdown-alert-important .markdown-alert-title { color: #8250df; }
        .markdown-alert-warning { border-color: #9a6700; } .markdown-alert-warning .markdown-alert-title { color: #9a6700; }
        .markdown-alert-caution { border-color: #d1242f; } .markdown-alert-caution .markdown-alert-title { color: #d1242f; }
        .contains-task-list { list-style: none; padding-left: 1.2em; }
        .missing-image { font-style: italic; }
        img.appearance-dark { display: none; }
        @media (prefers-color-scheme: dark) { img.appearance-light { display: none; } img.appearance-dark { display: inline; } }
        .footnotes { margin-top: 2em; border-top: 1px solid rgba(127, 127, 127, 0.4); font-size: 0.9em; }
        """

    /// Rules for the opening of a document, which come before a page's own style sheet.
    package static func openingStylesheet(for opening: DocumentOpening?) -> String {
        guard opening != nil else { return "" }
        return """
            .document-title { font-size: 2.5em; font-weight: 700; line-height: 1.2; margin: 0 0 0.3em; }
            .document-subtitle { font-size: 1.25em; line-height: 1.3; margin: 0 0 0.6em; }
            .document-byline { opacity: 0.75; margin: 0 0 2em; }
            .contents { margin: 0 0 2em; }
            .contents-title { font-size: 1.4em; font-weight: 700; margin: 0 0 0.5em; }
            .contents ol { list-style: none; margin: 0; padding: 0; }
            .contents ol ol { padding-left: 1.2em; }
            .contents a { color: inherit; text-decoration: none; }
            .contents a.contents-chapter { font-weight: 700; }

            """
    }

    /// Pages for the parts of a document that have their own when it is printed. A page style comes after them.
    private static func partStylesheet(for document: SemanticDocument) -> String {
        guard !document.pageParts.isEmpty else { return "" }
        return """
            @page page-landscape { size: landscape; }
            @media print {
              .page-landscape { page: page-landscape; break-before: page; break-after: page; }
              .page-index { page: page-index; break-before: page; break-after: page; column-count: 2; column-fill: auto; }
            }

            """
    }

    /// Writes a standalone page.
    ///
    /// - Parameters:
    ///   - document: The document.
    ///   - title: The page title.
    ///   - language: The BCP 47 language of the document, such as `en` or `de`.
    ///   - stylesheet: Trusted CSS for the page.
    ///   - artifacts: Rendered math and diagrams and loaded images.
    ///   - container: The file format.
    ///   - date: The record date of a WARC file.
    /// - Returns: The file's bytes and diagnostics.
    /// - Throws: ``HTMLError``, or `CancellationError` if the task is cancelled.
    public func page(
        _ document: SemanticDocument, title: String, language: String = "en",
        stylesheet: String = defaultStylesheet, artifacts: ArtifactStore = .empty,
        container: HTMLContainer = .html, date: Date = Date()
    ) throws -> WriterOutput<Data> {
        var options = options
        options.resourceLinking = container == .html ? .embedded : .files(prefix: Self.archiveOrigin + "assets/")
        let body = try HTMLWriter(options: options).body(document, artifacts: artifacts)
        let (cleanTitle, titleReplaced) = XMLText.sanitize(title)
        let (cleanLanguage, languageReplaced) = XMLText.sanitize(language)
        var diagnostics = body.diagnostics
        if titleReplaced || languageReplaced {
            diagnostics.append(
                SemanticDiagnostic(
                    code: .invalidCharacter,
                    message: "A character XML cannot contain was replaced.", byteRange: nil))
        }
        let lang = XMLText.escape(cleanLanguage)
        // `</` would end the style element early; CSS never needs it.
        let css = (Self.openingStylesheet(for: options.opening) + Self.partStylesheet(for: document) + stylesheet).replacingOccurrences(of: "</", with: "<\\/")
        let html =
            "<!DOCTYPE html>\n<html xmlns=\"http://www.w3.org/1999/xhtml\" lang=\"\(lang)\" xml:lang=\"\(lang)\">\n"
            + "<head>\n<meta charset=\"utf-8\"/>\n<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\"/>\n"
            + "<meta name=\"generator\" content=\"Swift-MD\"/>\n<title>\(XMLText.escape(cleanTitle))</title>\n"
            + "<style>\n\(css)\n</style>\n</head>\n<body>\n<main>\n\(body.value.html)\n</main>\n</body>\n</html>\n"
        let page = Data(html.utf8)
        let resources = body.value.resources
        let data: Data
        switch container {
        case .html: data = page
        case .webArchive: data = try webArchive(page, resources)
        case .mhtml: data = mhtml(page, resources)
        case .warc: data = warc(page, resources, date: date)
        }
        guard data.count <= 256 * 1024 * 1024 else { throw HTMLError.tooLarge }
        return WriterOutput(value: data, diagnostics: diagnostics)
    }

    private func webArchive(_ page: Data, _ resources: [HTMLResource]) throws -> Data {
        let main: [String: Any] = [
            "WebResourceURL": Self.archiveOrigin + "index.html", "WebResourceMIMEType": "text/html",
            "WebResourceTextEncodingName": "UTF-8", "WebResourceFrameName": "", "WebResourceData": page,
        ]
        let subresources: [[String: Any]] = resources.map {
            [
                "WebResourceURL": Self.archiveOrigin + "assets/" + $0.name,
                "WebResourceMIMEType": $0.format.rawValue, "WebResourceData": $0.data,
            ]
        }
        return try PropertyListSerialization.data(
            fromPropertyList: ["WebMainResource": main, "WebSubresources": subresources] as [String: Any],
            format: .binary, options: 0)
    }

    /// Every part is base64, whose alphabet has no `-`, so the fixed boundary cannot occur in a part.
    private func mhtml(_ page: Data, _ resources: [HTMLResource]) -> Data {
        let boundary = "----=_Swift-MD_Part"
        var result = Data()
        func append(_ text: String) { result.append(contentsOf: text.utf8) }
        func part(_ data: Data, type: String, location: String) {
            append(
                "--\(boundary)\r\nContent-Type: \(type)\r\nContent-Transfer-Encoding: base64\r\n"
                    + "Content-Location: \(location)\r\n\r\n")
            append(
                data.base64EncodedString(options: [
                    .lineLength76Characters, .endLineWithCarriageReturn,
                    .endLineWithLineFeed,
                ]))
            append("\r\n")
        }
        append(
            "MIME-Version: 1.0\r\nContent-Type: multipart/related; type=\"text/html\"; boundary=\"\(boundary)\"\r\n\r\n"
        )
        part(page, type: "text/html; charset=utf-8", location: Self.archiveOrigin + "index.html")
        for resource in resources {
            part(
                resource.data, type: resource.format.rawValue, location: Self.archiveOrigin + "assets/" + resource.name)
        }
        append("--\(boundary)--\r\n")
        return result
    }

    /// A record ID derived from the record's name and content, so that equal input gives an equal archive.
    private static func recordID(_ name: String, _ body: Data) -> String {
        // Two FNV-1a hashes with different offsets fill the 128 bits of a version 8 UUID.
        func fnv(_ offset: UInt64) -> UInt64 {
            var hash = offset
            for byte in Array(name.utf8) + [0] + Array(body) {
                hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3
            }
            return hash
        }
        var bytes =
            withUnsafeBytes(of: fnv(0xcbf2_9ce4_8422_2325).bigEndian, Array.init)
            + withUnsafeBytes(of: fnv(0x8422_2325_cbf2_9ce4).bigEndian, Array.init)
        bytes[6] = bytes[6] & 0x0f | 0x80
        bytes[8] = bytes[8] & 0x3f | 0x80
        let hex = Array(bytes.map { ($0 < 16 ? "0" : "") + String($0, radix: 16) }.joined())
        let groups = [0..<8, 8..<12, 12..<16, 16..<20, 20..<32].map { String(hex[$0]) }
        return "<urn:uuid:\(groups.joined(separator: "-"))>"
    }

    private func warc(_ page: Data, _ resources: [HTMLResource], date: Date) -> Data {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        let timestamp = formatter.string(from: date)
        let info = Self.recordID("warcinfo", page)
        var result = Data()
        func record(_ type: String, id: String, target: String?, mediaType: String, body: Data) {
            var fields = ["WARC/1.1", "WARC-Type: \(type)", "WARC-Record-ID: \(id)", "WARC-Date: \(timestamp)"]
            if let target {
                fields += ["WARC-Target-URI: \(target)", "WARC-Warcinfo-ID: \(info)"]
            }
            fields += ["Content-Type: \(mediaType)", "Content-Length: \(body.count)"]
            result.append(contentsOf: (fields.joined(separator: "\r\n") + "\r\n\r\n").utf8)
            result.append(body)
            result.append(contentsOf: "\r\n\r\n".utf8)
        }
        record(
            "warcinfo", id: info, target: nil, mediaType: "application/warc-fields",
            body: Data("software: Swift-MD\r\ndescription: A generated page, not a capture of a website\r\n".utf8))
        record(
            "resource", id: Self.recordID("index.html", page), target: Self.archiveOrigin + "index.html",
            mediaType: "text/html; charset=utf-8", body: page)
        for resource in resources {
            record(
                "resource", id: Self.recordID("assets/" + resource.name, resource.data),
                target: Self.archiveOrigin + "assets/" + resource.name, mediaType: resource.format.rawValue,
                body: resource.data)
        }
        return result
    }
}
