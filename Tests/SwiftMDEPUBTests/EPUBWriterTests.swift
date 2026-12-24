// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftMD
import SwiftMDTestSupport
import Testing

@testable import SwiftMDEPUB

private let metadata = EPUBMetadata(
    title: "Grüße & mehr", language: "de",
    identifier: "urn:uuid:7c8d2f8e-6f63-4b1b-9a43-0d0f5e8d1a11",
    modified: Date(timeIntervalSince1970: 1_735_689_600), author: "A. Autor")

private func write(
    _ markdown: String, artifacts: ArtifactStore = .empty, options: EPUBOptions = EPUBOptions(),
    metadata: EPUBMetadata = metadata
) throws -> WriterOutput<Data> {
    try EPUBWriter(options: options).write(
        try SemanticDocument(markdown: markdown), metadata: metadata,
        artifacts: artifacts)
}

private let sample = """
    # Erstes Kapitel

    Text mit *Betonung*, einer Fußnote[^n] und [einem Link](https://www.w3.org/TR/epub-33/) [zurück](#teil-b).

    ## Teil A

    > [!NOTE]
    > Hinweis.

    - [x] erledigt
    - offen

    ### Tiefer

    | a | b |
    | - | - |
    | 1 | 2 |

    ## Teil B

    ![Bild](figure.png) und $x^2$.

    # Zweites Kapitel

    <span>raw</span>

    [^n]: Die Fußnote.
    """

private func artifacts() -> ArtifactStore {
    var store = ArtifactStore()
    store.add(Artifact(data: TestSupport.png, format: .png), for: .image(destination: "figure.png"))
    store.add(
        Artifact(
            data: Data(
                "<math xmlns=\"http://www.w3.org/1998/Math/MathML\"><msup><mi>x</mi><mn>2</mn></msup></math>".utf8),
            format: .mathML), for: .math(tex: "x^2", display: false))
    return store
}

@Test func packageIsDeterministicAndPassesEPUBCheck() throws {
    let output = try write(sample, artifacts: artifacts())
    #expect(output.value == (try write(sample, artifacts: artifacts()).value))
    let entries = TestSupport.entries(output.value)
    #expect(
        entries.map(\.name) == [
            "mimetype", "META-INF/container.xml", "EPUB/package.opf", "EPUB/nav.xhtml", "EPUB/content.xhtml",
            "EPUB/style.css", "EPUB/images/image-0001.png",
        ])
    #expect(entries[0].data == Data("application/epub+zip".utf8))
    for entry in entries
    where entry.name.hasSuffix(".xml") || entry.name.hasSuffix(".opf") || entry.name.hasSuffix(".xhtml") {
        #expect(TestSupport.isWellFormedXML(entry.data), "\(entry.name) is not well-formed")
    }
    let package = TestSupport.text(output.value, "EPUB/package.opf") ?? ""
    #expect(
        package.contains(
            "<dc:title>Grüße &amp; mehr</dc:title><dc:language>de</dc:language><dc:creator>A. Autor</dc:creator>"))
    #expect(package.contains("<meta property=\"dcterms:modified\">2025-01-01T00:00:00Z</meta>"))
    #expect(package.contains("href=\"content.xhtml\" media-type=\"application/xhtml+xml\" properties=\"mathml\""))
    #expect(package.contains("<item id=\"image-1\" href=\"images/image-0001.png\" media-type=\"image/png\"/>"))
    let content = TestSupport.text(output.value, "EPUB/content.xhtml") ?? ""
    #expect(content.contains("<img src=\"images/image-0001.png\" alt=\"Bild\"/>"))
    #expect(content.contains("<a href=\"#teil-b\">zurück</a>"))
    #expect(output.diagnostics.compactMap(\.fallback) == [.htmlAsText, .htmlAsText])
    _ = try TestSupport.epubCheck(output.value)
}

@Test func navigationNestsHeadings() throws {
    let output = try write(sample)
    let navigation = TestSupport.text(output.value, "EPUB/nav.xhtml") ?? ""
    #expect(
        navigation.contains(
            """
            <ol>
            <li><a href="content.xhtml#erstes-kapitel">Erstes Kapitel</a>
            <ol>
            <li><a href="content.xhtml#teil-a">Teil A</a>
            <ol>
            <li><a href="content.xhtml#tiefer">Tiefer</a></li>
            </ol></li>
            <li><a href="content.xhtml#teil-b">Teil B</a></li>
            </ol></li>
            <li><a href="content.xhtml#zweites-kapitel">Zweites Kapitel</a></li>
            </ol>
            """))
    let flat = TestSupport.text(try write("No headings.\n").value, "EPUB/nav.xhtml") ?? ""
    #expect(flat.contains("<ol><li><a href=\"content.xhtml\">Grüße &amp; mehr</a></li></ol>"))
    _ = try TestSupport.epubCheck(try write("## Starts deep\n\n# Then top\n\n### Skips\n").value)
}

@Test func sourceIsIncludedOnlyWhenAsked() throws {
    let output = try write("Text.\n", options: EPUBOptions(includesSource: true))
    #expect(TestSupport.text(output.value, "EPUB/source.md") == "Text.\n")
    #expect(
        (TestSupport.text(output.value, "EPUB/package.opf") ?? "").contains(
            "<link rel=\"alternate\" href=\"source.md\""))
    #expect(TestSupport.text(try write("Text.\n").value, "EPUB/source.md") == nil)
    _ = try TestSupport.epubCheck(output.value)
}

@Test func metadataIsChecked() throws {
    var bad = metadata
    bad.title = "  "
    #expect(throws: EPUBError.invalidMetadata) { try write("x", metadata: bad) }
    bad = metadata
    bad.language = "de_DE"
    #expect(throws: EPUBError.invalidMetadata) { try write("x", metadata: bad) }
    bad = metadata
    bad.identifier = ""
    #expect(throws: EPUBError.invalidMetadata) { try write("x", metadata: bad) }
}

@Test func aBookShowsOneOfTwoAppearances() throws {
    let request = ArtifactRequest.diagram(language: "mermaid", source: "A\n")
    var artifacts = ArtifactStore()
    artifacts.add(Artifact(data: TestSupport.svg, format: .svg, appearance: .light), for: request)
    artifacts.add(Artifact(data: TestSupport.svg + Data(" ".utf8), format: .svg, appearance: .dark), for: request)
    let entries = TestSupport.entries(try write("```mermaid\nA\n```\n", artifacts: artifacts).value)
    func text(_ name: String) throws -> String {
        String(decoding: try #require(entries.first { $0.name == name }).data, as: UTF8.self)
    }
    // The content has both pictures, so the style sheet must hide one in each color scheme.
    let content = try text("EPUB/content.xhtml")
    #expect(content.contains("appearance-light") && content.contains("appearance-dark"))
    let css = try text("EPUB/style.css")
    #expect(css.contains("\nimg.appearance-dark { display: none; }"))
    #expect(css.contains("@media (prefers-color-scheme: dark) { img.appearance-light { display: none; }"))
}
