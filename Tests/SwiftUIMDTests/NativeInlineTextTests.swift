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

private enum FixtureError: Error { case missingParagraph }

private func projection(_ source: String) throws -> InlineTextProjection {
    let document = try MarkdownPreparer().prepare(source)
    guard case .paragraph(let runs) = try #require(document.blocks.first).content else {
        throw FixtureError.missingParagraph
    }
    return InlineTextProjection(runs, configuration: document.configuration)
}

@Test @MainActor func nativeTextPreservesLiteralContentAndExplicitFonts() throws {
    let p = try projection("plain **bold *both*** `code` ~~gone~~ \\*literal\\*")
    let body = Font.system(size: 18, design: .serif)
    let code = Font.system(size: 16, design: .monospaced)
    let prepared = NativeInlineTextRenderer.prepare(p, style: .init(font: body, codeFont: code))
    let value = prepared.attributedString
    #expect(String(value.characters) == p.plainText)
    let boldBoth = try #require(value.runs.first { String(value[$0.range].characters) == "both" })
    #expect(boldBoth.swiftUI.font == body.weight(.bold).italic())
    let codeRun = try #require(value.runs.first { String(value[$0.range].characters) == "code" })
    #expect(codeRun.swiftUI.font == code)
    let strike = try #require(value.runs.first { String(value[$0.range].characters) == "gone" })
    #expect(strike.swiftUI.strikethroughStyle != nil)
    #expect(String(value.characters).contains("*literal*"))
}

@Test @MainActor func nativeTextDoesNotGrantLinkOrAttachmentAccess() throws {
    let p = try projection("[read](https://example.org) ![alt](/private/file) <b>x</b>")
    let prepared = NativeInlineTextRenderer.prepare(
        p, style: .init(foreground: .black, fallbackForeground: .red, referenceForeground: .blue)
    )
    let value = prepared.attributedString
    #expect(value.runs.allSatisfy { $0.link == nil })
    #expect(String(value.characters) == "read [Image: alt] <b>x</b>")
    #expect(!String(value.characters).contains("/private/file"))
    let link = try #require(value.runs.first { String(value[$0.range].characters) == "read" })
    #expect(link.swiftUI.foregroundColor == .blue)
    #expect(value.runs.contains { $0.swiftUI.foregroundColor == .red })
}

@Test @MainActor func nativeTextStyleProjectionDoesNotChangeTextOrSourceIDs() throws {
    let p = try projection("A **bold** and *italic* sentence.")
    let ids = p.runs.map(\.id)
    let first = NativeInlineTextRenderer.prepare(p, style: .init(font: .system(size: 14)))
    let second = NativeInlineTextRenderer.prepare(p, style: .init(font: .system(size: 26)))
    #expect(String(first.attributedString.characters) == String(second.attributedString.characters))
    #expect(first.attributedString != second.attributedString)
    #expect(p.runs.map(\.id) == ids)
}

#if os(macOS)
@Test @MainActor func actualNativeTextWrapsAndProducesInk() throws {
    _ = NSApplication.shared
    let p = try projection("The **document** is the primary abstraction. This *native* text wraps across lines with `SwiftUI` and ~~obsolete~~ text. The same immutable preparation is reused at both widths. Unicode: λ 👩‍💻.")
    let prepared = NativeInlineTextRenderer.prepare(
        p, style: .init(font: .system(size: 20), codeFont: .system(size: 18, design: .monospaced),
                        foreground: .black, codeForeground: .black)
    )
    func render(width: CGFloat) throws -> CGImage {
        let renderer = ImageRenderer(content:
            MarkdownInlineView(content: prepared)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: width, alignment: .leading)
                .padding(12)
                .background(Color.white)
                .environment(\.colorScheme, .light)
        )
        renderer.scale = 1
        renderer.isOpaque = true
        return try #require(renderer.cgImage)
    }
    let wide = try render(width: 640)
    let narrow = try render(width: 190)
    #expect(wide.width == 664)
    #expect(narrow.width == 214)
    #expect(narrow.height > wide.height)
    #expect(try hasInk(wide))
    #expect(try hasInk(narrow))

    // Optional CI evidence output, never production I/O.
    if let path = ProcessInfo.processInfo.environment["SWIFTUIMD_NATIVE_EVIDENCE_DIR"] {
        let url = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        for (name, image) in [("wide", wide), ("narrow", narrow)] {
            let data = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
            try data.write(to: url.appendingPathComponent("nr02-\(name).png"), options: .atomic)
        }
        let receipt = "wide=\(wide.width)x\(wide.height)\nnarrow=\(narrow.width)x\(narrow.height)\nink=true\n"
        try Data(receipt.utf8).write(to: url.appendingPathComponent("nr02-layout.txt"), options: .atomic)
    }
}

private func hasInk(_ image: CGImage) throws -> Bool {
    let width = image.width
    let height = image.height
    var bytes = [UInt8](repeating: 0, count: width * height * 4)
    return try bytes.withUnsafeMutableBytes { raw in
        let ctx = try #require(CGContext(
            data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        ))
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = raw.bindMemory(to: UInt8.self)
        return stride(from: 0, to: pixels.count, by: 4).contains { i in
            pixels[i] < 180 && pixels[i + 1] < 180 && pixels[i + 2] < 180 && pixels[i + 3] > 200
        }
    }
}
#endif
