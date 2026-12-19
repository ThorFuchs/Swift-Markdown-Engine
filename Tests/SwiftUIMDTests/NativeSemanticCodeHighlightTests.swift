// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftUI
import SwiftUIMD
import SwiftUIMDCore
import Testing
#if os(macOS)
import AppKit
import CoreGraphics

private let highlightSource = """
```swift
let answer = 42
```

```
plain fence
```

<div>inert</div>
"""

/// NR10.5 R2a: `trailing` makes a genuinely different (foreign) input.
private func highlightDisplay(trailing: String = "") throws -> PreparedDisplayDocument {
    PreparedDisplayDocument(try MarkdownPreparer().prepare(highlightSource + trailing))
}

/// Producer-shaped carrier for both admitted input kinds; not an analysis.
private func fixtureHighlights(_ display: PreparedDisplayDocument,
    revision: UUID? = nil, alterHTML: Bool = false) -> PreparedCodeHighlights {
    var results: [PreparedNodeID: CodeHighlightDisposition] = [:]
    for input in CodeHighlightInput.collect(display) {
        var source = input.source
        if case .rawHTML = input, alterHTML { source += " " }
        let head = String(source.prefix(3))
        let runs: [PreparedCodeRun] = [.init(text: head, scopes: [input.language == "swift" ? "keyword" : "tag"]),
                                       .init(text: String(source.dropFirst(3)), scopes: [])]
        results[input.id] = .ready(.init(id: input.id, source: source, language: input.language, runs: runs))
    }
    return .init(revision: revision ?? display.revision, results: results, attempts: results.count,
        analyzedBytes: results.count * 16)
}

private var theme: NativeCodeTheme { NativeCodeTheme(foreground: .black, background: .white, scopes: [
    "keyword": .init(color: Color(red: 1, green: 0, blue: 0), bold: true),
    "tag": .init(color: Color(red: 1, green: 0, blue: 0)),
]) }

@MainActor
private func prepared() throws -> (PreparedDisplayDocument, NativeSemanticDocumentPreparation) {
    let display = try highlightDisplay()
    let selection = try SemanticStyleSelection.canonicalDefault(mode: .light)
    let plan = try #require(SemanticCompoundCompositionPlan.prepare(display, selection: selection))
    let preparation = try #require(try NativeSemanticSequenceRenderer.prepare(plan, availableWidth: 480))
    return (display, preparation)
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

@Test @MainActor func nr09b7SemanticCodeHighlightsBindExactFenceAndRawHTMLOccurrences() throws {
    _ = NSApplication.shared
    let (display, preparation) = try prepared()
    let root = try #require(preparation.sequence(preparation.root))
    var codeIDs: [PreparedNodeID] = []
    for block in root.blocks {
        switch block.content {
        case .code(let code):
            codeIDs.append(code.blockID)
            #expect(code.diagnostics == [.codeInsetNotProjected])
        case .rawHTML(let html):
            codeIDs.append(html.blockID)
            #expect(html.diagnostics == [.codeInsetNotProjected, .rawHTMLShownAsSource])
        default: Issue.record("Unexpected block")
        }
    }
    try #require(codeIDs.count == 3)

    let bound = NativeSemanticCodeHighlights.prepare(fixtureHighlights(display),
        display: display, preparation: preparation, theme: theme)
    // The typed fence and the raw HTML block; never the untyped fence.
    #expect(bound.revision == display.revision)
    #expect(bound.blockIDs == [codeIDs[0], codeIDs[2]])

    // Foreign revision and altered source bytes are not admitted.
    #expect(NativeSemanticCodeHighlights.prepare(fixtureHighlights(display, revision: UUID()),
        display: display, preparation: preparation, theme: theme).count == 0)
    #expect(NativeSemanticCodeHighlights.prepare(fixtureHighlights(display, alterHTML: true),
        display: display, preparation: preparation, theme: theme).blockIDs == [codeIDs[0]])
    // A foreign display (other revision) binds nothing to this preparation.
    let foreign = try highlightDisplay(trailing: "\n")
    #expect(NativeSemanticCodeHighlights.prepare(fixtureHighlights(foreign),
        display: foreign, preparation: preparation, theme: theme).count == 0)
}

@Test @MainActor func nr09b7SemanticCodeHighlightsPaintScopesOnlyWhenBound() throws {
    _ = NSApplication.shared
    let (display, preparation) = try prepared()
    let plain = try image(NativeSemanticSequenceView(preparation: preparation))
    #expect(try countRed(plain) == 0)
    let bound = NativeSemanticCodeHighlights.prepare(fixtureHighlights(display),
        display: display, preparation: preparation, theme: theme)
    let highlighted = try image(NativeSemanticSequenceView(preparation: preparation, codeHighlights: bound))
    #expect(highlighted.width == plain.width && highlighted.height == plain.height)
    #expect(try countRed(highlighted) > 20)
    // Highlights of another revision are refused at the view boundary.
    let other = try highlightDisplay(trailing: "\n")
    let otherPlan = try #require(SemanticCompoundCompositionPlan.prepare(other,
        selection: try .canonicalDefault(mode: .light)))
    let otherPreparation = try #require(try NativeSemanticSequenceRenderer.prepare(otherPlan, availableWidth: 480))
    let foreign = NativeSemanticCodeHighlights.prepare(fixtureHighlights(other),
        display: other, preparation: otherPreparation, theme: theme)
    #expect(try countRed(image(NativeSemanticSequenceView(preparation: preparation, codeHighlights: foreign))) == 0)
    if let path = ProcessInfo.processInfo.environment["SWIFTUIMD_NATIVE_EVIDENCE_DIR"] {
        let dir = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let png = try #require(NSBitmapImageRep(cgImage: highlighted).representation(using: .png, properties: [:]))
        try png.write(to: dir.appendingPathComponent("nr09b7b1-highlights.png"), options: .atomic)
    }
}
#endif
