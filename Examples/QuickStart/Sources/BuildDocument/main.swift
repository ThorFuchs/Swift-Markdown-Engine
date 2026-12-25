import Foundation
import MarkdownCompiler
import MarkdownEngineMath
import MarkdownEnginePDF
import MarkdownSemantics

let source = SourceText("""
    # A short note

    Energy and mass are the same thing: $E = mc^2$.

    - [x] Written in Markdown
    - [x] Read as a web page, a PDF or a Word file
    """)

let math = SwiftMathMLProvider()
let request = CompilationRequest(
    source: source,
    providers: [math],
    mathContext: math,
    typstMath: SwiftMathTypstRenderer.renderer(),
    converters: [SwiftMathOMMLConverter.converter()],
    policy: .strict,
    stylesheets: [SwiftMathMLProvider.pageStylesheet],
    pdf: SwiftTypstPDFRenderer.renderer())

let snapshot = try DocumentSnapshot.read(
    source, revision: DocumentRevision(1), profile: request.profile, options: request.options)
let parts = await Compiler.buildTargets(
    snapshot, request: request, targets: [.html, .pdf, .docx], rasterConverters: [])
try Publisher.publish(parts, to: URL(fileURLWithPath: "Note"))

let files = try FileManager.default.contentsOfDirectory(atPath: "Note")
print(files.sorted().joined(separator: "\n"))
