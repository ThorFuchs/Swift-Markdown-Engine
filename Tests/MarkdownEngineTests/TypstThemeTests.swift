// SPDX-License-Identifier: Apache-2.0
import DocumentStyles
import Foundation
import MarkdownArtifacts
import MarkdownCompiler
import MarkdownEnginePDF
import MarkdownSemantics
import Testing

/// The theme in the Typst project and in the PDF typeset from it.
@Suite struct TypstThemeTests {
    static let markdown = """
        ---
        title: Themed
        ---

        # One

        > [!NOTE]
        > Text with `code`.

        <!-- page: landscape -->

        ```swift
        let x = 1
        ```

        <!-- page: end -->
        """
    static let dejaVu = ["/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", "/usr/share/fonts/dejavu/DejaVuSans.ttf"]
        .first(where: FileManager.default.fileExists)

    static func write(
        _ target: OutputTarget, theme: ResolvedTheme?, appearance: RenderAppearance = .light, fonts: [Data] = []
    ) async throws -> BuildOutput {
        try await Compiler.build(
            CompilationRequest(
                source: SourceText(markdown), options: .publication, parameters: RenderParameters(appearance: appearance),
                theme: theme, pdf: SwiftTypstPDFRenderer.renderer(fonts: fonts), titleBlock: true)
        ).write(target)
    }

    @Test func theProjectImportsTheModuleOfTheTheme() async throws {
        let theme = try CodeWordTests.theme()
        let themed = try await Self.write(.typst, theme: theme).files
        #expect(themed.map(\.path) == ["main.typ", "theme.typ"])
        let main = String(decoding: themed[0].data, as: UTF8.self)
        let module = String(decoding: themed[1].data, as: UTF8.self)
        let rule = "\n#import \"theme.typ\": theme\n#show: theme\n"
        #expect(module.contains("#let theme(mode: \"light\", body) = {") && module.hasPrefix("// Theme “Words”"))

        let dark = try await Self.write(.typst, theme: theme, appearance: .dark).files
        #expect(String(decoding: dark[0].data, as: UTF8.self).contains("#show: theme.with(mode: \"dark\")\n"))
        #expect(dark[1].data == themed[1].data)

        // The theme changes nothing else.
        let plain = try await Self.write(.typst, theme: nil).files
        #expect(plain.map(\.path) == ["main.typ"])
        #expect(main.contains(rule))
        #expect(main.replacingOccurrences(of: rule, with: "\n") == String(decoding: plain[0].data, as: UTF8.self))
    }

    /// Typst colors words of code itself, for white paper. On a dark background they stay plain unless the theme
    /// has colors for them.
    @Test(arguments: [RenderAppearance.light, .dark]) func codeStaysReadableOnDarkPaper(_ appearance: RenderAppearance) async throws {
        let rule = "#set raw(theme: none)\n"
        for words in [false, true] {
            let files = try await Self.write(.typst, theme: try CodeWordTests.theme(words: words), appearance: appearance).files
            let main = String(decoding: files[0].data, as: UTF8.self)
            let module = String(decoding: files[1].data, as: UTF8.self)
            #expect(main.contains(rule) == (appearance == .dark))
            #expect(module.contains("set raw(theme: bytes(") == words)
            if appearance == .dark {
                #expect(try #require(main.range(of: rule)).lowerBound < main.range(of: "#show: theme")!.lowerBound)
            }
        }
    }

    @Test(.enabled(if: SwiftTypstPDFRenderer.isAvailable)) func thePDFHasTheTheme() async throws {
        let theme = try CodeWordTests.theme()
        let light = try await Self.write(.pdf, theme: theme)
        let again = try await Self.write(.pdf, theme: theme)
        let dark = try await Self.write(.pdf, theme: theme, appearance: .dark)
        let plain = try await Self.write(.pdf, theme: nil)
        #expect(light.files[0].data == again.files[0].data)
        #expect(Set([light, dark, plain].map { $0.files[0].data }).count == 3)
        #expect(plain.diagnostics.isEmpty)
        // DejaVu Sans is not among Typst's own fonts.
        #expect(light.diagnostics.contains { $0.code == "pdf-warning" && $0.message.contains("dejavu sans ") })
    }

    @Test(.enabled(if: SwiftTypstPDFRenderer.isAvailable && dejaVu != nil, "needs DejaVuSans.ttf"))
    func thePDFUsesTheFontsOfTheHost() async throws {
        let font = try Data(contentsOf: URL(fileURLWithPath: #require(Self.dejaVu)))
        let pdf = try await Self.write(.pdf, theme: try CodeWordTests.theme(), fonts: [font])
        #expect(!pdf.diagnostics.contains { $0.message.contains("dejavu sans ") }, "\(pdf.diagnostics)")
    }
}
