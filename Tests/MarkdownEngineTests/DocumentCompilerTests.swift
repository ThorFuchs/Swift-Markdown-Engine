// SPDX-License-Identifier: Apache-2.0
import Foundation
import MarkdownCompiler
import MarkdownEngineMath
import MarkdownEnginePDF
import MarkdownSemantics
import SwiftMDTestSupport
import Testing
#if canImport(SwiftMathML)
import SwiftMathML
#endif

/// The document compiler end to end: front matter, local images, page CSS,
/// the PDF target and multi-build publication, on Examples/Qualification.md.
@Suite struct DocumentCompilerTests {
    static let qualificationURL = Pilot.root.appendingPathComponent("Examples/Qualification.md")
    static var qualification: SourceText {
        try! SourceText(bytes: try! Data(contentsOf: qualificationURL))
    }

    static let frontMatterDocument = """
        ---
        title: "Über Licht: Notizen"
        author:
          - Ada
          - Grace
        lang: de-AT
        tags: [optik, "licht"]
        summary: |
          a block scalar
        ---

        # Erste Überschrift

        Text mit $x^2$.

        """

    // MARK: Front matter

    @Test func frontMatterIsMetadataAndKeepsEveryOffset() throws {
        let source = SourceText(Self.frontMatterDocument)
        let snapshot = try DocumentSnapshot.read(
            source, revision: DocumentRevision(1), profile: .viewMarkdownV1, options: .publication)
        let frontMatter = try #require(snapshot.frontMatter)
        #expect(frontMatter.title == "Über Licht: Notizen")
        #expect(frontMatter.author == "Ada, Grace")
        #expect(frontMatter.language == "de-AT")
        #expect(frontMatter["tags"] == "optik, licht")
        #expect(frontMatter["summary"] == "a block scalar")
        #expect(frontMatter.raw.contains("  a block scalar"))
        let closing = Array(Self.frontMatterDocument.utf8)
        #expect(Array(closing[frontMatter.span.upperBound - 4..<frontMatter.span.upperBound]) == Array("---\n".utf8))

        // No block for the metadata: the first block is the heading.
        #expect(snapshot.blocks.map(\.kind) == [.heading, .paragraph])
        #expect(snapshot.semantic.headings.map(\.text) == ["Erste Überschrift"])
        // Offsets are original offsets: the formula's span still spells it.
        let math = try #require(snapshot.occurrences.first { $0.kind == .inlineMath })
        let span = try #require(math.span)
        #expect(String(decoding: source.bytes[span], as: UTF8.self) == "$x^2$")
        #expect(SemanticTrace.render(snapshot).contains("front-matter span=0..\(frontMatter.span.upperBound) "
            + "fields=title,author,lang,tags,summary"))
    }

    @Test func frontMatterSpansMapToOriginalBytesWithCRLFAndBOM() throws {
        let crlf = Self.frontMatterDocument.replacingOccurrences(of: "\n", with: "\r\n")
        let source = try SourceText(bytes: [0xEF, 0xBB, 0xBF] + Array(crlf.utf8))
        let snapshot = try DocumentSnapshot.read(
            source, revision: DocumentRevision(1), profile: .viewMarkdownV1, options: .publication)
        let frontMatter = try #require(snapshot.frontMatter)
        #expect(frontMatter.span.lowerBound == 3)
        #expect(Array(source.bytes[frontMatter.span].suffix(5)) == Array("---\r\n".utf8))
        let heading = try #require(snapshot.blocks.first)
        #expect(String(decoding: source.bytes[heading.span], as: UTF8.self) == "# Erste Überschrift")
    }

    @Test func standardOptionsKeepFrontMatterAsMarkdown() throws {
        // Interactive paths keep every byte in a block.
        let snapshot = try DocumentSnapshot.read(
            SourceText(Self.frontMatterDocument), revision: DocumentRevision(1), profile: .viewMarkdownV1)
        #expect(snapshot.frontMatter == nil)
        #expect(snapshot.blocks.first?.kind == .rule)
        #expect(!SemanticOptions.standard.identity.contains("frontmatter"))
        #expect(SemanticOptions.publication.identity.hasSuffix("-frontmatter"))
    }

    @Test(arguments: [
        "---\nSome text after a rule\n\n---\n",  // a rule, a paragraph, a rule
        "---\ntitle: never closed\n\nBody\n",  // no closing delimiter
        "\n---\ntitle: not first\n---\n",  // not on the first line
        "----\ntitle: x\n----\n",  // four dashes
        "---\nNote: this is text\n\nA paragraph.\n\n---\nEnd\n",  // two rules around text that starts like an entry
    ])
    func textThatIsNoFrontMatterStaysMarkdown(_ markdown: String) throws {
        let snapshot = try DocumentSnapshot.read(
            SourceText(markdown), revision: DocumentRevision(1), profile: .viewMarkdownV1, options: .publication)
        #expect(snapshot.frontMatter == nil)
        #expect(!snapshot.blocks.isEmpty)
    }

    @Test func frontMatterClosesWithDotsAndReadsQuotes() throws {
        let markdown = "---\ntitle: 'It''s here' # comment kept out\ndate: 2026-12-20\n...\nBody\n"
        let snapshot = try DocumentSnapshot.read(
            SourceText(markdown), revision: DocumentRevision(1), profile: .viewMarkdownV1, options: .publication)
        let frontMatter = try #require(snapshot.frontMatter)
        #expect(frontMatter.title == "It's here")
        #expect(frontMatter.date == "2026-12-20")
        #expect(snapshot.blocks.map(\.kind) == [.paragraph])
    }

    @Test func frontMatterIsReadAsYAML() throws {
        let markdown = """
            ---
            title: A long
              title
            subtitle: "\\u00C4ther" # say "hi"
            version: 1.10
            authors:
              - name: Ada
                site: example.org
              - Grace
            params:
              math: true
            draft: ~
            ---
            Body

            """
        let snapshot = try DocumentSnapshot.read(
            SourceText(markdown), revision: DocumentRevision(1), profile: .viewMarkdownV1, options: .publication)
        let frontMatter = try #require(snapshot.frontMatter)
        #expect(frontMatter.title == "A long title")
        #expect(frontMatter.subtitle == "Äther")
        #expect(frontMatter["version"] == "1.10", "a number keeps its spelling")
        #expect(frontMatter.author == "Ada, Grace")
        #expect(frontMatter["params"] == nil && frontMatter["draft"] == nil)
        #expect(frontMatter.data.objectValue?["params"]?.objectValue?["math"] == .boolean(true))
        #expect(frontMatter.problems.isEmpty && snapshot.diagnostics.isEmpty)
    }

    @Test(arguments: ["\n", "\r\n"])
    func brokenEntriesOfFrontMatterAreReportedAndLeftOut(_ ending: String) throws {
        let markdown = "---\ntitle: A\ntags: [a, b\nlang: de\nlang: en\n---\nBody\n".replacingOccurrences(of: "\n", with: ending)
        let source = SourceText(markdown)
        let snapshot = try DocumentSnapshot.read(
            source, revision: DocumentRevision(1), profile: .viewMarkdownV1, options: .publication)
        let frontMatter = try #require(snapshot.frontMatter)
        #expect(frontMatter.title == "A" && frontMatter.language == "de" && frontMatter["tags"] == nil)
        #expect(snapshot.diagnostics.map(\.code) == ["front-matter-invalid", "front-matter-invalid"])
        #expect(snapshot.diagnostics.allSatisfy { $0.severity == .warning })
        let first = try #require(snapshot.diagnostics.first?.span)
        #expect(String(decoding: source.bytes[first], as: UTF8.self) == "tags: [a, b")
        let last = try #require(snapshot.diagnostics.last?.span)
        #expect(String(decoding: source.bytes[last], as: UTF8.self) == "lang: en")
        #expect(snapshot.blocks.map(\.kind) == [.paragraph], "broken YAML never shows up as text")
    }

    @Test func aSecondDocumentInFrontMatterIsReported() throws {
        let snapshot = try DocumentSnapshot.read(
            SourceText("---\ntitle: A\n--- x\nlang: de\n---\nBody\n"), revision: DocumentRevision(1),
            profile: .viewMarkdownV1, options: .publication)
        let frontMatter = try #require(snapshot.frontMatter)
        #expect(frontMatter.fields.isEmpty)
        #expect(snapshot.diagnostics.map(\.code) == ["front-matter-invalid"])
        #expect(snapshot.blocks.map(\.kind) == [.paragraph])
    }

    @Test func metadataIsOneLineWithoutControlCharacters() throws {
        let read = try FrontMatter.read(SourceText("---\ntitle: \"a\\tb\\n\\0c\"\n---\n"))
        #expect(read?.title == "a b c")
        #expect(read?["title"] == "a\tb\n\0c")
    }

    @Test func aCancelledReadThrowsInsteadOfDroppingMetadata() async {
        let result = await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return Result { try FrontMatter.read(SourceText("---\ntitle: A\n---\n")) }
        }.value
        #expect(throws: SnapshotError.cancelled) { try result.get() }
    }

    @Test func writersUseFrontMatterAndRequestMetadataWins() async throws {
        let build = try await Compiler.build(
            CompilationRequest(source: SourceText(Self.frontMatterDocument), options: .publication))
        #expect(build.title == "Über Licht: Notizen")
        #expect(build.language == "de-AT")
        let html = String(decoding: try build.write(.html).files[0].data, as: UTF8.self)
        #expect(html.contains("<title>Über Licht: Notizen</title>"))
        #expect(html.contains("lang=\"de-AT\""))
        #expect(!html.contains("title:"), "no YAML in the page")
        let typst = String(decoding: try build.write(.typst).files[0].data, as: UTF8.self)
        #expect(typst.hasPrefix(
            "#set document(title: \"Über Licht: Notizen\", author: \"Ada, Grace\")\n#set text(lang: \"de\", region: \"at\")\n"))

        let overridden = try await Compiler.build(
            CompilationRequest(
                source: SourceText(Self.frontMatterDocument), options: .publication,
                metadata: ["title": "Anders \"quoted\""]))
        #expect(overridden.title == "Anders \"quoted\"")
        let typstOverridden = String(decoding: try overridden.write(.typst).files[0].data, as: UTF8.self)
        #expect(typstOverridden.hasPrefix("#set document(title: \"Anders \\\"quoted\\\"\""))
    }

    // MARK: PDF

    @Test func pdfTargetWithoutRendererFailsClearly() async throws {
        let build = try await Compiler.build(CompilationRequest(source: SourceText("# Title\n")))
        #expect(throws: PDFRenderingError.self) { try build.write(.pdf) }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("pdf-\(UUID().uuidString)")
        #expect(throws: PublicationError.self) { try Publisher.publish(build, targets: [.html, .pdf], to: directory) }
        #expect(!FileManager.default.fileExists(atPath: directory.path), "nothing is published")
    }

    @Test func pdfTargetPassesTheTypstProjectWithAssets() async throws {
        let seen = Captured()
        let renderer = PDFRenderer(name: "Recorder", version: "1") { main, files in
            seen.set(main, files)
            return PDFRendering(pdf: Array("%PDF-1.7\n".utf8), pageCount: 1, warnings: ["font fallback"])
        }
        let build = try await Compiler.build(
            CompilationRequest(
                source: SourceText(String(decoding: Pilot.bytes, as: UTF8.self)), providers: [DiagramDouble()],
                pdf: renderer))
        let output = try build.write(.pdf)
        #expect(output.files.map(\.path) == ["document.pdf"])
        #expect(output.diagnostics.contains { $0.code == "pdf-warning" && $0.message == "font fallback" })
        let (main, files) = try #require(seen.value)
        #expect(main.hasPrefix("#set document(title: \"Über Licht\")"))
        #expect(files.count == 2, "both diagram assets reach the typesetter")
        for path in files.keys { #expect(main.contains("\"\(path)\"")) }
    }

    @Test(.enabled(if: SwiftTypstPDFRenderer.isAvailable, "needs the PDF trait"))
    func qualificationDocumentTypesetsWithSwiftTypst() async throws {
        let math = SwiftMathMLProvider()
        let source = Self.qualification
        let snapshot = try DocumentSnapshot.read(
            source, revision: DocumentRevision(1), profile: .viewMarkdownV1, options: .publication)
        let media = LocalMedia.catalog(for: snapshot, in: Self.qualificationURL.deletingLastPathComponent())
        let request = CompilationRequest(
            source: source, options: .publication, providers: [math, media], mathContext: math,
            typstMath: SwiftMathTypstRenderer.renderer(),
            stylesheets: [SwiftMathMLProvider.pageStylesheet], pdf: SwiftTypstPDFRenderer.renderer())
        let build = await Compiler.build(snapshot, request: request)

        // Every formula and the image render; only diagrams (no provider here) are missing.
        let problems = build.blockingProblems.filter { problem in
            !(problem.occurrence.flatMap { id in snapshot.occurrences.first { $0.id == id } }
                .map { if case .diagram = $0.kind { true } else { false } } ?? false)
        }
        #expect(problems.isEmpty, "\(problems)")
        #expect(snapshot.occurrences.filter { $0.kind == .image }.count == 1)

        let pdf = try build.write(.pdf)
        let bytes = try #require(pdf.files.first).data
        #expect(bytes.starts(with: Array("%PDF-".utf8)))
        #expect(!pdf.diagnostics.contains { $0.code.hasPrefix("math-") }, "\(pdf.diagnostics)")
        // Deterministic: an equal build gives equal bytes.
        #expect(try build.write(.pdf).files[0].data == bytes)

        let html = String(decoding: try build.write(.html).files[0].data, as: UTF8.self)
        #expect(html.contains("<title>Wärmeleitung in dünnen Platten</title>"))
        #expect(html.contains("lang=\"de\""))
        #expect(html.contains("math.swiftmath .swiftmath-rule-table"), "Swift Math CSS for array rules")
        #expect(html.contains("<img src=\"data:image/png;base64,"), "local image embedded")
        #expect(!html.contains("<h2>title:"))
    }

    // MARK: Word equations

    #if canImport(SwiftMathML)
    func omml(_ tex: String) throws -> String {
        let markup = try MathMLEngine().render(tex, mode: .display, options: RenderOptions()).markup
        return try MathMLToOMML.convert(markup)
    }

    @Test func stretchyFencesBecomeWordDelimiters() throws {
        let matrix = try omml(#"K = \begin{pmatrix} 2 & -1 \\ -1 & 2 \end{pmatrix}"#)
        #expect(matrix.contains(#"<m:d><m:dPr><m:begChr m:val="("/><m:endChr m:val=")"/></m:dPr><m:e><m:m>"#))
        let cases = try omml(#"\operatorname{sgn}(x) = \begin{cases} 1 & x > 0 \\ -1 & x < 0 \end{cases}"#)
        #expect(cases.contains(#"<m:begChr m:val="{"/><m:endChr m:val=""/>"#), "cases has no closing brace")
        #expect(cases.contains(#"<m:mcJc m:val="left"/>"#), "cases columns stay left-aligned")
        let fenced = try omml(#"\left(\frac{n\pi}{d}\right)^2"#)
        #expect(fenced.contains(#"<m:sSup><m:e><m:d>"#))
        // Text-size parentheses stay plain runs.
        let plain = try omml("f(x)")
        #expect(!plain.contains("<m:d>"))
        let aligned = try omml(#"\begin{aligned} u(0,t) &= 0 \\ u(d,t) &= 0 \end{aligned}"#)
        #expect(aligned.contains(#"<m:mcJc m:val="right"/></m:mcPr></m:mc><m:mc><m:mcPr><m:count m:val="1"/><m:mcJc m:val="left"/>"#))
    }
    #endif

    // MARK: Pages, publication

    @Test func pageStylesheetCoversRulesAndGaps() {
        let css = SwiftMathMLProvider.pageStylesheet
        #expect(css.contains("swiftmath-rule-table"))
        #expect(css.contains("swiftmath-gap-rows"))
        #expect(css.contains("double"))
    }

    @Test func localMediaStaysInsideTheDocumentDirectory() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("media-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: directory.appendingPathComponent("doc/img"), withIntermediateDirectories: true)
        try Data([0x89, 0x50]).write(to: directory.appendingPathComponent("doc/img/a b.png"))
        try Data([0x89, 0x50]).write(to: directory.appendingPathComponent("secret.png"))
        let markdown = """
            ![a](img/a%20b.png) ![b](../secret.png) ![c](/etc/x.png) ![d](https://example.org/d.png) ![e](img/none.png)

            """
        let snapshot = try DocumentSnapshot.read(
            SourceText(markdown), revision: DocumentRevision(1), profile: .viewMarkdownV1)
        let catalog = LocalMedia.catalog(for: snapshot, in: directory.appendingPathComponent("doc"))
        let resolution = await ArtifactResolver.resolve(snapshot, providers: [catalog])
        let images = snapshot.occurrences.filter { $0.kind == .image }
        #expect(images.count == 5)
        let admitted = images.filter {
            if case .success? = resolution.result(for: $0.id) { true } else { false }
        }
        #expect(admitted.map(\.payload) == ["img/a%20b.png"])
        try? FileManager.default.removeItem(at: directory)
    }

    @Test func multiBuildPublicationIsAtomicAndStrict() async throws {
        let source = SourceText(String(decoding: Pilot.bytes, as: UTF8.self))
        let snapshot = try DocumentSnapshot.read(
            source, revision: DocumentRevision(1), profile: .viewMarkdownV1, options: .publication)
        let math = MathDouble()
        let preview = await Compiler.build(
            snapshot, request: CompilationRequest(source: source, providers: [math, DiagramDouble()]))
        let strictWithoutDiagrams = await Compiler.build(
            snapshot, request: CompilationRequest(source: source, providers: [math], policy: .strict))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("multi-\(UUID().uuidString)")
        #expect(throws: PublicationError.self) {
            try Publisher.publish([(preview, [.html]), (strictWithoutDiagrams, [.docx])], to: directory)
        }
        #expect(!FileManager.default.fileExists(atPath: directory.path))
        try Publisher.publish([(preview, [.html]), (preview, [.docx])], to: directory)
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
        #expect(names == ["document.docx", "index.html"])
        try? FileManager.default.removeItem(at: directory)
    }

    // MARK: ODT and LaTeX

    @Test func officeAndLaTeXTargetsShareOneSnapshotAndTheHostsPageSetup() async throws {
        let source = Self.qualification
        let counters = EngineCounters()
        let snapshot = try DocumentSnapshot.read(
            source, revision: DocumentRevision(1), profile: .viewMarkdownV1, options: .publication, counters: counters)
        let math = SwiftMathMLProvider()
        let request = CompilationRequest(
            source: source, options: .publication, providers: [math, DiagramDouble()], mathContext: math,
            converters: [SwiftMathOMMLConverter.converter()],
            pageSetup: PageSetup(paper: .letter, bodyFontSize: 12, headingPageBreak: true))
        let parts = await Compiler.buildTargets(snapshot, request: request, targets: [.docx, .odt, .latex], counters: counters)
        #expect(counters.count(.parse) == 1, "one parse for every target")
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("office-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        try Publisher.publish(parts, to: directory)

        // ODT: every formula an editable MathML object, the host's page setup.
        let odt = try Data(contentsOf: directory.appendingPathComponent("document.odt"))
        let objects = TestSupport.entries(odt).filter { $0.name.hasPrefix("Object") }
        #expect(objects.count >= 12, "\(objects.map(\.name))")
        #expect(objects.allSatisfy { TestSupport.isWellFormedXML($0.data) })
        #expect(TestSupport.text(odt, "styles.xml")?.contains("fo:page-width=\"8.5in\"") == true)
        #expect(TestSupport.text(odt, "meta.xml")?.contains("<dc:title>Wärmeleitung in dünnen Platten</dc:title>") == true)

        // DOCX: Letter, with native equations.
        let docx = try Data(contentsOf: directory.appendingPathComponent("document.docx"))
        let word = TestSupport.text(docx, "word/document.xml") ?? ""
        #expect(word.contains("w:w=\"12240\"") && word.contains("<m:oMath"))

        // LaTeX: a complete Letter article; the front matter title; TeX kept.
        let latex = try String(contentsOf: directory.appendingPathComponent("document.tex"), encoding: .utf8)
        #expect(latex.contains("\\documentclass[11pt,letterpaper]{article}"))
        #expect(latex.contains("\\title{Wärmeleitung in dünnen Platten}"))
        #expect(latex.contains("\\frac{\\partial u}{\\partial t}"))
        #expect(latex.hasSuffix("\\end{document}\n"))
    }

    @Test func strictPublicationRefusesWhatLaTeXCanOnlyWriteAsSource() async throws {
        let source = Self.qualification
        let snapshot = try DocumentSnapshot.read(
            source, revision: DocumentRevision(1), profile: .viewMarkdownV1, options: .publication)
        let math = SwiftMathMLProvider()
        let media = LocalMedia.catalog(for: snapshot, in: Self.qualificationURL.deletingLastPathComponent())
        let build = await Compiler.build(
            snapshot, request: CompilationRequest(
                source: source, options: .publication, providers: [math, DiagramDouble(), media], mathContext: math,
                policy: .strict))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("latex-\(UUID().uuidString)")
        do {
            try Publisher.publish(build, targets: [.html, .latex], to: directory)
            Issue.record("strict LaTeX with a formula written as source was published")
        } catch PublicationError.incomplete(let problems) {
            // The array with a column rule is written as code in LaTeX: one located error.
            #expect(problems.contains { $0.code == "math-as-source" || $0.code.hasSuffix(":math-as-source") })
            #expect(problems.allSatisfy { $0.span != nil })
        }
        #expect(!FileManager.default.fileExists(atPath: directory.path))
        // The same build publishes HTML alone.
        try Publisher.publish(build, targets: [.html], to: directory)
        try? FileManager.default.removeItem(at: directory)
    }
}

/// A thread-safe box for what a renderer saw.
final class Captured: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: (String, [String: [UInt8]])?
    var value: (String, [String: [UInt8]])? { lock.withLock { stored } }
    func set(_ main: String, _ files: [String: [UInt8]]) { lock.withLock { stored = (main, files) } }
}
