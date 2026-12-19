// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftUI
import SwiftUIMD
import SwiftUIMDCore
import Testing
#if os(macOS)
import AppKit
import CoreGraphics

private let artworkSource = """
Alpha $a$ text.

$$
b
$$

```mermaid
graph LR
A --> B
```
"""

private func redPDF(width: CGFloat, height: CGFloat) throws -> Data {
    let buffer = NSMutableData()
    let consumer = try #require(CGDataConsumer(data: buffer as CFMutableData))
    var box = CGRect(x: 0, y: 0, width: width, height: height)
    let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
    context.beginPDFPage(nil)
    context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
    context.fill(box)
    context.endPDFPage()
    context.closePDF()
    return buffer as Data
}

private func art(_ source: RichArtifactSource, width: Double, height: Double,
                 baseline: Double) throws -> NativeRichPDF {
    let request = try #require(RichArtifactRequest(content: source, appearance: .light, mathPointSize: 17))
    return try NativeRichPDF(request: request, pdf: redPDF(width: width, height: height),
        width: width, height: height, baseline: baseline)
}

@MainActor
/// NR10.5 R2a: `trailing` makes a genuinely different (foreign) input.
private func artworkPlan(trailing: String = "") throws -> (PreparedDisplayDocument, SemanticCompoundCompositionPlan) {
    let display = PreparedDisplayDocument(try MarkdownPreparer().prepare(artworkSource + trailing,
        mathRecognition: .enabled))
    let plan = try #require(SemanticCompoundCompositionPlan.prepare(display,
        selection: try .canonicalDefault(mode: .light)))
    return (display, plan)
}

/// Inline and display formulas ready; the diagram failed visibly.
private func resolutions(_ plan: SemanticCompoundCompositionPlan) throws
    -> [PreparedNodeID: NativeRichResolution] {
    var result: [PreparedNodeID: NativeRichResolution] = [:]
    for occurrence in plan.richOccurrences {
        switch occurrence.source.kind {
        case .mathInline:
            result[occurrence.id] = .ready(try art(occurrence.source, width: 20, height: 14, baseline: 10))
        case .mathDisplay:
            result[occurrence.id] = .ready(try art(occurrence.source, width: 120, height: 40, baseline: 30))
        case .mermaid:
            result[occurrence.id] = .failed(occurrence.source, "Diagram producer refused")
        default:
            Issue.record("Unexpected kind \(occurrence.source.kind)")
        }
    }
    return result
}

private func countRed(_ image: CGImage) throws -> Int {
    let w = image.width, h = image.height
    var data = [UInt8](repeating: 0, count: w * h * 4)
    let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    try data.withUnsafeMutableBytes { raw in
        let flags = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        let context = try #require(CGContext(data: raw.baseAddress, width: w, height: h,
            bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: flags))
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    }
    var count = 0
    for i in stride(from: 0, to: data.count, by: 4)
        where data[i] >= 200 && data[i + 1] <= 60 && data[i + 2] <= 60 { count += 1 }
    return count
}

@MainActor
private func image<V: View>(_ view: V) throws -> CGImage {
    let renderer = ImageRenderer(content: view.fixedSize(horizontal: true, vertical: true)
        .background(Color.white).environment(\.colorScheme, .light))
    renderer.scale = 1
    renderer.isOpaque = true
    return try #require(renderer.cgImage)
}

@Test @MainActor func nr09b7SemanticRichArtworkBindsExactBlockAndInlineOccurrences() throws {
    _ = NSApplication.shared
    let (_, plan) = try artworkPlan()
    let occurrences = plan.richOccurrences
    try #require(occurrences.map(\.source.kind) == [.mathInline, .mathDisplay, .mermaid])
    let bound = NativeSemanticRichArtwork.prepare(try resolutions(plan), plan: plan)
    #expect(bound.revision == plan.revision)
    #expect(bound.blockIDs == [occurrences[1].id, occurrences[2].id])
    #expect(Set(bound.inlineAttachments.keys) == [occurrences[0].id])

    // Wrong typed source for an actual occurrence is not bound.
    var swapped = try resolutions(plan)
    swapped[occurrences[1].id] = .ready(try art(.init(kind: .mathDisplay, source: "other"),
        width: 120, height: 40, baseline: 30))
    swapped[occurrences[0].id] = .ready(try art(.init(kind: .mathInline, source: "other"),
        width: 20, height: 14, baseline: 10))
    let refused = NativeSemanticRichArtwork.prepare(swapped, plan: plan)
    #expect(refused.blockIDs == [occurrences[2].id])
    #expect(refused.inlineAttachments.isEmpty)

    // Another revision's plan binds nothing from these resolutions.
    let (_, other) = try artworkPlan(trailing: "\n")
    let foreign = NativeSemanticRichArtwork.prepare(try resolutions(plan), plan: other)
    #expect(foreign.blockIDs.isEmpty && foreign.inlineAttachments.isEmpty)

    // Inline attachments enter the semantic text layout as reservations.
    let prepared = try #require(try NativeSemanticSequenceRenderer.prepare(plan, availableWidth: 480,
        attachments: bound.inlineAttachments))
    let root = try #require(prepared.sequence(prepared.root))
    guard case .paragraph(let paragraph) = try #require(root.blocks.first).content else {
        Issue.record("Expected semantic paragraph"); return
    }
    #expect(paragraph.vertical.paint.text.attachmentCount == 1)
    // NR09C.2: a bound inline formula announces its role and exact literal.
    #expect(paragraph.vertical.paint.text.accessibleText == "Alpha Formula, a text.")
}

@Test @MainActor func nr09b7SemanticRichArtworkPaintsBoundFormulasAndVisibleFailure() throws {
    _ = NSApplication.shared
    let (_, plan) = try artworkPlan()
    let bound = NativeSemanticRichArtwork.prepare(try resolutions(plan), plan: plan)
    let plainPreparation = try #require(try NativeSemanticSequenceRenderer.prepare(plan, availableWidth: 480))
    #expect(try countRed(image(NativeSemanticSequenceView(preparation: plainPreparation))) == 0)

    let prepared = try #require(try NativeSemanticSequenceRenderer.prepare(plan, availableWidth: 480,
        attachments: bound.inlineAttachments))
    let inlineOnly = try countRed(image(NativeSemanticSequenceView(preparation: prepared)))
    #expect(inlineOnly > 100, "inline red pixels: \(inlineOnly)")
    #expect(inlineOnly < 600, "inline red pixels: \(inlineOnly)")
    let full = try image(NativeSemanticSequenceView(preparation: prepared, richArtwork: bound))
    let fullRed = try countRed(full)
    #expect(fullRed > inlineOnly + 3000, "full red pixels: \(fullRed), inline: \(inlineOnly)")
    // Artwork of another revision is refused at the view boundary.
    let (_, other) = try artworkPlan(trailing: "\n")
    let foreign = NativeSemanticRichArtwork.prepare(try resolutions(other), plan: other)
    #expect(try countRed(image(NativeSemanticSequenceView(preparation: prepared, richArtwork: foreign))) == inlineOnly)
    if let path = ProcessInfo.processInfo.environment["SWIFTUIMD_NATIVE_EVIDENCE_DIR"] {
        let dir = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let png = try #require(NSBitmapImageRep(cgImage: full).representation(using: .png, properties: [:]))
        try png.write(to: dir.appendingPathComponent("nr09b7b2-rich-artwork.png"), options: .atomic)
    }
}
#endif
