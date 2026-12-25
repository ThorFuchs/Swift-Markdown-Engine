// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftMD
import SwiftMDTestSupport
import Testing

@testable import SwiftMDHTML

private func body(_ markdown: String, artifacts: ArtifactStore = .empty, options: HTMLOptions = HTMLOptions())
    throws -> WriterOutput<HTMLBody>
{
    try HTMLWriter(options: options).body(try SemanticDocument(markdown: markdown), artifacts: artifacts)
}

private func isWellFormed(_ html: String) -> Bool {
    TestSupport.isWellFormedXML(Data("<root>\(html)</root>".utf8))
}

@Test func blocksMatchCommonMarkHTML() throws {
    let output = try body("# Title\n\nA *b* **c** ~~d~~ `e`  \nf\ng\n\n> q\n\n---\n\n2. two\n3. three\n\n- a\n\n- b\n")
    #expect(
        output.value.blocks.map(\.html) == [
            "<h1 id=\"title\">Title</h1>",
            "<p>A <em>b</em> <strong>c</strong> <del>d</del> <code>e</code><br/>\nf\ng</p>",
            "<blockquote>\n<p>q</p>\n</blockquote>",
            "<hr/>",
            "<ol start=\"2\">\n<li>two</li>\n<li>three</li>\n</ol>",
            "<ul>\n<li>\n<p>a</p>\n</li>\n<li>\n<p>b</p>\n</li>\n</ul>",
        ])
    #expect(output.value.blocks.map(\.byteRange?.lowerBound) == [0, 9, 38, 43, 48, 65])
    #expect(output.value.footnotes.isEmpty && output.value.resources.isEmpty && output.diagnostics.isEmpty)
    #expect(isWellFormed(output.value.html))
}

@Test func sourceMarkupIsNeverActive() throws {
    let markdown =
        "<script>alert(1)</script>\n\nx <b onclick=\"y\">z</b> [a](javascript:alert(1)) [b](https://e.org/?a=1&b=\"2\")\n"
    let output = try body(markdown)
    let html = output.value.html
    #expect(!html.contains("<script") && !html.contains("<b ") && !html.contains("href=\"javascript"))
    #expect(html.contains("<pre class=\"html\"><code>&lt;script&gt;alert(1)&lt;/script&gt;</code></pre>"))
    #expect(html.contains("a (javascript:alert(1))"))
    #expect(html.contains("<a href=\"https://e.org/?a=1&amp;b=%222%22\">b</a>"))
    #expect(output.diagnostics.compactMap(\.fallback) == [.htmlAsText, .htmlAsText, .htmlAsText, .linkAsText])
    let omitted = try body(markdown, options: HTMLOptions(rawHTML: .omit))
    #expect(omitted.value.blocks.first?.html == "")
    #expect(omitted.diagnostics.compactMap(\.fallback).filter { $0 == .htmlOmitted }.count == 3)
    #expect(isWellFormed(html))
}

private final class Recorder: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String] = []
    func append(_ value: String) { lock.withLock { storage.append(value) } }
    var values: [String] { lock.withLock { storage } }
}

@Test func rawHTMLFilterSeesBlocksAndSingleTags() throws {
    let seen = Recorder()
    let filter = HTMLRawFilter(identifier: "test") { html, placement in
        seen.append("\(placement):\(html)")
        return html.contains("script") ? nil : html.uppercased()
    }
    let markdown = "<details>\n\nx <kbd>K</kbd>\n\n</details>\n\n<script>s</script>\n"
    let output = try body(markdown, options: HTMLOptions(rawHTML: .filter(filter)))
    let html = output.value.html
    #expect(html.contains("<DETAILS>") && html.contains("<KBD>K</KBD>") && html.contains("</DETAILS>"))
    #expect(!html.contains("script"))
    #expect(
        seen.values == [
            "block:<details>", "inline:<kbd>", "inline:</kbd>", "block:</details>", "block:<script>s</script>",
        ])
    #expect(output.diagnostics.compactMap(\.fallback) == [.htmlOmitted])
    #expect(HTMLRawPolicy.filter(filter) == .filter(HTMLRawFilter(identifier: "test") { _, _ in nil }))
}

