// SPDX-License-Identifier: Apache-2.0
import Foundation
import MarkdownCompiler
#if canImport(SwiftTypst)
import SwiftTypst
#endif

/// The PDF target's typesetter: Swift-Typst's embedded Typst compiler, which
/// runs in process without a subprocess. Available with the `PDF` trait.
public enum SwiftTypstPDFRenderer {
    /// Whether this build links Swift-Typst.
    public static var isAvailable: Bool {
        #if canImport(SwiftTypst)
        true
        #else
        false
        #endif
    }

    /// The renderer for ``CompilationRequest/pdf``, nil without the `PDF` trait.
    ///
    /// The output is reproducible: the document clock is unavailable, the
    /// creation date omitted and the PDF identifier derived from the Typst
    /// source, the theme and the fonts, so equal builds give equal bytes.
    /// Tagged PDF is on.
    ///
    /// - Parameter fonts: OpenType or TrueType files, such as those of the
    ///   theme's families. They come before the bundled fonts, which include
    ///   STIX Two Math. A family that is in neither is replaced, with a
    ///   `pdf-warning`.
    public static func renderer(fonts: [Data] = []) -> PDFRenderer? {
        #if canImport(SwiftTypst)
        PDFRenderer(name: "Swift-Typst", version: "Typst \(TypstCompiler.engineVersion)") { main, files in
            var projectFiles: [String: TypstFile] = ["main.typ": .text(main)]
            for (path, data) in files { projectFiles[path] = .bytes(Data(data)) }
            let theme = ["theme.typ", "supplement.typ"].compactMap { files[$0] }
            // In a fixed order, because the first of two equal faces counts.
            let fonts = fonts + files.filter { $0.key.hasPrefix(PDFRenderer.fontFolder) }
                .sorted { $0.key < $1.key }.map { Data($0.value) }
            let options = TypstCompileOptions(
                clock: .unavailable,
                pdf: TypstPDFOptions(creationDate: nil, identifier: "fnv1a:\(digest([Array(main.utf8)] + theme + fonts.map { Array($0) }))"),
                cacheRetention: 0)
            do {
                let result = try TypstCompiler().compilePDF(
                    TypstProject(main: "main.typ", files: projectFiles, fonts: fonts), options: options)
                return PDFRendering(
                    pdf: Array(result.pdf), pageCount: result.pageCount,
                    warnings: result.warnings.map(describe))
            } catch let error as TypstError {
                let details = error.diagnostics.map(describe)
                throw PDFRenderingError.failed(([error.message ?? error.description] + details).joined(separator: "; "))
            }
        }
        #else
        nil
        #endif
    }

    #if canImport(SwiftTypst)
    static func describe(_ diagnostic: TypstDiagnostic) -> String {
        var text = diagnostic.message
        if let path = diagnostic.path, let start = diagnostic.start { text += " (\(path) @\(start))" }
        return text
    }
    #endif

    /// A short, stable FNV-1a digest; only used to make the PDF identifier
    /// depend on the content.
    static func digest(_ parts: [[UInt8]]) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in parts.joined() {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01B3
        }
        return String(hash, radix: 16)
    }
}
