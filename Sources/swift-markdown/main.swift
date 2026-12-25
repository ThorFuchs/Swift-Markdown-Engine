// SPDX-License-Identifier: Apache-2.0
// A thin command line over the same API a library client uses.
import Foundation
import MarkdownCompiler
import MarkdownEngineDiagrams
import MarkdownEngineMath
import MarkdownEnginePDF
import MarkdownSemantics
import MarkdownSession
import SwiftMD
import SwiftMDTypst
#if canImport(DiagramEngines)
import DiagramEngines
import DiagramRuntime
#endif

let usage = """
    usage: swift-markdown trace <file>
           swift-markdown build <file> --out <dir> [--target html,pdf,epub,typst,docx,odt,latex,text,trace,manifest] [--strict]
                                [--width <points>] [--no-math] [--no-diagrams] [--dark-variants] [--max-renders <n>]
                                [--paper a4|letter] [--title-block] [--contents <levels>]
           swift-markdown plan <file> [--visible <first>..<end>] [--prefetch <n>] [--width <points>]
           swift-markdown stream <file> [--chunk <bytes>] [--updates every|batched]

    Meaning, for every command:
           [--semantics standard|publication] [--math-languages a,b] [--diagram-languages a,b]
           [--front-matter on|off]
    trace and build default to publication (YAML front matter is metadata),
    plan to standard, as an interactive session does. The effective options
    are written to standard error.

    Builds parse once, resolve every artifact, then publish atomically. With
    --strict nothing is written unless every formula, diagram and image has an
    exact artifact. Leading YAML front matter (title, author, lang) is read
    as metadata; --title-block writes it before the text, --contents a table
    of contents. The pdf target typesets the Typst project in process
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
    converters.append(SwiftMathOMMLConverter.converter())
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

/// The semantic options for a command: its default preset, then explicit flags.
func semanticOptions(default preset: SemanticOptions) -> SemanticOptions {
    var options: SemanticOptions
    switch option("--semantics") {
    case nil: options = preset
    case "standard": options = .standard
    case "publication": options = .publication
    case let other?: fail("unknown semantics \(other)")
    }
    func list(_ value: String) -> Set<String> { Set(value.split(separator: ",").map(String.init)) }
    if let value = option("--math-languages") { options.mathLanguages = list(value) }
    if let value = option("--diagram-languages") { options.diagramLanguages = list(value) }
    switch option("--front-matter") {
    case nil: break
    case "on": options.frontMatter = true
    case "off": options.frontMatter = false
    case let other?: fail("--front-matter takes on or off, not \(other)")
    }
    FileHandle.standardError.write(Data("options \(options.identity)\n".utf8))
    return options
}
let counters = EngineCounters()

switch command {
case "trace":
    do {
        let snapshot = try DocumentSnapshot.read(
            source, revision: DocumentRevision(1), profile: .viewMarkdownV1,
            options: semanticOptions(default: .publication), counters: counters)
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
        source: source, options: semanticOptions(default: .publication), parameters: parameters, alternateAppearances: flag("--dark-variants") ? [.dark] : [],
        providers: providers, mathContext: mathContext,
        typstMath: typstMath, converters: converters, policy: flag("--strict") ? .strict : .preview,
        budget: ResourceBudget(maximumRenders: option("--max-renders").flatMap(Int.init)),
        metadata: ["input": URL(fileURLWithPath: path).lastPathComponent],
        stylesheets: stylesheets, pdf: SwiftTypstPDFRenderer.renderer(),
        pageSetup: PageSetup(paper: option("--paper").map {
            guard let paper = PageSetup.Paper(rawValue: $0) else { fail("unknown paper \($0)") }
            return paper
        } ?? .a4),
        titleBlock: flag("--title-block"),
        contents: option("--contents").map {
            guard let levels = Int($0), (1...6).contains(levels) else { fail("--contents takes 1 to 6, not \($0)") }
            return TableOfContents(levels: levels)
        })
    do {
        var request = request
        let snapshot = try DocumentSnapshot.read(
            source, revision: DocumentRevision(1), profile: request.profile, options: request.options, counters: counters)
        // Images beside the document; the CLI is the host that admits them.
        request.providers.append(
            LocalMedia.catalog(for: snapshot, in: URL(fileURLWithPath: path).deletingLastPathComponent()))
        let parts = await Compiler.buildTargets(
            snapshot, request: request, targets: targets, rasterConverters: rasterConverters, counters: counters)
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
    let session = MarkdownSession(
        options: semanticOptions(default: .standard), parameters: parameters, providers: providers,
        mathContext: mathContext, counters: counters)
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

case "stream":
    // Feeds the file to a session in chunks and reports what it cost.
    let chunk = option("--chunk").flatMap(Int.init) ?? 8192
    guard chunk > 0 else { fail("--chunk must be positive") }
    let updates: StreamUpdates
    switch option("--updates") ?? "every" {
    case "every": updates = .everyChunk
    case "batched": updates = .batched(growth: 1)
    case let other: fail("unknown updates \(other)")
    }
    let session = MarkdownSession(
        options: semanticOptions(default: .standard), parameters: parameters, counters: counters,
        streamUpdates: updates)
    let clock = ContinuousClock()
    let start = clock.now
    var firstPlan: Duration?
    var parsedBytes = 0
    var previews = 0
    do {
        await session.beginStream()
        let bytes = source.bytes
        for offset in stride(from: 0, to: bytes.count, by: chunk) {
            guard try await session.append(Array(bytes[offset..<min(offset + chunk, bytes.count)])) != nil
            else { continue }
            previews += 1
            parsedBytes += await session.snapshot?.source.bytes.count ?? 0
            if firstPlan == nil, await session.blockPlan(visible: 0..<3, prefetch: 2) != nil {
                firstPlan = clock.now - start
            }
        }
        try await session.finish()
        parsedBytes += bytes.count
    } catch {
        fail("stream failed: \(error)", code: 1)
    }
    let total = clock.now - start
    func milliseconds(_ duration: Duration?) -> String {
        guard let duration else { return "none" }
        let (seconds, attoseconds) = duration.components
        return String(format: "%.1f", Double(seconds) * 1000 + Double(attoseconds) / 1e15)
    }
    var peak = "unknown"
    if let status = try? String(contentsOfFile: "/proc/self/status", encoding: .utf8),
        let line = status.split(separator: "\n").first(where: { $0.hasPrefix("VmHWM:") })
    {
        peak = line.split(separator: " ", omittingEmptySubsequences: true).dropFirst().first.map(String.init) ?? peak
    }
    print(
        "stream bytes=\(source.bytes.count) chunk=\(chunk) updates=\(option("--updates") ?? "every") "
            + "previews=\(previews) parsedBytes=\(parsedBytes) firstPlanMs=\(milliseconds(firstPlan)) "
            + "totalMs=\(milliseconds(total)) peakKiB=\(peak)")

default:
    fail(usage)
}
FileHandle.standardError.write(Data("counters \(counters.summary)\n".utf8))
