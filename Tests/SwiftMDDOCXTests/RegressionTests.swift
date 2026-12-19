// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftMD
import SwiftMDTestSupport
import Testing

@testable import SwiftMDDOCX

private func docx(_ markdown: String, artifacts: ArtifactStore = .empty) throws -> WriterOutput<Data> {
    try DOCXWriter().write(try SemanticDocument(markdown: markdown), title: "Test", artifacts: artifacts)
}

@Test func nestedNotesLinksAndLargeStarts() throws {
    let markdown = """
        # Kopf

        [hoch](#kopf) [weg](#fehlt) [web](<https://e.org/a b>)

        999999999. groß

        Notiz[^a] und[^b].

        [^a]: Erste[^b] und[^a].

        [^b]: Zweite.
        """
    let output = try docx(markdown)
    let document = TestSupport.text(output.value, "word/document.xml") ?? ""
    let notes = TestSupport.text(output.value, "word/footnotes.xml") ?? ""
    let relationships = TestSupport.text(output.value, "word/_rels/document.xml.rels") ?? ""
    let numbering = TestSupport.text(output.value, "word/numbering.xml") ?? ""
    #expect(!notes.contains("<w:footnoteReference"), "notes nest: \(notes)")
    #expect(notes.contains("Zweite."))
    #expect(relationships.contains("Target=\"https://e.org/a%20b\""))
    #expect(document.contains(" (#fehlt)"))
    #expect(numbering.contains("<w:start w:val=\"32767\"/>"))
    guard let html = try TestSupport.libreOfficeHTML(output.value, extension: "docx") else { return }
    for expected in ["Zweite.", "Erste"] {
        #expect(html.contains(expected), "LibreOffice text lacks \(expected): \(html)")
    }
}

@Test func picturesWithInvalidSizesAreWritten() throws {
    var artifacts = ArtifactStore()
    let sizes: [ArtifactSize] = [
        ArtifactSize(width: .infinity, height: 10), ArtifactSize(width: .nan, height: 1),
        ArtifactSize(width: 1e300, height: 1), ArtifactSize(width: -5, height: 3),
    ]
    for (index, size) in sizes.enumerated() {
        artifacts.add(
            Artifact(data: TestSupport.png, format: .png, size: size), for: .image(destination: "\(index).png"))
    }
    let output = try docx("![a](0.png) ![b](1.png) ![c](2.png) ![d](3.png)\n", artifacts: artifacts)
    #expect(TestSupport.isWellFormedXML(Data((TestSupport.text(output.value, "word/document.xml") ?? "").utf8)))
}
