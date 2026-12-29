// SPDX-License-Identifier: Apache-2.0
// Imported from the Adapters/SwiftUIMDMath harness of SwiftUI-MD 9c21104.
#if os(macOS) && Math
import AppKit
import CoreGraphics
import Foundation
import SwiftUI
@testable import SwiftUIMD
@testable import SwiftUIMDCore
import SwiftUIMDMath
import Testing

// NR07C: real Swift Math Engine qualification. No fixtures stand in for the
// engine; every assertion below observes actual engine output.

private func request(_ kind: SpecialContentKind, _ source: String,
                     appearance: RichArtifactAppearance = .light,
                     size: Double = 18) throws -> RichArtifactRequest {
    try #require(RichArtifactRequest(content: .init(kind: kind, source: source),
                                     appearance: appearance, mathPointSize: size))
}

/// Rasterizes the PDF page on a given background and counts pixels that
/// differ clearly from it: light ink on black, dark ink on white.
private func inkPixels(_ artwork: NativeRichPDF, onBlack: Bool) throws -> Int {
    let provider = try #require(CGDataProvider(data: artwork.pdf as CFData))
    let document = try #require(CGPDFDocument(provider))
    let page = try #require(document.page(at: 1))
    let box = page.getBoxRect(.mediaBox)
    let scale = min(4, 1024 / max(box.width, box.height))
    let width = max(1, Int(ceil(box.width * scale)))
    let height = max(1, Int(ceil(box.height * scale)))
    var pixels = [UInt8](repeating: 0, count: width * height * 4)
    return try pixels.withUnsafeMutableBytes { raw in
        let context = try #require(CGContext(data: raw.baseAddress, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
        context.setFillColor(CGColor(gray: onBlack ? 0 : 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -box.minX, y: -box.minY)
        context.drawPDFPage(page)
        let data = raw.bindMemory(to: UInt8.self)
        return stride(from: 0, to: data.count, by: 4).filter { i in
            onBlack ? data[i] > 160 && data[i + 1] > 160 && data[i + 2] > 160
                    : data[i] < 96 && data[i + 1] < 96 && data[i + 2] < 96
        }.count
    }
}

@Test @MainActor func nr07cInlineMathUsesEngineArtworkAndMetrics() async throws {
    let provider = SwiftMathEngineProvider()
    let inline = try request(.mathInline, "x^2+1")
    let art = try await provider.render(inline)
    #expect(art.request == inline)
    #expect(art.width > 10 && art.height > 5)
    #expect(art.baseline > 0 && art.baseline < art.height)
    let metrics = try #require(art.inlineMetrics)
    #expect(metrics.ascent == art.baseline && metrics.descent == art.height - art.baseline)
    #expect(try inkPixels(art, onBlack: false) > 50)
    // Larger point size scales the engine geometry.
    let large = try await provider.render(try request(.mathInline, "x^2+1", size: 36))
    #expect(large.width > art.width * 1.6 && large.height > art.height * 1.6)
}

@Test @MainActor func nr07cDisplayModeAndAppearanceReachTheEngine() async throws {
    let provider = SwiftMathEngineProvider()
    let inline = try await provider.render(try request(.mathInline, "\\frac{a}{b}"))
    let display = try await provider.render(try request(.mathDisplay, "\\frac{a}{b}"))
    #expect(display.inlineMetrics == nil)
    #expect(display.height > inline.height)
    let dark = try await provider.render(try request(.mathDisplay, "\\frac{a}{b}", appearance: .dark))
    #expect(try inkPixels(dark, onBlack: true) > 50)
    #expect(try inkPixels(display, onBlack: false) > 50)
    #expect(try inkPixels(display, onBlack: true) == 0)
}

@Test @MainActor func nr07cRefusesMermaidAndInvalidFormulasExplicitly() async throws {
    let provider = SwiftMathEngineProvider()
    await #expect(throws: SwiftMathEngineProviderError.unsupportedKind(.mermaid)) {
        _ = try await provider.render(try request(.mermaid, "graph TD; A-->B"))
    }
    do {
        _ = try await provider.render(try request(.mathInline, "\\frac{"))
        Issue.record("An incomplete formula must be refused")
    } catch let error as SwiftMathEngineProviderError {
        guard case .engineRefused(let stage, let message) = error else {
            Issue.record("Unexpected refusal \(error)"); return
        }
        #expect(!stage.isEmpty && !message.isEmpty)
    }
    #expect(provider.statistics().retainedEntries == 0)
}

