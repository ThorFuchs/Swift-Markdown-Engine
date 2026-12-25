// SPDX-License-Identifier: Apache-2.0
import DocumentStyles
import Foundation
import MarkdownCompiler
import MarkdownEngineMath
import MarkdownSemantics
import SwiftMD
import SwiftMDDOCX
import SwiftMDODT
import SwiftMDTestSupport
import Testing

/// Word and OpenDocument with a theme: the styles of the theme, and the distances that depend on neighbors.
@Suite struct OfficeThemeTests {
    static let markdown = #"""
        # Title with `code` and **strong** words

        Text with **strong**, *emphasis*, ***both***, ~~struck~~ and `a_b {c}` words, a [link](https://example.org/a),
        a **[`jump`](#lists)** and $e^{i\pi}$.[^n]

        ###### Level six

        > A quote with `code`.
        >
        > Second words of the quote.
        >
        > - point in the quote
        > - second point
        >   continued
        >
        >   more of the point
        >   - deeper
        > - [x] task in the quote
        >
        > ```
        > code in the quote
        > ```
        >
        > > Inner quote.

        After the quote.

        > [!WARNING]
        > Careful & **now**.
        >
        > More care.

        > [!NOTE]
        >
        > 9. Only a list
        > 10. with numbers

        ```swift
        let x = "\end{y}" // <&>
        let y = 2
        ```

        ## Lists

        3. three
        4. four
           - [x] done
           - [ ] open
           - plain
             1. deep

           ```
           code in the item
           ```

           > quote in the item
        5. five

        Loose:

        - first

          second paragraph

        - other

        ---

        | Name | Value |
        | :--- | ---: |
        | `a_b` | 42 |
        | **Pear** & Co | |

        | Next | Table |
        | --- | --- |
        | 1 | 2 |

        $$
        \int_0^1 x^2 \, dx
        $$

        ```mermaid
        A
        ```

        Last words.

        [^n]: The note with `code`.

            Second paragraph of the note.
        """#

    /// A theme that sets what the built-in ones leave to the target.
    static func theme() throws -> ResolvedTheme {
        try ResolvedTheme(
            StyleTheme(
                name: "Office",
                fonts: [ThemeFont(id: "font/a", label: "A", family: "DejaVu Sans", fallback: .sansSerif)],
                colors: [
                    ThemeColor(id: "color/paper", label: "Paper", light: "#FBFAF7", dark: "#101818"),
                    ThemeColor(id: "color/ink", label: "Ink", light: "#22302F", dark: "#E6ECEB"),
                    ThemeColor(id: "color/accent", label: "Accent", light: "#0B5C63", dark: "#6CC5CC"),
                ],
                surfaces: [ThemeSurface(id: "surface/a", label: "A", light: "#D5E8E6", dark: "#18403F")],
                scales: [
                    ThemeScale(id: "scale/body", label: "Body", kind: .typeSize, value: 16),
                    ThemeScale(id: "scale/wide", label: "Wide", kind: .spacing, value: 40),
                ],
                styles: [
                    ThemeRoleStyle(role: .paper, foregroundRef: "color/paper"),
                    ThemeRoleStyle(role: .body, fontRef: "font/a", foregroundRef: "color/ink", sizeRef: "scale/body"),
                    ThemeRoleStyle(role: .strong, foregroundRef: "color/accent"),
                    ThemeRoleStyle(role: .quote, surfaceRef: "surface/a"),
                    ThemeRoleStyle(role: .code, surfaceRef: "surface/a"),
                    ThemeRoleStyle(role: .inlineCode, surfaceRef: "surface/a"),
                    ThemeRoleStyle(role: .displayMath, foregroundRef: "color/accent", layout: .init(alignment: .end)),
                    ThemeRoleStyle(role: .checkedMarker, foregroundRef: "color/accent"),
                    ThemeRoleStyle(role: .table, layout: .init(before: .token("scale/wide"))),
                    ThemeRoleStyle(role: .tableHeaderRow, surfaceRef: "surface/a"),
                ]))
    }

    static func file(_ target: OutputTarget, theme: ResolvedTheme?, appearance: RenderAppearance = .light) async throws
        -> Data
    {
        let math = SwiftMathMLProvider()
        let build = try await Compiler.build(
            CompilationRequest(
                source: SourceText(markdown), parameters: RenderParameters(appearance: appearance),
                providers: [math, LaTeXThemeTests.Pictures()], mathContext: math, converters: [SwiftMathOMMLConverter.converter()],
                theme: theme))
        return Data(try #require(try build.write(target).files.first).data)
    }
    static func part(
        _ target: OutputTarget, _ name: String, theme: ResolvedTheme?, appearance: RenderAppearance = .light
    )
        async throws -> String
    {
        try #require(TestSupport.text(try await file(target, theme: theme, appearance: appearance), name))
    }

    /// The paragraph with some words.
    static func paragraph(_ words: String, in body: String, element: String) throws -> String {
        let end = try #require(body.range(of: words)).upperBound
        let start = try #require(
            body[..<end].range(of: "<\(element)>", options: .backwards)
                ?? body[..<end].range(of: "<\(element) ", options: .backwards)
        ).lowerBound
        return String(body[start..<end])
    }

    /// The properties of the automatic style a paragraph has.
    static func properties(_ words: String, in body: String) throws -> String {
        let name = try #require(
            try paragraph(words, in: body, element: "text:p").firstMatch(of: /style-name="(Like[0-9]+)"/)
        ).1
        let style = try #require(body.range(of: "style:name=\"\(name)\""))
        return String(body[style.lowerBound...].prefix { $0 != "\n" }.components(separatedBy: "</style:style>")[0])
    }

    @Test func everyPartIsWellFormed() async throws {
        for target in [OutputTarget.docx, .odt] {
            for appearance in [RenderAppearance.light, .dark] {
                let data = try await Self.file(target, theme: try Self.theme(), appearance: appearance)
                for entry in TestSupport.entries(data)
                where entry.name.hasSuffix(".xml") || entry.name.hasSuffix(".rels") || entry.name.hasSuffix(".rdf") {
                    #expect(TestSupport.isWellFormedXML(entry.data), "\(target) \(entry.name)")
                }
            }
        }
    }

    @Test func everyStyleThatIsUsedExists() async throws {
        let theme = try Self.theme()
        let word = try await Self.part(.docx, "word/styles.xml", theme: theme)
        for name in ["word/document.xml", "word/footnotes.xml"] {
            let body = try await Self.part(.docx, name, theme: theme)
            for match in body.matches(of: /<w:(?:pStyle|rStyle|tblStyle) w:val="([^"]+)"/) {
                #expect(word.contains("w:styleId=\"\(match.1)\""), "\(match.1)")
            }
        }
        let content = try await Self.part(.odt, "content.xml", theme: theme)
        let text = try await Self.part(.odt, "styles.xml", theme: theme) + content
        for match in content.matches(of: /(?:text|table|draw):style-name="([^"]+)"/) {
            #expect(text.contains("style:name=\"\(match.1)\""), "\(match.1)")
        }
    }

    @Test func theAppearancePicksTheColors() async throws {
        let theme = try Self.theme()
        for (appearance, paper, ink) in [(RenderAppearance.light, "FBFAF7", "22302F"), (.dark, "101818", "E6ECEB")] {
            #expect(
                try await Self.part(.docx, "word/document.xml", theme: theme, appearance: appearance).contains(
                    "<w:background w:color=\"\(paper)\"/>"))
            #expect(
                try await Self.part(.docx, "word/styles.xml", theme: theme, appearance: appearance).contains(
                    "w:val=\"\(ink)\""))
            let text = try await Self.part(.odt, "styles.xml", theme: theme, appearance: appearance)
            #expect(text.contains("fo:background-color=\"#\(paper)\"") && text.contains("fo:color=\"#\(ink)\""))
        }
    }

    @Test func wordsWithSeveralRolesHaveOneStyleInWord() async throws {
        let theme = try Self.theme()
        let word = try await Self.part(.docx, "word/document.xml", theme: theme)
        #expect(word.contains("<w:rStyle w:val=\"StrongEmphasis\"/><w:b/>"))
        #expect(word.contains("<w:rStyle w:val=\"StrongHyperlinkInlineCode\"/>"))
        #expect(word.contains("<w:rStyle w:val=\"CheckedMarker\"/>"))
        let text = try await Self.part(.odt, "content.xml", theme: theme)
        #expect(text.contains("<text:span text:style-name=\"CheckedMarker\">☒</text:span>"))
    }

    @Test func aBoxGoesOnAroundItsList() async throws {
        let theme = try Self.theme()
        // The lines of a list hang to the edge of the box, whose text stands 11 points inside.
        let word = try await Self.part(.docx, "word/document.xml", theme: theme)
        let first = try Self.paragraph("point in the quote", in: word, element: "w:p")
        #expect(first.contains("<w:pStyle w:val=\"Quote\"/><w:numPr>"))
        #expect(first.contains("w:left=\"580\" w:hanging=\"360\""))
        let more = try Self.paragraph("more of the point", in: word, element: "w:p")
        #expect(more.contains("w:left=\"580\" w:hanging=\"360\"") && more.contains("<w:r><w:tab/></w:r>"))
        #expect(!more.contains("<w:numPr>"))

        let text = try await Self.part(.odt, "content.xml", theme: theme)
        #expect(text.contains("<text:list text:style-name=\"BoxBullet\">"))
        #expect(text.contains("<text:list text:style-name=\"BoxNumberDot\"><text:list-item text:start-value=\"9\">"))
        #expect(try Self.paragraph("more of the point", in: text, element: "text:p").contains("<text:tab/>"))
        let style = try Self.properties("more of the point", in: text)
        #expect(style.contains("fo:margin-left=\"18.00pt\" fo:text-indent=\"-18.00pt\""))
        #expect(style.contains("<style:tab-stop style:position=\"11.00pt\"/>"))
        // Outside a box the marker stands beside the text.
        #expect(text.contains("<text:list text:style-name=\"NumberDot\"><text:list-item text:start-value=\"3\">"))
    }

    @Test func distancesDependOnTheNeighbors() async throws {
        let theme = try Self.theme()
        let word = try await Self.part(.docx, "word/document.xml", theme: theme)
        // Between two paragraphs of a quote stands one gap, not two.
        #expect(
            try Self.paragraph("Second words", in: word, element: "w:p").contains(
                "<w:spacing w:before=\"0\" w:after=\"240\"/>"))
        // The table asks for 40 pixels, and the paragraph gap is there already.
        #expect(word.contains("w:line=\"360\" w:lineRule=\"exact\"/></w:pPr></w:p><w:tbl>"))
        let text = try await Self.part(.odt, "content.xml", theme: theme)
        #expect(
            try Self.properties("Second words", in: text).contains(
                "fo:margin-top=\"0.00pt\" fo:margin-bottom=\"12.00pt\""))
        #expect(try await Self.part(.odt, "settings.xml", theme: theme).contains("AddParaTableSpacing"))
    }

    @Test func formulasTakeTheColorOfTheTheme() async throws {
        let theme = try Self.theme()
        let word = try await Self.part(.docx, "word/document.xml", theme: theme)
        #expect(word.contains("<m:jc m:val=\"right\"/>") && word.contains("<w:color w:val=\"0B5C63\"/>"))
        let inline = try await Self.part(.odt, "Object1/content.xml", theme: theme, appearance: .dark)
        #expect(inline.contains("<semantics><mstyle mathcolor=\"#E6ECEB\""))
        #expect(inline.contains("</mstyle><annotation"))
        #expect(
            try await Self.part(.odt, "Object2/content.xml", theme: theme).contains("<mstyle mathcolor=\"#0B5C63\""))
        #expect(try await !Self.part(.odt, "Object2/content.xml", theme: nil).contains("<mstyle"))
    }

    @Test func aPageStyleReplacesThePaperOfTheTheme() async throws {
        let theme = try Self.theme()
        let document = try SemanticDocument(markdown: "> - first\n\n# Chapter\n\nText.\n")
        let section = DOCXPages.Section(first: "<w:sectPr/>", following: "<w:sectPr/>")
        let word = try DOCXWriter(
            options: DOCXOptions(
                pages: DOCXPages(
                    background: "<w:background w:color=\"112233\"/>",
                    cover: .init(section: section, lines: ["Cover", "Author"], textColor: "FFFFFF"), text: section,
                    columnWidth: 400),
                theme: DOCXTheme(DOCXThemeProjector.parts(for: theme)))
        ).write(document, title: "T").value
        let body = try #require(TestSupport.text(word, "word/document.xml"))
        #expect(body.contains("112233") && !body.contains("FBFAF7"))
        let styles = try #require(TestSupport.text(word, "word/styles.xml"))
        for match in body.matches(of: /<w:pStyle w:val="([^"]+)"/) {
            #expect(styles.contains("w:styleId=\"\(match.1)\""), "\(match.1)")
        }

        let text = try ODTWriter(
            options: ODTOptions(
                pages: ODTPages(
                    automaticStyles: "<style:page-layout style:name=\"L\"/>",
                    masterStyles: "<style:master-page style:name=\"Text\" style:page-layout-name=\"L\"/>",
                    textMaster: "Text", columnWidth: 400),
                theme: ODTTheme(ODTThemeProjector.parts(for: theme)))
        ).write(document, title: "T").value
        let content = try #require(TestSupport.text(text, "content.xml"))
        // The first paragraph starts the page and still hangs in its box.
        let start = try #require(content.range(of: "style:name=\"PageStart1\""))
        let style = content[start.lowerBound...].components(separatedBy: "</style:style>")[0]
        #expect(style.contains("style:parent-style-name=\"Quote\" style:master-page-name=\"Text\""))
        #expect(style.contains("fo:text-indent=\"-18.00pt\"") && style.contains("<style:tab-stop "))
        #expect(try #require(TestSupport.text(text, "styles.xml")).contains("style:page-layout-name=\"L\""))
    }

    @Test func libreOfficeReadsEveryWord() async throws {
        for (target, name) in [(OutputTarget.docx, "docx"), (.odt, "odt")] {
            let data = try await Self.file(target, theme: try Self.theme())
            guard let html = try TestSupport.libreOfficeHTML(data, extension: name) else { return }
            for words in [
                "more of the point", "deeper", "code in the quote", "Only a list", "quote in the item", "Last words.",
            ] {
                #expect(
                    html.split(whereSeparator: \.isWhitespace).joined(separator: " ").contains(words),
                    "\(name): \(words)")
            }
        }
    }
}
