// SPDX-License-Identifier: Apache-2.0
// Imported from the Adapters/SwiftUIMDHighlight harness of SwiftUI-MD 9c21104.
#if os(macOS) && Highlighting
import AppKit
import CoreGraphics
import Foundation
import SwiftUI
@testable import SwiftUIMD
@testable import SwiftUIMDCore
import SwiftUIMDHighlight
import Testing

@MainActor
private func capture<V: View>(_ view: V, width: CGFloat, dark: Bool) throws -> CGImage {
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

// A broad red-dominance test also counts the yellow/orange pixels of
// color emoji in otherwise unstyled native Text. Match the actual
// light (magenta-red) and dark (coral-red) keyword palette hues instead.
// The old witness remains in the fixture, including its exact Unicode.
private func matchesKeywordPalette(_ r: Int, _ g: Int, _ b: Int, dark: Bool) -> Bool {
    guard r > 90, r > g + 30, r > b + 20 else { return false }
    return dark ? abs(g - b) <= 25 : b > g + 12
}

private func keywordInk(_ image: CGImage, dark: Bool = false) throws -> Int {
    let w = image.width, h = image.height
    guard w > 0, h > 0, w <= 4096, h <= 4096 else { return 0 }
    var bytes = [UInt8](repeating: 0, count: w * h * 4)
    return try bytes.withUnsafeMutableBytes { buffer in
        let context = try #require(CGContext(data: buffer.baseAddress, width: w, height: h,
            bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let pixels = buffer.bindMemory(to: UInt8.self)
        return stride(from: 0, to: pixels.count, by: 4).reduce(into: 0) { count, i in
            let r = Int(pixels[i]), g = Int(pixels[i + 1]), b = Int(pixels[i + 2])
            if matchesKeywordPalette(r, g, b, dark: dark) { count += 1 }
        }
    }
}

@Test @MainActor func actualSwiftHighlightTokensDrawInNativeCodeBlocksAcrossThemesAndWidths() async throws {
    let source = #"""
    ```swift
    struct Reader {
        let title = "café é 👩‍💻"
        let description = "A long line of code whose content must survive native wrapping"
        // A comment
        let count = 42
    }
    ```

    > ```python
    > def answer():
    >     return 42
    > ```

    ```unknown-nr08
    This is ordinary literal code.
    ```

    ```math
    x^2
    ```
    """#
    // NR09B.7c.4: the production semantic session analyzes once per
    // revision and provider and projects the theme of the current mode.
    let cache = MarkdownPreparationCache()
    let analyzer = CodeHighlightPreparation()
    let display = try await cache.prepare(.init(source))
    let analysis = try await analyzer.prepare(display)
    #expect(analysis.attempts == 2)
    #expect(analysis.results.count == 3)
    let options = NativeCodeHighlightOptions(provider: analyzer)
    let style = try SemanticStyleSnapshot.canonicalDefault()
    let request = SemanticMarkdownRequest(source: .init(source), style: style)
    let session = NativeSemanticDocumentSession(cache: cache)
    func present(dark: Bool) async throws -> NativeSemanticPresentation {
        let inputs = NativeSemanticSourceRequest.inputs(request, colorScheme: dark ? .dark : .light,
            width: 520, resources: nil, highlighting: options, richProvider: nil, mathPointSize: 0)
        await session.load(inputs, resources: nil, highlighting: options, richProvider: nil)
        guard case .ready(let value) = session.phase(for: inputs) else {
            throw CancellationError()
        }
        return value
    }
    let lightDocument = try await present(dark: false)
    #expect(lightDocument.display.document.source == source)
    let light = try #require(lightDocument.codeHighlights)
    #expect(light.count == 2)
    let root = try #require(lightDocument.preparation.sequence(lightDocument.preparation.root)?.blocks)
    guard let firstBlock = root.first, case .code(let code) = firstBlock.content else {
        Issue.record("Expected code block"); return
    }
    let lightCode = try #require(light.highlighted(code))
    #expect(String(lightCode.characters).utf8.elementsEqual(code.literal.utf8))
    let plain = try capture(NativeSemanticCodeBlockView(preparation: code), width: 520, dark: false)
    let lightBlock = try capture(NativeSemanticCodeBlockView(preparation: code)
        .environment(\.nativeSemanticCodeHighlights, light), width: 520, dark: false)
    let narrow = try capture(NativeSemanticCodeBlockView(preparation: code)
        .environment(\.nativeSemanticCodeHighlights, light), width: 190, dark: false)
    let mixed = try capture(NativeSemanticPresentationView(presentation: lightDocument, layout: .eager),
        width: 520, dark: false)

    let darkDocument = try await present(dark: true)
    let dark = try #require(darkDocument.codeHighlights)
    #expect(dark.count == 2)
    let darkRoot = try #require(darkDocument.preparation.sequence(darkDocument.preparation.root)?.blocks)
    guard let darkFirst = darkRoot.first, case .code(let darkCodePreparation) = darkFirst.content else {
        Issue.record("Expected dark code block"); return
    }
    let darkCode = try #require(dark.highlighted(darkCodePreparation))
    #expect(String(darkCode.characters).utf8.elementsEqual(code.literal.utf8))
    let darkBlock = try capture(NativeSemanticCodeBlockView(preparation: darkCodePreparation)
        .environment(\.nativeSemanticCodeHighlights, dark), width: 520, dark: true)
    #expect(session.statistics().analysisAttempts == 1)
    let lightInk = try keywordInk(lightBlock)
    let darkInk = try keywordInk(darkBlock, dark: true)
    let plainInk = try keywordInk(plain)
    // Exact palette anchors and actual warm-color samples from the previous
    // plain-text emoji regression are positive/negative classifier controls.
    #expect(matchesKeywordPalette(164, 14, 52, dark: false))
    #expect(matchesKeywordPalette(255, 123, 114, dark: true))
    for (r, g, b) in [(228, 194, 121), (187, 130, 30), (250, 215, 120), (128, 128, 128)] {
        #expect(!matchesKeywordPalette(r, g, b, dark: false))
        #expect(!matchesKeywordPalette(r, g, b, dark: true))
    }
    #expect(lightInk > 5)
    #expect(darkInk > 5)
    #expect(plainInk == 0)
    #expect(try keywordInk(narrow) > 5)
    // Independently require actual keyword-colored text runs, not just
    // a colored pixel somewhere in the Unicode-containing screenshot.
    #expect(lightCode.runs.contains { run in
        run.swiftUI.foregroundColor == NativeCodeTheme.light.scopes["keyword"]?.color &&
        String(lightCode[run.range].characters).contains("let")
    })
    #expect(darkCode.runs.contains { run in
        run.swiftUI.foregroundColor == NativeCodeTheme.dark.scopes["keyword"]?.color &&
        String(darkCode[run.range].characters).contains("let")
    })
    #expect(narrow.height > lightBlock.height)
    #expect(try keywordInk(mixed) > lightInk)
    let stats = await cache.statistics()
    #expect(stats.parseAttempts == 1)
    #expect(stats.displayProjections == 1)
    if let path = ProcessInfo.processInfo.environment["SWIFTUIMD_HIGHLIGHT_EVIDENCE_DIR"] {
        let dir = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for (name, image) in [("nr08b-code-plain", plain), ("nr08b-code-light", lightBlock),
                              ("nr08b-code-dark", darkBlock), ("nr08b-code-narrow", narrow),
                              ("nr08b-document", mixed)] {
            let png = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
            try png.write(to: dir.appendingPathComponent(name + ".png"))
        }
        let receipt = "attempts=\(analysis.attempts)\npreparedBlocks=\(light.count)\nparses=\(stats.parseAttempts)\n" +
            "keywordClassifier=palette-hue-v2\nplainKeywordPixels=\(plainInk)\n" +
            "lightKeywordPixels=\(lightInk)\ndarkKeywordPixels=\(darkInk)\n" +
            "wide=\(lightBlock.width)x\(lightBlock.height)\nnarrow=\(narrow.width)x\(narrow.height)\n"
        try Data(receipt.utf8).write(to: dir.appendingPathComponent("nr08b-highlight-receipt.txt"))
    }
}
#endif
