// SPDX-License-Identifier: Apache-2.0
import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import SwiftUIMD
import SwiftUIMDCore
import Testing
import UniformTypeIdentifiers
#if os(macOS)
import AppKit

private let semanticImageSource = """
![Standalone](block.png)

Inline ![Badge](badge.png) text and ![Missing](missing.png).
"""

private func redPNG(width: Int, height: Int) throws -> Data {
    let context = try #require(CGContext(data: nil, width: width, height: height,
        bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let image = try #require(context.makeImage())
    let data = NSMutableData()
    let destination = try #require(CGImageDestinationCreateWithData(data as CFMutableData,
        UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, nil)
    #expect(CGImageDestinationFinalize(destination))
    return data as Data
}

@MainActor
private func catalog(source: String = semanticImageSource) throws -> NativeImageResources {
    let block = try #require(MarkdownImageResourceKey("block.png"))
    let badge = try #require(MarkdownImageResourceKey("badge.png"))
    let images = [
        block: try NativeRasterImage(data: redPNG(width: 200, height: 60)),
        badge: try NativeRasterImage(data: redPNG(width: 16, height: 12)),
    ]
    return try #require(NativeImageResources(source: source, images: images))
}

@MainActor
private func imagePlan() throws -> (PreparedDisplayDocument, SemanticCompoundCompositionPlan) {
    let display = PreparedDisplayDocument(try MarkdownPreparer().prepare(semanticImageSource))
    let plan = try #require(SemanticCompoundCompositionPlan.prepare(display,
        selection: try .canonicalDefault(mode: .light)))
    return (display, plan)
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

@Test @MainActor func nr09b7SemanticImagesBindStandaloneAndInlineOccurrences() throws {
    _ = NSApplication.shared
    let (display, plan) = try imagePlan()
    let occurrences = plan.imageOccurrences
    try #require(occurrences.map(\.standalone) == [true, false, false])
    let bound = NativeSemanticImages.prepare(resources: try catalog(), display: display, plan: plan)
    #expect(bound.revision == plan.revision)
    #expect(bound.standaloneBlockIDs == [display.blocks[0].id])
    // The missing key keeps its literal label; only the badge is reserved.
    #expect(Set(bound.inlineAttachments.keys) == [occurrences[1].id])

    // A catalog for other source bytes binds nothing.
    let foreign = NativeSemanticImages.prepare(resources: try catalog(source: semanticImageSource + " "),
        display: display, plan: plan)
    #expect(foreign.standaloneBlockIDs.isEmpty && foreign.inlineAttachments.isEmpty)

    let prepared = try #require(try NativeSemanticSequenceRenderer.prepare(plan, availableWidth: 480,
        attachments: bound.inlineAttachments))
    let root = try #require(prepared.sequence(prepared.root))
    guard case .paragraph(let paragraph) = root.blocks[1].content else {
        Issue.record("Expected semantic paragraph"); return
    }
    #expect(paragraph.vertical.paint.text.attachmentCount == 1)
}

@Test @MainActor func nr09b7SemanticImagesPaintOnlyWhenBound() throws {
    _ = NSApplication.shared
    let (display, plan) = try imagePlan()
    let bound = NativeSemanticImages.prepare(resources: try catalog(), display: display, plan: plan)
    let plain = try #require(try NativeSemanticSequenceRenderer.prepare(plan, availableWidth: 480))
    #expect(try countRed(image(NativeSemanticSequenceView(preparation: plain))) == 0)

    let prepared = try #require(try NativeSemanticSequenceRenderer.prepare(plan, availableWidth: 480,
        attachments: bound.inlineAttachments))
    let inlineOnly = try countRed(image(NativeSemanticSequenceView(preparation: prepared)))
    #expect(inlineOnly > 100 && inlineOnly < 400)
    let full = try image(NativeSemanticSequenceView(preparation: prepared, images: bound))
    #expect(try countRed(full) > inlineOnly + 8000)
    if let path = ProcessInfo.processInfo.environment["SWIFTUIMD_NATIVE_EVIDENCE_DIR"] {
        let dir = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let png = try #require(NSBitmapImageRep(cgImage: full).representation(using: .png, properties: [:]))
        try png.write(to: dir.appendingPathComponent("nr09b7b3-images.png"), options: .atomic)
    }
}
private func countGreen(_ image: CGImage) throws -> Int {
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
        where data[i] <= 60 && data[i + 1] >= 200 && data[i + 2] <= 60 { count += 1 }
    return count
}

