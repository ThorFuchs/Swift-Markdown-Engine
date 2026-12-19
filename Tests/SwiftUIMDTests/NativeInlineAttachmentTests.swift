// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftUI
import SwiftUIMD
import SwiftUIMDCore
import Testing
#if os(macOS)
import AppKit
import CoreGraphics
#endif

private enum AttachmentFixtureError: Error { case missingParagraph }

private func attachmentProjection(_ source: String) throws -> InlineTextProjection {
    let document = try MarkdownPreparer().prepare(source)
    guard case .paragraph(let runs) = try #require(document.blocks.first).content else {
        throw AttachmentFixtureError.missingParagraph
    }
    return InlineTextProjection(runs, configuration: document.configuration)
}

@MainActor private func solidAttachment(
    width: Double, ascent: Double, descent: Double, color: Color, label: String
) throws -> NativeInlineAttachment {
    let metrics = try #require(InlineAttachmentMetrics(width: width, ascent: ascent, descent: descent))
    let size = CGSize(width: width, height: metrics.height)
    let art = Image(size: size) { context in
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(color))
    }
    return try #require(NativeInlineAttachment(metrics: metrics, artwork: art, accessibilityLabel: label))
}

@Test @MainActor func attachmentBindingsPreserveOccurrencesAndTextFallback() throws {
    let p = try attachmentProjection("A ![same](/image) B ![same](/image) C ![unbound](/other)")
    let ids = p.runs.filter { $0.role == .imageFallback }.map(\.id)
    #expect(ids.count == 3)
    guard ids.count == 3 else { return }
    #expect(Set(ids).count == 3)
    let art = try solidAttachment(width: 28, ascent: 16, descent: 4, color: .red, label: "prepared art")
    let native = try NativeInlineTextRenderer.prepare(p, attachments: [ids[0]: art, ids[1]: art])
    #expect(native.attachmentCount == 2)
    #expect(native.accessibleText == "A prepared art B prepared art C [Image: unbound]")
    #expect(String(native.attributedString.characters) == p.plainText)
    #expect(native.attributedString.runs.allSatisfy { $0.link == nil })
    let ordinary = try NativeInlineTextRenderer.prepare(p, attachments: [:])
    #expect(ordinary.attachmentCount == 0)
    #expect(ordinary.accessibleText == p.plainText)
}

@Test @MainActor func attachmentBindingRejectsWrongRevisionAndOrdinaryText() throws {
    let p = try attachmentProjection("A ![same](/image)")
    let q = try attachmentProjection("A ![same](/image)\n")
    let old = try #require(q.runs.first { $0.role == .imageFallback })
    let text = try #require(p.runs.first { $0.role == .text })
    let art = try solidAttachment(width: 20, ascent: 16, descent: 4, color: .blue, label: "art")
    #expect(throws: InlineAttachmentBindingError.unknownOccurrence(old.id)) {
        try NativeInlineTextRenderer.prepare(p, attachments: [old.id: art])
    }
    #expect(throws: InlineAttachmentBindingError.unsupportedRole(text.id)) {
        try NativeInlineTextRenderer.prepare(p, attachments: [text.id: art])
    }
    #expect(NativeInlineAttachment(metrics: art.metrics, artwork: art.artwork, accessibilityLabel: "") == nil)
}

@Test @MainActor func attachmentBindingIsBoundedAndRejectsDuplicateOccurrence() throws {
    let document = try MarkdownPreparer().prepare("![image](/asset)")
    guard case .paragraph(let runs) = try #require(document.blocks.first).content else {
        Issue.record("Missing paragraph"); return
    }
    let id = try #require(runs.first).id
    let p = InlineTextProjection(runs + runs, configuration: document.configuration)
    let art = try solidAttachment(width: 20, ascent: 15, descent: 5, color: .red, label: "art")
    #expect(throws: InlineAttachmentBindingError.duplicateOccurrence(id)) {
        try NativeInlineTextRenderer.prepare(p, attachments: [id: art])
    }
    let large = try attachmentProjection(Array(repeating: "![x](/asset)", count: 129).joined(separator: " "))
    let ids = large.runs.filter { $0.role == .imageFallback }.map(\.id)
    #expect(ids.count == 129)
    let bindings = Dictionary(uniqueKeysWithValues: ids.map { ($0, art) })
    #expect(throws: InlineAttachmentBindingError.tooManyOccurrences) {
        try NativeInlineTextRenderer.prepare(large, attachments: bindings)
    }
}

