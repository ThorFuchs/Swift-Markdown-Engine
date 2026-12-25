// SPDX-License-Identifier: Apache-2.0
// A thin command line over the same API a library client uses.
import Foundation
import MarkdownCommandLine
import MarkdownCompiler
import MarkdownEngineDiagrams
import MarkdownEngineMath
import MarkdownEnginePDF
import MarkdownSemantics
import MarkdownSession
import SwiftMD
import SwiftMDTypst
import Synchronization
#if canImport(DiagramEngines)
import DiagramEngines
import DiagramRuntime
#endif

/// Errors and diagnostics go to standard error only, as text or as one JSON object per line.
/// Every object has `kind`, `version` and `code`, as the lines of `jnc` have.
private struct Reporter {
    var isJSON = false
    var source: SourceText?

    private struct Line: Encodable {
        /// `diagnostic`, or `report` for what the run did.
        let kind: String
        let version = 1
        let code: String
        var severity: String?
        let message: String
        var span: [Int]?
        var line: Int?
        /// The exit status, on the line that ends the run.
        var status: Int32?
    }

    private func write(_ text: String) { FileHandle.standardError.write(Data((text + "\n").utf8)) }

    private func write(_ line: Line) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        if let data = try? encoder.encode(line) { write(String(decoding: data, as: UTF8.self)) }
    }

    func report(_ diagnostics: [EngineDiagnostic]) {
        guard isJSON else {
            for diagnostic in diagnostics { write(diagnostic.description) }
            return
        }
        for diagnostic in diagnostics {
            let line = diagnostic.span.flatMap { span in
                source.map { $0.bytes.prefix(span.lowerBound).reduce(1) { $0 + ($1 == 0x0A ? 1 : 0) } }
            }
            write(Line(
                kind: "diagnostic", code: diagnostic.code, severity: diagnostic.severity.rawValue, message: diagnostic.message,
                span: diagnostic.span.map { [$0.lowerBound, $0.upperBound] }, line: line))
        }
    }

    /// What the run did, such as `counters parse=1`.
    func note(_ code: String, _ message: String) {
        if isJSON {
            write(Line(kind: "report", code: code, message: message))
        } else {
            write("\(code) \(message)")
        }
    }

    func fail(_ message: String, _ status: ExitStatus) -> Never {
        if isJSON {
            write(Line(kind: "diagnostic", code: status.code, severity: "error", message: message, status: status.rawValue))
        } else {
            write(message)
        }
        exit(status.rawValue)
    }
}

/// Why the PDF could not be typeset: `Publisher` reports only that a writer failed.
private let typesettingFailure = Mutex<PDFRenderingError?>(nil)
private let pdfRenderer = SwiftTypstPDFRenderer.renderer().map { renderer in
    PDFRenderer(name: renderer.name, version: renderer.version) { main, files in
        do {
            return try renderer.render(main, files)
        } catch {
            let failure = error as? PDFRenderingError ?? .failed(String(describing: error))
            typesettingFailure.withLock { $0 = failure }
            throw failure
        }
    }
}

