// SPDX-License-Identifier: Apache-2.0
import DocumentStyles
import Foundation
import MarkdownCompiler
import MarkdownEngineHighlight
import MarkdownSemantics
import SwiftMD
import SwiftMDTestSupport
import SwiftUIMDCore
import SwiftUIMDDocumentStyles
import Testing

/// Keywords, strings and the other words of code in exported documents.
@Suite struct CodeWordTests {
    static let markdown = #"""
        # Code

        ```swift title="A"
        /* two  lines
           } of \remark */
        func run(_ n: Int) { let text = "a\n {b}"  // 100% # _ note
            return nil
        }
        ```

        > ```python
        > def f(x): return 0x1F  # sum
        > ```

        ```
        let plain = 1
        ```

        ```no-such-language
        let unknown = 1
        ```

        Words.[^n]

        [^n]: The note.

            ```swift
            let note = "b c"
            ```
        """#

    /// The theme of the office tests, with or without colors for the words.
    static func theme(words: Bool = true, adding styles: [ThemeRoleStyle] = []) throws -> ResolvedTheme {
        try ResolvedTheme(
            StyleTheme(
                name: "Words",
                fonts: [ThemeFont(id: "font/a", label: "A", family: "DejaVu Sans", fallback: .sansSerif)],
                colors: [
                    ThemeColor(id: "color/paper", label: "Paper", light: "#FBFAF7", dark: "#101818"),
                    ThemeColor(id: "color/ink", label: "Ink", light: "#22302F", dark: "#E6ECEB"),
                    ThemeColor(id: "color/keyword", label: "Keyword", light: "#A00060", dark: "#FF90D0"),
                    ThemeColor(id: "color/string", label: "String", light: "#1A6E2E", dark: "#8FD89B"),
                    ThemeColor(id: "color/number", label: "Number", light: "#0B4FA8", dark: "#8FC0FF"),
                ],
                surfaces: [ThemeSurface(id: "surface/a", label: "A", light: "#EEF3F2", dark: "#1C2827")],
                scales: [ThemeScale(id: "scale/body", label: "Body", kind: .typeSize, value: 16)],
                styles: [
                    ThemeRoleStyle(role: .paper, foregroundRef: "color/paper"),
                    ThemeRoleStyle(role: .body, fontRef: "font/a", foregroundRef: "color/ink", sizeRef: "scale/body"),
                    ThemeRoleStyle(role: .code, surfaceRef: "surface/a"),
                ]
                    + (words
                        ? [
                            ThemeRoleStyle(
                                role: .codeKeyword, foregroundRef: "color/keyword", text: .init(weight: .bold)),
                            ThemeRoleStyle(role: .codeString, foregroundRef: "color/string"),
                            ThemeRoleStyle(role: .codeNumber, foregroundRef: "color/number"),
                            ThemeRoleStyle(role: .codeComment, text: .init(slant: .italic)),
                        ] : []) + styles))
    }

    static func files(
        _ target: OutputTarget, theme: ResolvedTheme?, tokenizer: CodeTokenizer? = SwiftHighlightTokenizer.tokenizer,
        appearance: RenderAppearance = .light
    ) async throws -> [OutputFile] {
        let build = try await Compiler.build(
            CompilationRequest(
                source: SourceText(markdown), parameters: RenderParameters(appearance: appearance), theme: theme,
                codeTokenizer: tokenizer))
        return try build.write(target).files
    }

    static func text(_ target: OutputTarget, part: String? = nil) async throws -> String {
        let data = Data(try #require(try await files(target, theme: try theme()).first).data)
        guard let part else { return String(decoding: data, as: UTF8.self) }
        let text = try #require(TestSupport.text(data, part))
        #expect(TestSupport.isWellFormedXML(Data(text.utf8)))
        return text
    }

    @Test func withoutStyledWordsNothingChanges() async throws {
        for target in [OutputTarget.html, .epub, .latex, .docx, .odt] {
            for theme in [nil, try Self.theme(words: false)] {
                let marked = try await Self.files(target, theme: theme)
                #expect(marked == (try await Self.files(target, theme: theme, tokenizer: nil)), "\(target)")
            }
        }
    }

    @Test func aTokenizerCannotChangeTheCode() async throws {
        let wrong: CodeTokenizer = { _, _ in [CodeRun("other", .keyword)] }
        for target in [OutputTarget.html, .latex, .docx, .odt] {
            let output = try await Self.files(target, theme: try Self.theme(), tokenizer: wrong)
            #expect(output == (try await Self.files(target, theme: try Self.theme(), tokenizer: nil)), "\(target)")
        }
    }

    #if Highlighting
    @Test func swiftHighlightFindsTheWords() throws {
        func words(_ code: String, _ language: String) throws -> [String] {
            let runs = try #require(SwiftHighlightTokenizer.tokenizer(code, language))
            #expect(runs.map(\.text).joined() == code)
            return runs.compactMap { run in run.kind.map { "\($0) \(run.text)" } }
        }
        #expect(
            try words("let é👍 = \"a\" // b", "Swift title=\"x\"") == ["keyword let", "string \"a\"", "comment // b"])
        #expect(try words("let a = [true, 4]", "swift") == ["keyword let", "number true", "number 4"])
        // The code inside a string is not a string.
        #expect(try words("\"a \\(b) c\"", "swift").contains { $0.contains("b") } == false)
        #expect(SwiftHighlightTokenizer.tokenizer("let a", nil) == nil)
        #expect(SwiftHighlightTokenizer.tokenizer("let a", "no-such-language") == nil)
    }

    @Test func htmlHasTheClasses() async throws {
        let page = try await Self.text(.html)
        #expect(page.contains("<span class=\"code-keyword\">let</span> text"))
        #expect(page.contains("<span class=\"code-comment\">// 100% # _ note</span>"))
        #expect(page.contains("<code>let plain = 1</code>"))
        #expect(page.contains("pre .code-keyword { font-weight: 700; color: #A00060; }"))
    }

    @Test func wordHasTheCharacterStyles() async throws {
        for part in ["word/document.xml", "word/footnotes.xml"] {
            let body = try await Self.text(.docx, part: part)
            #expect(body.firstMatch(of: /<w:rStyle w:val="CodeKeyword"\/>.*?<w:t xml:space="preserve">let<\/w:t>/) != nil)
        }
        #expect(try await Self.text(.docx, part: "word/styles.xml").contains("w:styleId=\"CodeKeyword\""))
    }

    @Test func openDocumentKeepsTheSpaces() async throws {
        let body = try await Self.text(.odt, part: "content.xml")
        #expect(body.contains("<text:span text:style-name=\"CodeKeyword\">let</text:span><text:s text:c=\"1\"/>text"))
        #expect(try await Self.text(.odt, part: "styles.xml").contains("style:name=\"CodeKeyword\""))
    }

    @Test func latexHasTheCommands() async throws {
        let source = try await Self.text(.latex)
        #expect(source.contains(#"\begin{verbatim}[commandchars=\\\{\}]"#))
        // A command ends with its line, and the code's own backslashes and braces are escaped.
        #expect(
            source.contains(
                #"""
                \doccodecomment{/* two  lines}
                \doccodecomment{   \} of \textbackslash{}remark */}
                """#))
        // Code in a footnote can't be `verbatim`.
        #expect(source.contains(#"\texttt{\doccodekeyword{let}\ note\ =\ "#))
    }

    @Test func nativeViewsHaveTheSameColors() throws {
        let palette = try #require(CodeTokenPalette(try Self.theme(), mode: .dark))
        #expect(palette.scopes["keyword"]?.color?.hex == "#FF90D0" && palette.scopes["keyword"]?.bold == true)
        #expect(palette.scopes["literal"] == palette.scopes["number"])
        #expect(palette.scopes["comment"]?.italic == true && palette.scopes["comment"]?.color == nil)
        #expect(palette.scopes["title"] == CodeTokenPalette.Style())
        #expect(CodeTokenPalette(try Self.theme(words: false), mode: .dark) == nil)
    }
    #endif
}
