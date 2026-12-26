// SPDX-License-Identifier: Apache-2.0
import DiagramEngines
import DiagramRuntime
import DocumentStyles
import Foundation
import MarkdownCompiler
import MarkdownEngineDiagrams
import MarkdownEngineHighlight
import MarkdownEngineMath
import MarkdownEnginePDF
import MarkdownSemantics
import SwiftMD

/// What the site says about one build.
struct BuildReport: Encodable {
    struct Note: Encodable {
        var severity: String
        var code: String
        var message: String
        /// The formats that reported it, in the order of `OutputTarget`.
        var targets: [String]
    }
    var files: [String]
    var notes: [Note]
}

@MainActor
struct Builder {
    var gallery: Gallery
    var fonts: Fonts

    func build(
        _ source: SourceText, base: URL, theme: SiteTheme, appearance: RenderAppearance, targets: [OutputTarget],
        to out: URL, depth: Int, contents: Int? = nil, titleBlock: Bool = false, policy: PublicationPolicy = .preview
    ) async throws -> BuildReport {
        let math = SwiftMathMLProvider()
        var request = CompilationRequest(
            source: source, options: .publication,
            parameters: RenderParameters(themeIdentity: theme.resolved.styleIdentity, appearance: appearance),
            providers: [
                math,
                DiagramRuntimeProvider(
                    runtime: DiagramRuntime.standard(), documentStyle: DiagramDocumentStyle(theme.resolved)),
            ],
            mathContext: math, typstMath: SwiftMathTypstRenderer.renderer(), converters: [SwiftMathOMMLConverter.converter()],
            policy: policy,
            stylesheets: [SwiftMathMLProvider.pageStylesheet, fonts.stylesheet(depth: depth)],
            theme: theme.resolved, pdf: SwiftTypstPDFRenderer.renderer(fonts: fonts.files.map(\.data)),
            codeTokenizer: SwiftHighlightTokenizer.tokenizer, titleBlock: titleBlock,
            contents: contents.map { TableOfContents(levels: $0) })
        let snapshot = try DocumentSnapshot.read(
            source, revision: DocumentRevision(1), profile: request.profile, options: request.options)
        request.providers.append(LocalMedia.catalog(for: snapshot, in: base))
        var raster: [ArtifactConverter] = []
        #if canImport(CoreGraphics)
        raster.append(PDFRasterConverter.pdfToTransparentPNG)
        #endif
        let parts = await Compiler.buildTargets(
            snapshot, request: request, targets: targets, rasterConverters: raster)
        let diagnostics = try Publisher.publish(parts, to: out)
        // Publishing reports a message once for all formats. The site names the formats, so it asks each.
        var reporting: [String: Set<OutputTarget>] = [:]
        for (build, targets) in diagnostics.isEmpty ? [] : parts {
            for target in targets {
                for diagnostic in try build.write(target).diagnostics {
                    reporting["\(diagnostic.code) \(diagnostic.message)", default: []].insert(target)
                }
            }
        }
        var seen = Set<String>()
        let notes = diagnostics.filter { seen.insert("\($0.code) \($0.message)").inserted }.map { diagnostic in
            let targets = reporting["\(diagnostic.code) \(diagnostic.message)"] ?? []
            return BuildReport.Note(
                severity: diagnostic.severity.rawValue, code: diagnostic.code, message: diagnostic.message,
                targets: OutputTarget.allCases.filter(targets.contains).map(\.rawValue))
        }
        let files = try FileManager.default.subpathsOfDirectory(atPath: out.path).sorted().filter {
            var directory: ObjCBool = false
            _ = FileManager.default.fileExists(atPath: out.appendingPathComponent($0).path, isDirectory: &directory)
            return !directory.boolValue
        }
        return BuildReport(files: files, notes: notes)
    }
}
