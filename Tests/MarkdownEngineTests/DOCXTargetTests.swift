// SPDX-License-Identifier: Apache-2.0
import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif
import MarkdownCompiler
import MarkdownEngineMath
import MarkdownSemantics
import SwiftMD
import SwiftMDTestSupport
import Synchronization
import Testing

/// Raster diagram renderer for the DOCX path. A test double.
struct RasterDiagramDouble: ArtifactProvider {
    var identity: ProviderIdentity { ProviderIdentity(name: "RasterDiagramDouble", version: "1", isTestDouble: true) }
    var formats: [String] { ["image/png"] }
    var layoutDependencies: Set<LayoutDependency> { [.width] }
    func accepts(_ kind: Occurrence.Kind) -> Bool {
        if case .diagram = kind { return true }
        return false
    }
    func render(_ job: ArtifactJob) async throws(ArtifactFailure) -> RenderedArtifact {
        // 1x1 transparent PNG.
        let png: [UInt8] = [
            0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
            0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
            0x89, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
            0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
            0x42, 0x60, 0x82,
        ]
        return RenderedArtifact(data: png, format: "image/png", size: (job.parameters.width ?? 400, 40), provider: identity)
    }
}

/// DOCX from the frozen snapshot with native Office Math converted from semantic MathML.
@Suite struct DOCXTargetTests {
    func document(providers: [any ArtifactProvider], policy: PublicationPolicy, converters: Bool = true) async throws
        -> (FrozenBuild, BuildOutput, [String: String])
    {
        let math = SwiftMathMLProvider()
        let build = try await Compiler.build(
            CompilationRequest(
                source: try SourceText(bytes: Pilot.bytes), providers: [math] + providers, mathContext: math,
                converters: converters ? [SwiftMathOMMLConverter.converter()] : [], policy: policy))
        let output = try build.write(.docx)
        var files: [String: String] = [:]
        if let docx = output.files.first(where: { $0.path == "document.docx" }) {
            for entry in TestSupport.entries(Data(docx.data)) {
                files[entry.name] = String(decoding: entry.data, as: UTF8.self)
            }
        }
        return (build, output, files)
    }

    @Test func docxHasNativeEquationsAndRasterDiagrams() async throws {
        let (build, output, files) = try await document(providers: [RasterDiagramDouble()], policy: .strict)
        #expect(build.blockingProblems.isEmpty)
        #expect(output.diagnostics.filter { $0.severity == .error }.isEmpty, "\(output.diagnostics)")
        let body = try #require(files["word/document.xml"])
        #expect(body.contains("xmlns:m=\"http://schemas.openxmlformats.org/officeDocument/2006/math\""))
        #expect(body.components(separatedBy: "<m:oMath>").count - 1 == 3, "two inline uses and one display")
        #expect(body.components(separatedBy: "<m:oMathPara>").count - 1 == 1)
        #expect(body.contains("<m:sSup><m:e><m:r><m:rPr><m:sty m:val=\"i\"/></m:rPr><m:t>x</m:t></m:r></m:e>"))
        #expect(body.contains("<m:f><m:num>"))
        #expect(!body.contains("x^2$ and"), "no TeX source for converted math")
        #expect(body.contains("$x^2$ stays literal."))
        // Math is never a picture; the two diagrams are. The double renders identical bytes, so they
        // share one media part.
        #expect(files.keys.filter { $0.hasPrefix("word/media/") } == ["word/media/image-0001.png"], "\(files.keys.sorted())")
        #expect(body.components(separatedBy: "<w:drawing>").count - 1 == 2)
        // Every part is well-formed XML.
        for (name, text) in files where name.hasSuffix(".xml") || name.hasSuffix(".rels") {
            #expect(XMLParser(data: Data(text.utf8)).parse(), "\(name)")
        }
    }

    @Test func strictDocxRefusesSourceFallbacks() async throws {
        let (_, noDiagrams, _) = try await document(providers: [], policy: .strict)
        #expect(noDiagrams.diagnostics.contains { $0.severity == .error && $0.code == "fallback:diagram-as-source" })
        let (_, noOMML, files) = try await document(
            providers: [RasterDiagramDouble()], policy: .preview, converters: false)
        #expect(!(files["word/document.xml"] ?? "").contains("<m:oMath>"))
        #expect(noOMML.diagnostics.contains { $0.code.hasPrefix("fallback:math") || $0.code.hasPrefix("math") },
                "\(noOMML.diagnostics.map(\.code))")
    }

    @Test func mathMLToOMMLCoversStructuresAndRejectsUnknown() throws {
        let m = "http://www.w3.org/1998/Math/MathML"
        let sum = try MathMLToOMML.convert(
            "<math xmlns=\"\(m)\"><munderover><mo>∑</mo><mrow><mi>i</mi><mo>=</mo><mn>1</mn></mrow><mi>n</mi></munderover><msup><mi>i</mi><mn>2</mn></msup></math>")
        #expect(sum.hasPrefix("<m:oMath>") && sum.hasSuffix("</m:oMath>"))
        #expect(sum.contains("<m:nary>") && sum.contains("<m:chr m:val=\"∑\"/>"))
        #expect(sum.contains("<m:e><m:sSup>"), "the following term is the operand")
        let root = try MathMLToOMML.convert("<math><mroot><mi>x</mi><mn>3</mn></mroot></math>")
        #expect(root.contains("<m:rad>") && root.contains("<m:deg>"))
        let sqrt = try MathMLToOMML.convert("<math><msqrt><mi>x</mi></msqrt></math>")
        #expect(sqrt.contains("<m:degHide m:val=\"1\"/>"))
        let matrix = try MathMLToOMML.convert("<math><mtable><mtr><mtd><mn>1</mn></mtd><mtd><mn>0</mn></mtd></mtr></mtable></math>")
        #expect(matrix.contains("<m:m>") && matrix.components(separatedBy: "<m:e>").count - 1 == 2)
        let escaped = try MathMLToOMML.convert("<math><mo>&lt;</mo></math>")
        #expect(escaped.contains("&lt;"))
        #expect(throws: MathMLToOMML.Failure.self) { try MathMLToOMML.convert("<math><mmultiscripts/></math>") }
        #expect(throws: MathMLToOMML.Failure.self) { try MathMLToOMML.convert("<math><mi>x</math>") }
    }
}

