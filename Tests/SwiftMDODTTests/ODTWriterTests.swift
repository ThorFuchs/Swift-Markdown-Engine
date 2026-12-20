// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftMD
import SwiftMDTestSupport
import Testing

@testable import SwiftMDODT

private func write(_ markdown: String, artifacts: ArtifactStore = .empty, options: ODTOptions = ODTOptions())
    throws -> WriterOutput<Data>
{
    try ODTWriter(options: options).write(try SemanticDocument(markdown: markdown), title: "Test", artifacts: artifacts)
}

private func content(_ output: WriterOutput<Data>) -> String {
    TestSupport.text(output.value, "content.xml") ?? ""
}

@Test func packageLayoutIsDeterministicAndWellFormed() throws {
    let output = try write("# Grüße & Titel\n\nText with  two spaces\tand a tab.\n")
    #expect(output.value == (try write("# Grüße & Titel\n\nText with  two spaces\tand a tab.\n").value))
    let entries = TestSupport.entries(output.value)
    #expect(entries.map(\.name) == ["mimetype", "content.xml", "styles.xml", "meta.xml", "META-INF/manifest.xml"])
    #expect(entries[0].data == Data("application/vnd.oasis.opendocument.text".utf8))
    for entry in entries.dropFirst() {
        #expect(TestSupport.isWellFormedXML(entry.data), "\(entry.name) is not well-formed")
    }
    let body = content(output)
    #expect(body.contains("<text:bookmark text:name=\"grüße--titel\"/>Grüße &amp; Titel"))
    #expect(body.contains("with<text:s text:c=\"2\"/>two spaces<text:tab/>and"))
    #expect(output.diagnostics.isEmpty)
}

@Test func artifactsAreEmbeddedOnceAndSized() throws {
    var artifacts = ArtifactStore()
    artifacts.add(Artifact(data: TestSupport.png, format: .png), for: .image(destination: "figure.png"))
    artifacts.add(Artifact(data: TestSupport.jpeg, format: .jpeg), for: .image(destination: "../photo.jpg"))
    artifacts.add(
        Artifact(data: TestSupport.svg, format: .svg, size: ArtifactSize(width: 20, height: 10), baseline: 3),
        for: .math(tex: "x^2", display: false))
    artifacts.add(
        Artifact(data: TestSupport.svg, format: .svg, size: ArtifactSize(width: 900, height: 300)),
        for: .diagram(language: "mermaid", source: "graph TD\n"))
    let markdown =
        "![A & B](figure.png \"PNG\") ![Foto](../photo.jpg) again ![x](figure.png) and $x^2$.\n\n```mermaid\ngraph TD\n```\n"
    let output = try write(markdown, artifacts: artifacts)
    let entries = TestSupport.entries(output.value)
    #expect(
        entries.map(\.name).suffix(3) == [
            "Pictures/image-0001.png", "Pictures/image-0002.jpg", "Pictures/image-0003.svg",
        ])
    #expect(entries.first { $0.name == "Pictures/image-0001.png" }?.data == TestSupport.png)
    let body = content(output)
    #expect(body.components(separatedBy: "xlink:href=\"Pictures/image-0001.png\"").count == 3)
    #expect(body.contains("svg:width=\"48.00pt\" svg:height=\"24.00pt\""))
    #expect(body.contains("<svg:title>PNG</svg:title><svg:desc>A &amp; B</svg:desc>"))
    #expect(body.contains("draw:style-name=\"InlineMath\"") && body.contains("svg:y=\"-7.00pt\""))
    // The 900 pt diagram is scaled down to the text width.
    #expect(body.contains("svg:width=\"451.00pt\" svg:height=\"150.33pt\""))
    #expect(!body.contains("../photo.jpg"))
    let manifest = TestSupport.text(output.value, "META-INF/manifest.xml") ?? ""
    #expect(manifest.contains("manifest:full-path=\"Pictures/image-0003.svg\" manifest:media-type=\"image/svg+xml\""))
    #expect(output.diagnostics.isEmpty)
}

@Test func missingArtifactsFallBackAndAreReported() throws {
    let markdown =
        "![Alt](missing.png) $a$\n\n$$\nb\n$$\n\n```mermaid\nA\n```\n\n<div>x</div>\n\n[site](ftp://x) [web](https://example.com)\n"
    let output = try write(markdown)
    let body = content(output)
    #expect(body.contains("[Alt]"))
    #expect(body.contains("$a$"))
    #expect(body.contains("<text:p text:style-name=\"Code\">b</text:p>"))
    #expect(body.contains("&lt;div&gt;x&lt;/div&gt;"))
    #expect(body.contains("site (ftp://x)"))
    #expect(body.contains("<text:a xlink:type=\"simple\" xlink:href=\"https://example.com\">web</text:a>"))
    #expect(
        output.diagnostics.compactMap(\.fallback) == [
            .imageAsText, .mathAsSource, .mathAsSource, .diagramAsSource, .htmlAsText, .linkAsText,
        ])
    #expect(output.diagnostics.allSatisfy { $0.byteRange != nil })
}

@Test func footnotesAreNativeNotes() throws {
    let body = content(try write("One[^a] two[^b] again[^a].\n\n[^a]: First *note*.\n[^b]: Second.\n"))
    #expect(
        body.contains(
            "<text:note text:id=\"ftn1\" text:note-class=\"footnote\"><text:note-citation>1</text:note-citation>"))
    #expect(
        body.contains(
            "<text:note-ref text:note-class=\"footnote\" text:reference-format=\"text\" text:ref-name=\"ftn1\">1</text:note-ref>"
        ))
    #expect(body.contains("First <text:span text:style-name=\"Italic\">note</text:span>."))
}

