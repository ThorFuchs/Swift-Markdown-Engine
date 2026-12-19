// SPDX-License-Identifier: Apache-2.0
import Foundation
import MarkdownSemantics
import SwiftGFM
import SwiftMD
import SwiftMDDOCX
import SwiftMDEPUB
import SwiftMDHTML
import SwiftMDText
import SwiftMDTypst

/// A file a build produces, relative to the publication directory.
public struct OutputFile: Sendable, Hashable {
    /// Relative path with `/` separators.
    public let path: String
    /// The bytes.
    public let data: [UInt8]
    /// Creates a file.
    public init(path: String, data: [UInt8]) {
        self.path = path
        self.data = data
    }
}

/// What a writer produced and every diagnostic with original locations.
public struct BuildOutput: Sendable {
    /// The files.
    public let files: [OutputFile]
    /// Build and writer diagnostics.
    public let diagnostics: [EngineDiagnostic]
}

/// The outputs a frozen build can write. New targets are added here.
public enum OutputTarget: String, Sendable, Hashable, CaseIterable {
    /// A standalone XHTML-compatible page with embedded artwork.
    case html
    /// An EPUB 3.3 publication with MathML and the Markdown source as a
    /// linked, non-reading resource.
    case epub
    /// A Typst project: `main.typ` and named assets.
    case typst
    /// A WordprocessingML document with native equations.
    case docx
    /// Plain text.
    case text
    /// The semantic trace.
    case trace
    /// The build manifest.
    case manifest
}

extension FrozenBuild {
    /// The resolved artifacts as the Swift-MD writers read them, and
    /// diagnostics for occurrences whose binding a request-keyed store
    /// cannot express.
    ///
    /// Swift-MD writers look artifacts up by request (TeX and mode, or
    /// diagram language and source). Two occurrences with the same request
    /// but different render keys, such as `\v+1` under two macro contexts,
    /// cannot both be bound; the second is reported and left to the
    /// writer's fallback rather than bound to the wrong artwork.
    public func artifactStore() -> (store: ArtifactStore, diagnostics: [EngineDiagnostic]) {
        var store = ArtifactStore()
        var boundKeys: [ArtifactRequest: RenderKey] = [:]
        var diagnostics: [EngineDiagnostic] = []
        for occurrence in snapshot.occurrences {
            guard let request = Self.request(for: occurrence), let key = plan.keys[occurrence.id] else { continue }
            if let existing = boundKeys[request] {
                if existing != key {
                    diagnostics.append(
                        EngineDiagnostic(
                            code: "occurrence-binding-ambiguous", severity: .error,
                            message: "\(occurrence.kind.name) needs a different artifact than an earlier identical "
                                + "spelling; the writer cannot bind it by occurrence.",
                            span: occurrence.span, occurrence: occurrence.id))
                }
                continue
            }
            boundKeys[request] = key
            guard case .success(let artifact)? = results[key] else { continue }
            if case .degraded = artifact.fidelity, policy == .strict { continue }
            store.add(
                Artifact(
                    data: Data(artifact.data), format: Artifact.Format(rawValue: artifact.format),
                    size: artifact.size.map { ArtifactSize(width: $0.width, height: $0.height) },
                    baseline: artifact.baseline),
                for: request)
            for converter in converters where converter.from == artifact.format {
                if let converted = converter.convert(artifact.data) {
                    store.add(Artifact(data: Data(converted), format: Artifact.Format(rawValue: converter.to)), for: request)
                }
            }
        }
        return (store, diagnostics)
    }

    static func request(for occurrence: Occurrence) -> ArtifactRequest? {
        switch occurrence.kind {
        case .inlineMath: .math(tex: occurrence.payload, display: false)
        case .displayMath: .math(tex: occurrence.payload, display: true)
        case .diagram(let language): .diagram(language: language, source: occurrence.payload)
        case .image: .image(destination: occurrence.payload)
        default: nil
        }
    }

    /// Writer codes that mean content was lost or approximated. They block
    /// strict publication.
    static let lossCodes: Set<SemanticDiagnostic.Code> = [.mathApproximated, .mathConversionFailed]
    static let lossFallbacks: Set<SemanticDiagnostic.Fallback> = [.mathAsSource, .diagramAsSource, .imageAsText]

    /// Writer diagnostics mapped from parser offsets to original offsets.
    func engineDiagnostics(_ diagnostics: [SemanticDiagnostic]) -> [EngineDiagnostic] {
        diagnostics.map { diagnostic in
            let loss = Self.lossCodes.contains(diagnostic.code)
                || diagnostic.fallback.map { Self.lossFallbacks.contains($0) } ?? false
            return EngineDiagnostic(
                code: diagnostic.fallback.map { "\(diagnostic.code.rawValue):\($0.rawValue)" }
                    ?? diagnostic.code.rawValue,
                severity: loss && policy == .strict ? .error : .warning, message: diagnostic.message,
                span: diagnostic.byteRange.map {
                    snapshot.source.originalRange(ofParserRange: $0.lowerBound..<$0.upperBound)
                })
        }
    }

    /// The document title: the first heading's text, else `Document`.
    public var title: String { snapshot.semantic.headings.first?.text ?? "Document" }