/// Runs `swift-markdown` with the arguments of the process. Both executables, the long and the short name, call this.
@MainActor package func runMarkdownCommandLine() async {
    var reporter = Reporter()
    let allArguments = Array(CommandLine.arguments.dropFirst())
    // A wrong call is reported in the format it asks for.
    let beforeOperands = allArguments.prefix { $0 != "--" }
    reporter.isJSON = beforeOperands.contains("--diagnostics=json")
        || zip(beforeOperands, beforeOperands.dropFirst()).contains { $0 == "--diagnostics" && $1 == "json" }
    switch allArguments.first {
    case nil:
        reporter.fail(contract.help, .usage)
    case "--help", "-h", "help":
        if let name = allArguments.dropFirst().first {
            guard let command = contract.command(name) else { reporter.fail("unknown command \(name)", .usage) }
            print(contract.help(for: command), terminator: "")
        } else {
            print(contract.help, terminator: "")
        }
        exit(0)
    case "--version":
        switch Array(allArguments.dropFirst()) {
        case []: print("\(contract.name) \(contract.version)")
        case ["--json"]: print("{\"name\":\"\(contract.name)\",\"version\":\"\(contract.version)\"}")
        default: reporter.fail("--version takes only --json", .usage)
        }
        exit(0)
    default:
        if let command = contract.command(allArguments[0]),
            allArguments.dropFirst().prefix(while: { $0 != "--" }).contains(where: { $0 == "--help" || $0 == "-h" })
        {
            print(contract.help(for: command), terminator: "")
            exit(0)
        }
    }

    let invocation: Invocation
    do {
        invocation = try contract.parse(allArguments)
    } catch {
        reporter.fail("\(error)\nSee \(contract.name) help.", .usage)
    }
    let command = invocation.command
    reporter.isJSON = invocation.value("--diagnostics") == "json"

    func flag(_ name: String) -> Bool { invocation.has(name) }

    /// A number an option gives, at least `minimum`.
    func number(_ name: String, minimum: Int) -> Int? {
        invocation.value(name).map {
            guard let value = Int($0), value >= minimum else { reporter.fail("\(name) takes a number from \(minimum), not \($0)", .usage) }
            return value
        }
    }

    switch command {
    case "capabilities":
        do { print(try contract.capabilities(), terminator: "") } catch { reporter.fail("\(error)", .internalError) }
        exit(0)
    case "completions":
        print(contract.completions(for: invocation.operands[0]) ?? "", terminator: "")
        exit(0)
    default: break
    }

    /// The document's path, nil for standard input.
    let path = invocation.operands[0] == "-" ? nil : invocation.operands[0]
    let directory = path.map { URL(fileURLWithPath: $0).deletingLastPathComponent() }
        ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
    let bytes: Data
    do {
        bytes = try path.map { try Data(contentsOf: URL(fileURLWithPath: $0)) } ?? FileHandle.standardInput.readToEnd() ?? Data()
    } catch {
        reporter.fail("cannot read \(path ?? "standard input"): \(error.localizedDescription)", .inputOutput)
    }
    let source: SourceText
    do {
        source = try SourceText(bytes: bytes)
    } catch {
        reporter.fail("cannot read \(path ?? "standard input"): \(error)", .source)
    }
    reporter.source = source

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
    let width = invocation.value("--width").map {
        guard let value = Double($0), value > 0, value.isFinite else { reporter.fail("--width takes points, not \($0)", .usage) }
        return value
    }
    let parameters = RenderParameters(width: width)

    /// The semantic options for a command: its default preset, then explicit options.
    func semanticOptions(default preset: SemanticOptions) -> SemanticOptions {
        var options: SemanticOptions =
            switch invocation.value("--semantics") {
            case "standard": .standard
            case "publication": .publication
            default: preset
            }
        if let languages = invocation.list("--math-languages") { options.mathLanguages = Set(languages) }
        if let languages = invocation.list("--diagram-languages") { options.diagramLanguages = Set(languages) }
        if let state = invocation.value("--front-matter") { options.frontMatter = state == "on" }
        reporter.note("options", options.identity)
        return options
    }
    let counters = EngineCounters()

    /// The request of `build` and `check`.
    func request(isStrict: Bool) -> CompilationRequest {
        CompilationRequest(
            source: source, options: semanticOptions(default: .publication), parameters: parameters,
            alternateAppearances: flag("--dark-variants") ? [.dark] : [], providers: providers, mathContext: mathContext,
            typstMath: typstMath, converters: converters, policy: isStrict ? .strict : .preview,
            budget: ResourceBudget(maximumRenders: number("--max-renders", minimum: 0)),
            metadata: ["input": path.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "-"],
            stylesheets: stylesheets, pdf: pdfRenderer,
            pageSetup: PageSetup(paper: invocation.value("--paper") == "letter" ? .letter : .a4),
            titleBlock: flag("--title-block"),
            contents: number("--contents", minimum: 1).map { TableOfContents(levels: $0) })
    }

    /// Builds every target the call names.
    func builds(_ request: CompilationRequest) async throws -> [(build: FrozenBuild, targets: [OutputTarget])] {
        var names = Set<String>()
        let targets = (invocation.list("--target") ?? ["html", "text", "trace", "manifest"])
            .filter { names.insert($0).inserted }.compactMap(OutputTarget.init)
        if targets.contains(.pdf), request.pdf == nil { throw PDFRenderingError.unavailable }
        var request = request
        let snapshot = try DocumentSnapshot.read(
            source, revision: DocumentRevision(1), profile: request.profile, options: request.options, counters: counters)
        // Images beside the document; the CLI is the host that admits them.
        request.providers.append(LocalMedia.catalog(for: snapshot, in: directory))
        return await Compiler.buildTargets(
            snapshot, request: request, targets: targets, rasterConverters: rasterConverters, counters: counters)
    }

    /// The status of a strict build or a check that found `problems`.
    func status(of problems: [EngineDiagnostic], otherwise status: ExitStatus) -> ExitStatus {
        problems.contains { $0.code == "budget-exhausted" } ? .limit : status
    }

    switch command {
    case "trace":
        do {
            let snapshot = try DocumentSnapshot.read(
                source, revision: DocumentRevision(1), profile: .viewMarkdownV1,
                options: semanticOptions(default: .publication), counters: counters)
            let trace = SemanticTrace.render(snapshot)
            if let output = invocation.value("--output") {
                do { try Data(trace.utf8).write(to: URL(fileURLWithPath: output), options: .atomic) } catch {
                    reporter.fail("cannot write \(output): \(error.localizedDescription)", .inputOutput)
                }
            } else {
                print(trace, terminator: "")
            }
        } catch {
            reporter.fail("cannot read the document: \(error)", .source)
        }

    case "build":
        guard let out = invocation.value("--output") else { reporter.fail("build needs --output <directory>", .usage) }
        let destination = URL(fileURLWithPath: out).standardizedFileURL
        do {
            let others = try Publisher.unrelatedEntries(in: destination)
            guard others.isEmpty || flag("--force") else {
                reporter.fail(
                    "\(out) holds other files, which a build would remove: \(others.prefix(3).joined(separator: ", "))"
                        + (others.count > 3 ? " and \(others.count - 3) more" : "") + ". Choose another directory or use --force.",
                    .usage)
            }
            let parts = try await builds(request(isStrict: flag("--strict")))
            reporter.report(try Publisher.publish(parts, to: destination))
            print("published \(invocation.value("--target") ?? "html,text,trace,manifest") to \(out)")
        } catch let error as PDFRenderingError {
            reporter.fail(error.description, .typesetting)
        } catch PublicationError.incomplete(let problems) {
            reporter.report(problems)
            reporter.fail("Strict publication refused, \(problems.count) problem(s). Nothing was written.", status(of: problems, otherwise: .refused))
        } catch PublicationError.cancelled {
            reporter.fail("cancelled", .cancelled)
        } catch let error as PublicationError {
            if let failure = typesettingFailure.withLock({ $0 }) { reporter.fail(failure.description, .typesetting) }
            reporter.fail(error.description, .inputOutput)
        } catch let error as SnapshotError {
            reporter.fail("cannot read the document: \(error)", .source)
        } catch {
            reporter.fail("build failed: \(error)", .internalError)
        }

    case "check":
        do {
            var seen = Set<EngineDiagnostic>()
            var found: [EngineDiagnostic] = []
            for (build, targets) in try await builds(request(isStrict: true)) {
                for target in targets {
                    for diagnostic in try build.write(target).diagnostics where seen.insert(diagnostic).inserted { found.append(diagnostic) }
                }
            }
            reporter.report(found)
            let problems = found.filter { $0.severity == .error }
            reporter.note("counters", counters.summary)
            guard problems.isEmpty else { exit(status(of: problems, otherwise: .negative).rawValue) }
            exit(0)
        } catch let error as PDFRenderingError {
            reporter.fail(error.description, .typesetting)
        } catch let error as SnapshotError {
            reporter.fail("cannot read the document: \(error)", .source)
        } catch {
            reporter.fail("check failed: \(error)", .internalError)
        }

    case "plan":
        let session = MarkdownSession(
            options: semanticOptions(default: .standard), parameters: parameters, providers: providers,
            mathContext: mathContext, counters: counters)
        do {
            try await session.open(source)
        } catch {
            reporter.fail("cannot read the document: \(error)", .source)
        }
        var visible = 0..<3
        if let value = invocation.value("--visible") {
            // `0..3` and `0..<3` mean the same.
            let bounds = value.replacingOccurrences(of: "..<", with: "..").components(separatedBy: "..").map { Int($0) }
            guard bounds.count == 2, let first = bounds[0], let end = bounds[1], first >= 0, first <= end else {
                reporter.fail("--visible takes first..<end, not \(value)", .usage)
            }
            visible = first..<end
        }
        guard let plan = await session.blockPlan(visible: visible, prefetch: number("--prefetch", minimum: 0) ?? 2)
        else { reporter.fail("no plan", .internalError) }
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
        let chunk = number("--chunk", minimum: 1) ?? 8192
        let updates: StreamUpdates = invocation.value("--updates") == "batched" ? .batched(growth: 1) : .everyChunk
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
            reporter.fail("stream failed: \(error)", .source)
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
            "stream bytes=\(source.bytes.count) chunk=\(chunk) updates=\(invocation.value("--updates") ?? "every") "
                + "previews=\(previews) parsedBytes=\(parsedBytes) firstPlanMs=\(milliseconds(firstPlan)) "
                + "totalMs=\(milliseconds(total)) peakKiB=\(peak)")

    default:
        reporter.fail("\(command) is not implemented", .internalError)
    }
    reporter.note("counters", counters.summary)
}
