// SPDX-License-Identifier: Apache-2.0
#if os(macOS)
import AppKit
import CoreGraphics
import Foundation
import SwiftUI
@testable import SwiftUIMD
@testable import SwiftUIMDCore
import SwiftUIMDRich
import Testing

@MainActor
private func mathSnapshot<V: View>(_ content: V, width: CGFloat) throws -> CGImage {
    let renderer = ImageRenderer(content: content
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: width, alignment: .leading)
        .padding(12).background(Color.white)
        .environment(\.colorScheme, .light))
    renderer.scale = 1
    renderer.isOpaque = true
    return try #require(renderer.cgImage)
}

private func snapshotHasInk(_ image: CGImage) throws -> Bool {
    let width = image.width, height = image.height
    guard width > 0, height > 0, width <= 4096, height <= 4096 else { return false }
    var bytes = [UInt8](repeating: 0, count: width * height * 4)
    return try bytes.withUnsafeMutableBytes { buffer in
        let context = try #require(CGContext(data: buffer.baseAddress, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = buffer.bindMemory(to: UInt8.self)
        return stride(from: 0, to: pixels.count, by: 4).contains {
            pixels[$0] < 180 && pixels[$0 + 1] < 180 && pixels[$0 + 2] < 180
        }
    }
}

@Test @MainActor func actualSourceDrivenMathAndMermaidUseTypedOccurrences() async throws {
    _ = NSApplication.shared
    let provider = LegacyRichProvider()
    let source = #"""
    # Mathematical reading

    Before $\frac{x^2+1}{y-1}$, and again $\frac{x^2+1}{y-1}$ after.

    $$\frac{x^2+1}{y-1}$$

    > Nested $\sqrt{2}$.

    ```mermaid
    graph LR
      A[Start] --> B[Done]
    ```

    Prices $12 and $34, `$code$`, and \$escaped\$ remain literal.
    """#
    // NR09B.7c.4: one production semantic session per width; the shared
    // cache proves one parse and the producer cache one call per formula.
    let cache = MarkdownPreparationCache()
    let session = NativeSemanticDocumentSession(cache: cache)
    let wideDocument = try await semanticPresentation(session, source: source, width: 520, rich: provider)
    let occurrences = wideDocument.plan.richOccurrences
    #expect(wideDocument.display.document.source == source)
    #expect(occurrences.map(\.source.kind) == [.mathInline, .mathInline, .mathDisplay, .mathInline, .mermaid])
    #expect(Set(occurrences.map(\.id)).count == 5)
    let root = semanticRoot(wideDocument)
    guard occurrences.count == 5, root.count >= 4 else {
        Issue.record("Expected complete mixed-document fixture"); return
    }
    #expect(occurrences[0].source == occurrences[1].source)
    #expect(provider.statistics().producerCalls == 4)
    // 0.2.0 (P0-2): the engine host coalesces the repeated formula, so the
    // provider's own cache is not asked.
    #expect(provider.statistics().hits == 0)
    let artwork = try #require(wideDocument.richArtwork)
    #expect(artwork.inlineAttachments.count == 3 && artwork.blockIDs.count == 2)
    guard case .displayMath = root[2].content, case .quote = root[3].content else {
        Issue.record("Expected ordinary hierarchy with typed formula leaves"); return
    }
    let resolved = try #require(semanticText(root[1]))
    let nested = try #require(semanticText(semanticQuoteChildren(wideDocument, root[3]).first))
    #expect(resolved.attachmentCount == 2)
    #expect(nested.attachmentCount == 1)
    // The same source without bindings keeps the readable delimited text.
    let plainDocument = try await semanticPresentation(NativeSemanticDocumentSession(cache: cache),
        source: source, width: 520)
    let paragraph = try #require(semanticText(semanticRoot(plainDocument)[1]))
    #expect(paragraph.attachmentCount == 0)
    #expect(paragraph.accessibleText.contains(#"$\frac{x^2+1}{y-1}$"#))
    let narrowDocument = try await semanticPresentation(session, source: source, width: 180, rich: provider)
    let wide = try mathSnapshot(semanticView(wideDocument), width: 520)
    let narrow = try mathSnapshot(semanticView(narrowDocument), width: 180)
    let plain = try mathSnapshot(MarkdownInlineView(content: paragraph), width: 520)
    let math = try mathSnapshot(MarkdownInlineView(content: resolved), width: 520)
    #expect(narrow.height > wide.height)
    #expect(try snapshotHasInk(wide))
    #expect(try snapshotHasInk(narrow))
    #expect(try snapshotHasInk(math))
    let mathPixels = try #require(math.dataProvider?.data)
    let plainPixels = try #require(plain.dataProvider?.data)
    #expect(math.height != plain.height || math.width != plain.width ||
            !CFEqual(mathPixels, plainPixels))
    let stats = await cache.statistics()
    #expect(stats.parseAttempts == 1)
    #expect(stats.displayProjections == 1)
    #expect(provider.statistics().producerCalls == 4)
    if let path = ProcessInfo.processInfo.environment["SWIFTUIMD_RICH_EVIDENCE_DIR"] {
        let url = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        for (name, image) in [("nr07b2-source-wide", wide), ("nr07b2-source-narrow", narrow),
                              ("nr07b2-inline-math", math), ("nr07b2-inline-fallback", plain)] {
            let png = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
            try png.write(to: url.appendingPathComponent(name + ".png"))
        }
        let receipt = "occurrences=\(occurrences.count)\ninlineAttachments=\(resolved.attachmentCount)\n" +
            "producerCalls=\(provider.statistics().producerCalls)\ncacheHits=\(provider.statistics().hits)\n" +
            "parseAttempts=\(stats.parseAttempts)\nwide=\(wide.width)x\(wide.height)\nnarrow=\(narrow.width)x\(narrow.height)\n"
        try Data(receipt.utf8).write(to: url.appendingPathComponent("nr07b2-source-receipt.txt"))
    }
}
#endif
