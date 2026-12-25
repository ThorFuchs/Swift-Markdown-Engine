// SPDX-License-Identifier: Apache-2.0
import DocumentStyles
import Foundation
import MarkdownCompiler
import MarkdownSemantics
import SwiftMD
import SwiftMDTestSupport
import Testing

/// The title block and the table of contents before the text.
@Suite struct OpeningTests {
    static let markdown = """
        ---
        title: "Notes & #more"
        subtitle: In short
        author: Ada Example
        date: 25 December 2026
        ---

        # First *chapter*[^1]

        ## A `part`

        #### Too deep

        > ## Quoted

        # Second

        [^1]: A note.
        """

    static func text(
        _ target: OutputTarget, part: String? = nil, theme: ResolvedTheme? = nil, markdown: String = markdown,
        titleBlock: Bool = true, contents: TableOfContents? = TableOfContents()
    ) async throws -> String {
        let build = try await Compiler.build(
            CompilationRequest(
                source: SourceText(markdown), options: .publication, theme: theme, titleBlock: titleBlock,
                contents: contents))
        let data = Data(try #require(try build.write(target).files.first).data)
        guard let part else { return String(decoding: data, as: UTF8.self) }
        let text = try #require(TestSupport.text(data, part))
        #expect(TestSupport.isWellFormedXML(Data(text.utf8)))
        return text
    }

    @Test func htmlHasTheClassesOfATheme() async throws {
        let page = try await Self.text(.html)
        #expect(page.contains("<p class=\"document-title\">Notes &amp; #more</p>\n<p class=\"document-subtitle\">In short</p>"))
        #expect(page.contains("<p class=\"document-byline\">Ada Example · 25 December 2026</p>"))
        #expect(page.contains("<p class=\"contents-title\">Contents</p>\n<ol>\n<li><a class=\"contents-chapter\" href=\"#first-chapter\">First chapter</a>\n<ol>\n<li><a class=\"contents-entry\" href=\"#a-part\">A part</a></li>"))
        #expect(!page.contains(">Too deep</a>"))
        #expect(TestSupport.isWellFormedXML(Data(page.dropFirst("<!DOCTYPE html>\n".count).utf8)))
    }

    @Test func aBookHasItsOwnContents() async throws {
        let content = try await Self.text(.epub, part: "EPUB/content.xhtml")
        #expect(content.contains("class=\"document-title\"") && !content.contains("class=\"contents\""))
    }

    @Test func typstLeavesFootnotesOutOfTheEntries() async throws {
        let source = try await Self.text(.typst)
        #expect(source.contains("#md-title-line(\"document-title\", (size: 2em, weight: \"bold\"), 1em, \"Notes & #more\")"))
        #expect(source.contains("outline(title: \"Contents\", depth: 3)"))
        #expect(source.contains("#context if not state(\"md-outline\", false).get() [#footnote["))
        #expect(!(try await Self.text(.typst, contents: nil)).contains("md-outline"))
    }

    @Test func latexHasAnEntryForEachHeading() async throws {
        let plain = try await Self.text(.latex)
        #expect(plain.contains("{\\LARGE\\bfseries Notes \\& \\#more\\par}") && !plain.contains("\\maketitle"))
        #expect(plain.contains("\\setcounter{tocdepth}{3}\n\\renewcommand\\contentsname{Contents}\n"))
        #expect(plain.contains("\\addcontentsline{toc}{section}{First chapter}\n\\section*{"))
        #expect(plain.contains("\\addcontentsline{toc}{subsection}{Quoted}") && !plain.contains("{toc}{paragraph}"))
        let themed = try await Self.text(.latex, theme: try CodeWordTests.theme())
        #expect(themed.contains("\\doctitle{Notes \\& \\#more}\n\\docsubtitle{In short}\n\\docbyline{Ada Example"))
    }

    @Test(arguments: [false, true]) func officeFilesHaveTheStyles(isThemed: Bool) async throws {
        let theme = isThemed ? try CodeWordTests.theme() : nil
        let word = try await Self.text(.docx, part: "word/document.xml", theme: theme)
        let wordStyles = try await Self.text(.docx, part: "word/styles.xml", theme: theme)
        #expect(word.contains(" TOC \\o &quot;1-3&quot; \\h \\z \\u ") && word.contains(" PAGEREF _md_heading_1 \\h "))
        #expect(word.components(separatedBy: "\"begin\"").count == word.components(separatedBy: "\"end\"").count)
        #expect(try await Self.text(.docx, part: "word/settings.xml", theme: theme).contains("<w:updateFields"))
        let text = try await Self.text(.odt, part: "content.xml", theme: theme)
        let textStyles = try await Self.text(.odt, part: "styles.xml", theme: theme)
        #expect(text.contains("text:reference-format=\"page\" text:ref-name=\"first-chapter\""))
        for style in ["Title", "Subtitle", "Byline", "TOCHeading", "TOC1", "TOC2"] {
            #expect(word.contains("<w:pStyle w:val=\"\(style)\"/>") && wordStyles.contains("w:styleId=\"\(style)\""))
            #expect(text.contains("=\"\(style)\"") && textStyles.contains("style:name=\"\(style)\""))
        }
    }

    @Test func onlyWhatIsGivenIsWritten() async throws {
        let markdown = "Only text."
        for target in [OutputTarget.typst, .latex] {
            let without = try await Self.text(target, markdown: markdown, titleBlock: false, contents: nil)
            #expect(try await Self.text(target, markdown: markdown) == without, "\(target)")
        }
        let page = try await Self.text(.html, markdown: markdown)
        #expect(page.contains("<main>\n<p>Only text.</p>"))
        #expect(!(try await Self.text(.docx, part: "word/settings.xml", markdown: markdown)).contains("updateFields"))
    }
}
