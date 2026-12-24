// SPDX-License-Identifier: Apache-2.0
import Foundation
import MarkdownSemantics

#if canImport(DiagramRuntime)
import DiagramRuntime
import Diagrams
@_exported import struct MarkdownDiagramStyle.DiagramDocumentStyle
import enum SwiftUIMDCore.RichArtifactAppearance

/// Diagram artwork from a Swift-Diagram-Engine runtime, a real provider on
/// every platform.
///
/// The host injects the runtime, normally `DiagramRuntime.standard()` from
/// `DiagramEngines`. Where a language has no backend (every language on
/// Linux, AntV G2, Graphviz and PlantUML on visionOS) the runtime says why,
/// and the provider reports it as ``ArtifactFailure/missingCapability(_:)``
/// with that reason, so writers keep the source and strict publication
/// refuses. Input the backend rejects is a representation failure.
///
/// The identity names every registered backend with its engine version, so
/// a new engine release changes every diagram's render key. With a
/// ``documentStyle`` the identity names the style too.
public struct DiagramRuntimeProvider: ArtifactProvider {
    /// The runtime every render goes through.
    public let runtime: DiagramRuntime
    /// The document style every diagram takes on, or nil for the engines' own look.
    public let documentStyle: DiagramDocumentStyle?
    public let identity: ProviderIdentity
    private let fenceLanguages: [String: DiagramLanguage]

    /// Creates a provider over a runtime. Set `isTestDouble` when the
    /// runtime's registry holds test backends, so every result says so.
    /// `documentStyle` is normally that of the request's theme:
    /// `DiagramDocumentStyle(theme)`.
    @MainActor
    public init(runtime: DiagramRuntime, documentStyle: DiagramDocumentStyle? = nil, isTestDouble: Bool = false) {
        self.runtime = runtime
        self.documentStyle = documentStyle
        let versions = runtime.registry.descriptors
            .map { "\($0.language.id)@\($0.engineVersion)" }
            .sorted()
        identity = ProviderIdentity(
            name: "Swift-Diagram-Engine",
            version: (versions.isEmpty ? "no-backends" : versions.joined(separator: ","))
                + (documentStyle.map { "/" + $0.identity } ?? ""),
            isTestDouble: isTestDouble)
        var languages: [String: DiagramLanguage] = [:]
        for language in DiagramLanguage.known { languages[language.id] = language }
        for descriptor in runtime.registry.descriptors {
            languages[descriptor.language.id] = descriptor.language
            for fence in descriptor.fenceNames { languages[fence.lowercased()] = descriptor.language }
        }
        // Markdown fence names that differ from the language id.
        languages["dot"] = languages["dot"] ?? .graphviz
        fenceLanguages = languages
    }

    public var formats: [String] { ["image/svg+xml", "application/pdf"] }
    /// Appearance follows the theme; engines choose their own size.
    public var layoutDependencies: Set<LayoutDependency> { [.theme, .appearance] }

    public func accepts(_ kind: Occurrence.Kind) -> Bool {
        if case .diagram = kind { return true }
        return false
    }

    /// The Diagram Engine language for a Markdown fence language, if known.
    public func language(forFence fence: String) -> DiagramLanguage? {
        fenceLanguages[fence.lowercased()] ?? DiagramLanguage(id: fence.lowercased())
    }

    public func render(_ job: ArtifactJob) async throws(ArtifactFailure) -> RenderedArtifact {
        guard case .diagram(let fence) = job.kind else { throw .representation("Not a diagram.") }
        guard let language = language(forFence: fence) else {
            throw .missingCapability("\(fence) is not a diagram language the Diagram Engine knows.")
        }
        if Task.isCancelled { throw .cancelled }
        let appearance: RichArtifactAppearance = job.parameters.appearance == .dark ? .dark : .light
        let request = DiagramRequest(
            language: language, source: job.input, appearance: appearance == .dark ? .dark : .light,
            style: documentStyle?.style(for: appearance))
        let artwork: DiagramArtwork
        do {
            artwork = try await runtime.render(request)
        } catch let error as DiagramRenderError {
            switch error.failure {
            case .unavailable: throw .missingCapability(error.failure.description)
            case .invalidInput, .backendFailure: throw .representation(error.failure.description)
            }
        } catch is CancellationError {
            throw .cancelled
        } catch {
            throw .representation(String(describing: error))
        }
        let size = (width: artwork.width, height: artwork.height)
        // The planned format: PDF for Typst and print, SVG for the web.
        // SVG falls back to PDF when an engine draws no SVG.
        if job.key.format != "application/pdf", let svg = artwork.svg {
            return RenderedArtifact(
                data: Array(svg.utf8), format: "image/svg+xml", size: size, baseline: artwork.baseline,
                provider: identity)
        }
        return RenderedArtifact(
            data: Array(artwork.pdf), format: "application/pdf", size: size, baseline: artwork.baseline,
            provider: identity)
    }
}
#endif
