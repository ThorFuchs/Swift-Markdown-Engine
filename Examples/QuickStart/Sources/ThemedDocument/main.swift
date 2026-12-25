import DocumentStyles
import Foundation
import MarkdownCompiler
import MarkdownSemantics

// Start from a built-in theme and change what you like.
var theme = BuiltinThemes.all.first { $0.name == "Ocean Notes" }!
theme.name = "House style"
for index in theme.colors.indices where theme.colors[index].id == "color/accent" {
    theme.colors[index].light = "#354CAA"
    theme.colors[index].dark = "#A6B8FF"
}

let source = SourceText("# Minutes\n\nWe chose **indigo**.\n")
let request = CompilationRequest(source: source, theme: try ResolvedTheme(theme))
let snapshot = try DocumentSnapshot.read(
    source, revision: DocumentRevision(1), profile: request.profile, options: request.options)
let parts = await Compiler.buildTargets(
    snapshot, request: request, targets: [.html, .docx, .typst], rasterConverters: [])
try Publisher.publish(parts, to: URL(fileURLWithPath: "Minutes"))

let files = try FileManager.default.contentsOfDirectory(atPath: "Minutes")
print(theme.name + ":", files.sorted().joined(separator: ", "))
