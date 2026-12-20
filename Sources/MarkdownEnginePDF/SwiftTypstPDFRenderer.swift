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
    /// source, so equal builds give equal bytes. Bundled fonts (with STIX Two
    /// Math) are used; tagged PDF is on.
    public static func renderer() -> PDFRenderer? {
        #if canImport(SwiftTypst)
        PDFRenderer(name: "Swift-Typst", version: "Typst \(TypstCompiler.engineVersion)") { main, files in
            var projectFiles: [String: TypstFile] = ["main.typ": .text(main)]
            for (path, data) in files { projectFiles[path] = .bytes(Data(data)) }
            let options = TypstCompileOptions(
                clock: .unavailable,
                pdf: TypstPDFOptions(creationDate: nil, identifier: "fnv1a:\(digest(main))"),
                cacheRetention: 0)
            do {
                let result = try TypstCompiler().compilePDF(
                    TypstProject(main: "main.typ", files: projectFiles), options: options)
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
    static func digest(_ text: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01B3
        }
        return String(hash, radix: 16)
    }
}