@Test func alertsTasksTablesAndCode() throws {
    let highlighter: HTMLOptions.CodeHighlighter = { code, language in
        language == "swift" ? "<span class=\"hl-keyword\">\(code)</span>" : nil
    }
    let markdown =
        "> [!TIP]\n> Try.\n\n- [x] done\n- [ ] open\n\n| a | b |\n| :-: | --: |\n| 1 | 2 |\n\n```swift\nlet\n```\n\n```\n<x>\n```\n"
    let output = try body(markdown, options: HTMLOptions(codeHighlighter: highlighter))
    let blocks = output.value.blocks.map(\.html)
    #expect(
        blocks[0]
            == "<div class=\"markdown-alert markdown-alert-tip\">\n<p class=\"markdown-alert-title\">Tip</p>\n<p>Try.</p>\n</div>"
    )
    #expect(
        blocks[1].contains(
            "<ul class=\"contains-task-list\">\n<li class=\"task-list-item\"><input type=\"checkbox\" class=\"task-list-item-checkbox\" disabled=\"disabled\" checked=\"checked\"/> done</li>"
        ))
    #expect(
        blocks[2]
            == "<table>\n<thead>\n<tr><th style=\"text-align: center\">a</th><th style=\"text-align: right\">b</th></tr>\n</thead>\n<tbody>\n<tr><td style=\"text-align: center\">1</td><td style=\"text-align: right\">2</td></tr>\n</tbody>\n</table>"
    )
    #expect(blocks[3] == "<pre><code class=\"language-swift\"><span class=\"hl-keyword\">let</span></code></pre>")
    #expect(blocks[4] == "<pre><code>&lt;x&gt;</code></pre>")
    #expect(isWellFormed(output.value.html))
}

@Test func footnotesLinkBothWays() throws {
    let output = try body("One[^a] two[^b] again[^a].\n\n[^a]: First.\n[^b]: Second.\n\n    code\n")
    let html = output.value.html
    #expect(html.contains("<sup class=\"footnote-ref\"><a href=\"#fn:1\" id=\"fnref:1\">1</a></sup>"))
    #expect(html.contains("<a href=\"#fn:1\" id=\"fnref:1:2\">1</a>"))
    #expect(
        output.value.footnotes.contains(
            "<li id=\"fn:1\" value=\"1\">\n<p>First. <a href=\"#fnref:1\" class=\"footnote-backref\">↩</a> <a href=\"#fnref:1:2\" class=\"footnote-backref\">↩<sup>2</sup></a></p>\n</li>"
        ))
    #expect(output.value.footnotes.contains("<li id=\"fn:2\" value=\"2\">"))
    #expect(isWellFormed(html))
}

