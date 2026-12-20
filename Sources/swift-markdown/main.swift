// SPDX-License-Identifier: Apache-2.0
// A thin command line over the same API a library client uses.
import Foundation
import MarkdownCompiler
import MarkdownEngineDiagrams
import MarkdownEngineMath
import MarkdownEnginePDF
import MarkdownSemantics
import MarkdownSession
import SwiftMDTypst
#if canImport(DiagramEngines)
import DiagramEngines
import DiagramRuntime
#endif

let usage = """
    usage: swift-markdown trace <file>
           swift-markdown build <file> --out <dir> [--target html,pdf,epub,typst,docx,text,trace,manifest] [--strict]
                                [--width <points>] [--no-math] [--no-diagrams] [--dark-variants] [--max-renders <n>]
           swift-markdown plan <file> [--visible <first>..<end>] [--prefetch <n>] [--width <points>]

    Builds parse once, resolve every artifact, then publish atomically. With
    --strict nothing is written unless every formula, diagram and image has an
    exact artifact. Leading YAML front matter (title, author, lang) is read
    as metadata. The pdf target typesets the Typst project in process
    (trait PDF). Counters are written to standard error.
    """

func fail(_ message: String, code: Int32 = 2) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(code)
}

let allArguments = Array(CommandLine.arguments.dropFirst())
guard allArguments.count >= 2 else { fail(usage) }
let command = allArguments[0]
let path = allArguments[1]
let arguments = Array(allArguments.dropFirst(2))

nonisolated func option(_ name: String) -> String? {
    guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
    return arguments[index + 1]
}
nonisolated func flag(_ name: String) -> Bool { arguments.contains(name) }

let source: SourceText
do {
    source = try SourceText(bytes: try Data(contentsOf: URL(fileURLWithPath: path)))
} catch {
    fail("cannot read \(path): \(error)", code: 1)
}

var providers: [any ArtifactProvider] = []
var mathContext: (any MathContextProvider)?
var typstMath: TypstWriter.MathRenderer?
var converters: [ArtifactConverter] = []
var stylesheets: [String] = []
var rasterConverters: [ArtifactConverter] = []
#if canImport(SwiftMathML)
if !flag("--no-math") {
    let math = SwiftMathMLProvider()
    providers.append(math)
    mathContext = math
    typstMath = SwiftMathTypstRenderer.renderer()
    converters.append(MathMLToOMML.converter)
    stylesheets.append(SwiftMathMLProvider.pageStylesheet)
}
#endif
#if canImport(DiagramEngines)
if !flag("--no-diagrams") {
    // Backends this platform does not link are reported as missing capabilities with the reason.
    providers.append(DiagramRuntimeProvider(runtime: DiagramRuntime.standard()))
    #if canImport(CoreGraphics) && canImport(ImageIO)
    rasterConverters.append(PDFRasterConverter.pdfToPNG)
    #endif
}
#endif
let parameters = RenderParameters(width: option("--width").flatMap(Double.init))
let counters = EngineCounters()

