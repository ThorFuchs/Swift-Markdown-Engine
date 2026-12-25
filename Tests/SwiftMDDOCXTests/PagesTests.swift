// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftMD
import SwiftMDTestSupport
import Testing

@testable import SwiftMDDOCX

private func section(_ name: String) -> DOCXPages.Section {
    func properties(_ position: String) -> String {
        "<w:sectPr><w:headerReference w:type=\"default\" r:id=\"rIdPage1\"/><w:pgSz w:w=\"9000\" w:h=\"12000\"/>"
            + "<!--\(name) \(position)--></w:sectPr>"
    }
    return .init(first: properties("first"), following: properties("following"))
}

private func pages(cover: Bool = false, chapters: Bool = true) -> DOCXPages {
    DOCXPages(
        files: [
            .init(
                kind: .header, name: "page-header1.xml", relationshipID: "rIdPage1",
                xml: "<w:hdr xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\"><w:p/></w:hdr>")
        ],
        background: "<w:background w:color=\"F8F7F2\"/>", settings: "<w:mirrorMargins/>",
        cover: cover ? .init(section: section("cover"), lines: ["A & B", "Author"], textColor: "FFFFFF") : nil,
        text: section("text"), chapter: chapters ? section("chapter") : nil, columnWidth: 200)
}

private func write(_ markdown: String, _ pages: DOCXPages?) throws -> Data {
    try DOCXWriter(options: DOCXOptions(pages: pages)).write(try SemanticDocument(markdown: markdown), title: "T").value
}

/// The names in the section properties, in order.
private func sections(_ data: Data) -> [String] {
    (TestSupport.text(data, "word/document.xml") ?? "").matches(of: /<!--([a-z ]+)-->/).map { String($0.output.1) }
}

@Test func chaptersBecomeSections() throws {
    let markdown = "Before.\n\n# One\n\n| a |\n|---|\n| b |\n\n# Two\n\n## Part\n\nText.\n"
    let data = try write(markdown, pages(cover: true))
    #expect(sections(data) == ["cover first", "text following", "chapter following", "chapter following"])
    #expect(sections(try write("# One\n\nText.\n\n# Two\n", pages())) == ["chapter first", "chapter following"])
    #expect(sections(try write(markdown, pages(chapters: false))) == ["text first"])
    #expect(sections(try write("", pages())) == ["text first"])
    #expect(sections(try write("", pages(cover: true))) == ["cover first", "text following"])
    for entry in TestSupport.entries(data) { #expect(TestSupport.isWellFormedXML(entry.data), "\(entry.name)") }
    let body = TestSupport.text(data, "word/document.xml") ?? ""
    #expect(body.contains("<w:background w:color=\"F8F7F2\"/><w:body>"))
    #expect(body.contains("<w:color w:val=\"FFFFFF\"/></w:rPr><w:t xml:space=\"preserve\">A &amp; B</w:t>"))
    // A section's properties stand in its last paragraph, and after a table in one of their own.
    #expect(body.contains("<w:pStyle w:val=\"Subtitle\"/><w:sectPr>"))
    #expect(body.contains("</w:tbl><w:p><w:pPr><w:spacing"))
    // Tables fit the column: 200 pt are 4000 twips.
    #expect(body.contains("<w:tblW w:w=\"4000\" w:type=\"dxa\"/>"))
}

@Test func pageFilesBelongToThePackage() throws {
    let data = try write("# One\n", pages())
    #expect(TestSupport.entries(data).contains { $0.name == "word/page-header1.xml" })
    #expect(TestSupport.text(data, "[Content_Types].xml")?.contains("wordprocessingml.header+xml") == true)
    #expect(
        TestSupport.text(data, "word/_rels/document.xml.rels")?.contains(
            "Id=\"rIdPage1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/header\"")
            == true)
    #expect(TestSupport.text(data, "word/settings.xml")?.contains("<w:mirrorMargins/><w:compat>") == true)
}

