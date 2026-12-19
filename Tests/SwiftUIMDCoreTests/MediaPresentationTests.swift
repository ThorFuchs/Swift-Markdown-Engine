// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftUIMDCore
import Testing

@Test func projectedImageMetadataAndInertLinkSurvivePreparation() throws {
    let source = "[![A *small* picture](assets/a.png \"Title\")](https://example.org)"
    let prepared = try MarkdownPreparer().prepare(source)
    let display = PreparedDisplayDocument(prepared)
    guard case .paragraph(let inline) = try #require(display.blocks.first).content else {
        Issue.record("Expected paragraph"); return
    }
    let run = try #require(inline.runs.first)
    let image = try #require(run.image)
    #expect(inline.runs.count == 1)
    #expect(run.role == .imageFallback)
    #expect(image.destination == "assets/a.png")
    #expect(image.title == "Title")
    #expect(image.altText == "A small picture")
    #expect(image.accessibilityLabel == "A small picture")
    #expect(run.link?.destination == "https://example.org")
    #expect(run.text == "[Image: A small picture]")
    #expect(run.id.revision == prepared.revision)
    #expect(prepared.source == source)
}

@Test func imageResourceKeysAreOpaqueByteExactAndBounded() throws {
    let composed = try #require(MarkdownImageResourceKey("a/é.png"))
    let decomposed = try #require(MarkdownImageResourceKey("a/e\u{0301}.png"))
    #expect(composed.destination == decomposed.destination)
    #expect(composed != decomposed)
    #expect(MarkdownImageResourceKey("") == nil)
    #expect(MarkdownImageResourceKey(String(repeating: "x", count: 4097)) == nil)
    #expect(MarkdownImageResourceKey("../a.png") != MarkdownImageResourceKey("a.png"))
    #expect(MarkdownImageResourceKey("https://example.org/a.png") != nil)
}

@Test func mediaFitPreservesAspectAndNeverUpscalesInlineReservation() throws {
    let size = try #require(MediaDisplaySize(width: 240, height: 120))
    let fit = try #require(size.fitting(maximumWidth: 120))
    #expect(fit.width == 120 && fit.height == 60)
    #expect(size.fitting(maximumWidth: 500) == size)
    let metrics = try #require(size.inlineMetrics)
    #expect(metrics.width == 96 && metrics.ascent == 48 && metrics.descent == 0)
    let small = try #require(MediaDisplaySize(width: 20, height: 12))
    #expect(small.inlineMetrics?.width == 20)
    #expect(small.inlineMetrics?.height == 12)
    #expect(MediaDisplaySize(width: 0, height: 1) == nil)
    #expect(MediaDisplaySize(width: .infinity, height: 1) == nil)
    #expect(size.fitting(maximumWidth: .nan) == nil)
    #expect(MediaDisplaySize(width: 2048, height: 1)?.inlineMetrics == nil)
}
