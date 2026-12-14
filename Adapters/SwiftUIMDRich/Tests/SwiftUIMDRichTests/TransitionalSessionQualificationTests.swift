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
private func sessionSnapshot<V: View>(_ view: V, width: CGFloat, dark: Bool) throws -> CGImage {
    let renderer = ImageRenderer(content: view
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: width, alignment: .leading)
        .padding(12)
        .background(dark ? Color.black : Color.white)
        .environment(\.colorScheme, dark ? .dark : .light))
    renderer.scale = 1
    renderer.isOpaque = true
    return try #require(renderer.cgImage)
}

private func hasContrast(_ image: CGImage, dark: Bool) throws -> Bool {
    let w = image.width, h = image.height
    guard w > 0, h > 0, w <= 4096, h <= 4096 else { return false }
    var bytes = [UInt8](repeating: 0, count: w * h * 4)
    return try bytes.withUnsafeMutableBytes { buffer in
        let context = try #require(CGContext(data: buffer.baseAddress, width: w, height: h,
            bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let p = buffer.bindMemory(to: UInt8.self)
        return stride(from: 0, to: p.count, by: 4).contains { i in
            dark ? (p[i] > 200 && p[i+1] > 200 && p[i+2] > 200)
                 : (p[i] < 100 && p[i+1] < 100 && p[i+2] < 100)
        }
    }
}

@Test @MainActor func actualLegacyProviderRunsProductionSessionAcrossAppearanceAndRefusal() async throws {
    _ = NSApplication.shared
    let provider = LegacyRichProvider()
    // NR09B.7c.4: the production semantic session, canonical default style.
    let session = NativeSemanticDocumentSession()
    let source = #"""
    # Mathematical reading

    Before $\frac{x^2+1}{y-1}$ and again $\frac{x^2+1}{y-1}$ after.

    $$\frac{x^2+1}{y-1}$$

    > Nested $\sqrt{2}$.

    ```mermaid
    graph LR
      A[Start] --> B[Done]
    ```

    Invalid $\thisCommandDoesNotExistNR07D$ but valid $x^2$.
    """#
    let doc = try await semanticPresentation(session, source: source, width: 520, rich: provider)
    let occurrences = doc.plan.richOccurrences
    #expect(doc.display.document.source == source)
    #expect(occurrences.map(\.source.kind) == [.mathInline, .mathInline, .mathDisplay, .mathInline, .mermaid, .mathInline, .mathInline])
    let root = semanticRoot(doc)
    guard occurrences.count == 7, root.count == 6, case .displayMath = root[2].content,
          case .quote = root[3].content else {
        Issue.record("Expected complete typed fixture"); return
    }
    #expect(Set(occurrences.map(\.id)).count == 7)

    func check(_ presentation: NativeSemanticPresentation, dark: Bool) throws -> NativeRichPDF {
        let root = semanticRoot(presentation)
        let artwork = try #require(presentation.richArtwork)
        // Six ready occurrences: four inline attachments and two blocks.
        // The invalid inline formula stays readable source text.
        #expect(artwork.inlineAttachments.count == 4)
        #expect(artwork.blockIDs.count == 2)
        var display: NativeRichPDF?
        for occurrence in presentation.plan.richOccurrences where occurrence.placement == .block {
            guard case .ready(let art)? = artwork.blocks.resolution(for: occurrence.id,
                source: occurrence.source) else {
                Issue.record("Missing block occurrence"); continue
            }
            #expect(art.request.content == occurrence.source)
            #expect(art.request.appearance == (dark ? .dark : .light))
            #expect(art.request.mathPointSize == 18)
            if occurrence.source.kind == .mathDisplay { display = art }
        }
        #expect(semanticText(root[1])?.attachmentCount == 2)
        #expect(semanticText(semanticQuoteChildren(presentation, root[3]).first)?.attachmentCount == 1)
        let finalText = try #require(semanticText(root[5]))
        #expect(finalText.attachmentCount == 1)
        #expect(finalText.accessibleText.contains(#"$\thisCommandDoesNotExistNR07D$"#))
        return try #require(display)
    }
    let lightDisplay = try check(doc, dark: false)
    #expect(provider.statistics().producerCalls == 6)
    // 0.2.0 (P0-2): repeats and revisits are served by the content-keyed
    // engine host (coalesced or bound synchronously), not the adapter cache.
    #expect(provider.statistics().hits == 0)
    #expect(session.statistics().renderRequests == 7)
    let lightImage = try sessionSnapshot(semanticView(doc), width: 520, dark: false)
    let lightFormula = try sessionSnapshot(NativeRichPDFView(artwork: lightDisplay), width: 220, dark: false)
    #expect(try hasContrast(lightImage, dark: false))
    #expect(try hasContrast(lightFormula, dark: false))

    let darkDoc = try await semanticPresentation(session, source: source, dark: true, width: 520, rich: provider)
    #expect(darkDoc.display.revision == doc.display.revision)
    #expect(darkDoc.plan.selection.mode == .dark)
    let darkDisplay = try check(darkDoc, dark: true)
    #expect(provider.statistics().producerCalls == 12)
    #expect(provider.statistics().hits == 0)
    let darkImage = try sessionSnapshot(semanticView(darkDoc), width: 520, dark: true)
    let darkFormula = try sessionSnapshot(NativeRichPDFView(artwork: darkDisplay), width: 220, dark: true)
    #expect(try hasContrast(darkImage, dark: true))
    #expect(try hasContrast(darkFormula, dark: true))

    let again = try await semanticPresentation(session, source: source, width: 520, rich: provider)
    _ = try check(again, dark: false)
    #expect(again.display.revision == doc.display.revision)
    // NR10.5 R2b: the plan store keeps the light plan; returning to light
    // reuses it instead of building a third plan.
    #expect(session.statistics().planBuilds == 2)
    // Six success occurrences are bound from the engine host's cache; one
    // invalid formula is not retained and must make a new producer attempt.
    #expect(provider.statistics().producerCalls == 13)
    #expect(provider.statistics().hits == 0)
    #expect(provider.statistics().retainedEntries == 10)
    let narrowDoc = try await semanticPresentation(session, source: source, width: 180, rich: provider)
    let narrow = try sessionSnapshot(semanticView(narrowDoc), width: 180, dark: false)
    #expect(narrow.height > lightImage.height)
    #expect(provider.statistics().producerCalls == 13)

    if let path = ProcessInfo.processInfo.environment["SWIFTUIMD_RICH_EVIDENCE_DIR"] {
        let dir = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for (name, image) in [("nr07d-session-light", lightImage), ("nr07d-session-dark", darkImage),
                              ("nr07d-session-narrow", narrow), ("nr07d-formula-light", lightFormula),
                              ("nr07d-formula-dark", darkFormula)] {
            let png = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
            try png.write(to: dir.appendingPathComponent(name + ".png"))
        }
        let stats = provider.statistics()
        let receipt = "occurrences=7\nready=6\nfailed=1\nplanBuilds=\(session.statistics().planBuilds)\n" +
            "producerCalls=\(stats.producerCalls)\ncacheHits=\(stats.hits)\nretainedEntries=\(stats.retainedEntries)\n"
        try Data(receipt.utf8).write(to: dir.appendingPathComponent("nr07d-session-receipt.txt"))
    }
}
#endif
