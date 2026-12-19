// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftMD
import SwiftMDTestSupport
import Testing

@testable import SwiftMDEPUB

private let metadata = EPUBMetadata(
    title: "Test", language: "en", identifier: "urn:uuid:0b5c3c39-3f55-4d52-9d6a-6a3f1c0f7c21",
    modified: Date(timeIntervalSince1970: 1_735_689_600))

private func epub(_ markdown: String, metadata: EPUBMetadata = metadata) throws -> WriterOutput<Data> {
    try EPUBWriter().write(try SemanticDocument(markdown: markdown), metadata: metadata)
}

@Test func navigationFollowsUnevenLevelsAndLinksAreValid() throws {
    let markdown = """
        # One

        ### Deep

        ## Middle

        # Two ä

        [space](<https://e.org/a b>) [quote](https://e.org/?q="x") [mail](mailto:a@e.org) [bad](https:x)
        [empty](mailto:) [up](#two-ä) [encoded](#two-%C3%A4)

        Note[^a].

        [^a]: First[^b].

        [^b]: Second.
        """
    let output = try epub(markdown)
    let navigation = TestSupport.text(output.value, "EPUB/nav.xhtml") ?? ""
    #expect(
        navigation.contains(
            """
            <li><a href="content.xhtml#one">One</a>
            <ol>
            <li><a href="content.xhtml#deep">Deep</a></li>
            <li><a href="content.xhtml#middle">Middle</a></li>
            </ol></li>
            """), "\(navigation)")
    let content = TestSupport.text(output.value, "EPUB/content.xhtml") ?? ""
    #expect(content.contains("href=\"https://e.org/a%20b\""))
    #expect(content.contains("href=\"https://e.org/?q=%22x%22\""))
    #expect(!content.contains("href=\"https:x\"") && !content.contains("href=\"mailto:\""))
    #expect(
        content.contains("<a href=\"#two-%C3%A4\">up</a>") && content.contains("<a href=\"#two-%C3%A4\">encoded</a>"))
    _ = try TestSupport.epubCheck(output.value)
}

@Test func languageMustBeOneTag() throws {
    for language in ["en\n", "en-", "-en", "e", "en US", "en-\u{301}", "deutsch-ändern"] {
        var bad = metadata
        bad.language = language
        #expect(throws: EPUBError.invalidMetadata) { try epub("x", metadata: bad) }
    }
    var good = metadata
    good.language = "de-CH-1996"
    _ = try epub("x", metadata: good)
}