#if os(macOS)
@Test @MainActor func actualAttachmentArtworkSharesNativeTextBaseline() throws {
    _ = NSApplication.shared
    let p = try attachmentProjection("H ![high](/synthetic) H ![deep](/synthetic) H")
    let ids = p.runs.filter { $0.role == .imageFallback }.map(\.id)
    #expect(ids.count == 2)
    guard ids.count == 2 else { return }
    let red = try solidAttachment(width: 40, ascent: 22, descent: 8,
                                  color: Color(red: 1, green: 0, blue: 0), label: "high art")
    let blue = try solidAttachment(width: 28, ascent: 8, descent: 14,
                                   color: Color(red: 0, green: 0, blue: 1), label: "deep art")
    let style = NativeInlineStyle(font: .system(size: 20, design: .monospaced), foreground: .black)
    let prepared = try NativeInlineTextRenderer.prepare(p, style: style, attachments: [ids[0]: red, ids[1]: blue])
    let image = try renderAttachmentText(prepared, width: 400)
    let pixels = try AttachmentPixels(image)
    let reds = pixels.components(.red), blues = pixels.components(.blue)
    #expect(reds.count == 1)
    #expect(blues.count == 1)
    let r = try #require(reds.first), b = try #require(blues.first)
    #expect(abs(r.width - 40) <= 1)
    #expect(abs(r.height - 30) <= 1)
    #expect(abs(b.width - 28) <= 1)
    #expect(abs(b.height - 22) <= 1)
    #expect(r.maxX < b.minX)
    let redBaseline = r.minY + 22
    let blueBaseline = b.minY + 8
    #expect(abs(redBaseline - blueBaseline) <= 2)
    // Capital H has no descender. Its black ink bottom is just above baseline.
    let glyphs = pixels.components(.black)
    #expect(glyphs.count >= 3)
    let glyphBottom = try #require(glyphs.map(\.maxY).max())
    #expect(abs(glyphBottom + 1 - redBaseline) <= 3)
    #expect(r.minY >= 0 && b.maxY < image.height)
    try writeAttachmentEvidence([("nr06-baseline", image)],
        receipt: "red=\(r)\nblue=\(b)\nredBaseline=\(redBaseline)\nblueBaseline=\(blueBaseline)\nglyphBottom=\(glyphBottom)\n",
        name: "nr06-baseline.txt")
}

@Test @MainActor func actualRepeatedAttachmentsReflowAtTwoWidthsWithoutRepreparing() throws {
    _ = NSApplication.shared
    let p = try attachmentProjection("Start ![same](/synthetic) middle ![same](/synthetic) further words ![same](/synthetic) end.")
    let ids = p.runs.filter { $0.role == .imageFallback }.map(\.id)
    #expect(ids.count == 3)
    let art = try solidAttachment(width: 32, ascent: 18, descent: 6,
                                  color: Color(red: 1, green: 0, blue: 0), label: "repeated artwork")
    let prepared = try NativeInlineTextRenderer.prepare(
        p, style: .init(font: .system(size: 18), foreground: .black),
        attachments: Dictionary(uniqueKeysWithValues: ids.map { ($0, art) }))
    let wide = try renderAttachmentText(prepared, width: 500)
    let narrow = try renderAttachmentText(prepared, width: 132)
    let wideRects = try AttachmentPixels(wide).components(.red)
    let narrowRects = try AttachmentPixels(narrow).components(.red)
    #expect(wideRects.count == 3)
    #expect(narrowRects.count == 3)
    #expect(narrow.height > wide.height)
    #expect(Set(wideRects.map(\.minY)).count == 1)
    #expect(Set(narrowRects.map(\.minY)).count > 1)
    for rect in wideRects + narrowRects {
        #expect(abs(rect.width - 32) <= 1)
        #expect(abs(rect.height - 24) <= 1)
    }
    #expect(prepared.attachmentCount == 3)
    try writeAttachmentEvidence([("nr06-wide", wide), ("nr06-narrow", narrow)],
        receipt: "wide=\(wide.width)x\(wide.height) \(wideRects)\nnarrow=\(narrow.width)x\(narrow.height) \(narrowRects)\n",
        name: "nr06-wrap.txt")
}