@Test @MainActor func nr07cCachesExactRequestsOnly() async throws {
    let provider = SwiftMathEngineProvider()
    let first = try request(.mathInline, "a+b")
    _ = try await provider.render(first)
    _ = try await provider.render(first)
    #expect(provider.statistics().producerCalls == 1)
    #expect(provider.statistics().hits == 1)
    _ = try await provider.render(try request(.mathInline, "a+b", appearance: .dark))
    _ = try await provider.render(try request(.mathInline, "a+b", size: 20))
    let stats = provider.statistics()
    #expect(stats.producerCalls == 3 && stats.hits == 1)
    #expect(stats.retainedEntries == 3 && stats.retainedPDFBytes > 0)
}

@Test @MainActor func nr07cSemanticSessionBindsEngineMath() async throws {
    _ = NSApplication.shared
    let source = "Inline $x^2$ text.\n\n$$\\frac{a}{b}$$\n"
    let provider = SwiftMathEngineProvider()
    let session = NativeSemanticDocumentSession()
    let semantic = SemanticMarkdownRequest(source: .init(source, mathRecognition: .enabled),
        style: try .canonicalDefault())
    let inputs = NativeSemanticSourceRequest.inputs(semantic, colorScheme: .light, width: 480,
        resources: nil, highlighting: nil, richProvider: provider, mathPointSize: 18)
    await session.load(inputs, resources: nil, highlighting: nil, richProvider: provider)
    guard case .ready(let presentation) = session.phase(for: inputs) else {
        Issue.record("Semantic presentation is not ready"); return
    }
    let artwork = try #require(presentation.richArtwork)
    #expect(artwork.inlineAttachments.count == 1)
    #expect(artwork.blockIDs.count == 1)
    #expect(provider.statistics().producerCalls == 2)

    let renderer = ImageRenderer(content: NativeSemanticPresentationView(presentation: presentation,
            layout: .eager)
        .fixedSize(horizontal: false, vertical: true).frame(width: 480, alignment: .leading)
        .padding(12).background(Color.white).environment(\.colorScheme, .light))
    renderer.scale = 2
    renderer.isOpaque = true
    let image = try #require(renderer.cgImage)
    #expect(image.width > 0 && image.height > 0)
    if let path = ProcessInfo.processInfo.environment["SWIFTUIMD_MATH_EVIDENCE_DIR"] {
        let dir = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let png = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        try png.write(to: dir.appendingPathComponent("nr07c-engine-math.png"), options: .atomic)
    }
}

@Test @MainActor func nr105SwiftMathEngineRegistrationRendersThroughTheEngineHost() async throws {
    _ = NSApplication.shared
    let registration = MarkdownArtworkEngineRegistration.swiftMathEngine
    #expect(registration.identity == SwiftMathEngineProvider.revision)
    #expect(registration.kinds == [.mathInline, .mathDisplay])
    let catalog = try MarkdownEngineCatalog.none.adding(registration)
    let host = MarkdownEngineHost()
    let session = NativeSemanticDocumentSession(engines: host)
    let semantic = SemanticMarkdownRequest(source: .init("Inline $x^2$ text.\n\n$$\\frac{a}{b}$$\n",
        mathRecognition: .enabled), style: try .canonicalDefault())
    let inputs = NativeSemanticSourceRequest.inputs(semantic, colorScheme: .light, width: 480,
        resources: nil, highlighting: nil, richProvider: nil, mathPointSize: 0, engineCatalog: catalog)
    await session.load(inputs, resources: nil, highlighting: nil, richProvider: nil)
    guard case .ready(let presentation) = session.phase(for: inputs) else {
        Issue.record("Semantic presentation is not ready"); return
    }
    let artwork = try #require(presentation.richArtwork)
    #expect(artwork.inlineAttachments.count == 1 && artwork.blockIDs.count == 1)
    #expect(host.creations == 1 && host.renders == 2)
}
#endif