switch command {
case "trace":
    do {
        let snapshot = try DocumentSnapshot.read(
            source, revision: DocumentRevision(1), profile: .viewMarkdownV1, options: .publication, counters: counters)
        print(SemanticTrace.render(snapshot), terminator: "")
    } catch {
        fail("cannot read source: \(error)", code: 1)
    }

case "build":
    guard let out = option("--out") else { fail(usage) }
    let targets = (option("--target") ?? "html,text,trace,manifest").split(separator: ",").map {
        guard let target = OutputTarget(rawValue: String($0)) else { fail("unknown target \($0)") }
        return target
    }
    let request = CompilationRequest(
        source: source, options: .publication, parameters: parameters, alternateAppearances: flag("--dark-variants") ? [.dark] : [],
        providers: providers, mathContext: mathContext,
        typstMath: typstMath, converters: converters, policy: flag("--strict") ? .strict : .preview,
        budget: ResourceBudget(maximumRenders: option("--max-renders").flatMap(Int.init)),
        metadata: ["input": URL(fileURLWithPath: path).lastPathComponent],
        stylesheets: stylesheets, pdf: SwiftTypstPDFRenderer.renderer())
    do {
        var request = request
        let snapshot = try DocumentSnapshot.read(
            source, revision: DocumentRevision(1), profile: request.profile, options: request.options, counters: counters)
        // Images beside the document; the CLI is the host that admits them.
        request.providers.append(
            LocalMedia.catalog(for: snapshot, in: URL(fileURLWithPath: path).deletingLastPathComponent()))
        let build = await Compiler.build(snapshot, request: request, counters: counters)
        // Diagrams are resolved per family of targets from the same snapshot:
        // vector SVG for pages (HTML, EPUB), vector PDF for print (Typst, PDF),
        // because Typst cannot draw the SVG text labels some backends write
        // as foreignObject, and PDF rasterized to PNG for Word (Apple platforms).
        let hasDiagrams = build.snapshot.occurrences.contains {
            if case .diagram = $0.kind { true } else { false }
        }
        let printTargets = hasDiagrams ? targets.filter { $0 == .typst || $0 == .pdf } : []
        let officeTargets = hasDiagrams && !rasterConverters.isEmpty ? targets.filter { $0 == .docx } : []
        var parts: [(build: FrozenBuild, targets: [OutputTarget])] = [
            (build, targets.filter { !printTargets.contains($0) && !officeTargets.contains($0) })
        ]
        let vectorPDF = ["application/mathml+xml", "application/pdf", "image/svg+xml", "image/png"]
        if !printTargets.isEmpty {
            var printing = request
            printing.preferredFormats = vectorPDF
            parts.append((await Compiler.build(build.snapshot, request: printing, counters: counters), printTargets))
        }
        if !officeTargets.isEmpty {
            var office = request
            office.preferredFormats = vectorPDF
            office.converters = converters + rasterConverters
            parts.append((await Compiler.build(build.snapshot, request: office, counters: counters), officeTargets))
        }
        let diagnostics = try Publisher.publish(parts, to: URL(fileURLWithPath: out))
        for diagnostic in diagnostics { FileHandle.standardError.write(Data("\(diagnostic)\n".utf8)) }
        print("published \(targets.map(\.rawValue).joined(separator: ",")) to \(out)")
    } catch let error as PDFRenderingError {
        fail(error.description, code: 3)
    } catch let error as PublicationError {
        fail(error.description, code: 3)
    } catch {
        fail("build failed: \(error)", code: 1)
    }

case "plan":
    let session = MarkdownSession(parameters: parameters, providers: providers, mathContext: mathContext, counters: counters)
    do {
        try await session.open(source)
    } catch {
        fail("cannot open source: \(error)", code: 1)
    }
    let bounds = (option("--visible") ?? "0..3").components(separatedBy: "..").compactMap { Int($0) }
    let visible = bounds.count == 2 ? bounds[0]..<bounds[1] : 0..<3
    guard let plan = await session.blockPlan(visible: visible, prefetch: option("--prefetch").flatMap(Int.init) ?? 2)
    else { fail("no plan", code: 1) }
    print("lazy block plan \(plan.revision)")
    for (descriptor, action) in plan.blocks {
        let name: String
        switch action {
        case .render: name = "render"
        case .prefetch: name = "prefetch"
        case .placeholder: name = "placeholder"
        case .source: name = "source"
        }
        print("  \(descriptor.index) \(descriptor.id) \(descriptor.kind.rawValue) lines=\(descriptor.lineCount) \(name)")
    }
    for job in plan.jobs { print("  job \(job.key)") }

default:
    fail(usage)
}
FileHandle.standardError.write(Data("counters \(counters.summary)\n".utf8))
