// SPDX-License-Identifier: Apache-2.0
import DocumentStyles
import Foundation
import MarkdownCompiler
import MarkdownEngineMath
import MarkdownSemantics
import SwiftMDTestSupport
import Testing

/// EPUB from the frozen snapshot: ADR 0001's first compiler target.
@Suite struct EPUBTargetTests {
    func publication(providers: [any ArtifactProvider], policy: PublicationPolicy) async throws
        -> (FrozenBuild, [String: String])
    {
        let math = SwiftMathMLProvider()
        let build = try await Compiler.build(
            CompilationRequest(
                source: try SourceText(bytes: Pilot.bytes), providers: [math] + providers, mathContext: math,
                policy: policy))
        let output = try build.write(.epub)
        #expect(output.files.map(\.path) == ["document.epub"])
        var files: [String: String] = [:]
        for entry in TestSupport.entries(Data(output.files[0].data)) {
            files[entry.name] = String(decoding: entry.data, as: UTF8.self)
        }
        return (build, files)
    }

    @Test func epubKeepsOrderAnchorsFootnotesAssetsAndSourceDigest() async throws {
        let (build, files) = try await publication(providers: [DiagramDouble()], policy: .strict)
        #expect(build.blockingProblems.isEmpty)
        let opf = try #require(files["EPUB/package.opf"])
        let content = try #require(files["EPUB/content.xhtml"])
        let nav = try #require(files["EPUB/nav.xhtml"])

        // Source digest as the identifier; the source is a separate, non-reading resource.
        #expect(opf.contains("urn:sha256:\(Pilot.expected.sha256)"))
        #expect(files["EPUB/source.md"].map { Array($0.utf8) } == Pilot.bytes)
        #expect(opf.contains("<spine><itemref idref=\"content\"/></spine>"))

        // Navigation follows heading order and anchors exist in the content.
        let anchors = build.snapshot.semantic.headings.map(\.anchor)
        let positions = anchors.compactMap { anchor in
            let encoded = anchor.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) ?? anchor
            return nav.range(of: "content.xhtml#\(encoded)\"")?.lowerBound
        }
        #expect(positions.count == anchors.count && positions == positions.sorted())
        for anchor in anchors { #expect(content.contains("id=\"\(anchor)\"")) }

        // Footnote reference and its return link.
        #expect(content.contains("href=\"#fn:1\""))
        #expect(content.contains("href=\"#fnref:1\""))

        // Native MathML; diagrams as declared image resources; closure complete.
        #expect(content.components(separatedBy: "<msup>").count == 3)
        #expect(content.contains("<mfrac>"))
        #expect(!content.contains("flowchart LR"))
        let references = content.components(separatedBy: "src=\"").dropFirst().compactMap { $0.split(separator: "\"").first }
        #expect(references.count == 2)
        for reference in references {
            #expect(files["EPUB/\(reference)"] != nil, "missing asset \(reference)")
            #expect(opf.contains("href=\"\(reference)\""), "undeclared asset \(reference)")
        }
    }

    @Test func epubPreviewWithoutDiagramsKeepsSourceStrictRefuses() async throws {
        let (preview, files) = try await publication(providers: [], policy: .preview)
        #expect(try #require(files["EPUB/content.xhtml"]).contains("flowchart LR"))
        #expect(preview.blockingProblems.map(\.code) == ["missing-capability", "missing-capability"])
        let (strict, _) = try await publication(providers: [], policy: .strict)
        #expect(throws: PublicationError.self) {
            try Publisher.publish(
                strict, targets: [.epub],
                to: FileManager.default.temporaryDirectory.appendingPathComponent("epub-\(UUID().uuidString)"))
        }
    }

    /// The styles of a page or book written with a theme.
    func css(_ target: OutputTarget, theme: ResolvedTheme?, appearance: RenderAppearance = .light) async throws -> String {
        let build = try await Compiler.build(
            CompilationRequest(
                source: try SourceText(bytes: Array("# Title\n\nText\n".utf8)),
                parameters: RenderParameters(appearance: appearance), stylesheets: ["/* host */"], theme: theme))
        let file = Data(try #require(try build.write(target).files.first).data)
        guard target == .epub else { return String(decoding: file, as: UTF8.self) }
        let entry = try #require(TestSupport.entries(file).first { $0.name == "EPUB/style.css" })
        return String(decoding: entry.data, as: UTF8.self)
    }

    @Test func aBookCarriesTheTheme() async throws {
        let theme = try ResolvedTheme(BuiltinThemes.all[0])
        let css = try await css(.epub, theme: theme)
        // The theme overrides the writer's defaults, and the host overrides the theme.
        let rules = CSSThemeProjector.epubStylesheet(for: theme)
        let start = try #require(css.range(of: rules))
        #expect(css[..<start.lowerBound].contains("body { line-height: 1.5; }"))
        #expect(css[start.upperBound...].contains("/* host */"))
        #expect(try await !self.css(.epub, theme: nil).contains("Theme"))
    }

    @Test func aPageCarriesTheThemeInItsAppearance() async throws {
        let theme = try ResolvedTheme(BuiltinThemes.all[0])
        for (appearance, mode) in [(RenderAppearance.light, ThemeMode.light), (.dark, .dark)] {
            let page = try await css(.html, theme: theme, appearance: appearance)
            #expect(page.contains(CSSThemeProjector.stylesheet(for: theme, mode: mode)))
        }
    }
}
