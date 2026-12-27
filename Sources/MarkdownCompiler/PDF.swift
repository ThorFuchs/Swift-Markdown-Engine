// SPDX-License-Identifier: Apache-2.0

/// Typesets a Typst project as PDF. The compiler writes the project
/// (``OutputTarget/typst``) and hands it to this renderer for
/// ``OutputTarget/pdf``; it does not link a typesetter itself.
/// `MarkdownEnginePDF` supplies Swift-Typst's embedded compiler with the
/// `PDF` trait.
public struct PDFRenderer: Sendable {
    /// Where a project holds the font files of its theme. A renderer gives the files in it to the typesetter as fonts.
    public static let fontFolder = "fonts/"

    /// Name, recorded in the manifest.
    public let name: String
    /// Version, recorded in the manifest.
    public let version: String
    /// Typesets `main.typ` with its assets.
    ///
    /// - Parameters:
    ///   - main: The Typst source.
    ///   - files: Assets by project-relative path, as the Typst writer names them, and
    ///     the theme's font files in ``fontFolder``.
    /// - Returns: The PDF bytes and the typesetter's warnings.
    public let render: @Sendable (_ main: String, _ files: [String: [UInt8]]) throws -> PDFRendering

    /// Creates a renderer.
    public init(
        name: String, version: String,
        render: @escaping @Sendable (_ main: String, _ files: [String: [UInt8]]) throws -> PDFRendering
    ) {
        self.name = name
        self.version = version
        self.render = render
    }
}

/// One typeset PDF.
public struct PDFRendering: Sendable {
    /// The PDF bytes.
    public let pdf: [UInt8]
    /// Pages in the PDF.
    public let pageCount: Int
    /// Typesetter warnings, as text.
    public let warnings: [String]

    /// Creates a result.
    public init(pdf: [UInt8], pageCount: Int, warnings: [String] = []) {
        self.pdf = pdf
        self.pageCount = pageCount
        self.warnings = warnings
    }
}

/// Why no PDF was written.
public enum PDFRenderingError: Error, Sendable, CustomStringConvertible {
    /// The build has no ``PDFRenderer``.
    case unavailable
    /// The typesetter refused the generated project.
    case failed(String)

    public var description: String {
        switch self {
        case .unavailable:
            "No PDF renderer: build with the PDF trait (MarkdownEnginePDF) or pass CompilationRequest.pdf."
        case .failed(let detail): "PDF typesetting failed: \(detail)"
        }
    }
}