@Test func collidingPagePartsAreRefused() throws {
    var invalid: [DOCXPages] = []
    for name in ["styles.xml", "../a.xml", "a.txt"] {
        var pages = pages()
        pages.files[0].name = name
        invalid.append(pages)
    }
    var identifier = pages()
    identifier.files[0].relationshipID = "rId5"
    var twice = pages()
    twice.files += twice.files
    var level = pages()
    level.chapterLevel = 7
    var color = pages(cover: true)
    color.cover?.textColor = "\"/>"
    for pages in invalid + [identifier, twice, level, color] {
        #expect(throws: DOCXError.invalidOptions) { try write("Text.", pages) }
    }
}

@Test func anOpeningStandsBeforeTheChapters() throws {
    func write(_ markdown: String) throws -> Data {
        let opening = DocumentOpening(title: "T", contents: TableOfContents())
        return try DOCXWriter(options: DOCXOptions(pages: pages(cover: true), opening: opening))
            .write(try SemanticDocument(markdown: markdown), title: "T").value
    }
    #expect(sections(try write("# One\n")) == ["cover first", "text following", "chapter following"])
    #expect(sections(try write("Before.\n\n# One\n")) == ["cover first", "text following", "chapter following"])
    #expect(sections(try write("")) == ["cover first", "text following"])
    // The numbers stand at the edge of the column.
    let body = TestSupport.text(try write("# One\n"), "word/document.xml") ?? ""
    #expect(TestSupport.isWellFormedXML(Data(body.utf8)) && body.contains("w:leader=\"dot\" w:pos=\"4000\"/>"))
}

private let marked = "Before.\n\n<!-- page: landscape -->\n\n| a |\n|---|\n| b |\n\n<!-- page: end -->\n\nAfter.\n\n# One\n\n<!-- page: index -->\n\n# Two\n\nText.\n\n<!-- page: end -->\n"

@Test func partsHaveSections() throws {
    var pages = pages()
    pages.parts = [
        .landscape: .init(section: section("landscape"), chapter: section("wide chapter"), columnWidth: 300),
        .index: .init(section: section("index"), chapter: section("index chapter"), columnWidth: 100),
    ]
    pages.continuation = section("continuation")
    let data = try write(marked, pages)
    #expect(
        sections(data) == [
            "text first", "landscape following", "continuation following", "chapter following", "index chapter following",
        ])
    let body = TestSupport.text(data, "word/document.xml") ?? ""
    #expect(TestSupport.isWellFormedXML(Data(body.utf8)) && !body.contains("&lt;!--"))
    // Tables fit the column of their part.
    #expect(body.contains("<w:tblW w:w=\"6000\" w:type=\"dxa\"/>"))
    let start = "<!-- page: index -->\n\nText.\n\n<!-- page: end -->\n"
    #expect(sections(try write(start, pages)) == ["index first"])
    pages.parts[.index]?.columnWidth = 0
    #expect(throws: DOCXError.invalidOptions) { try write(start, pages) }
}

@Test func partsWithoutPagesRunOn() throws {
    let output = try DOCXWriter(options: DOCXOptions(pages: pages()))
        .write(try SemanticDocument(markdown: marked), title: "T")
    #expect(sections(output.value) == ["text first", "chapter following", "chapter following"])
    #expect(output.diagnostics.compactMap(\.fallback) == [.pagePartAsText, .pagePartAsText])
}

@Test func partsNeedNoPageStyle() throws {
    let body = TestSupport.text(try write(marked, nil), "word/document.xml") ?? ""
    #expect(TestSupport.isWellFormedXML(Data(body.utf8)))
    #expect(body.contains("<w:pgSz w:w=\"16838\" w:h=\"11906\" w:orient=\"landscape\"/>"))
    #expect(body.contains("<w:cols w:num=\"2\" w:space=\"360\"/></w:sectPr>"))
    #expect(body.components(separatedBy: "<w:sectPr>").count == 5)
}
