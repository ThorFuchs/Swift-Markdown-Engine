// SPDX-License-Identifier: Apache-2.0
// 0.2.0 (P0-8): compiled only with the `Diagrams` package trait (on by default).
#if Diagrams
import CoreGraphics
import Foundation
import Mermaid
import SwiftUIMD
import SwiftUIMDCore

/// Mermaid diagrams through Swift-Mermaid's local offscreen WebKit producer,
/// drawn by the native renderer as PDF artwork. It renders the
/// `diagram.mermaid` kind only; every other kind is refused, so formulas
/// keep their source unless a math engine renders them. Owner decision
/// 2026-12-10: the root package's diagram trait carries Mermaid only; KaTeX
/// stays in the `Adapters/SwiftUIMDRich` package until its retirement (R6).
@MainActor
public final class MermaidDiagramProvider: NativeRichArtifactProvider {
    public nonisolated static let revision = "mermaid-0.1/pdf-profile-1"
    private static let maximumEntries = 16
    private static let maximumBytes = 16 * 1024 * 1024

    private struct Entry {
        let key: RichArtifactRequest
        let value: NativeRichPDF
    }
    private var cache: [Entry] = []
    private var bytes = 0
    private var renderer = MermaidRenderer()
    private var hostCalls = 0
    private var inFlight = 0
    public private(set) var producerCalls = 0

    public init() {}

    /// Equal revisions render equal requests identically.
    public nonisolated var artworkIdentity: String? { Self.revision }

    public func render(_ request: RichArtifactRequest) async throws -> NativeRichPDF {
        try Task.checkCancellation()
        guard request.content.kind == .mermaid else { throw RichArtifactError.invalidRequest }
        if let index = cache.firstIndex(where: { $0.key == request }) {
            let entry = cache.remove(at: index)
            cache.append(entry)
            return entry.value
        }
        // One offscreen web view at a time.
        guard inFlight == 0 else { throw RichArtifactError.busy }
        if hostCalls >= 16 {
            renderer = MermaidRenderer()
            hostCalls = 0
        }
        inFlight += 1
        producerCalls += 1
        hostCalls += 1
        defer { inFlight -= 1 }
        let source = request.content.source
        // The upstream cache keys canonically equivalent strings together;
        // non-NFC input uses a fresh isolated host, without normalizing.
        let nfc = Data(source.precomposedStringWithCanonicalMapping.utf8) == request.content.utf8
        let art = try await (nfc ? renderer : MermaidRenderer()).render(source, dark: request.appearance == .dark)
        let value = try NativeRichPDF(request: request, pdf: art.pdf, width: art.size.width,
            height: art.size.height, baseline: art.baseline)
        try Task.checkCancellation()
        while !cache.isEmpty && (cache.count >= Self.maximumEntries || bytes + value.pdf.count > Self.maximumBytes) {
            bytes -= cache.removeFirst().value.pdf.count
        }
        cache.append(.init(key: request, value: value))
        bytes += value.pdf.count
        return value
    }
}

extension MarkdownArtworkEngineRegistration {
    /// NR10.5 R4: Mermaid diagrams through the offscreen WebKit producer.
    /// The engine host creates the producer only when a document first
    /// contains a diagram, runs one diagram at a time (one offscreen web
    /// view), and releases it when unused.
    public static let mermaidDiagrams = MarkdownArtworkEngineRegistration(
        identity: MermaidDiagramProvider.revision, kinds: [.mermaid]) { MermaidDiagramProvider() }!
}
#endif