/// NR09B.7c.4b: semantic successor of the retired legacy table-catalog
/// witness. Table-cell images bind only through the exact-source catalog;
/// the unadmitted key and a revoked catalog keep literal fallbacks, and the
/// current table-cell math attachment is conserved in every state.
@Test @MainActor func nr09b7SemanticTableCatalogBindsCellImagesAndConservesMath() throws {
    _ = NSApplication.shared
    let source = """
    | Mixed | Unauthorized |
    | --- | --- |
    | ![badge](badge.png) and $x$ | ![missing](missing.png) |
    | ![alone](badge.png) | plain |
    """
    let display = PreparedDisplayDocument(try MarkdownPreparer().prepare(source,
        mathRecognition: .enabledIncludingTableCells))
    let plan = try #require(SemanticCompoundCompositionPlan.prepare(display,
        selection: try .canonicalDefault(mode: .light)))
    let occurrences = plan.imageOccurrences
    try #require(occurrences.count == 3)
    #expect(occurrences.allSatisfy { !$0.standalone })
    try #require(plan.richOccurrences.count == 1)
    let formula = try #require(plan.richOccurrences.first)
    #expect(formula.source.source == "x")
    let metrics = try #require(InlineAttachmentMetrics(width: 24, ascent: 16, descent: 4))
    let math = try #require(NativeInlineAttachment(metrics: metrics,
        artwork: Image(size: CGSize(width: 24, height: 20)) { cg in
            cg.fill(Path(CGRect(x: 0, y: 0, width: 24, height: 20)),
                with: .color(Color(.sRGB, red: 0, green: 1, blue: 0)))
        }, accessibilityLabel: formula.fallback))

    let badge = try #require(MarkdownImageResourceKey("badge.png"))
    let admitted = try #require(NativeImageResources(source: source,
        images: [badge: try NativeRasterImage(data: redPNG(width: 16, height: 12))]))
    let bound = NativeSemanticImages.prepare(resources: admitted, display: display, plan: plan)
    #expect(Set(bound.inlineAttachments.keys) == [occurrences[0].id, occurrences[2].id])
    let empty = try #require(NativeImageResources(source: source, images: [:]))
    let revokedImages = NativeSemanticImages.prepare(resources: empty, display: display, plan: plan)
    #expect(revokedImages.inlineAttachments.isEmpty)

    func render(_ images: NativeSemanticImages?) throws -> CGImage {
        var attachments = images?.inlineAttachments ?? [:]
        attachments[formula.id] = math
        let prepared = try #require(try NativeSemanticSequenceRenderer.prepare(plan,
            availableWidth: 440, attachments: attachments))
        return try image(NativeSemanticSequenceView(preparation: prepared, images: images))
    }
    let fallback = try render(nil)
    let combined = try render(bound)
    let revoked = try render(revokedImages)
    #expect(try countRed(fallback) == 0)
    #expect(try countRed(combined) > 150)
    #expect(try countRed(revoked) == 0)
    for shot in [fallback, combined, revoked] { #expect(try countGreen(shot) > 150) }

    if let path = ProcessInfo.processInfo.environment["SWIFTUIMD_NATIVE_EVIDENCE_DIR"] {
        let dir = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for (name, shot) in [("fallback", fallback), ("combined", combined), ("revoked", revoked)] {
            let png = try #require(NSBitmapImageRep(cgImage: shot).representation(using: .png, properties: [:]))
            try png.write(to: dir.appendingPathComponent("nr09b-table-catalog-" + name + ".png"),
                options: .atomic)
        }
    }
}
#endif
