// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftMD
import SwiftMDTestSupport
import Testing

@testable import SwiftMDDOCX

private func write(_ markdown: String, artifacts: ArtifactStore = .empty, options: DOCXOptions = DOCXOptions())
    throws -> WriterOutput<Data>
{
    try DOCXWriter(options: options).write(
        try SemanticDocument(markdown: markdown), title: "Test", artifacts: artifacts)
}

private func part(_ output: WriterOutput<Data>, _ name: String = "word/document.xml") -> String {
    TestSupport.text(output.value, name) ?? ""
}

@Test func packageLayoutIsDeterministicAndWellFormed() throws {
    let markdown = "# Grüße & Titel\n\nText with  two spaces\tand a tab.\n"
    let output = try write(markdown)
    #expect(output.value == (try write(markdown).value))
    let entries = TestSupport.entries(output.value)
    #expect(
        entries.map(\.name) == [
            "[Content_Types].xml", "_rels/.rels", "docProps/core.xml", "docProps/app.xml", "word/document.xml",
            "word/_rels/document.xml.rels", "word/styles.xml", "word/settings.xml",
        ])
    for entry in entries {
        #expect(TestSupport.isWellFormedXML(entry.data), "\(entry.name) is not well-formed")
    }
    let body = part(output)
    #expect(
        body.contains("<w:pStyle w:val=\"Heading1\"/></w:pPr><w:bookmarkStart w:id=\"1\" w:name=\"_md_heading_1\"/>"))
    #expect(body.contains("Grüße &amp; Titel"))
    #expect(body.contains("<w:t xml:space=\"preserve\">Text with  two spaces</w:t><w:tab/>"))
    #expect(body.contains("<w:pgSz w:w=\"11906\" w:h=\"16838\"/>"))
    #expect(part(output, "docProps/core.xml").contains("<dc:title>Test</dc:title>"))
    #expect(part(output, "word/settings.xml").contains("w:name=\"compatibilityMode\""))
    #expect(output.diagnostics.isEmpty)
}

@Test func artifactsAreEmbeddedOnceAndSized() throws {
    var artifacts = ArtifactStore()
    artifacts.add(Artifact(data: TestSupport.png, format: .png), for: .image(destination: "figure.png"))
    artifacts.add(Artifact(data: TestSupport.jpeg, format: .jpeg), for: .image(destination: "../photo.jpg"))
    artifacts.add(
        Artifact(data: TestSupport.png, format: .png, size: ArtifactSize(width: 20, height: 10), baseline: 3),
        for: .math(tex: "x^2", display: false))
    artifacts.add(
        Artifact(data: TestSupport.jpeg, format: .jpeg, size: ArtifactSize(width: 900, height: 300)),
        for: .diagram(language: "mermaid", source: "graph TD\n"))
    artifacts.add(
        Artifact(data: TestSupport.svg, format: .svg), for: .diagram(language: "mermaid", source: "graph TD\n"))
    let markdown =
        "![A & B](figure.png \"PNG\") ![Foto](../photo.jpg) again ![x](figure.png) and $x^2$.\n\n```mermaid\ngraph TD\n```\n"
    let output = try write(markdown, artifacts: artifacts)
    let entries = TestSupport.entries(output.value)
    #expect(
        entries.map(\.name).suffix(3) == [
            "word/media/image-0001.png", "word/media/image-0002.jpg", "word/media/image-0003.svg",
        ])
    #expect(entries.first { $0.name == "word/media/image-0002.jpg" }?.data == TestSupport.jpeg)
    let body = part(output)
    #expect(body.components(separatedBy: "<a:blip r:embed=\"rId5\"").count == 4)
    // 64 × 32 pixels at 96 dpi are 48 × 24 points.
    #expect(body.contains("<wp:extent cx=\"609600\" cy=\"304800\"/>"))
    #expect(body.contains("descr=\"A &amp; B\" title=\"PNG\""))
    #expect(body.contains("<w:position w:val=\"-6\"/>"))
    // The 900 pt diagram is scaled down to the A4 text width, 451.3 pt.
    #expect(body.contains("<wp:extent cx=\"5731510\" cy=\"1910503\"/>"))
    #expect(body.contains("<asvg:svgBlip") && body.contains("r:embed=\"rId7\"/></a:ext>"))
    #expect(!body.contains("../photo.jpg"))
    let types = part(output, "[Content_Types].xml")
    for format in [
        "png\" ContentType=\"image/png", "jpg\" ContentType=\"image/jpeg", "svg\" ContentType=\"image/svg+xml",
    ] {
        #expect(types.contains("<Default Extension=\"\(format)\"/>"))
    }
    let relationships = part(output, "word/_rels/document.xml.rels")
    #expect(
        relationships.contains(
            "Id=\"rId5\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/image\" Target=\"media/image-0001.png\""
        ))
    #expect(output.diagnostics.isEmpty)
}

