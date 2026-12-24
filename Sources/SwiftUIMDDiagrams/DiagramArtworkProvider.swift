// SPDX-License-Identifier: Apache-2.0
// 0.3.0: compiled only with the `Diagrams` package trait (on by default).
#if Diagrams
import CryptoKit
import DiagramEngines
import Diagrams
import Foundation
@_exported import struct MarkdownDiagramStyle.DiagramDocumentStyle
import SwiftUIMD
import SwiftUIMDCore
import SwiftUIMDDocumentStyles

extension SpecialContentKind {
    /// The largest admitted diagram source, in UTF-8 bytes. Chart
    /// specifications carry their data, so they get more room than Mermaid.
    public static let diagramUTF8Limit = 262_144

    /// The content kind of a diagram language: `diagram.<language>`, a block.
    /// Mermaid is ``mermaid``, with its established limit.
    public static func diagram(_ language: DiagramLanguage) -> SpecialContentKind {
        if language == .mermaid { return .mermaid }
        // Language identifiers are lower-case ASCII letters, digits, `.` and
        // `-`, at most 64 bytes; "diagram." keeps the kind within 64 bytes
        // for every identifier of up to 56 bytes.
        return SpecialContentKind(id: "diagram." + language.id, placement: .block, utf8Limit: diagramUTF8Limit)!
    }

    /// The diagram language of a `diagram.<language>` kind, or nil.
    public var diagramLanguage: DiagramLanguage? {
        guard id.hasPrefix("diagram.") else { return nil }
        return DiagramLanguage(id: String(id.dropFirst("diagram.".count)))
    }
}

extension SpecialContentAdmission {
    /// A table that also admits the fences of every diagram engine: each
    /// fence name of a registration names its language's kind. Fences the
    /// table already admits (`mermaid` in ``standard``) keep their rule.
    public func addingDiagramFences(
        _ registrations: [DiagramRegistry.Registration] = DiagramArtworkProvider.registrations
    ) throws(SpecialContentAdmissionError) -> SpecialContentAdmission {
        var table = self
        for registration in registrations {
            let kind = SpecialContentKind.diagram(registration.descriptor.language)
            for fence in registration.descriptor.fenceNames where table.kind(for: .fence(fence)) == nil {
                table = try table.adding(.fence(fence), kind)
            }
        }
        return table
    }

    /// ``standard`` plus the fences of every diagram engine this build links:
    /// `mermaid`, `vega-lite`, `echarts`, `g2` and, once linked, `dot`,
    /// `graphviz` and `plantuml`.
    public static let standardWithDiagrams = try! SpecialContentAdmission.standard.addingDiagramFences()
}

/// Diagrams of every engine that Swift-Diagrams links, as native PDF artwork.
///
/// It renders the `diagram.<language>` kinds of its registrations and
/// refuses every other kind, so formulas keep their source unless a math
/// engine renders them. Engines are created when the first diagram of their
/// language is drawn. Without a document style, diagrams take the request's
/// appearance but not its ink: the engines draw with their own light and dark
/// themes. With a ``DiagramDocumentStyle`` they take the document's font, ink,
/// lines, accent and palette for the request's appearance.
@MainActor
public final class DiagramArtworkProvider: NativeRichArtifactProvider {
    /// The registrations of every engine this build links.
    public nonisolated static var registrations: [DiagramRegistry.Registration] {
        DiagramRegistry.standardRegistrations
    }

    /// The output identity of the standard engines: the PDF profile and a
    /// digest of every engine's version. It changes whenever any engine's
    /// output can change.
    public nonisolated static let revision = identity(for: registrations.map(\.descriptor))

    /// `swift-diagrams/pdf-1/` and the first 16 hex digits of the SHA-256 of
    /// the engines' languages and engine versions.
    public nonisolated static func identity(for descriptors: [DiagramEngineDescriptor]) -> String {
        let versions = descriptors.map { "\($0.language.id)=\($0.engineVersion)" }
            .sorted().joined(separator: "\n")
        let digest = SHA256.hash(data: Data(versions.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
        return "swift-diagrams/pdf-1/" + digest
    }

    private let registry: DiagramRegistry
    private nonisolated let identity: String
    /// The document style diagrams take on, if any.
    public let documentStyle: DiagramDocumentStyle?
    public private(set) var producerCalls = 0

    /// A provider over `registry`, the standard engines by default, drawing
    /// in `documentStyle` when given. The style is part of the provider's
    /// ``artworkIdentity``.
    public init(registry: DiagramRegistry = .standard(), documentStyle: DiagramDocumentStyle? = nil) {
        self.registry = registry
        self.documentStyle = documentStyle
        self.identity = Self.identity(for: registry.descriptors) + (documentStyle.map { "/" + $0.identity } ?? "")
    }

    /// Equal identities render equal requests identically.
    public nonisolated var artworkIdentity: String? { identity }

    /// The content kinds this provider renders.
    public var kinds: Set<SpecialContentKind> {
        Set(registry.languages.map(SpecialContentKind.diagram))
    }

    public func render(_ request: RichArtifactRequest) async throws -> NativeRichPDF {
        try Task.checkCancellation()
        guard let language = request.content.kind.diagramLanguage,
              registry.descriptor(for: language) != nil else { throw RichArtifactError.invalidRequest }
        let diagram = DiagramRequest(language: language, source: request.content.source,
                                     appearance: request.appearance == .dark ? .dark : .light,
                                     style: documentStyle?.style(for: request.appearance))
        let artwork: DiagramArtwork
        if case .success(let cached)? = registry.cached(diagram) {
            artwork = cached
        } else {
            producerCalls += 1
            artwork = try await registry.render(diagram)
        }
        try Task.checkCancellation()
        return try NativeRichPDF(request: request, pdf: artwork.pdf, width: artwork.width,
                                 height: artwork.height, baseline: artwork.baseline)
    }
}

extension MarkdownArtworkEngineRegistration {
    /// 0.3.0: diagrams of every engine Swift-Diagrams links (Mermaid,
    /// Vega-Lite, ECharts, AntV G2, and Graphviz and PlantUML once linked).
    /// The engine host creates the provider only when a document first
    /// contains a diagram, and runs one diagram at a time: Mermaid draws in
    /// one offscreen web view.
    public static let diagrams = MarkdownArtworkEngineRegistration(
        identity: DiagramArtworkProvider.revision,
        kinds: Set(DiagramArtworkProvider.registrations.map { SpecialContentKind.diagram($0.descriptor.language) })
    ) { DiagramArtworkProvider() }!

    /// Diagrams of every linked engine in a document's style. Register one
    /// per style: its identity carries the style, so artwork of different
    /// styles never mixes.
    public static func diagrams(style: DiagramDocumentStyle) -> MarkdownArtworkEngineRegistration {
        MarkdownArtworkEngineRegistration(
            identity: DiagramArtworkProvider.revision + "/" + style.identity,
            kinds: Set(DiagramArtworkProvider.registrations.map { SpecialContentKind.diagram($0.descriptor.language) })
        ) { DiagramArtworkProvider(documentStyle: style) }!
    }
}
#endif
