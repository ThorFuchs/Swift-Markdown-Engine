// SPDX-License-Identifier: Apache-2.0
import Foundation
import MarkdownCompiler
import MarkdownEngineMath
import MarkdownSemantics
import SwiftMD
import SwiftMDTypst

guard CommandLine.arguments.count == 2 else {
    print("usage: HeadlessClient <file.md>")
    exit(2)
}
let bytes = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
let counters = EngineCounters()
let build = try await Compiler.build(CompilationRequest(source: try SourceText(bytes: bytes)), counters: counters)

#if canImport(SwiftMathML)
print("math provider linked: yes")
#else
print("math provider linked: no (traits: [])")
#endif
// Swift-MD's writer API, unchanged module names.
let typst = try TypstWriter().write(build.snapshot.semantic)
print("typst bytes: \(typst.value.body.utf8.count), diagnostics: \(typst.diagnostics.count)")
let html = try build.write(.html)
print("html bytes: \(html.files[0].data.count)")
print("rich occurrences: \(build.snapshot.occurrences.filter(\.kind.isRich).count)")
print("counters: \(counters.summary)")