@Test func missingArtifactsFallBackAndAreReported() throws {
    var artifacts = ArtifactStore()
    // Word cannot show an SVG without a raster fallback.
    artifacts.add(
        Artifact(data: TestSupport.svg, format: .svg, size: ArtifactSize(width: 4, height: 4)),
        for: .math(tex: "a", display: false))
    let markdown =
        "![Alt](missing.png) $a$\n\n$$\nb\n$$\n\n```mermaid\nA\n```\n\n<div>x</div>\n\n[site](ftp://x) [web](https://example.com) [gone](#nowhere)\n"
    let output = try write(markdown, artifacts: artifacts)
    let body = part(output)
    #expect(body.contains("[Alt]"))
    #expect(body.contains("$a$"))
    #expect(body.contains("<w:pStyle w:val=\"Code\"/></w:pPr><w:r><w:t xml:space=\"preserve\">b</w:t>"))
    #expect(body.contains("&lt;div&gt;x&lt;/div&gt;"))
    #expect(body.contains(" (ftp://x)"))
    #expect(body.contains("<w:hyperlink r:id=\"rId5\" w:history=\"1\"><w:r><w:rPr><w:rStyle w:val=\"Hyperlink\"/>"))
    #expect(
        part(output, "word/_rels/document.xml.rels").contains("Target=\"https://example.com\" TargetMode=\"External\""))
    #expect(
        output.diagnostics.compactMap(\.fallback) == [
            .imageAsText, .mathAsSource, .mathAsSource, .diagramAsSource, .htmlAsText, .linkAsText, .linkAsText,
        ])
    #expect(output.diagnostics.allSatisfy { $0.byteRange != nil })
}

@Test func internalLinksTargetHeadingBookmarks() throws {
    let body = part(try write("[Go](#später) [Back](#intro)\n\n# Intro\n\n## Später\n"))
    #expect(body.contains("<w:hyperlink w:anchor=\"_md_heading_2\" w:history=\"1\">"))
    #expect(body.contains("<w:hyperlink w:anchor=\"_md_heading_1\" w:history=\"1\">"))
    #expect(body.contains("<w:bookmarkStart w:id=\"2\" w:name=\"_md_heading_2\"/>"))
}

@Test func footnotesAreNativeNotes() throws {
    var artifacts = ArtifactStore()
    artifacts.add(Artifact(data: TestSupport.png, format: .png), for: .image(destination: "n.png"))
    let output = try write(
        "One[^a] two[^b] again[^a].\n\n[^a]: First *note* ![n](n.png) [x](https://x.org).\n[^b]: Second.\n",
        artifacts: artifacts)
    let body = part(output)
    #expect(body.contains("<w:footnoteReference w:id=\"1\"/>") && body.contains("<w:footnoteReference w:id=\"2\"/>"))
    #expect(body.contains("<w:rStyle w:val=\"FootnoteReference\"/></w:rPr><w:t xml:space=\"preserve\">1</w:t>"))
    let notes = part(output, "word/footnotes.xml")
    #expect(TestSupport.isWellFormedXML(Data(notes.utf8)))
    #expect(
        notes.contains(
            "<w:footnote w:id=\"1\"><w:p><w:pPr><w:pStyle w:val=\"FootnoteText\"/></w:pPr><w:r><w:rPr><w:rStyle w:val=\"FootnoteReference\"/></w:rPr><w:footnoteRef/></w:r>"
        ))
    #expect(notes.contains("<w:i/></w:rPr><w:t xml:space=\"preserve\">note</w:t>"))
    #expect(notes.contains("<a:blip r:embed=\"rId1\""))
    let relationships = part(output, "word/_rels/footnotes.xml.rels")
    #expect(relationships.contains("Id=\"rId1\"") && relationships.contains("Id=\"rId2\""))
    #expect(part(output, "word/settings.xml").contains("<w:footnotePr>"))
    #expect(part(output, "word/_rels/document.xml.rels").contains("Target=\"footnotes.xml\""))
}

