// SPDX-License-Identifier: Apache-2.0
import DocumentStyles
import Foundation
import MarkdownArtifacts
import MarkdownCompiler
import MarkdownEnginePDF
import MarkdownSemantics
import Testing
import ZIPFormat

/// Patterns and font files that a style brings beside its theme.
@Suite struct SupplementTests {
    static let markdown = "| A | B |\n| --- | --- |\n| 1 | 2 |\n"

    static func supplement(_ theme: ResolvedTheme, font: Data = Data("font".utf8)) throws -> ThemeSupplement {
        let file = try ThemeSupplement.File(name: "Some.ttf", mediaType: "font/ttf", data: font)
        let rule = "@font-face { font-family: 'Some'; src: url(\"\(file.reference)\"); }\n"
        return try ThemeSupplement(
            theme: theme,
            texts: [
                .page(.light): rule + "/* light pattern */", .page(.dark): rule + "/* dark pattern */",
                .book: rule + "/* book pattern */",
                .typst: """
                    #let supplement(mode: "light", body) = {
                      set table(fill: (_, y) => if y == 0 { if mode == "dark" { blue } else { red } })
                      body
                    }

                    """,
            ],
            files: [file],
            losses: [ThemePropertyLoss(target: .docx, role: .tableHeaderRow, property: .surface, reason: "No pattern.")])
    }

    static func build(
        theme: ResolvedTheme?, supplement: ThemeSupplement?, appearance: RenderAppearance = .light
    ) async throws -> FrozenBuild {
        try await Compiler.build(
            CompilationRequest(
                source: SourceText(markdown), parameters: RenderParameters(appearance: appearance),
                stylesheets: ["/* host */"], theme: theme, pdf: SwiftTypstPDFRenderer.renderer(), supplement: supplement))
    }

    static func text(_ data: [UInt8]) -> String { String(decoding: data, as: UTF8.self) }

    @Test func aPageCarriesPatternsAndFonts() async throws {
        let theme = try CodeWordTests.theme()
        for (appearance, own, other) in [(RenderAppearance.light, "light", "dark"), (.dark, "dark", "light")] {
            let output = try await Self.build(theme: theme, supplement: Self.supplement(theme), appearance: appearance).write(.html)
            #expect(output.files.map(\.path) == ["index.html"])
            let page = Self.text(output.files[0].data)
            #expect(page.contains("src: url('data:font/ttf;base64,Zm9udA==')"))
            #expect(page.contains("/* \(own) pattern */") && !page.contains("/* \(other) pattern */"))
            // After the theme, before the CSS of the host.
            let places = ["Theme “Words”", "/* \(own) pattern */", "/* host */"].compactMap { page.range(of: $0)?.lowerBound }
            #expect(places.count == 3 && places == places.sorted())
        }
    }

    @Test func aBookHasTheFontsAsFiles() async throws {
        let theme = try CodeWordTests.theme()
        let book = try await Self.build(theme: theme, supplement: Self.supplement(theme)).write(.epub).files[0].data
        let archive = try ZIPReader(data: Data(book))
        func entry(_ path: String) throws -> Data {
            try archive.data(for: #require(archive.entries.first { $0.path == path }))
        }
        #expect(try entry("EPUB/fonts/Some.ttf") == Data("font".utf8))
        #expect(try Self.text(Array(entry("EPUB/style.css"))).contains("src: url('fonts/Some.ttf')"))
        #expect(try Self.text(Array(entry("EPUB/package.opf"))).contains("href=\"fonts/Some.ttf\" media-type=\"font/ttf\""))
    }

    @Test func aTypstProjectUsesTheModuleAfterTheTheme() async throws {
        let theme = try CodeWordTests.theme()
        let files = try await Self.build(theme: theme, supplement: Self.supplement(theme), appearance: .dark).write(.typst).files
        #expect(files.map(\.path) == ["main.typ", "theme.typ", "supplement.typ", "fonts/Some.ttf"])
        #expect(Self.text(files[0].data).contains("""
            #show: theme.with(mode: "dark")
            #import "supplement.typ": supplement
            #show: supplement.with(mode: "dark")
            """))
    }

    @Test(.enabled(if: SwiftTypstPDFRenderer.isAvailable && TypstThemeTests.dejaVu != nil)) func aPDFUsesModuleAndFonts() async throws {
        let theme = try CodeWordTests.theme()
        let font = try Data(contentsOf: URL(fileURLWithPath: #require(TypstThemeTests.dejaVu)))
        let supplement = try Self.supplement(theme, font: font)
        let first = try await Self.build(theme: theme, supplement: supplement).write(.pdf).files
        #expect(try await Self.build(theme: theme, supplement: supplement).write(.pdf).files == first)
        #expect(try await Self.build(theme: theme, supplement: nil).write(.pdf).files != first)
    }

    @Test func whatATargetLeavesOutIsAWarning() async throws {
        let theme = try CodeWordTests.theme()
        let build = try await Self.build(theme: theme, supplement: Self.supplement(theme))
        let loss = try #require(build.write(.docx).diagnostics.first { $0.code == "theme-loss:surface" })
        #expect(loss.severity == .warning && loss.message == "table.header-row: No pattern.")
        #expect(try !build.write(.html).diagnostics.contains { $0.code.hasPrefix("theme-loss") })
        // Word gets the theme alone.
        let plain = try await Self.build(theme: theme, supplement: nil)
        #expect(try build.write(.docx).files == plain.write(.docx).files)
    }

    @Test func aSupplementOfAnotherThemeIsRefused() async throws {
        let theme = try CodeWordTests.theme()
        let supplement = try Self.supplement(ResolvedTheme(BuiltinThemes.all[0]))
        for theme in [theme, nil] {
            let build = try await Self.build(theme: theme, supplement: supplement)
            for target in OutputTarget.allCases { #expect(throws: ThemeSupplementError.self) { try build.write(target) } }
        }
    }

    @Test func theManifestNamesTheDigest() async throws {
        let theme = try CodeWordTests.theme()
        let supplement = try Self.supplement(theme)
        let manifest = try await Self.build(theme: theme, supplement: supplement).write(.manifest).files[0].data
        #expect(Self.text(manifest).contains("\"supplement\" : \"\(supplement.digest)\""))
        let plain = try await Self.build(theme: theme, supplement: nil).write(.manifest).files[0].data
        #expect(!Self.text(plain).contains("\"supplement\""))
    }
}