/// A conversion is the same picture in another format: it keeps the
/// rendered frame, so a raster made at twice the size is placed at size.
@Test func convertedArtifactsKeepTheRenderedFrame() async throws {
    let doubled = ArtifactConverter(
        from: "image/svg+xml", to: "image/png", identity: ProviderIdentity(name: "Doubled", version: "1")
    ) { _ in [0x89, 0x50, 0x4E, 0x47] }
    let build = try await Compiler.build(
        CompilationRequest(
            source: SourceText("~~~mermaid\nflowchart LR\n  A --> B\n~~~\n"),
            parameters: RenderParameters(width: 320), providers: [DiagramDouble()], converters: [doubled]))
    let request = try #require(build.snapshot.semantic.artifactRequests.first)
    let artifacts = build.artifactStore().store.artifacts(for: request)
    let svg = try #require(artifacts.first { $0.format == .svg })
    let png = try #require(artifacts.first { $0.format == .png })
    #expect(svg.size == ArtifactSize(width: 320, height: 40))
    #expect(png.size == svg.size)
}

/// Word equations written from the TeX and its definitions, not from MathML.
@Suite struct OfficeMathFromTeXTests {
    func word(_ markdown: String, policy: PublicationPolicy = .preview) async throws -> (body: String, output: BuildOutput) {
        let math = SwiftMathMLProvider()
        let build = try await Compiler.build(
            CompilationRequest(
                source: SourceText(markdown), providers: [math], mathContext: math,
                converters: [SwiftMathOMMLConverter.converter()], policy: policy))
        let output = try build.write(.docx)
        let docx = try #require(output.files.first { $0.path == "document.docx" })
        return (try #require(TestSupport.text(Data(docx.data), "word/document.xml")), output)
    }

    @Test func eachUseHasTheDefinitionsAtItsPlace() async throws {
        let (body, output) = try await word(
            #"""
            $\gdef\size{a}\size$ then $\size+1$ then $\gdef\size{b}\size$ then $\size+1$

            """#, policy: .strict)
        #expect(output.diagnostics.filter { $0.severity == .error }.isEmpty, "\(output.diagnostics)")
        let equations = body.components(separatedBy: "<m:oMath>").dropFirst().map { $0.components(separatedBy: "</m:oMath>")[0] }
        try #require(equations.count == 4)
        #expect(equations[1].contains("<m:t>a") && !equations[1].contains("<m:t>b"))
        #expect(equations[3].contains("<m:t>b") && !equations[3].contains("<m:t>a"))
    }

    @Test func aLossIsReportedAndRefusedByStrict() async throws {
        // Office Math matrices have no rules.
        let source = "Text $\\begin{array}{c|c} a & b \\end{array}$ end.\n"
        let (preview, reported) = try await word(source)
        #expect(preview.contains("<m:oMath>"))
        let warning = try #require(reported.diagnostics.first { $0.code == "math-approximated" })
        #expect(warning.severity == .warning && warning.span?.lowerBound == 5 && warning.occurrence != nil, "\(warning)")
        let (strict, refused) = try await word(source, policy: .strict)
        #expect(!strict.contains("<m:oMath>"))
        #expect(refused.diagnostics.contains { $0.code == "math-approximated" && $0.severity == .error })
    }

    @Test(arguments: [#"\sin\!x"#, #"a \mathrel{x+y} b"#, #"\big( x \big)"#])
    func spacingAndSizesAreNotedButNeverBlock(tex: String) async throws {
        let (body, output) = try await word("Text $\(tex)$ end.\n", policy: .strict)
        #expect(body.contains("<m:oMath>"))
        #expect(Set(output.diagnostics.map(\.code)) == ["conversion-note"], "\(output.diagnostics)")
        #expect(output.diagnostics.allSatisfy { $0.severity == .warning })
    }

    @Test func anEquationNumberStaysVisible() async throws {
        let (body, output) = try await word("$$\nE = mc^2 \\tag{3}\n$$\n", policy: .strict)
        #expect(body.contains("(3)</m:t></m:r></m:oMath>"), "\(body.suffix(900))")
        #expect(output.diagnostics.filter { $0.severity == .error }.isEmpty, "\(output.diagnostics)")
    }

    @Test func otherTargetsRunNoOfficeMathConversion() async throws {
        let calls = Mutex(0)
        let counting = ArtifactConverter(
            from: "application/mathml+xml", to: "application/omml+xml",
            identity: ProviderIdentity(name: "Counting", version: "1", isTestDouble: true)
        ) { (_: RenderedArtifact, _: ArtifactJob) in
            calls.withLock { $0 += 1 }
            return nil
        }
        let build = try await Compiler.build(
            CompilationRequest(
                source: SourceText("$x$ and $x$ and $y$\n"), providers: [MathDouble()], converters: [counting]))
        for target in [OutputTarget.html, .epub, .odt, .latex, .typst] { _ = try build.write(target) }
        #expect(calls.withLock { $0 } == 0)
        _ = try build.write(.docx)
        #expect(calls.withLock { $0 } == 2, "once for each formula, not for each use")
    }
}
