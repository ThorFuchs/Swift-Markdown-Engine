// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftUI
@testable import SwiftUIMD
import SwiftUIMDCore
import Testing
#if os(macOS)
import AppKit

// NR09E: the native block layout follows the donor's CSS box model for the
// canonical default (17 px text, line-height 1.5, paragraph spacing 16 px):
// - F1: adjacent sibling spacing collapses to max(after, before), and the
//   root sequence leaves its outer edges to the host;
// - F2: a paragraph as the first or last child of a list item has no edge
//   spacing (donor `li > p:first-child` / `li > p:last-child`);
// - F3: each text line occupies a full line box (font size × line height),
//   with half-leading above the first and below the last line.
// Expected heights are the WebKit values of the same layout; the tolerance
// covers native font metric rounding, not a different model.

private let tolerance = 1.5

@MainActor
private func documentHeight(_ source: String, width: Double = 480) throws -> Double {
    _ = NSApplication.shared
    let display = PreparedDisplayDocument(try MarkdownPreparer().prepare(source))
    let plan = try #require(SemanticCompoundCompositionPlan.prepare(display,
        selection: try .canonicalDefault(mode: .light)))
    let preparation = try #require(try NativeSemanticSequenceRenderer.prepare(plan, availableWidth: width))
    let host = NSHostingView(rootView: NativeSemanticSequenceView(preparation: preparation))
    return Double(host.fittingSize.height)
}

private func near(_ actual: Double, _ expected: Double) -> Bool {
    abs(actual - expected) <= tolerance
}

@Test @MainActor func nr09eSingleLineParagraphOccupiesOneLineBox() throws {
    let height = try documentHeight("Hello")
    #expect(near(height, 25.5), "single paragraph: \(height)")
}

@Test @MainActor func nr09eHardBreakParagraphOccupiesTwoLineBoxes() throws {
    let height = try documentHeight("first  \nsecond")
    #expect(near(height, 51), "two-line paragraph: \(height)")
}

@Test @MainActor func nr09eAdjacentSpacingCollapsesToTheLarger() throws {
    // paragraph (after 16) → h2 (before 32, 30 px line box): one gap of 32.
    let pair = try documentHeight("Text\n\n## Two")
    #expect(near(pair, 25.5 + 32 + 30), "paragraph → h2: \(pair)")
    // Two paragraphs: one gap of 16.
    let paragraphs = try documentHeight("One\n\nTwo")
    #expect(near(paragraphs, 25.5 + 16 + 25.5), "paragraph → paragraph: \(paragraphs)")
}

@Test @MainActor func nr09eListItemParagraphsHaveNoEdgeSpacing() throws {
    let tight = try documentHeight("- a\n- b")
    #expect(near(tight, 25.5 + 4 + 25.5), "tight list: \(tight)")
    let loose = try documentHeight("- a\n\n- b")
    #expect(near(loose, 25.5 + 4 + 25.5), "loose list: \(loose)")
}

@Test @MainActor func mixedFontsKeepTheLineSpacing() throws {
    let plain = try documentHeight("first and more  \nsecond")
    for mixed in ["first **and** more  \nsecond", "first *and* more  \nsecond", "first and more  \n**second**"] {
        let height = try documentHeight(mixed)
        #expect(near(height, plain), "\(mixed): \(height), plain \(plain)")
    }
}

@Test @MainActor func listNestedInATightItemFollowsWithoutAGap() throws {
    let tight = try documentHeight("- a\n  - b")
    #expect(near(tight, 25.5 + 25.5), "tight: \(tight)")
    // The outer list is loose: its paragraph keeps the spacing of 16.
    let loose = try documentHeight("- a\n\n  - b")
    #expect(near(loose, 25.5 + 16 + 25.5), "loose: \(loose)")
}

/// A bullet is centred on the lowercase letters of the item's first line.
@Test(arguments: ["- x", "- x\n- x", "- x  \n  x"]) @MainActor func bulletSitsOnTheFirstLine(source: String) throws {
    _ = NSApplication.shared
    let display = PreparedDisplayDocument(try MarkdownPreparer().prepare(source))
    let plan = try #require(SemanticCompoundCompositionPlan.prepare(display,
        selection: try .canonicalDefault(mode: .light)))
    let preparation = try #require(try NativeSemanticSequenceRenderer.prepare(plan, availableWidth: 200))
    let host = NSHostingView(rootView: NativeSemanticSequenceView(preparation: preparation).background(.white))
    host.appearance = NSAppearance(named: .aqua)
    host.frame = NSRect(origin: .zero, size: host.fittingSize)
    host.layoutSubtreeIfNeeded()
    let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
    host.cacheDisplay(in: host.bounds, to: rep)
    let scale = Double(rep.pixelsHigh) / Double(host.bounds.height)
    // The indent is 24 points: the marker is left of it, the text right of it.
    func centre(_ columns: Range<Int>) throws -> Double {
        var rows: [Int] = []
        for y in 0..<Int(25.5 * scale) where columns.contains(where: { x in
            (rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB)?.brightnessComponent ?? 1) < 0.8
        }) { rows.append(y) }
        return Double(try #require(rows.first) + #require(rows.last)) / 2 / scale
    }
    let split = Int(24 * scale)
    let bullet = try centre(0..<split), letter = try centre(split..<Int(60 * scale))
    #expect(abs(bullet - letter) <= 1.5, "bullet \(bullet), letter \(letter)")
}

@Test @MainActor func nr09eQuoteKeepsItsPaddedInteriorSpacing() throws {
    // padding 8 + line box + retained paragraph after 16 + padding 8.
    let quote = try documentHeight("> quoted")
    #expect(near(quote, 8 + 25.5 + 16 + 8), "quote: \(quote)")
}

@Test @MainActor func nr09eTableCellsUseTheLineBox() throws {
    // Two rows of padding 8 + line box + padding 8, three 1 px rules.
    let table = try documentHeight("| A |\n| - |\n| b |")
    #expect(near(table, 3 + 2 * (16 + 25.5)), "table: \(table)")
}

@Test @MainActor func nr09eCodeBlockUsesDonorPaddingAndOneLineBox() throws {
    // padding 16 + one line box + padding 16; the fence's final line
    // terminator is not a displayed empty line.
    let code = try documentHeight("```\nlet code = 1\n```")
    #expect(near(code, 16 + 25.5 + 16), "code block: \(code)")
}
#endif
