// SPDX-License-Identifier: Apache-2.0
import Foundation
import MarkdownCompiler
import MarkdownEngineMath
import MarkdownSemantics
import Testing

/// Typst from the frozen snapshot with Swift Math Engine's native Typst math.
@Suite struct TypstTargetTests {
    /// The pinned Typst CLI, given by `TYPST_BIN`. Its version must equal
    /// `SwiftMathTypstRenderer.typstVersion`.
    static let typst = ProcessInfo.processInfo.environment["TYPST_BIN"]

    static let markdown = String(decoding: Pilot.bytes, as: UTF8.self) + """

        See [the notes](#notes) and [the title](#über-licht) again, with $\\sum_{i=1}^{n} i^2$ inline.

        """

    func project(policy: PublicationPolicy) async throws -> (FrozenBuild, BuildOutput) {
        let math = SwiftMathMLProvider()
        let build = try await Compiler.build(
            CompilationRequest(
                source: SourceText(Self.markdown), providers: [math, DiagramDouble()], mathContext: math,
                typstMath: SwiftMathTypstRenderer.renderer(), policy: policy))
        return (build, try build.write(.typst))
    }

    @Test func typstProjectHasNativeMathNamedAssetsAndReferences() async throws {
        let (build, output) = try await project(policy: .strict)
        #expect(build.blockingProblems.isEmpty)
        #expect(output.diagnostics.filter { $0.severity == .error }.isEmpty, "\(output.diagnostics)")
        let main = String(decoding: try #require(output.files.first { $0.path == "main.typ" }).data, as: UTF8.self)
        #expect(main.contains("$x^(2)$"))
        #expect(main.contains("$ frac(1, 2) $"))
        #expect(!main.contains("x^2$ and"), "no raw TeX outside the literal fence")
        #expect(main.contains("#raw(\"$x^2$ stays literal.\""))
        #expect(main.contains("<notes>"))
        #expect(main.contains("#link(label(\"notes\"))[the notes]"), "internal reference to a heading label")
        #expect(main.contains("∑_(i"), "nontrivial formula as native Typst")
        #expect(main.contains("#footnote[One observation.]"))
        let assets = output.files.map(\.path).filter { $0 != "main.typ" }
        #expect(assets.count == 2, "\(assets)")
        for asset in assets { #expect(main.contains("\"\(asset)\"")) }
    }

    /// Typst writes a footnote at its reference, but its formulas see the macros in source order, as in the
    /// other formats: `\w` is defined after the reference, `\z` is changed after it.
    @Test func footnotesSeeTheMacrosDefinedBeforeTheirText() async throws {
        let math = SwiftMathMLProvider()
        let markdown = """
            Start $\\gdef\\z{a}$ $\\z+1$.[^n]

            Then $\\gdef\\w{c}\\gdef\\z{b}$ $\\z+2$.

            [^n]: Note $\\w+\\z$.

            """
        let build = try await Compiler.build(
            CompilationRequest(
                source: SourceText(markdown), providers: [math], mathContext: math,
                typstMath: SwiftMathTypstRenderer.renderer(), policy: .strict))
        let output = try build.write(.typst)
        #expect(output.diagnostics.isEmpty, "\(output.diagnostics)")
        let main = String(decoding: output.files[0].data, as: UTF8.self)
        #expect(main.contains(#"$a\+1$"#))
        #expect(main.contains(##"#footnote[Note $c\+b$.]"##))
        #expect(main.contains(#"$b\+2$"#))
    }

    @Test(.enabled(if: typst != nil, "set TYPST_BIN to the pinned Typst CLI"))
    func typstProjectCompilesWithThePinnedToolchain() async throws {
        let binary = try #require(Self.typst)
        let version = Process()
        version.executableURL = URL(fileURLWithPath: binary)
        version.arguments = ["--version"]
        let pipe = Pipe()
        version.standardOutput = pipe
        try version.run()
        version.waitUntilExit()
        let reported = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        #expect(reported.hasPrefix("typst \(SwiftMathTypstRenderer.typstVersion) "))

        let (_, output) = try await project(policy: .strict)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("typst-\(UUID().uuidString)")
        try Publisher.commit(output.files, to: directory)
        let compile = Process()
        compile.executableURL = URL(fileURLWithPath: binary)
        compile.arguments = ["compile", "--diagnostic-format", "short", directory.appendingPathComponent("main.typ").path,
                             directory.appendingPathComponent("main.pdf").path]
        let errors = Pipe()
        compile.standardError = errors
        try compile.run()
        compile.waitUntilExit()
        let log = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        #expect(compile.terminationStatus == 0, "\(log)")
        #expect(!log.contains("warning"), "\(log)")
        let pdf = try Data(contentsOf: directory.appendingPathComponent("main.pdf"))
        #expect(pdf.starts(with: Array("%PDF".utf8)))
        try? FileManager.default.removeItem(at: directory)
    }
}