@Test func alertsListsTasksAndTables() throws {
    let markdown = "> [!CAUTION]\n> Hot.\n\n3) three\n4) four\n\n- [x] done\n\n| a | b |\n| :-: | -: |\n| 1 | 2 |\n"
    let body = content(try write(markdown))
    #expect(
        body.contains(
            "<text:p text:style-name=\"AlertTitle\">Caution</text:p><text:p text:style-name=\"Alert\">Hot.</text:p>"))
    #expect(body.contains("<text:list text:style-name=\"NumberParen\"><text:list-item text:start-value=\"3\">"))
    #expect(body.contains("☒ done"))
    #expect(body.contains("<table:table-header-rows><table:table-row>"))
    #expect(body.contains("text:style-name=\"HeaderCenter\"") && body.contains("text:style-name=\"CellRight\""))
}

@Test func invalidCharactersAreReplacedAndOptionsChecked() throws {
    let output = try write("Bell \u{7} here.\n")
    #expect(content(output).contains("Bell \u{FFFD} here."))
    #expect(output.diagnostics.map(\.code) == [.invalidCharacter])
    #expect(throws: ODTError.invalidOptions) { try write("x", options: ODTOptions(bodyFontSize: 40)) }
    let letter = try write("x", options: ODTOptions(paper: .letter, headingPageBreak: true))
    let styles = TestSupport.text(letter.value, "styles.xml") ?? ""
    #expect(styles.contains("fo:page-width=\"8.5in\"") && styles.contains("fo:break-before=\"page\""))
}

@Test func libreOfficeReadsTheDocument() throws {
    var artifacts = ArtifactStore()
    artifacts.add(Artifact(data: TestSupport.png, format: .png), for: .image(destination: "p.png"))
    let markdown =
        "# Überschrift\n\nText[^n] mit ![Bild](p.png).\n\n> [!NOTE]\n> Hinweis.\n\n| a | b |\n| - | - |\n| 1 | 2 |\n\n[^n]: Fußnote.\n"
    let output = try write(markdown, artifacts: artifacts)
    guard let text = try TestSupport.libreOfficeHTML(output.value, extension: "odt") else { return }
    for expected in ["Überschrift", "Text", "Note", "Hinweis.", "Fußnote.", "<img"] {
        #expect(text.contains(expected), "LibreOffice text lacks \(expected): \(text)")
    }
}

@Test func mathMLBecomesEditableFormulaObjects() throws {
    let inline = "<math xmlns=\"http://www.w3.org/1998/Math/MathML\"><semantics><msup><mi>x</mi><mn>2</mn></msup>"
        + "<annotation encoding=\"application/x-tex\">x^2</annotation></semantics></math>"
    var artifacts = ArtifactStore()
    artifacts.add(Artifact(data: Data(inline.utf8), format: .mathML), for: .math(tex: "x^2", display: false))
    // A display formula with only a picture keeps the picture.
    artifacts.add(
        Artifact(data: TestSupport.svg, format: .svg, size: ArtifactSize(width: 40, height: 20)),
        for: .math(tex: "y", display: true))
    // MathML without a namespace gets one.
    artifacts.add(
        Artifact(data: Data("<math display=\"block\"><mi>z</mi></math>".utf8), format: .mathML),
        for: .math(tex: "z", display: true))
    let output = try write("Inline $x^2$ and again $x^2$.\n\n$$\ny\n$$\n\n$$\nz\n$$\n", artifacts: artifacts)
    let entries = TestSupport.entries(output.value)
    #expect(entries.map(\.name).suffix(4) == [
        "Pictures/image-0001.svg", "Object1/content.xml", "Object2/content.xml", "Object3/content.xml",
    ])
    for entry in entries.dropFirst() {
        #expect(TestSupport.isWellFormedXML(entry.data), "\(entry.name) is not well-formed")
    }
    #expect(TestSupport.text(output.value, "Object1/content.xml")?.contains("<annotation encoding=\"application/x-tex\">x^2") == true)
    #expect(TestSupport.text(output.value, "Object3/content.xml")?.contains(
        "<math xmlns=\"http://www.w3.org/1998/Math/MathML\" display=\"block\">") == true)
    let body = content(output)
    #expect(body.components(separatedBy: "<draw:object xlink:href=\"./Object").count == 4)
    #expect(body.contains("draw:style-name=\"Formula\" draw:name=\"Formula1\" text:anchor-type=\"as-char\""))
    #expect(body.contains("xlink:href=\"Pictures/image-0001.svg\""))
    let manifest = TestSupport.text(output.value, "META-INF/manifest.xml") ?? ""
    #expect(manifest.contains(
        "manifest:full-path=\"Object2/\" manifest:version=\"1.4\" manifest:media-type=\"application/vnd.oasis.opendocument.formula\""))
    #expect(manifest.contains("manifest:full-path=\"Object2/content.xml\" manifest:media-type=\"text/xml\""))
    #expect(output.diagnostics.isEmpty)
}

@Test func libreOfficeReadsFormulaObjects() throws {
    var artifacts = ArtifactStore()
    artifacts.add(
        Artifact(data: Data("<math xmlns=\"http://www.w3.org/1998/Math/MathML\"><mfrac><mi>a</mi><mi>b</mi></mfrac></math>".utf8),
            format: .mathML),
        for: .math(tex: "\\frac{a}{b}", display: false))
    let output = try write("Bruch $\\frac{a}{b}$ im Text.\n", artifacts: artifacts)
    guard let text = try TestSupport.libreOfficeHTML(output.value, extension: "odt") else { return }
    #expect(text.contains("Bruch") && text.contains("im Text"))
    // LibreOffice exports an embedded formula object as an image or as MathML.
    #expect(text.contains("<img") || text.contains("<math"), "\(text)")
}