    /// Writes one target. Writing never parses or renders again.
    public func write(_ target: OutputTarget) throws -> BuildOutput {
        let (store, bindingDiagnostics) = artifactStore()
        let base = diagnostics + bindingDiagnostics
        switch target {
        case .html:
            let options = HTMLOptions(mathFormats: [.mathML, .svg, .png, .jpeg])
            let page = try HTMLWriter(options: options).page(
                snapshot.semantic, title: title, language: metadata["language"] ?? "en", artifacts: store,
                container: .html, date: Date(timeIntervalSince1970: 0))
            return BuildOutput(
                files: [OutputFile(path: "index.html", data: Array(page.value))],
                diagnostics: base + engineDiagnostics(page.diagnostics))
        case .epub:
            let options = EPUBOptions(html: HTMLOptions(mathFormats: [.mathML, .svg, .png, .jpeg]), includesSource: true)
            let metadata = EPUBMetadata(
                title: title, language: metadata["language"] ?? "en",
                identifier: "urn:sha256:\(snapshot.source.sha256)",
                modified: Date(timeIntervalSince1970: 0), author: metadata["author"])
            let epub = try EPUBWriter(options: options).write(snapshot.semantic, metadata: metadata, artifacts: store)
            return BuildOutput(
                files: [OutputFile(path: "document.epub", data: Array(epub.value))],
                diagnostics: base + engineDiagnostics(epub.diagnostics))
        case .typst:
            let writer = TypstWriter(math: typstMath)
            let typst = try writer.write(snapshot.semantic, artifacts: store)
            var files = [OutputFile(path: "main.typ", data: Array(typst.value.source.utf8))]
            files += typst.value.files.map { OutputFile(path: $0.path, data: Array($0.data)) }
            return BuildOutput(files: files, diagnostics: base + engineDiagnostics(typst.diagnostics))
        case .docx:
            let docx = try DOCXWriter().write(snapshot.semantic, title: title, artifacts: store)
            return BuildOutput(
                files: [OutputFile(path: "document.docx", data: Array(docx.value))],
                diagnostics: base + engineDiagnostics(docx.diagnostics))
        case .text:
            let text = try PlainTextWriter().write(snapshot.semantic)
            return BuildOutput(
                files: [OutputFile(path: "document.txt", data: Array(text.value.utf8))],
                diagnostics: base + engineDiagnostics(text.diagnostics))
        case .trace:
            return BuildOutput(
                files: [OutputFile(path: "trace.txt", data: Array(SemanticTrace.render(snapshot).utf8))],
                diagnostics: base)
        case .manifest:
            return BuildOutput(
                files: [OutputFile(path: "build-manifest.json", data: try manifestJSON(diagnostics: base))],
                diagnostics: base)
        }
    }

    /// The build manifest: source, profile, providers, bindings and counts.
    public func manifestJSON(diagnostics: [EngineDiagnostic]) throws -> [UInt8] {
        let manifest = BuildManifest(
            sourceSHA256: snapshot.source.sha256, sourceBytes: snapshot.source.bytes.count,
            byteOrderMark: snapshot.source.hasByteOrderMark, lineEndings: snapshot.source.lineEndings.rawValue,
            profile: snapshot.profileIdentity, semanticOptions: snapshot.options.identity,
            parseIdentity: snapshot.parseIdentity, policy: policy.rawValue,
            parameters: [
                "width": parameters.width.map { "\($0)" } ?? "auto", "scale": "\(parameters.scale)",
                "theme": parameters.themeIdentity, "fonts": parameters.fontsDigest,
            ],
            providers: providers.map {
                .init(name: $0.name, version: $0.version, testDouble: $0.isTestDouble)
            },
            mathContextProvider: mathContextProvider.map {
                .init(name: $0.name, version: $0.version, testDouble: $0.isTestDouble)
            },
            occurrences: snapshot.occurrences.filter(\.kind.isRich).map { occurrence in
                let key = plan.keys[occurrence.id]
                let status: String
                switch key.flatMap({ results[$0] }) {
                case .success(let artifact)?:
                    if case .degraded = artifact.fidelity { status = "degraded" } else { status = "rendered" }
                case .failure(let failure)?: status = failure.category
                case nil: status = "unplanned"
                }
                return .init(
                    id: occurrence.id.description, kind: occurrence.kind.name,
                    span: occurrence.span.map { [$0.lowerBound, $0.upperBound] }, key: key?.description ?? "none",
                    status: status)
            },
            renderJobs: plan.entries.count,
            counters: Dictionary(uniqueKeysWithValues: counters.map { ($0.key.rawValue, $0.value) }),
            diagnostics: diagnostics.map(\.description), metadata: metadata)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return Array(try encoder.encode(manifest)) + [0x0A]
    }
}

struct BuildManifest: Codable {
    struct Provider: Codable {
        let name: String
        let version: String
        let testDouble: Bool
    }
    struct Binding: Codable {
        let id: String
        let kind: String
        let span: [Int]?
        let key: String
        let status: String
    }
    let sourceSHA256: String
    let sourceBytes: Int
    let byteOrderMark: Bool
    let lineEndings: String
    let profile: String
    let semanticOptions: String
    let parseIdentity: String
    let policy: String
    let parameters: [String: String]
    let providers: [Provider]
    let mathContextProvider: Provider?
    let occurrences: [Binding]
    let renderJobs: Int
    let counters: [String: Int]
    let diagnostics: [String]
    let metadata: [String: String]
}