@Test @MainActor func actualAttachmentExplicitScaleAndRetinaAreIndependent() throws {
    _ = NSApplication.shared
    let p = try attachmentProjection("H ![scaled](/synthetic) H")
    let id = try #require(p.runs.first { $0.role == .imageFallback }).id
    let original = try solidAttachment(width: 20, ascent: 12, descent: 4,
                                       color: Color(red: 0, green: 0, blue: 1), label: "scaled art")
    let metrics = try #require(original.metrics.scaled(by: 1.5))
    let scaled = try #require(NativeInlineAttachment(metrics: metrics, artwork: original.artwork, accessibilityLabel: original.accessibilityLabel))
    let prepared = try NativeInlineTextRenderer.prepare(p, style: .init(font: .system(size: 18), foreground: .black), attachments: [id: scaled])
    let one = try renderAttachmentText(prepared, width: 250)
    let two = try renderAttachmentText(prepared, width: 250, scale: 2)
    let a = try #require(try AttachmentPixels(one).components(.blue).first)
    let b = try #require(try AttachmentPixels(two).components(.blue).first)
    #expect(abs(a.width - 30) <= 1)
    #expect(abs(a.height - 24) <= 1)
    #expect(abs(b.width - 60) <= 2)
    #expect(abs(b.height - 48) <= 2)
    #expect(two.width == one.width * 2)
    try writeAttachmentEvidence([("nr06-retina", two)],
        receipt: "scale1=\(a)\nscale2=\(b)\n",
        name: "nr06-scale.txt")
}

@MainActor private func renderAttachmentText(_ content: NativeInlineText, width: CGFloat,
                                             scale: CGFloat = 1) throws -> CGImage {
    let renderer = ImageRenderer(content:
        MarkdownInlineView(content: content)
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: width, alignment: .leading)
            .padding(12)
            .background(Color.white)
            .environment(\.colorScheme, .light))
    renderer.scale = scale
    renderer.isOpaque = true
    return try #require(renderer.cgImage)
}

private func writeAttachmentEvidence(_ images: [(String, CGImage)], receipt: String, name: String) throws {
    guard let path = ProcessInfo.processInfo.environment["SWIFTUIMD_NATIVE_EVIDENCE_DIR"] else { return }
    let url = URL(fileURLWithPath: path, isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    for (name, image) in images {
        let png = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        try png.write(to: url.appendingPathComponent(name + ".png"), options: .atomic)
    }
    try Data(receipt.utf8).write(to: url.appendingPathComponent(name), options: .atomic)
}

private struct AttachmentPixelBounds: CustomStringConvertible {
    var minX: Int, minY: Int, maxX: Int, maxY: Int
    var width: Int { maxX - minX + 1 }
    var height: Int { maxY - minY + 1 }
    var description: String { "[\(minX),\(minY),\(width),\(height)]" }
}

private struct AttachmentPixels {
    enum Ink { case red, blue, black }
    let width: Int, height: Int
    let bytes: [UInt8]

    init(_ image: CGImage) throws {
        let w = image.width, h = image.height
        var data = [UInt8](repeating: 0, count: w * h * 4)
        try data.withUnsafeMutableBytes { raw in
            let context = try #require(CGContext(
                data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8,
                bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        width = w; height = h; bytes = data
    }

    private func matches(_ index: Int, _ ink: Ink) -> Bool {
        let i = index * 4
        let r = bytes[i], g = bytes[i + 1], b = bytes[i + 2]
        guard bytes[i + 3] > 200 else { return false }
        switch ink {
        case .red: return r > 200 && g < 80 && b < 80
        case .blue: return b > 200 && r < 80 && g < 80
        case .black: return r < 100 && g < 100 && b < 100
        }
    }

    func components(_ ink: Ink) -> [AttachmentPixelBounds] {
        var visited = [Bool](repeating: false, count: width * height)
        var boxes: [AttachmentPixelBounds] = []
        for i in 0..<visited.count {
            guard !visited[i], matches(i, ink) else { continue }
            visited[i] = true
            var todo = [i]
            var rect = AttachmentPixelBounds(minX: i % width, minY: i / width, maxX: i % width, maxY: i / width)
            var count = 0
            while let current = todo.popLast() {
                count += 1
                let x = current % width, y = current / width
                rect.minX = min(rect.minX, x); rect.maxX = max(rect.maxX, x)
                rect.minY = min(rect.minY, y); rect.maxY = max(rect.maxY, y)
                for (nx, ny) in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)] {
                    guard (0..<width).contains(nx), (0..<height).contains(ny) else { continue }
                    let next = ny * width + nx
                    guard !visited[next], matches(next, ink) else { continue }
                    visited[next] = true
                    todo.append(next)
                }
            }
            if count >= 4 { boxes.append(rect) }
        }
        return boxes
    }
}
#endif