@Test func artifactsAndFallbacks() throws {
    var artifacts = ArtifactStore()
    artifacts.add(Artifact(data: TestSupport.png, format: .png), for: .image(destination: "a.png"))
    artifacts.add(
        Artifact(data: TestSupport.svg, format: .svg, size: ArtifactSize(width: 20, height: 10), baseline: 3),
        for: .math(tex: "x", display: false))
    artifacts.add(
        Artifact(data: Data("<math><mi>y</mi></math>".utf8), format: .mathML), for: .math(tex: "y", display: true))
    artifacts.add(Artifact(data: TestSupport.svg, format: .svg), for: .diagram(language: "mermaid", source: "A\n"))
    let markdown =
        "![A & B](a.png \"T\") ![again](a.png) $x$ $z$ ![no](b.png) [up](#top) [gone](#nope)\n\n$$\ny\n$$\n\n```mermaid\nA\n```\n\n```mermaid\nB\n```\n\n# Top\n"
    let files = try body(markdown, artifacts: artifacts)
    let html = files.value.html
    #expect(files.value.resources.map(\.name) == ["image-0001.png", "image-0002.svg"])
    #expect(html.contains("<img src=\"assets/image-0001.png\" alt=\"A &amp; B\" title=\"T\"/>"))
    #expect(html.contains("<img src=\"assets/image-0001.png\" alt=\"again\"/>"))
    #expect(
        html.contains(
            "<span class=\"math inline\"><img src=\"assets/image-0002.svg\" alt=\"x\" class=\"math\" style=\"width: 20.00pt; vertical-align: -3.00pt\"/></span>"
        ))
    #expect(html.contains("<code class=\"math\">$z$</code>"))
    #expect(html.contains("<span class=\"missing-image\">[no]</span>"))
    #expect(html.contains("<a href=\"#top\">up</a>") && html.contains("gone (#nope)"))
    #expect(html.contains("<div class=\"math display\"><math><mi>y</mi></math></div>"))
    #expect(
        html.contains(
            "<figure class=\"diagram\"><img src=\"assets/image-0002.svg\" alt=\"mermaid\" class=\"diagram\"/></figure>")
    )
    #expect(html.contains("<pre><code class=\"language-mermaid\">B</code></pre>"))
    #expect(files.diagnostics.compactMap(\.fallback) == [.mathAsSource, .imageAsText, .linkAsText, .diagramAsSource])
    #expect(isWellFormed(html))
    let embedded = try body(markdown, artifacts: artifacts, options: HTMLOptions(resourceLinking: .embedded))
    #expect(embedded.value.resources.isEmpty)
    #expect(embedded.value.html.contains("src=\"data:image/png;base64,\(TestSupport.png.base64EncodedString())\""))
}

@Test func pagesAndArchives() throws {
    var artifacts = ArtifactStore()
    artifacts.add(Artifact(data: TestSupport.png, format: .png), for: .image(destination: "a.png"))
    let document = try SemanticDocument(markdown: "# Grüße\n\n![a](a.png)\n")
    let writer = HTMLWriter()
    let page = try writer.page(document, title: "T & U", language: "de", artifacts: artifacts)
    let html = String(decoding: page.value, as: UTF8.self)
    #expect(
        html.hasPrefix("<!DOCTYPE html>\n<html xmlns=\"http://www.w3.org/1999/xhtml\" lang=\"de\" xml:lang=\"de\">"))
    #expect(html.contains("<title>T &amp; U</title>") && html.contains("src=\"data:image/png;base64,"))
    #expect(TestSupport.isWellFormedXML(Data(html.dropFirst("<!DOCTYPE html>\n".count).utf8)))

    let mhtml = String(
        decoding: try writer.page(document, title: "T", artifacts: artifacts, container: .mhtml).value,
        as: UTF8.self)
    #expect(mhtml.hasPrefix("MIME-Version: 1.0\r\nContent-Type: multipart/related;"))
    #expect(mhtml.contains("Content-Location: https://document.invalid/assets/image-0001.png"))
    #expect(mhtml.hasSuffix("------=_Swift-MD_Part--\r\n"))

    let date = Date(timeIntervalSince1970: 0)
    let warc = String(
        decoding: try writer.page(
            document, title: "T", artifacts: artifacts, container: .warc,
            date: date
        ).value, as: UTF8.self)
    #expect(warc.components(separatedBy: "WARC/1.1\r\n").count == 4)
    #expect(warc.contains("WARC-Date: 1970-01-01T00:00:00Z"))
    #expect(warc.contains("Content-Length: \(TestSupport.png.count)\r\n\r\n"))

    let archive = try writer.page(document, title: "T", artifacts: artifacts, container: .webArchive).value
    let plist = try PropertyListSerialization.propertyList(from: archive, format: nil) as? [String: Any]
    let main = plist?["WebMainResource"] as? [String: Any]
    #expect(main?["WebResourceURL"] as? String == "https://document.invalid/index.html")
    let mainHTML = String(decoding: main?["WebResourceData"] as? Data ?? Data(), as: UTF8.self)
    #expect(mainHTML.contains("src=\"https://document.invalid/assets/image-0001.png\""))
    let resources = plist?["WebSubresources"] as? [[String: Any]]
    #expect(resources?.first?["WebResourceData"] as? Data == TestSupport.png)
}

