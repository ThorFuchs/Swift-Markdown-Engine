// SPDX-License-Identifier: Apache-2.0
import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
@testable import SwiftUIMD
import SwiftUIMDCore
import Testing
import UniformTypeIdentifiers
#if os(macOS)
import AppKit

private let nativeAccessibilitySource = """
## Section

- [x] done
- [ ] open

| A | B |
| - | - |
| 1 | 2 |

$$
a+b
$$

Badge ![Chart](badge.png) and ![](blank.png) [the **guide**](https://example.com/guide).
"""

@MainActor
private final class AdmitAll: NativeLinkAuthority {
    func admits(_ link: SemanticLinkOccurrence) -> Bool { true }
    func activate(_ link: SemanticLinkOccurrence) {}
}

private func accessibilityPNG(width: Int, height: Int) throws -> Data {
    let context = try #require(CGContext(data: nil, width: width, height: height,
        bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let image = try #require(context.makeImage())
    let data = NSMutableData()
    let destination = try #require(CGImageDestinationCreateWithData(data as CFMutableData,
        UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, nil)
    #expect(CGImageDestinationFinalize(destination))
    return data as Data
}

@Test @MainActor func nr09c2PreparedBlocksCarryTypedAccessibility() throws {
    _ = NSApplication.shared
    let display = PreparedDisplayDocument(try MarkdownPreparer().prepare(nativeAccessibilitySource,
        mathRecognition: .enabled))
    let plan = try #require(SemanticCompoundCompositionPlan.prepare(display,
        selection: try .canonicalDefault(mode: .light)))
    let preparation = try #require(try NativeSemanticSequenceRenderer.prepare(plan, availableWidth: 480))
    let root = try #require(preparation.sequence(preparation.root))
    #expect(root.blocks.map(\.accessibility) == [
        .heading(level: 2),
        .list(ordered: false, items: 2, checkedTasks: 1, uncheckedTasks: 1),
        .table(rows: 2, columns: 2, headerRows: 1),
        .displayFormula(source: "a+b\n"),
        nil,
    ])
    // Every carrier equals the plan's own derivation; nothing is inferred in a view.
    for block in root.blocks {
        #expect(block.accessibility == plan.blockAccessibility[block.id])
    }
}

@Test @MainActor func nr09c2InlineImageAttachmentsAnnounceTheirRole() throws {
    _ = NSApplication.shared
    let display = PreparedDisplayDocument(try MarkdownPreparer().prepare(nativeAccessibilitySource,
        mathRecognition: .enabled))
    let plan = try #require(SemanticCompoundCompositionPlan.prepare(display,
        selection: try .canonicalDefault(mode: .light)))
    let badge = try #require(MarkdownImageResourceKey("badge.png"))
    let blank = try #require(MarkdownImageResourceKey("blank.png"))
    let resources = try #require(NativeImageResources(source: nativeAccessibilitySource, images: [
        badge: try NativeRasterImage(data: accessibilityPNG(width: 16, height: 12)),
        blank: try NativeRasterImage(data: accessibilityPNG(width: 16, height: 12)),
    ]))
    let bound = NativeSemanticImages.prepare(resources: resources, display: display, plan: plan)
    let labels = Set(bound.inlineAttachments.values.map(\.accessibilityLabel))
    #expect(labels == ["Image, Chart", "Image"])
}

@Test @MainActor func nr09c2AdmittedLinksStayReachableWhereALabelReplacesText() throws {
    _ = NSApplication.shared
    let display = PreparedDisplayDocument(try MarkdownPreparer().prepare(nativeAccessibilitySource,
        mathRecognition: .enabled))
    let plan = try #require(SemanticCompoundCompositionPlan.prepare(display,
        selection: try .canonicalDefault(mode: .light)))
    let links = NativeSemanticLinks.prepare(authority: AdmitAll(), plan: plan)
    let occurrence = try #require(links.admitted.first)
    let token = try #require(links.token(forRun: occurrence.id))
    let preparation = try #require(try NativeSemanticSequenceRenderer.prepare(plan,
        availableWidth: 480, links: links))
    let root = try #require(preparation.sequence(preparation.root))
    guard case .paragraph(let paragraph) = try #require(root.blocks.last).content else {
        Issue.record("Expected semantic paragraph"); return
    }
    // One target per admitted link: contiguous runs merge, order is kept.
    #expect(paragraph.vertical.paint.text.linkTargets == [.init(text: "the guide", token: token)])
    #expect(SemanticAccessibilityText.linkAction("the guide") == "Open link, the guide")
}
#endif
