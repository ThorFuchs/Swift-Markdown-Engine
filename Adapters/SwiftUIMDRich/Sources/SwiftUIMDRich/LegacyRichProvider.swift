// SPDX-License-Identifier: Apache-2.0
import Foundation
import CoreGraphics
import KaTeX
import Mermaid
import SwiftUIMD
import SwiftUIMDCore

public struct LegacyRichStatistics: Sendable {
    public let hits: Int
    public let producerCalls: Int
    public let retainedEntries: Int
    public let retainedPDFBytes: Int
}

/// Local/offscreen WebKit producer, not a visible document renderer.
/// The adapter owns its upstream instances, not the process-wide shared ones.
/// Fixed release identities and an instance-local exact-byte LRU prevent
/// reuse across provider revisions. No failed or cancelled result is retained.
@MainActor
public final class LegacyRichProvider: NativeRichArtifactProvider {
    public nonisolated static let revision = "katex-0.2.1/mermaid-0.1.5/pdf-profile-1"
    private struct Entry {
        let key: RichArtifactRequest
        let value: NativeRichPDF
    }
    private var cache: [Entry] = []
    private var bytes = 0
    private var hits = 0
    private var calls = 0
    private var inFlight = 0
    private var kaTeX = KaTeXRenderer()
    private var mermaid = MermaidRenderer()
    private var hostCalls = 0

    public init() {}

    /// 0.2.0 (P0-2): equal revisions render equal requests identically, so
    /// the views share results across provider instances.
    public nonisolated var artworkIdentity: String? { Self.revision }

    public func render(_ request: RichArtifactRequest) async throws -> NativeRichPDF {
        try Task.checkCancellation()
        if let index = cache.firstIndex(where: { $0.key == request }) {
            let entry = cache.remove(at: index)
            cache.append(entry)
            hits += 1
            return entry.value
        }
        guard inFlight < 2 else { throw RichArtifactError.busy }
        // Rotate private upstream hosts periodically, but never while a
        // request is in flight. Their internal caches are not our byte LRU.
        if inFlight == 0, hostCalls >= 16 {
            kaTeX = KaTeXRenderer()
            mermaid = MermaidRenderer()
            hostCalls = 0
        }
        inFlight += 1
        calls += 1
        hostCalls += 1
        defer { inFlight -= 1 }

        let source = request.content.source
        // KaTeX's internal Swift String key is canonically equivalent, not
        // byte-exact. For non-NFC input use a fresh isolated host without
        // normalizing the actual source. All persistent-host inputs are NFC.
        let nfc = Data(source.precomposedStringWithCanonicalMapping.utf8) == request.content.utf8
        let value: NativeRichPDF
        switch request.content.kind {
        case .mathInline, .mathDisplay:
            let renderer = nfc ? kaTeX : KaTeXRenderer()
            let art = try await renderer.render(source,
                displayMode: request.content.kind == .mathDisplay,
                fontSize: CGFloat(request.mathPointSize),
                // 0.2.0 (P0-7): the role's ink from the style.
                color: request.inkHex)
            value = try .init(request: request, pdf: art.pdf, width: art.size.width,
                              height: art.size.height, baseline: art.baseline)
        case .mermaid:
            let renderer = nfc ? mermaid : MermaidRenderer()
            let art = try await renderer.render(source, dark: request.appearance == .dark)
            value = try .init(request: request, pdf: art.pdf, width: art.size.width,
                              height: art.size.height, baseline: art.baseline)
        default:
            // NR10.5 R1: open kinds; this transitional provider owns only
            // KaTeX math and Mermaid.
            throw RichArtifactError.invalidRequest
        }
        try Task.checkCancellation()
        if let existing = cache.firstIndex(where: { $0.key == request }) {
            bytes -= cache.remove(at: existing).value.pdf.count
        }
        while !cache.isEmpty && (cache.count >= 16 || bytes + value.pdf.count > 16 * 1024 * 1024) {
            bytes -= cache.removeFirst().value.pdf.count
        }
        cache.append(.init(key: request, value: value))
        bytes += value.pdf.count
        return value
    }

    public func statistics() -> LegacyRichStatistics {
        .init(hits: hits, producerCalls: calls, retainedEntries: cache.count, retainedPDFBytes: bytes)
    }
}