@Test func warcRecordsAreDeterministic() throws {
    let document = try SemanticDocument(markdown: "# Page\n")
    let date = Date(timeIntervalSince1970: 0)
    let first = try HTMLWriter().page(document, title: "T", container: .warc, date: date).value
    #expect(first == (try HTMLWriter().page(document, title: "T", container: .warc, date: date).value))
    let text = String(decoding: first, as: UTF8.self)
    let ids = text.split(separator: "\r\n").filter { $0.hasPrefix("WARC-Record-ID: <urn:uuid:") }
    #expect(ids.count == 2 && Set(ids).count == 2)
    #expect(ids.allSatisfy { $0.count == "WARC-Record-ID: <urn:uuid:00000000-0000-8000-8000-000000000000>".count })
}

@Test func darkVariantsAreWrittenBesideLightOnes() throws {
    let darkSVG = Data(
        "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"40\" height=\"20\"><rect width=\"40\" height=\"20\" fill=\"#fff\"/></svg>"
            .utf8)
    let request = ArtifactRequest.diagram(language: "mermaid", source: "A\n")
    var artifacts = ArtifactStore()
    // The dark variant comes first: order in the store must not decide the default.
    artifacts.add(Artifact(data: darkSVG, format: .svg, appearance: .dark), for: request)
    artifacts.add(Artifact(data: TestSupport.svg, format: .svg, appearance: .light), for: request)
    let files = try body("```mermaid\nA\n```\n", artifacts: artifacts)
    #expect(files.value.resources.map(\.name) == ["image-0001.svg", "image-0002.svg"])
    #expect(files.value.resources.map(\.data) == [TestSupport.svg, darkSVG])
    #expect(
        files.value.html
            == "<figure class=\"diagram\"><img src=\"assets/image-0001.svg\" alt=\"mermaid\" class=\"diagram appearance-light\"/>"
            + "<img src=\"assets/image-0002.svg\" alt=\"mermaid\" class=\"diagram appearance-dark\"/></figure>")
    #expect(files.diagnostics.isEmpty)
    #expect(isWellFormed(files.value.html))
}

@Test func darkVariantAloneIsNotUsed() throws {
    let request = ArtifactRequest.diagram(language: "mermaid", source: "A\n")
    var artifacts = ArtifactStore()
    artifacts.add(Artifact(data: TestSupport.svg, format: .svg, appearance: .dark), for: request)
    let files = try body("```mermaid\nA\n```\n", artifacts: artifacts)
    #expect(files.value.html == "<pre><code class=\"language-mermaid\">A</code></pre>")
    #expect(files.diagnostics.compactMap(\.fallback) == [.diagramAsSource])
}

@Test func artifactsWithoutAppearanceAreWrittenAsBefore() throws {
    var artifacts = ArtifactStore()
    artifacts.add(Artifact(data: TestSupport.svg, format: .svg), for: .diagram(language: "mermaid", source: "A\n"))
    let files = try body("```mermaid\nA\n```\n", artifacts: artifacts)
    #expect(
        files.value.html
            == "<figure class=\"diagram\"><img src=\"assets/image-0001.svg\" alt=\"mermaid\" class=\"diagram\"/></figure>"
    )
}

@Test func partsAreSections() throws {
    let document = try SemanticDocument(
        markdown: "A\n\n<!-- page: landscape -->\n\nB\n\n<!-- page: end -->\n\nC\n")
    for policy in [HTMLRawPolicy.escape, .omit, .filter(.init(identifier: "all") { html, _ in html })] {
        let output = try HTMLWriter(options: HTMLOptions(rawHTML: policy)).body(document)
        #expect(output.value.html == "<p>A</p>\n<section class=\"page-landscape\">\n<p>B</p>\n</section>\n<p>C</p>")
        #expect(output.value.blocks.count == document.blocks.count && output.diagnostics.isEmpty)
    }
    let page = String(decoding: try HTMLWriter().page(document, title: "T").value, as: UTF8.self)
    #expect(page.contains("@page page-landscape { size: landscape; }"))
    let plain = String(decoding: try HTMLWriter().page(SemanticDocument(markdown: "A"), title: "T").value, as: UTF8.self)
    #expect(!plain.contains("page-landscape"))
}