@Test func alertsListsTasksAndTables() throws {
    let markdown =
        "> [!CAUTION]\n> Hot.\n\n3) three\n4) four\n\n- [x] done\n- ```\n  code\n  ```\n\n| a | b |\n| :-: | -: |\n| 1 | 2 |\n"
    let output = try write(markdown)
    let body = part(output)
    #expect(body.contains("<w:pStyle w:val=\"AlertTitle\"/></w:pPr><w:r><w:t xml:space=\"preserve\">Caution</w:t>"))
    #expect(body.contains("<w:pStyle w:val=\"Alert\"/></w:pPr><w:r><w:t xml:space=\"preserve\">Hot.</w:t>"))
    #expect(body.contains("<w:numPr><w:ilvl w:val=\"0\"/><w:numId w:val=\"1\"/></w:numPr>"))
    #expect(body.contains("☒ </w:t></w:r><w:r><w:t xml:space=\"preserve\">done"))
    // A list item that starts with code gets its marker on an empty paragraph.
    #expect(
        body.contains(
            "<w:numId w:val=\"2\"/></w:numPr><w:spacing w:after=\"40\"/></w:pPr></w:p><w:p><w:pPr><w:pStyle w:val=\"Code\"/><w:ind w:left=\"720\"/>"
        ))
    #expect(body.contains("<w:trPr><w:tblHeader/></w:trPr>"))
    #expect(body.contains("<w:pStyle w:val=\"TableHeader\"/><w:jc w:val=\"center\"/>"))
    #expect(body.contains("<w:pStyle w:val=\"TableText\"/><w:jc w:val=\"right\"/>"))
    let numbering = part(output, "word/numbering.xml")
    #expect(numbering.contains("<w:start w:val=\"3\"/><w:numFmt w:val=\"decimal\"/><w:lvlText w:val=\"%1)\"/>"))
    #expect(numbering.contains("<w:numFmt w:val=\"bullet\"/>"))
    #expect(TestSupport.isWellFormedXML(Data(numbering.utf8)))
}

@Test func invalidCharactersAreReplacedAndOptionsChecked() throws {
    let output = try write("Bell \u{7} here.\n")
    #expect(part(output).contains("Bell \u{FFFD} here."))
    #expect(output.diagnostics.map(\.code) == [.invalidCharacter])
    #expect(throws: DOCXError.invalidOptions) { try write("x", options: DOCXOptions(bodyFontSize: 40)) }
    let letter = try write("x", options: DOCXOptions(paper: .letter, bodyFontSize: 12, headingPageBreak: true))
    #expect(part(letter).contains("<w:pgSz w:w=\"12240\" w:h=\"15840\"/>"))
    let styles = part(letter, "word/styles.xml")
    #expect(styles.contains("<w:pageBreakBefore/>") && styles.contains("<w:sz w:val=\"24\"/>"))
}

@Test func libreOfficeReadsTheDocument() throws {
    var artifacts = ArtifactStore()
    artifacts.add(Artifact(data: TestSupport.png, format: .png), for: .image(destination: "p.png"))
    let markdown =
        "# Überschrift\n\nText[^n] mit ![Bild](p.png) und [Link](https://example.org).\n\n> [!NOTE]\n> Hinweis.\n\n1. eins\n2. zwei\n\n| a | b |\n| - | - |\n| 1 | 2 |\n\n[^n]: Fußnote.\n"
    let output = try write(markdown, artifacts: artifacts)
    guard let text = try TestSupport.libreOfficeHTML(output.value, extension: "docx") else { return }
    for expected in ["Überschrift", "Note", "Hinweis.", "Fußnote.", "<img", "href=\"https://example.org/\"", "zwei"] {
        #expect(text.contains(expected), "LibreOffice text lacks \(expected): \(text)")
    }
}
