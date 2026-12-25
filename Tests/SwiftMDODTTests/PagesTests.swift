// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftMD
import SwiftMDTestSupport
import Testing

@testable import SwiftMDODT

private func pages(cover: Bool = false, chapters: Bool = true) -> ODTPages {
    ODTPages(
        automaticStyles: "<style:page-layout style:name=\"L\"/>",
        masterStyles: ["Cover", "Text", "Chapter"].map {
            "<style:master-page style:name=\"\($0)\" style:page-layout-name=\"L\"/>"
        }.joined(),
        pictures: [.init(path: "Pictures/page-1.svg", mediaType: "image/svg+xml", data: Data("<svg/>".utf8))],
        cover: cover ? .init(master: "Cover", lines: ["A & B", "Author"], textColor: "#FFFFFF") : nil,
        textMaster: "Text", chapterMaster: chapters ? "Chapter" : nil, firstPageNumber: 5, columnWidth: 200)
}

private func write(_ markdown: String, _ pages: ODTPages) throws -> Data {
    try ODTWriter(options: ODTOptions(pages: pages)).write(try SemanticDocument(markdown: markdown), title: "T").value
}

private func masters(_ data: Data) -> [String] {
    (TestSupport.text(data, "content.xml") ?? "").matches(of: /style:master-page-name="([A-Za-z]+)"/)
        .map { String($0.output.1) }
}

@Test func chaptersStartMasterPages() throws {
    let markdown = "- item\n\n# One\n\nText.\n\n# Two\n\n## Part\n"
    let data = try write(markdown, pages(cover: true))
    #expect(masters(data) == ["Cover", "Text", "Chapter", "Chapter"])
    #expect(masters(try write("# One\n", pages())) == ["Chapter"])
    #expect(masters(try write(markdown, pages(chapters: false))) == ["Text"])
    #expect(masters(try write("", pages())) == ["Text"])
    for entry in TestSupport.entries(data) where entry.name.hasSuffix(".xml") {
        #expect(TestSupport.isWellFormedXML(entry.data), "\(entry.name)")
    }
    let content = TestSupport.text(data, "content.xml") ?? ""
    #expect(content.contains("style:parent-style-name=\"Heading1\" style:master-page-name=\"Chapter\""))
    // Only the first paragraph sets the number.
    #expect(content.components(separatedBy: "style:page-number=\"5\"").count == 2)
    let styles = TestSupport.text(data, "styles.xml") ?? ""
    #expect(styles.contains("style:name=\"Chapter\""))
    #expect(!styles.contains("style:name=\"Standard\""))
}

@Test func aTableAtTheStartGetsAPage() throws {
    let content = TestSupport.text(try write("| a |\n|---|\n| b |\n", pages()), "content.xml") ?? ""
    #expect(content.contains("<text:p text:style-name=\"PageStart1\"/><table:table"))
}

@Test func pagePicturesBelongToThePackage() throws {
    let data = try write("Text.", pages())
    #expect(TestSupport.entries(data).contains { $0.name == "Pictures/page-1.svg" })
    #expect(
        TestSupport.text(data, "META-INF/manifest.xml")?.contains(
            "manifest:full-path=\"Pictures/page-1.svg\" manifest:media-type=\"image/svg+xml\"") == true)
}

@Test func collidingPagePartsAreRefused() throws {
    var invalid: [ODTPages] = []
    for path in ["Pictures/image-0001.png", "content.xml", "Pictures/../a.svg"] {
        var pages = pages()
        pages.pictures[0].path = path
        invalid.append(pages)
    }
    var master = pages()
    master.textMaster = "\"/>"
    var number = pages()
    number.firstPageNumber = 0
    for pages in invalid + [master, number] {
        #expect(throws: ODTError.invalidOptions) { try write("Text.", pages) }
    }
}

@Test func anOpeningStandsBeforeTheChapters() throws {
    func write(_ markdown: String) throws -> Data {
        let opening = DocumentOpening(title: "T", contents: TableOfContents())
        return try ODTWriter(options: ODTOptions(pages: pages(), opening: opening))
            .write(try SemanticDocument(markdown: markdown), title: "T").value
    }
    #expect(masters(try write("# One\n")) == ["Text", "Chapter"])
    #expect(masters(try write("Before.\n\n# One\n")) == ["Text", "Chapter"])
    #expect(masters(try write("")) == ["Text"])
    let content = TestSupport.text(try write("# One\n"), "content.xml") ?? ""
    #expect(TestSupport.isWellFormedXML(Data(content.utf8)) && content.contains("style:position=\"200.00pt\""))
}

private let marked = "Before.\n\n<!-- page: landscape -->\n\nWide.\n\nMore.\n\n<!-- page: end -->\n\nAfter.\n\n<!-- page: index -->\n\n# Index\n\n<!-- page: end -->\n"

@Test func partsStartMasterPages() throws {
    var pages = pages()
    pages.parts = [
        .landscape: .init(master: "Wide", chapterMaster: "WideChapter", columnWidth: 300),
        .index: .init(master: "Index", chapterMaster: "IndexChapter", columnWidth: 100),
    ]
    #expect(masters(try write(marked, pages)) == ["Text", "Wide", "Text", "IndexChapter"])
    pages.continuationMaster = "Next"
    #expect(masters(try write(marked, pages)) == ["Text", "Wide", "Next", "IndexChapter"])
    #expect(masters(try write("<!-- page: index -->\n\nA\n\n<!-- page: end -->\n\n# One\n", pages)) == ["Index", "Chapter"])
    pages.parts = [:]
    let output = try ODTWriter(options: ODTOptions(pages: pages)).write(try SemanticDocument(markdown: marked), title: "T")
    #expect(masters(output.value) == ["Text", "Chapter"])
    #expect(output.diagnostics.compactMap(\.fallback) == [.pagePartAsText, .pagePartAsText])
    pages.parts = [.index: .init(master: "\"/>", columnWidth: 100)]
    #expect(throws: ODTError.invalidOptions) { try write("A", pages) }
}

@Test func partsNeedNoPageStyle() throws {
    let data = try ODTWriter().write(try SemanticDocument(markdown: marked), title: "T").value
    #expect(masters(data) == ["Standard", "LandscapePages", "Standard", "IndexPages"])
    let styles = TestSupport.text(data, "styles.xml") ?? ""
    #expect(TestSupport.isWellFormedXML(Data(styles.utf8)))
    #expect(styles.contains("fo:page-width=\"29.7cm\" fo:page-height=\"21cm\" style:print-orientation=\"landscape\""))
    #expect(styles.contains("fo:column-count=\"2\""))
}
