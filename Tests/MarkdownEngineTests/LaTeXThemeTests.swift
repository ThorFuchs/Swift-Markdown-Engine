// SPDX-License-Identifier: Apache-2.0
import DocumentStyles
import Foundation
import MarkdownCompiler
import MarkdownSemantics
import SwiftMDTestSupport
import Testing

/// LaTeX with a theme: the commands of the theme's package, and the package beside the document.
@Suite struct LaTeXThemeTests {
    static let markdown = #"""
        # Title with `code` and $x^2$

        Text with **strong**, *emphasis*, ~~struck~~ and `a_b {c}` words, a [link](https://example.org/a_b?x=1#f),
        a [jump](#lists) and $e^{i\pi}$.[^n]

        ###### Level six

        > A quote with `code`.

        > [!WARNING]
        > Careful & **now**.
        >
        > - in the alert

        ```swift
        let x = "\end{y}" % # _
        ```

        ## Lists

        3. three
        4. four
           - [x] done

             second paragraph
           - [ ] open
           - plain

        ---

        | Name | Value |
        | :--- | ---: |
        | `a_b` | 42 |
        | **Pear** & Co | |

        $$
        \int_0^1 x^2 \, dx
        $$

        ```mermaid
        A
        ```

        [^n]: The note with `code`.

            > [!NOTE]
            > Alert in a note.

            ```
            code in a note
            ```

        """#

    /// Draws every diagram as the same small PNG.
    struct Pictures: ArtifactProvider {
        var identity: ProviderIdentity { ProviderIdentity(name: "Pictures", version: "1", isTestDouble: true) }
        var formats: [String] { ["image/png"] }
        var layoutDependencies: Set<LayoutDependency> { [] }
        func accepts(_ kind: Occurrence.Kind) -> Bool {
            if case .diagram = kind { true } else { false }
        }
        func render(_ job: ArtifactJob) async throws(ArtifactFailure) -> RenderedArtifact {
            RenderedArtifact(data: Array(TestSupport.png), format: "image/png", size: (60, 40), provider: identity)
        }
    }

    static func files(theme: ResolvedTheme?, appearance: RenderAppearance = .light) async throws -> [String: Data] {
        let build = try await Compiler.build(
            CompilationRequest(
                source: SourceText(markdown), parameters: RenderParameters(appearance: appearance),
                providers: [Pictures()], preferredFormats: ["image/png"], theme: theme))
        return Dictionary(uniqueKeysWithValues: try build.write(.latex).files.map { ($0.path, Data($0.data)) })
    }

    @Test func theDocumentUsesTheCommandsOfThePackage() async throws {
        let theme = try ResolvedTheme(BuiltinThemes.all[0])
        let files = try await Self.files(theme: theme)
        #expect(files.keys.sorted() == ["document.tex", "images/image-0001.png", "theme.sty"])
        #expect(files["theme.sty"] == Data(LaTeXThemeProjector.package(for: theme).source.utf8))
        let source = String(decoding: try #require(files["document.tex"]), as: UTF8.self)
        for expected in [
            "\\usepackage{hyperref}\n\\usepackage{theme}\n\\title{",
            "\\section*{Title with \\doccode{code} and \\docmath{x^2}}", "\\subsubparagraph*{Level six}",
            "\\begin{docalert}{warning}{Warning}\nCareful \\& \\textbf{now}.",
            "\\begin{doctaskitem}{1}\ndone\n\nsecond paragraph\n\\end{doctaskitem}",
            "\\begin{doctaskitem}{0}\nopen\n\\end{doctaskitem}\n\\item plain", "\\docrule",
            "\\begin{doctable}\n\\begin{longtable}{lr}\n\\toprule\n\\docheaderrow \\dochead{Name} & \\dochead{Value} \\\\",
            "\\docbodyrow \\doccell{\\textbf{Pear} \\& Co} & \\doccell{} \\\\", "\\end{longtable}\n\\end{doctable}",
            "\\begin{docfigure}{math}\n\\[\n", "\\begin{docfigure}{diagram}\n\\includegraphics",
        ] {
            #expect(source.contains(expected), "\(expected)")
        }
        #expect(!source.contains("\\texttt{code}"))
    }

    @Test func theAppearancePicksTheMode() async throws {
        let theme = try ResolvedTheme(BuiltinThemes.all[0])
        let dark = try await Self.files(theme: theme, appearance: .dark)
        #expect(String(decoding: dark["document.tex"] ?? Data(), as: UTF8.self)
            .contains("\\usepackage{theme}\n\\docthemesetup{mode=dark}\n"))
    }

    @Test func withoutAThemeTheCommandsArePlain() async throws {
        let files = try await Self.files(theme: nil)
        #expect(files.keys.sorted() == ["document.tex", "images/image-0001.png"])
        let source = String(decoding: files["document.tex"] ?? Data(), as: UTF8.self)
        #expect(!source.contains("theme") && !source.contains("\\doccode") && !source.contains("{doctable}"))
        #expect(source.contains("\\texttt{code}") && source.contains("{\\centering\n\\includegraphics"))
    }

    /// Runs where LuaLaTeX and the package's own packages are installed.
    @Test func luaLaTeXTypesetsBothModes() async throws {
        let theme = try ResolvedTheme(BuiltinThemes.all[0])
        for appearance in [RenderAppearance.light, .dark] {
            let files = try await Self.files(theme: theme, appearance: appearance)
            let source = String(decoding: try #require(files["document.tex"]), as: UTF8.self)
            let text = try TestSupport.latexText(
                source, files: files.map { (path: $0.key, data: $0.value) }, engine: "lualatex",
                packages: ["tcolorbox", "titlesec", "enumitem", "fvextra", "lua-ul"])
            guard let text else { return }
            for expected in [
                "Title with code", "Level six", "Careful & now.", "in the alert", "\\end{y}", "done", "Pear & Co",
                "Alert in a note.", "code in a note",
            ] {
                #expect(text.contains(expected), "\(appearance.rawValue): \(expected)")
            }
        }
    }
}
