// SPDX-License-Identifier: Apache-2.0
import CoreGraphics
import Foundation
import SwiftUI
@testable import SwiftUIMD
import SwiftUIMDCore
import Testing
#if os(macOS)
import AppKit

private let followUpSource = """
| Name | Price |
| - | - |
| Tea | 3 |

- [x] done
- open

3. three
4. four
"""

private let tintSource = "[linked words here](https://example.com/x)"

@MainActor
private final class AdmitEverything: NativeLinkAuthority {
    func admits(_ link: SemanticLinkOccurrence) -> Bool { true }
    func activate(_ link: SemanticLinkOccurrence) {}
}

@MainActor
private func followUpPreparation(_ source: String, links: NativeSemanticLinks? = nil,
    plan: SemanticCompoundCompositionPlan? = nil) throws
    -> (SemanticCompoundCompositionPlan, NativeSemanticDocumentPreparation) {
    let display = PreparedDisplayDocument(try MarkdownPreparer().prepare(source))
    let fresh = SemanticCompoundCompositionPlan.prepare(display, selection: try .canonicalDefault(mode: .light))
    let plan = try #require(plan ?? fresh)
    let preparation = try #require(try NativeSemanticSequenceRenderer.prepare(plan,
        availableWidth: 480, links: links))
    return (plan, preparation)
}

@Test @MainActor func nr09c4TableCellsCarryPreparedPositionAndHeader() throws {
    _ = NSApplication.shared
    let (plan, preparation) = try followUpPreparation(followUpSource)
    let root = try #require(preparation.sequence(preparation.root))
    guard case .table(let table) = try #require(root.blocks.first).content else {
        Issue.record("Expected table"); return
    }
    let entry = try #require(plan.sequence(plan.root)?.blocks.first)
    guard case .table(let typed) = entry.block.content else { Issue.record("Expected typed table"); return }
    let expected = typed.cellAccessibility
    let cells = table.rows.flatMap(\.cells)
    #expect(cells.count == 4)
    for cell in cells {
        #expect(cell.accessibility != nil)
        #expect(cell.accessibility == expected[cell.id])
    }
    let spoken = cells.compactMap(\.accessibility).map(SemanticAccessibilityStrings(.german).describe)
    #expect(spoken == ["Spaltenüberschrift, Spalte 1", "Spaltenüberschrift, Spalte 2",
                       "Name, Zeile 2, Spalte 1", "Price, Zeile 2, Spalte 2"])
}

@Test @MainActor func nr09c4ListMarkersAnnounceTheirPosition() throws {
    _ = NSApplication.shared
    let (_, preparation) = try followUpPreparation(followUpSource)
    let root = try #require(preparation.sequence(preparation.root))
    var lists: [NativeSemanticListPlacement] = []
    for block in root.blocks { if case .list(let list) = block.content { lists.append(list) } }
    try #require(lists.count == 2)
    #expect(lists[0].items.map { $0.marker.position } == [1, 2])
    #expect(lists[0].items.map { $0.marker.count } == [2, 2])
    #expect(lists[0].items.map { $0.marker.spokenLabel(.english) }
        == ["Item 1 of 2, Checked task", "Item 2 of 2"])
    #expect(lists[1].items.map { $0.marker.spokenLabel(.english) }
        == ["Item 3, 1 of 2", "Item 4, 2 of 2"])
    #expect(lists[1].items.map { $0.marker.spokenLabel(SemanticAccessibilityStrings(.german)) }
        == ["Eintrag 3, 1 von 2", "Eintrag 4, 2 von 2"])
}

/// Average colour of the darker (ink) pixels of a white-backed render.
@MainActor
private func inkColor(_ text: NativeInlineText) throws -> (Double, Double, Double, Int) {
    let renderer = ImageRenderer(content: MarkdownInlineView(content: text)
        .fixedSize().padding(4).background(Color.white).environment(\.colorScheme, .light))
    renderer.scale = 2
    renderer.isOpaque = true
    let image = try #require(renderer.cgImage)
    let w = image.width, h = image.height
    var data = [UInt8](repeating: 0, count: w * h * 4)
    let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    try data.withUnsafeMutableBytes { raw in
        let flags = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        let context = try #require(CGContext(data: raw.baseAddress, width: w, height: h,
            bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: flags))
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    }
    var r = 0.0, g = 0.0, b = 0.0, n = 0
    for i in stride(from: 0, to: data.count, by: 4) {
        let red = Double(data[i]), green = Double(data[i + 1]), blue = Double(data[i + 2])
        guard (red + green + blue) / 3 < 170 else { continue }
        r += red; g += green; b += blue; n += 1
    }
    return n == 0 ? (0, 0, 0, 0) : (r / Double(n), g / Double(n), b / Double(n), n)
}

@MainActor
private func paragraphText(_ preparation: NativeSemanticDocumentPreparation) throws -> NativeInlineText {
    let root = try #require(preparation.sequence(preparation.root))
    guard case .paragraph(let paragraph) = try #require(root.blocks.first).content else {
        Issue.record("Expected paragraph"); return NativeInlineText(attributedString: AttributedString())
    }
    return paragraph.vertical.paint.text
}

/// Measurement: an admitted link keeps the semantic link foreground of the
/// theme; SwiftUI's accent tint must not replace it.
@Test @MainActor func nr09c4AdmittedLinksKeepTheSemanticForeground() throws {
    _ = NSApplication.shared
    let (plan, inert) = try followUpPreparation(tintSource)
    let links = NativeSemanticLinks.prepare(authority: AdmitEverything(), plan: plan)
    #expect(links.admitted.count == 1)
    let (_, admitted) = try followUpPreparation(tintSource, links: links, plan: plan)
    let inertText = try paragraphText(inert), admittedText = try paragraphText(admitted)
    #expect(admittedText.attributedString.runs.contains { $0.link != nil })
    let a = try inkColor(inertText), b = try inkColor(admittedText)
    #expect(a.3 > 50 && b.3 > 50)
    let delta = max(abs(a.0 - b.0), abs(a.1 - b.1), abs(a.2 - b.2))
    #expect(delta < 24, "inert \(a), admitted \(b)")
}
#endif
