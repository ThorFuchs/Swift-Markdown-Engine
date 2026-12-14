// SPDX-License-Identifier: Apache-2.0
import Foundation
import CoreGraphics
@testable import SwiftUIMD
@testable import SwiftUIMDCore
import Testing
@testable import SwiftUIMDRich
import SwiftUIMDMermaid
#if os(macOS)
import AppKit
#endif

private func request(_ kind: SpecialContentKind, _ source: String,
                     appearance: RichArtifactAppearance = .light,
                     size: Double = 18) throws -> RichArtifactRequest {
    try #require(RichArtifactRequest(content: .init(kind: kind, source: source),
                                     appearance: appearance, mathPointSize: size))
}

private func containsInk(_ artwork: NativeRichPDF) throws -> Bool {
    let provider = try #require(CGDataProvider(data: artwork.pdf as CFData))
    let document = try #require(CGPDFDocument(provider))
    let page = try #require(document.page(at: 1))
    let box = page.getBoxRect(.mediaBox)
    let scale = min(1, 512 / max(box.width, box.height))
    let width = max(1, Int(ceil(box.width * scale)))
    let height = max(1, Int(ceil(box.height * scale)))
    var pixels = [UInt8](repeating: 0, count: width * height * 4)
    return try pixels.withUnsafeMutableBytes { raw in
        let context = try #require(CGContext(data: raw.baseAddress, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -box.minX, y: -box.minY)
        context.drawPDFPage(page)
        let data = raw.bindMemory(to: UInt8.self)
        return stride(from: 0, to: data.count, by: 4).contains {
            data[$0] < 180 || data[$0+1] < 180 || data[$0+2] < 180
        }
    }
}

@Test @MainActor func actualKaTeXProducesVisibleInlineAndDisplayPDFs() async throws {
    #if os(macOS)
    _ = NSApplication.shared
    #endif
    let provider = LegacyRichProvider()
    let tex = #"\frac{x^2+1}{y-1}"#
    let inline = try request(.mathInline, tex)
    let display = try request(.mathDisplay, tex)
    let first = try await provider.render(inline)
    let repeatValue = try await provider.render(inline)
    let second = try await provider.render(display)
    #expect(first.request == inline)
    #expect(second.request == display)
    #expect(first.pdf == repeatValue.pdf)
    #expect(try containsInk(first))
    #expect(try containsInk(second))
    let metrics = try #require(first.inlineMetrics)
    #expect(metrics.ascent == first.baseline)
    #expect(metrics.descent == first.height - first.baseline)
    #expect(try first.inlineAttachment(label: tex).metrics == metrics)
    #expect(second.inlineMetrics == nil)
    #expect(provider.statistics().producerCalls == 2)
    #expect(provider.statistics().hits == 1)
    if let path = ProcessInfo.processInfo.environment["SWIFTUIMD_RICH_EVIDENCE_DIR"] {
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try first.pdf.write(to: directory.appendingPathComponent("nr07-inline.pdf"))
        try second.pdf.write(to: directory.appendingPathComponent("nr07-display.pdf"))
        let receipt = "inline=\(first.width)x\(first.height) baseline=\(first.baseline)\ndisplay=\(second.width)x\(second.height) baseline=\(second.baseline)\n"
        try Data(receipt.utf8).write(to: directory.appendingPathComponent("nr07-math-metrics.txt"))
    }
}

@Test @MainActor func actualMermaidProducesVisibleVectorPDFAndCachesIdenticalRequest() async throws {
    #if os(macOS)
    _ = NSApplication.shared
    #endif
    let provider = LegacyRichProvider()
    let key = try request(.mermaid, "graph LR\n  A[Start] --> B[Done]")
    let first = try await provider.render(key)
    let second = try await provider.render(key)
    #expect(first.request == key)
    #expect(first.pdf == second.pdf)
    #expect(first.baseline == first.height)
    #expect(try containsInk(first))
    #expect(provider.statistics().producerCalls == 1)
    #expect(provider.statistics().hits == 1)
    if let path = ProcessInfo.processInfo.environment["SWIFTUIMD_RICH_EVIDENCE_DIR"] {
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try first.pdf.write(to: directory.appendingPathComponent("nr07-mermaid.pdf"))
    }
}

@Test @MainActor func actualProviderRejectsInvalidFormulaWithoutCachingFailure() async throws {
    #if os(macOS)
    _ = NSApplication.shared
    #endif
    let provider = LegacyRichProvider()
    let invalid = try request(.mathDisplay, #"\thisCommandDoesNotExistNR07"#)
    do {
        _ = try await provider.render(invalid)
        Issue.record("Invalid formula must not return successful artwork")
    } catch is CancellationError {
        Issue.record("Unexpected cancellation")
    } catch {
        #expect(provider.statistics().retainedEntries == 0)
    }
}

@Test @MainActor func nr105MermaidRegistrationRendersOnlyDiagramsThroughTheEngineHost() async throws {
    #if os(macOS)
    _ = NSApplication.shared
    #endif
    let registration = MarkdownArtworkEngineRegistration.mermaidDiagrams
    // 0.2.0: Mermaid-only provider of the root package's `Diagrams` trait.
    #expect(registration.identity == MermaidDiagramProvider.revision)
    #expect(registration.kinds == [.mermaid])
    let catalog = try MarkdownEngineCatalog.none.adding(registration)
    let host = MarkdownEngineHost()
    let session = NativeSemanticDocumentSession(engines: host)
    let semantic = SemanticMarkdownRequest(source: .init(
        "```mermaid\ngraph LR\n  A --> B\n```\n\nInline $x$ stays source.\n", mathRecognition: .enabled),
        style: try .canonicalDefault())
    let inputs = NativeSemanticSourceRequest.inputs(semantic, colorScheme: .light, width: 480,
        resources: nil, highlighting: nil, richProvider: nil, mathPointSize: 0, engineCatalog: catalog)
    await session.load(inputs, resources: nil, highlighting: nil, richProvider: nil)
    guard case .ready(let presentation) = session.phase(for: inputs) else {
        Issue.record("Semantic presentation is not ready"); return
    }
    let artwork = try #require(presentation.richArtwork)
    #expect(artwork.blockIDs.count == 1 && artwork.inlineAttachments.isEmpty)
    #expect(host.creations == 1 && host.renders == 1)
}

