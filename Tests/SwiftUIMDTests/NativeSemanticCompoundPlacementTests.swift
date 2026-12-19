// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftUI
import SwiftUIMD
import SwiftUIMDCore
import Testing
#if os(macOS)
import AppKit
import CoreGraphics

private typealias PC = SemanticStyleContract

private func placementSelection(profile: PC.ThemeRoleProfile = .markdownV2,
    position: PC.StyleMarkerPosition = .outside) throws -> SemanticStyleSelection {
    func px(_ n: Double) -> PC.ResolvedLength { .init(value: n, unit: .px)! }
    func color(_ hex: String) -> PC.ResolvedThemeColor { .init(hex: hex)! }
    let leading = PC.ResolvedLeading(ratio: 1.5)!
    func mode(_ mode: PC.ResolvedThemeColorMode) -> PC.ResolvedThemeMode {
        let paper = color("#FFFFFF"), ink = color("#111111")
        let accent = color("#FF0000"), fill = color("#CCDDEE")
        let styles: [PC.ResolvedSemanticStyle] = profile.roles.map { role in
            switch role {
            case .paper: return .init(role: role, foreground: paper)
            case .body: return .init(role: role, font: .systemSans, foreground: ink,
                size: px(20), layout: .init(leading: leading))
            case .paragraph: return .init(role: role, layout: .init(before: px(0), after: px(0)))
            case .quote: return .init(role: role, foreground: color("#225577"),
                surface: .solid(fill), layout: .init(before: px(4), after: px(6)))
            case .orderedList: return .init(role: role, layout: .init(
                before: px(4), after: px(6), indent: px(40), markerPosition: position))
            case .listItem: return .init(role: role, foreground: color("#663311"),
                layout: .init(itemSpacing: px(8)))
            case .taskListItem: return .init(role: role, layout: .init(itemSpacing: px(0)))
            case .strong: return .init(role: role, text: .init(weight: .bold))
            case .emphasis: return .init(role: role, text: .init(slant: .italic))
            case .unorderedMarker: return .init(role: role, font: .systemSans,
                foreground: accent, size: px(20), marker: .disc)
            case .orderedMarker: return .init(role: role, font: .monospace,
                foreground: accent, size: px(16), marker: .upperRoman)
            case .inlineCode: return .init(role: role, font: .monospace, size: px(15), surface: .solid(paper))
            case .thematicBreak: return .init(role: role, foreground: accent,
                layout: .init(before: px(0), after: px(8)))
            case .checkedMarker: return .init(role: role, foreground: accent, size: px(16), surface: .solid(fill))
            case .uncheckedMarker: return .init(role: role, foreground: accent, size: px(12), surface: .solid(fill))
            default: return .init(role: role)
            }
        }
        return .init(mode: mode, paper: paper, ink: ink, accent: accent, muted: ink, rule: accent,
            code: fill, layout: .init(leading: leading, measure: px(720), paragraphSpacing: px(20)), styles: styles)
    }
    let theme = PC.ResolvedDocumentTheme(identity: .init(
        id: UUID(uuidString: "5F0519A8-B116-4329-A017-AD3174A9A2BC")!, revision: 1,
        name: "NR09B.6c.2b native placement witness"), profile: profile,
        light: mode(.light), dark: mode(.dark), diagnostics: [])
    return try SemanticStyleSelection(snapshot: .init(encodedTheme: JSONEncoder().encode(theme)),
        mode: .light, adjustments: .init(textPercent: 100))
}

private struct PlacementPixels {
    let width: Int
    let height: Int
    let bytes: [UInt8]

    init(_ image: CGImage) throws {
        let w = image.width, h = image.height
        try #require(w > 0 && h > 0 && w <= 4096 && h <= 4096)
        var data = [UInt8](repeating: 0, count: w * h * 4)
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        try data.withUnsafeMutableBytes { raw in
            let flags = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
            let context = try #require(CGContext(data: raw.baseAddress, width: w, height: h,
                bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: flags))
            context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        width = w; height = h; bytes = data
    }

    func bounds(_ rgb: UInt32) -> CGRect {
        var minX = width, minY = height, maxX = -1, maxY = -1
        for y in 0..<height {
            for x in 0..<width {
                let i = (y * width + x) * 4
                if bytes[i + 3] >= 250 &&
                    abs(Int(bytes[i]) - Int((rgb >> 16) & 255)) <= 10 &&
                    abs(Int(bytes[i + 1]) - Int((rgb >> 8) & 255)) <= 10 &&
                    abs(Int(bytes[i + 2]) - Int(rgb & 255)) <= 10 {
                    minX = min(minX, x); maxX = max(maxX, x)
                    minY = min(minY, y); maxY = max(maxY, y)
                }
            }
        }
        guard maxX >= minX && maxY >= minY else { return .zero }
        return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
    }
}

@MainActor
private func placementImage<V: View>(_ view: V) throws -> CGImage {
    let renderer = ImageRenderer(content: view.fixedSize(horizontal: true, vertical: true)
        .background(Color.white).environment(\.colorScheme, .light)
        .environment(\.layoutDirection, .leftToRight))
    renderer.scale = 1
    renderer.isOpaque = true
    return try #require(renderer.cgImage)
}

private func retainPlacementPNG(_ image: CGImage, name: String) throws {
    guard let path = ProcessInfo.processInfo.environment["SWIFTUIMD_NATIVE_EVIDENCE_DIR"] else { return }
    let dir = URL(fileURLWithPath: path, isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let png = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
    try png.write(to: dir.appendingPathComponent("nr09b6c2b-" + name + ".png"), options: .atomic)
}

@Test @MainActor func nr09bNativeOutsideListPlacementConservesMarkersAndOneSharedGutter() throws {
    _ = NSApplication.shared
    let source = "8. first\n9. second\n10. third\n"
    let doc = PreparedDisplayDocument(try MarkdownPreparer().prepare(source))
    let block = try #require(doc.blocks.first)
    let context = SemanticRoleContextIndex(doc)
    let index = try #require(SemanticBlockSequenceIndex.prepare(doc))
    let selection = try placementSelection()
    let geometry = try #require(SemanticCompoundGeometry.list(block, context: context, selection: selection))
    let ids = index.childSequences(for: block.id)
    let placement = try #require(NativeSemanticCompoundPlacementRenderer.prepareList(
        geometry, itemSequences: ids, availableWidth: 240))
    #expect(placement.geometry == geometry)
    #expect(placement.items.map(\.sequence) == ids)
    #expect(placement.items.map(\.id) == geometry.items.map(\.id))
    #expect(placement.items.map { $0.marker.ordinaryLabel } == [
        .counter("VIII.", usedDecimalFallback: false),
        .counter("IX.", usedDecimalFallback: false),
        .counter("X.", usedDecimalFallback: false)])
    #expect(placement.markerGap == 9)
    #expect(placement.effectiveIndent >= geometry.indent)
    #expect(placement.childWidth + placement.effectiveIndent == 240)
    let image = try placementImage(NativeSemanticListPlacementView(preparation: placement) { _ in
        Rectangle().fill(Color(.sRGB, red: 0, green: 1, blue: 0)).frame(height: 32)
    })
    let pixels = try PlacementPixels(image)
    let child = pixels.bounds(0x00FF00), marker = pixels.bounds(0xFF0000)
    #expect(image.width == 240)
    #expect(marker != .zero && child != .zero)
    #expect(abs(child.minX - placement.effectiveIndent) <= 1)
    #expect(abs(child.width - placement.childWidth) <= 1)
    #expect(marker.maxX <= child.minX - 8)
    // All probe children are taller than their markers. Item gaps are
    // 0,8,8, outer spacing 4+6. No second stack spacing is permitted.
    #expect(abs(Double(image.height) - 122) <= 1)
    try retainPlacementPNG(image, name: "outside-list")
    #expect(NativeSemanticCompoundPlacementRenderer.prepareList(geometry,
        itemSequences: Array(ids.reversed()), availableWidth: 240) == nil)
    #expect(NativeSemanticCompoundPlacementRenderer.prepareList(geometry,
        itemSequences: ids, availableWidth: .infinity) == nil)
    #expect(NativeSemanticCompoundPlacementRenderer.prepareList(geometry,
        itemSequences: ids, availableWidth: 1) == nil)
    let insideSelection = try placementSelection(position: .inside)
    let inside = try #require(SemanticCompoundGeometry.list(block, context: context, selection: insideSelection))
    #expect(NativeSemanticCompoundPlacementRenderer.prepareList(inside,
        itemSequences: ids, availableWidth: 240) == nil)

    let tasks = PreparedDisplayDocument(try MarkdownPreparer().prepare("7. [x] done\n8. [ ] todo\n9. ordinary\n"))
    let taskBlock = try #require(tasks.blocks.first)
    let taskIndex = try #require(SemanticBlockSequenceIndex.prepare(tasks))
    for profile in [PC.ThemeRoleProfile.markdownV1, .markdownV2] {
        let selected = try placementSelection(profile: profile)
        let taskGeometry = try #require(SemanticCompoundGeometry.list(taskBlock,
            context: SemanticRoleContextIndex(tasks), selection: selected))
        let actual = try #require(NativeSemanticCompoundPlacementRenderer.prepareList(
            taskGeometry, itemSequences: taskIndex.childSequences(for: taskBlock.id), availableWidth: 240))
        #expect(actual.items.map { $0.geometry.checked } == [true, false, nil])
        #expect(actual.items.map { $0.marker.taskMarker } == taskGeometry.items.map(\.taskMarker))
        #expect((actual.items[0].marker.ordinaryLabel != nil) == (profile == .markdownV1))
    }
}

@Test @MainActor func nr09bNativeQuotePlacementOwnsRailSurfaceAndSpacingExactlyOnce() throws {
    _ = NSApplication.shared
    let doc = PreparedDisplayDocument(try MarkdownPreparer().prepare("> content\n"))
    let block = try #require(doc.blocks.first)
    let geometry = try #require(SemanticCompoundGeometry.quote(block,
        context: SemanticRoleContextIndex(doc), selection: placementSelection()))
    let prepared = try #require(NativeSemanticCompoundPlacementRenderer.prepareQuote(
        geometry, sequence: .quote(block.id), availableWidth: 200))
    #expect(prepared.geometry == geometry)
    #expect(prepared.sequence == .quote(block.id))
    #expect(prepared.childWidth == 184)
    #expect(prepared.surface.paint == geometry.surface)
    let image = try placementImage(NativeSemanticQuotePlacementView(preparation: prepared) { _ in
        Rectangle().fill(Color(.sRGB, red: 0, green: 1, blue: 0)).frame(height: 20)
    })
    let pixels = try PlacementPixels(image)
    let rail = pixels.bounds(0xFF0000), surface = pixels.bounds(0xCCDDEE), child = pixels.bounds(0x00FF00)
    #expect(image.width == 200 && image.height == 46)
    #expect(rail.minX == 0 && rail.width == 3 && rail.height == 36)
    #expect(surface.width == 197 && surface.height == 36)
    #expect(child.minX == 16 && child.width == 184 && child.height == 20)
    #expect(child.midY == rail.midY)
    try retainPlacementPNG(image, name: "quote")
    #expect(NativeSemanticCompoundPlacementRenderer.prepareQuote(geometry,
        sequence: .document(doc.revision), availableWidth: 200) == nil)
    #expect(NativeSemanticCompoundPlacementRenderer.prepareQuote(geometry,
        sequence: .quote(block.id), availableWidth: 16) == nil)
}

@Test @MainActor func nr09bNativeRecursivePlacementRendersActualNestedSemanticLeaves() throws {
    _ = NSApplication.shared
    let source = "> 8. First item has a long paragraph with enough ordinary words to wrap across several lines at a narrow reading width.\n> 9. Second item retains its original role path.\n"
    let doc = PreparedDisplayDocument(try MarkdownPreparer().prepare(source))
    let index = try #require(SemanticBlockSequenceIndex.prepare(doc))
    let context = SemanticRoleContextIndex(doc)
    let selection = try placementSelection()
    let quoteBlock = try #require(doc.blocks.first)
    let quoteGeometry = try #require(SemanticCompoundGeometry.quote(quoteBlock, context: context, selection: selection))
    let quoteSequence = try #require(index.sequence(.quote(quoteBlock.id)))
    let listBlock = try #require(quoteSequence.blocks.first)
    let listGeometry = try #require(SemanticCompoundGeometry.list(listBlock, context: context, selection: selection))
    let ids = index.childSequences(for: listBlock.id)
    try #require(ids.count == 2)
    var leaves: [SemanticBlockSequenceID: NativeSemanticParagraphPreparation] = [:]
    for id in ids {
        let sequence = try #require(index.sequence(id))
        try #require(sequence.blocks.count == 1)
        let leaf = try #require(sequence.blocks.first)
        #expect(context.rolePath(for: leaf.id) == [.body, .quote, .orderedList, .listItem, .paragraph])
        let preparation = try #require(try NativeSemanticParagraphRenderer.prepare(leaf, context: context, selection: selection))
        #expect(preparation.vertical.blockID == leaf.id)
        #expect(preparation.vertical.paint.revision == doc.revision)
        leaves[id] = preparation
    }
    let preparedLeaves = leaves
    func render(width: Double) throws -> CGImage {
        let quote = try #require(NativeSemanticCompoundPlacementRenderer.prepareQuote(
            quoteGeometry, sequence: quoteSequence.id, availableWidth: width))
        let list = try #require(NativeSemanticCompoundPlacementRenderer.prepareList(
            listGeometry, itemSequences: ids, availableWidth: quote.childWidth))
        return try placementImage(NativeSemanticQuotePlacementView(preparation: quote) { _ in
            NativeSemanticListPlacementView(preparation: list) { sequence in
                if let leaf = preparedLeaves[sequence] {
                    NativeSemanticParagraphView(preparation: leaf)
                }
            }
        })
    }
    let wide = try render(width: 520), narrow = try render(width: 240)
    #expect(wide.width == 520 && narrow.width == 240)
    #expect(narrow.height > wide.height)
    for image in [wide, narrow] {
        let pixels = try PlacementPixels(image)
        #expect(pixels.bounds(0xFF0000).width >= 3)
        #expect(pixels.bounds(0x663311) != .zero)
    }
    #expect(Array(doc.document.source.utf8) == Array(source.utf8))
    try retainPlacementPNG(wide, name: "nested-wide")
    try retainPlacementPNG(narrow, name: "nested-narrow")
}
#endif

#if os(macOS)
// Reuse the exact admitted placement fixture and pixel evidence helpers.
// New tests are appended; all preceding witness bytes remain untouched.

@Test @MainActor func nr09bIntegratedRecursiveRendererPreservesHierarchyWidthsAndPaint() throws {
    _ = NSApplication.shared
    let source = "# Root\n\n> Intro\n>\n> 8. First item has a long paragraph with enough ordinary words to wrap across several lines at a narrow reading width.\n>    - nested bullet\n> 9. Second item retains its original role path.\n>\n> > inner quote\n"
    let display = PreparedDisplayDocument(try MarkdownPreparer().prepare(source))
    let selected = try placementSelection()
    let plan = try #require(SemanticCompoundCompositionPlan.prepare(display, selection: selected))
    let wide = try #require(try NativeSemanticSequenceRenderer.prepare(plan, availableWidth: 520))
    let narrow = try #require(try NativeSemanticSequenceRenderer.prepare(plan, availableWidth: 240))
    for (prepared, width) in [(wide, 520.0), (narrow, 240.0)] {
        #expect(prepared.revision == display.revision && prepared.selection == selected)
        #expect(prepared.root == plan.root)
        var pending: [(SemanticBlockSequenceID, Double)] = [(plan.root, width)]
        var seenSequences = Set<SemanticBlockSequenceID>()
        var seenBlocks = Set<PreparedNodeID>()
        var quotes = 0, lists = 0, paragraphs = 0, headings = 0
        while let (id, expectedWidth) = pending.popLast() {
            try #require(seenSequences.insert(id).inserted)
            let semantic = try #require(plan.sequence(id))
            let native = try #require(prepared.sequence(id))
            #expect(native.id == semantic.id && native.parent == semantic.parent)
            #expect(native.containerBlockID == semantic.containerBlockID)
            #expect(native.breadcrumbs == semantic.breadcrumbs)
            #expect(native.availableWidth == expectedWidth)
            #expect(native.blocks.map(\.id) == semantic.blocks.map(\.id))
            for (entry, original) in zip(native.blocks, semantic.blocks) {
                #expect(seenBlocks.insert(entry.id).inserted)
                #expect(entry.rolePath == original.rolePath && entry.block.id == original.block.id)
                #expect(entry.id.revision == display.revision)
                switch (entry.content, original.content) {
                case (.quote(let placement), .quote(let geometry, let sequence)):
                    quotes += 1
                    #expect(placement.geometry == geometry && placement.sequence == sequence)
                    #expect(placement.availableWidth == expectedWidth)
                    #expect(placement.childWidth == expectedWidth - geometry.paddingStart - geometry.paddingEnd)
                    pending.append((sequence, placement.childWidth))
                case (.list(let placement), .list(let geometry, let sequences)):
                    lists += 1
                    #expect(placement.geometry == geometry)
                    #expect(placement.availableWidth == expectedWidth)
                    #expect(placement.items.map(\.sequence) == sequences)
                    #expect(placement.items.map(\.id) == geometry.items.map(\.id))
                    #expect(placement.childWidth + placement.effectiveIndent == expectedWidth)
                    pending.append(contentsOf: sequences.map { ($0, placement.childWidth) })
                case (.paragraph(let leaf), .leaf):
                    paragraphs += 1
                    guard case .paragraph(let originalText) = original.block.content else {
                        Issue.record("Expected original paragraph"); continue
                    }
                    #expect(leaf.vertical.blockID == entry.id)
                    #expect(leaf.vertical.paint.revision == display.revision)
                    #expect(leaf.vertical.paint.selection == selected)
                    #expect(leaf.vertical.paint.text.accessibleText == originalText.plainText)
                case (.heading(let leaf), .leaf):
                    headings += 1
                    #expect(leaf.blockID == entry.id && leaf.headingLevel == 1)
                    #expect(leaf.paint.revision == display.revision)
                default:
                    Issue.record("Unexpected native disposition in fully admitted fixture")
                }
            }
        }
        #expect(quotes == 2 && lists == 2 && headings == 1 && paragraphs >= 5)
    }
    let wideImage = try placementImage(NativeSemanticSequenceView(preparation: wide))
    let narrowImage = try placementImage(NativeSemanticSequenceView(preparation: narrow))
    #expect(wideImage.width == 520 && narrowImage.width == 240)
    #expect(narrowImage.height > wideImage.height)
    for image in [wideImage, narrowImage] {
        let pixels = try PlacementPixels(image)
        #expect(pixels.bounds(0xFF0000).width >= 3)
        #expect(pixels.bounds(0x663311) != .zero)
        #expect(pixels.bounds(0xCCDDEE) != .zero)
    }
    #expect(Array(display.document.source.utf8) == Array(source.utf8))
    try retainPlacementPNG(wideImage, name: "integrated-wide")
    try retainPlacementPNG(narrowImage, name: "integrated-narrow")
}

@Test @MainActor func nr09bIntegratedRecursiveRendererRoutesExactAttachmentsAndRetainsFallbackLeaves() throws {
    _ = NSApplication.shared
    let source = """
    # Document

    > ![badge](asset.png) and $x$

    | Formula | Other |
    | --- | --- |
    | $y$ | literal |

    ```mermaid
    graph LR
    A --> B
    ```

    ---

    <div>inert html</div>
    """
    let display = PreparedDisplayDocument(try MarkdownPreparer().prepare(
        source, mathRecognition: .enabledIncludingTableCells))
    let selection = try placementSelection()
    let plan = try #require(SemanticCompoundCompositionPlan.prepare(display, selection: selection))
    let root = try #require(plan.sequence(plan.root))
    let quote = try #require(root.blocks.first { if case .quote = $0.content { true } else { false } })
    let quoteID = SemanticBlockSequenceID.quote(quote.id)
    let quoteSequence = try #require(plan.sequence(quoteID))
    let paragraph = try #require(quoteSequence.blocks.first)
    guard case .paragraph(let text) = paragraph.block.content else {
        Issue.record("Expected quoted paragraph"); return
    }
    let imageRun = try #require(text.runs.first { $0.role == .imageFallback })
    let inlineMath = try #require(text.runs.first { $0.role == .mathInline })
    let table = try #require(root.blocks.first { if case .table = $0.block.content { true } else { false } })
    guard case .table(let rawTable) = table.block.content else {
        Issue.record("Expected actual typed table"); return
    }
    let cell = try #require(rawTable.rows.dropFirst().first?.cells.first)
    let tableMath = try #require(cell.content.runs.first { $0.role == .mathInline })
    func art(_ color: Color, label: String) throws -> NativeInlineAttachment {
        let metrics = try #require(InlineAttachmentMetrics(width: 40, ascent: 24, descent: 6))
        return try #require(NativeInlineAttachment(metrics: metrics,
            artwork: Image(size: CGSize(width: 40, height: 30)) { cg in
                cg.fill(Path(CGRect(x: 0, y: 0, width: 40, height: 30)), with: .color(color))
            }, accessibilityLabel: label))
    }
    let bindings = [
        imageRun.id: try art(Color(.sRGB, red: 0, green: 1, blue: 0), label: "badge"),
        inlineMath.id: try art(Color(.sRGB, red: 0, green: 0, blue: 1), label: "$x$"),
        tableMath.id: try art(Color(.sRGB, red: 0, green: 0, blue: 1), label: "$y$")
    ]
    let prepared = try #require(try NativeSemanticSequenceRenderer.prepare(
        plan, availableWidth: 520, attachments: bindings))
    let nativeRoot = try #require(prepared.sequence(prepared.root))
    #expect(nativeRoot.blocks.map(\.id) == root.blocks.map(\.id))
    let nested = try #require(prepared.sequence(quoteID))
    let leaf = try #require(nested.blocks.first)
    guard case .paragraph(let actual) = leaf.content else {
        Issue.record("Expected semantic paragraph"); return
    }
    #expect(actual.vertical.paint.text.attachmentCount == 2)
    #expect(actual.vertical.paint.text.accessibleText == "badge and $x$")
    let nativeTable = try #require(nativeRoot.blocks.first { $0.id == table.id })
    guard case .table(let measured) = nativeTable.content else {
        Issue.record("Expected measured semantic table"); return
    }
    let measuredCell = try #require(measured.rows.dropFirst().first?.cells.first)
    #expect(measuredCell.id == cell.id)
    #expect(measuredCell.paint.text.attachmentCount == 1)
    #expect(measuredCell.paint.text.accessibleText == "$y$")
    // NR09B.6c.3/6c.4: code, rule and raw HTML source leaves are semantic;
    // no legacy disposition remains in this V2 fixture.
    var fallbackCount = 0, semanticLeaves = 0
    for entry in nativeRoot.blocks {
        switch entry.content {
        case .deferred(let preview):
            // NR09B.7c.2: an inert semantic text preview, never legacy.
            fallbackCount += 1
            #expect(preview.blockID == entry.id)
        case .code(let code):
            semanticLeaves += 1
            guard case .code(let original) = entry.block.content else {
                Issue.record("Expected original code"); continue
            }
            #expect(code.literal == original.literal && code.info == original.info)
            #expect(code.diagnostics == [.codeInsetNotProjected])
        case .rule(let rule):
            semanticLeaves += 1
            #expect(rule.blockID == entry.id)
        case .rawHTML(let html):
            semanticLeaves += 1
            #expect(html.blockID == entry.id && html.literal.hasPrefix("<div>inert html</div>"))
        default: break
        }
    }
    #expect(fallbackCount == 0 && semanticLeaves == 3)
    let image = try placementImage(NativeSemanticSequenceView(preparation: prepared))
    let pixels = try PlacementPixels(image)
    #expect(pixels.bounds(0x00FF00) != .zero && pixels.bounds(0x0000FF) != .zero)
    try retainPlacementPNG(image, name: "integrated-rich")

    // Removing host bindings re-prepares the same semantic plan; no old
    // art survives and the source-backed fallback remains.
    let unbound = try #require(try NativeSemanticSequenceRenderer.prepare(plan, availableWidth: 520))
    let unboundQuote = try #require(unbound.sequence(quoteID))
    let unboundLeaf = try #require(unboundQuote.blocks.first)
    guard case .paragraph(let fallback) = unboundLeaf.content else {
        Issue.record("Expected source fallback paragraph"); return
    }
    #expect(fallback.vertical.paint.text.attachmentCount == 0)
    #expect(fallback.vertical.paint.text.accessibleText == text.plainText)
    #expect(unbound.revision == prepared.revision)
    #expect(Array(display.document.source.utf8) == Array(source.utf8))
}

@Test @MainActor func nr09bIntegratedRecursiveRendererRefusesInvalidWidthForeignBindingAndUnsupportedCompound() throws {
    _ = NSApplication.shared
    let source = "8. first\n9. second\n\n| A | B |\n| --- | --- |\n| x | y |\n"
    let display = PreparedDisplayDocument(try MarkdownPreparer().prepare(source))
    let selected = try placementSelection()
    let plan = try #require(SemanticCompoundCompositionPlan.prepare(display, selection: selected))
    // Positive control prevents a universally nil implementation passing.
    let valid = try #require(try NativeSemanticSequenceRenderer.prepare(plan, availableWidth: 320))
    #expect(valid.revision == display.revision)
    #expect(try NativeSemanticSequenceRenderer.prepare(plan, availableWidth: 0) == nil)
    #expect(try NativeSemanticSequenceRenderer.prepare(plan, availableWidth: .infinity) == nil)
    #expect(try NativeSemanticSequenceRenderer.prepare(plan, availableWidth: 1) == nil)
    let inside = try placementSelection(position: .inside)
    let insidePlan = try #require(SemanticCompoundCompositionPlan.prepare(display, selection: inside))
    #expect(try NativeSemanticSequenceRenderer.prepare(insidePlan, availableWidth: 320) == nil)

    let foreign = PreparedDisplayDocument(try MarkdownPreparer().prepare("![foreign](x.png)"))
    let foreignBlock = try #require(foreign.blocks.first)
    guard case .paragraph(let foreignText) = foreignBlock.content else {
        Issue.record("Expected foreign image"); return
    }
    let foreignRun = try #require(foreignText.runs.first)
    let metrics = try #require(InlineAttachmentMetrics(width: 20, ascent: 15, descent: 5))
    let art = try #require(NativeInlineAttachment(metrics: metrics,
        artwork: Image(size: CGSize(width: 20, height: 20)) { _ in },
        accessibilityLabel: "foreign"))
    #expect(throws: InlineAttachmentBindingError.unknownOccurrence(foreignRun.id)) {
        try NativeSemanticSequenceRenderer.prepare(plan, availableWidth: 320, attachments: [foreignRun.id: art])
    }
    #expect(valid.sequence(.document(foreign.revision)) == nil)

    // NR09B.7c.1: V1 is refused explicitly for whole and focused
    // document presentation, never retained through a legacy table.
    let legacySelection = try placementSelection(profile: .markdownV1)
    let legacyPlan = try #require(SemanticCompoundCompositionPlan.prepare(display, selection: legacySelection))
    #expect(throws: NativeSemanticProfileRefusal.markdownV1) {
        try NativeSemanticSequenceRenderer.prepare(legacyPlan, availableWidth: 320)
    }
    #expect(throws: NativeSemanticProfileRefusal.markdownV1) {
        try NativeSemanticSequenceRenderer.prepareFocused(legacyPlan, focusing: legacyPlan.root,
            availableWidth: 320)
    }
}
#endif

#if os(macOS)
// NR09B.6c.2c.1: same-width structural focus on one exact preparation.
// All original integrated renderer and placement witnesses are retained.

@Test @MainActor func nr09bFocusedSequenceReusesRootAndActualNestedContent() throws {
    _ = NSApplication.shared
    let source = "# Root\n\n> Intro\n>\n> 8. Focused item with enough ordinary words to wrap at this width.\n> 9. Sibling item\n"
    let display = PreparedDisplayDocument(try MarkdownPreparer().prepare(source))
    let selected = try placementSelection()
    let plan = try #require(SemanticCompoundCompositionPlan.prepare(display, selection: selected))
    let prepared = try #require(try NativeSemanticSequenceRenderer.prepare(plan, availableWidth: 420))
    let root = try #require(prepared.sequence(prepared.root))
    let rootView = NativeSemanticSequenceView(preparation: prepared)
    #expect(rootView.sequenceID == prepared.root)
    let focusedRoot = try #require(NativeSemanticSequenceView(
        preparation: prepared, focusing: prepared.root))
    #expect(focusedRoot.sequenceID == prepared.root)
    let rootImage = try placementImage(rootView)
    let rootFocusImage = try placementImage(focusedRoot)
    let rootPixels = try PlacementPixels(rootImage)
    let rootFocusPixels = try PlacementPixels(rootFocusImage)
    #expect(rootImage.width == rootFocusImage.width && rootImage.height == rootFocusImage.height)
    #expect(rootPixels.bytes == rootFocusPixels.bytes)

    let quote = try #require(root.blocks.first { if case .quote = $0.content { true } else { false } })
    guard case .quote(let quotePlacement) = quote.content else {
        Issue.record("Expected original quote"); return
    }
    let quoteSequence = try #require(prepared.sequence(quotePlacement.sequence))
    let list = try #require(quoteSequence.blocks.first { if case .list = $0.content { true } else { false } })
    guard case .list(let listPlacement) = list.content else {
        Issue.record("Expected ordered list"); return
    }
    let item = try #require(listPlacement.items.first)
    let actual = try #require(prepared.sequence(item.sequence))
    let view = try #require(NativeSemanticSequenceView(preparation: prepared, focusing: item.sequence))
    #expect(view.sequenceID == item.sequence)
    #expect(view.preparation.revision == display.revision && view.preparation.selection == selected)
    let focused = try #require(view.preparation.sequence(view.sequenceID))
    #expect(focused.breadcrumbs == [prepared.root, quotePlacement.sequence, item.sequence])
    #expect(focused.parent == quoteSequence.id && focused.containerBlockID == list.id)
    #expect(focused.blocks.map(\.id) == actual.blocks.map(\.id))
    #expect(focused.availableWidth == listPlacement.childWidth)
    try #require(focused.blocks.count == 1)
    let leaf = try #require(focused.blocks.first)
    #expect(leaf.rolePath == [.body, .quote, .orderedList, .listItem, .paragraph])
    guard case .paragraph(let paragraph) = leaf.content else {
        Issue.record("Expected original semantic paragraph"); return
    }
    #expect(paragraph.vertical.blockID == leaf.id)
    #expect(paragraph.vertical.paint.selection == selected)
    let expected = try placementImage(
        NativeSemanticParagraphView(preparation: paragraph)
            .frame(width: CGFloat(focused.availableWidth), alignment: .leading))
    let image = try placementImage(view)
    let pixels = try PlacementPixels(image)
    let expectedPixels = try PlacementPixels(expected)
    #expect(abs(Double(image.width) - focused.availableWidth) <= 1)
    #expect(image.width == expected.width && image.height == expected.height)
    #expect(pixels.bytes == expectedPixels.bytes)
    #expect(pixels.bounds(0x663311) != .zero)
    #expect(pixels.bounds(0xFF0000) == .zero && pixels.bounds(0xCCDDEE) == .zero)
    #expect(rootPixels.bounds(0xFF0000) != .zero && rootPixels.bounds(0xCCDDEE) != .zero)
    #expect(image.height < rootImage.height)
    let restored = try placementImage(rootView)
    let restoredPixels = try PlacementPixels(restored)
    #expect(restoredPixels.bytes == rootPixels.bytes)
    #expect(Array(display.document.source.utf8) == Array(source.utf8))
    try retainPlacementPNG(rootImage, name: "focus-root")
    try retainPlacementPNG(image, name: "focus-item")
}

@Test @MainActor func nr09bFocusedSequenceKeepsAdmittedAttachmentsAndCurrentPreparation() throws {
    _ = NSApplication.shared
    let source = "# Outside\n\n> ![badge](asset.png) and $x$\n"
    let display = PreparedDisplayDocument(try MarkdownPreparer().prepare(source, mathRecognition: .enabled))
    let selected = try placementSelection()
    let plan = try #require(SemanticCompoundCompositionPlan.prepare(display, selection: selected))
    let root = try #require(plan.sequence(plan.root))
    let quote = try #require(root.blocks.first { if case .quote = $0.content { true } else { false } })
    let target = SemanticBlockSequenceID.quote(quote.id)
    let raw = try #require(plan.sequence(target))
    let entry = try #require(raw.blocks.first)
    guard case .paragraph(let projection) = entry.block.content else {
        Issue.record("Expected quoted inline sequence"); return
    }
    let imageRun = try #require(projection.runs.first { $0.role == .imageFallback })
    let mathRun = try #require(projection.runs.first { $0.role == .mathInline })
    func art(_ color: Color, label: String) throws -> NativeInlineAttachment {
        let metrics = try #require(InlineAttachmentMetrics(width: 40, ascent: 24, descent: 6))
        return try #require(NativeInlineAttachment(metrics: metrics,
            artwork: Image(size: CGSize(width: 40, height: 30)) { cg in
                cg.fill(Path(CGRect(x: 0, y: 0, width: 40, height: 30)), with: .color(color))
            }, accessibilityLabel: label))
    }
    let bindings = [
        imageRun.id: try art(Color(.sRGB, red: 0, green: 1, blue: 0), label: "badge"),
        mathRun.id: try art(Color(.sRGB, red: 0, green: 0, blue: 1), label: "$x$")
    ]
    let prepared = try #require(try NativeSemanticSequenceRenderer.prepare(plan,
        availableWidth: 420, attachments: bindings))
    let view = try #require(NativeSemanticSequenceView(preparation: prepared, focusing: target))
    let focused = try #require(view.preparation.sequence(view.sequenceID))
    let leaf = try #require(focused.blocks.first)
    guard case .paragraph(let paragraph) = leaf.content else {
        Issue.record("Expected prepared paragraph"); return
    }
    #expect(leaf.id == entry.id && leaf.rolePath == entry.rolePath)
    #expect(paragraph.vertical.paint.text.attachmentCount == 2)
    #expect(paragraph.vertical.paint.text.accessibleText == "badge and $x$")
    let bound = try placementImage(view)
    let boundPixels = try PlacementPixels(bound)
    #expect(boundPixels.bounds(0x00FF00) != .zero && boundPixels.bounds(0x0000FF) != .zero)
    #expect(boundPixels.bounds(0xFF0000) == .zero)
    // The full quote surface is not part of this focus. Compare against
    // the actual prepared leaf at the same width: tolerant RGB matching
    // can otherwise mistake antialiased foreground edges for surface ink.
    let direct = try placementImage(
        NativeSemanticParagraphView(preparation: paragraph)
            .frame(width: CGFloat(focused.availableWidth), alignment: .leading))
    let directPixels = try PlacementPixels(direct)
    #expect(bound.width == direct.width && bound.height == direct.height)
    #expect(boundPixels.bytes == directPixels.bytes)

    // Same semantic revision, new explicit native preparation: revoked
    // art and new width must be taken from this preparation, not old focus.
    let unbound = try #require(try NativeSemanticSequenceRenderer.prepare(plan, availableWidth: 300))
    let current = try #require(NativeSemanticSequenceView(preparation: unbound, focusing: target))
    let currentSequence = try #require(current.preparation.sequence(current.sequenceID))
    let currentLeaf = try #require(currentSequence.blocks.first)
    guard case .paragraph(let fallback) = currentLeaf.content else {
        Issue.record("Expected fallback paragraph"); return
    }
    #expect(current.preparation.revision == view.preparation.revision)
    #expect(currentLeaf.id == leaf.id && currentLeaf.rolePath == leaf.rolePath)
    #expect(currentSequence.availableWidth == 284 && focused.availableWidth == 404)
    #expect(fallback.vertical.paint.text.attachmentCount == 0)
    #expect(fallback.vertical.paint.text.accessibleText == projection.plainText)
    let revoked = try placementImage(current)
    let revokedPixels = try PlacementPixels(revoked)
    #expect(revokedPixels.bounds(0x00FF00) == .zero && revokedPixels.bounds(0x0000FF) == .zero)
    #expect(abs(Double(revoked.width) - currentSequence.availableWidth) <= 1)
    #expect(paragraph.vertical.paint.text.attachmentCount == 2)
    try retainPlacementPNG(bound, name: "focus-bound")
    try retainPlacementPNG(revoked, name: "focus-revoked")
}

@Test @MainActor func nr09bFocusedSequenceRefusesForeignAndUnadmittedTargets() throws {
    _ = NSApplication.shared
    let source = "First[^b].\n\n> Quote\n\n| A | B |\n| --- | --- |\n| x | y |\n\n[^b]: Note.\n"
    let display = PreparedDisplayDocument(try MarkdownPreparer().prepare(source,
        configuration: .init(extensions: .gfm, options: [.footnotes])))
    let selection = try placementSelection()
    let plan = try #require(SemanticCompoundCompositionPlan.prepare(display, selection: selection))
    let prepared = try #require(try NativeSemanticSequenceRenderer.prepare(plan, availableWidth: 420))
    let root = try #require(prepared.sequence(prepared.root))
    let quote = try #require(root.blocks.first { if case .quote = $0.content { true } else { false } })
    let table = try #require(root.blocks.first { if case .table = $0.content { true } else { false } })
    let note = try #require(root.blocks.first {
        if case .deferred(let preview) = $0.block.content { return preview.kind == .footnote }
        return false
    })
    let valid = try #require(NativeSemanticSequenceView(
        preparation: prepared, focusing: .quote(quote.id)))
    #expect(valid.sequenceID == .quote(quote.id))
    #expect(NativeSemanticSequenceView(preparation: prepared, focusing: .quote(table.id)) == nil)
    #expect(NativeSemanticSequenceView(preparation: prepared, focusing: .listItem(quote.id)) == nil)
    #expect(NativeSemanticSequenceView(preparation: prepared, focusing: .footnote(note.id)) == nil)

    // NR10.5 R2a: a foreign revision needs genuinely different input bytes.
    let foreign = PreparedDisplayDocument(try MarkdownPreparer().prepare(source + "\n",
        configuration: .init(extensions: .gfm, options: [.footnotes])))
    let foreignPlan = try #require(SemanticCompoundCompositionPlan.prepare(foreign, selection: selection))
    let foreignPreparation = try #require(try NativeSemanticSequenceRenderer.prepare(
        foreignPlan, availableWidth: 420))
    #expect(foreignPreparation.revision != prepared.revision)
    #expect(NativeSemanticSequenceView(preparation: prepared, focusing: foreignPreparation.root) == nil)
    #expect(NativeSemanticSequenceView(preparation: foreignPreparation, focusing: valid.sequenceID) == nil)
    #expect(NativeSemanticSequenceView(preparation: foreignPreparation, focusing: prepared.root) == nil)
    let rootView = try #require(NativeSemanticSequenceView(preparation: prepared, focusing: prepared.root))
    #expect(rootView.sequenceID == prepared.root)
    #expect(Array(display.document.source.utf8) == Array(source.utf8))
}
#endif

#if os(macOS)
// NR09B.6c.2c.2: explicit width-sensitive preparation of the original
// semantic subtree, distinct from the already qualified same-width focus.

@Test @MainActor func nr09bExpandedFocusReflowsActualSubtreeAndConservesAncestorContext() throws {
    _ = NSApplication.shared
    let source = "# Root\n\n> Intro\n>\n> 8. This focused item retains its original role path, while a longer reading paragraph demonstrates how the very same text wraps across fewer native lines after the available width increases. It must not be scaled or rendered as a newly parsed document.\n>    - nested bullet with its own original role context\n> 9. Sibling item\n"
    let display = PreparedDisplayDocument(try MarkdownPreparer().prepare(source))
    let selected = try placementSelection()
    let plan = try #require(SemanticCompoundCompositionPlan.prepare(display, selection: selected))
    let document = try #require(try NativeSemanticSequenceRenderer.prepare(plan, availableWidth: 260))
    let root = try #require(document.sequence(document.root))
    let quote = try #require(root.blocks.first { if case .quote = $0.content { true } else { false } })
    guard case .quote(let quotePlacement) = quote.content else {
        Issue.record("Expected original quote"); return
    }
    let quoted = try #require(document.sequence(quotePlacement.sequence))
    let list = try #require(quoted.blocks.first { if case .list = $0.content { true } else { false } })
    guard case .list(let listPlacement) = list.content else {
        Issue.record("Expected original ordered list"); return
    }
    try #require(listPlacement.items.count == 2)
    let target = listPlacement.items[0].sequence
    let sibling = listPlacement.items[1].sequence
    let original = try #require(document.sequence(target))
    let beforeView = try #require(NativeSemanticSequenceView(preparation: document, focusing: target))
    let narrowImage = try placementImage(beforeView)

    let same = try #require(try NativeSemanticSequenceRenderer.prepareFocused(
        plan, focusing: target, availableWidth: original.availableWidth))
    let wide = try #require(try NativeSemanticSequenceRenderer.prepareFocused(
        plan, focusing: target, availableWidth: 520))
    #expect(wide.revision == display.revision && wide.selection == selected)
    #expect(wide.documentRoot == document.root && wide.focus == target)
    #expect(wide.sequence(document.root) == nil)
    #expect(wide.sequence(quoted.id) == nil && wide.sequence(sibling) == nil)

    let focused = try #require(wide.sequence(target))
    #expect(focused.availableWidth == 520 && original.availableWidth < 260)
    #expect(focused.parent == original.parent && focused.containerBlockID == original.containerBlockID)
    #expect(focused.breadcrumbs == [document.root, quoted.id, target])
    #expect(focused.blocks.map(\.id) == original.blocks.map(\.id))
    #expect(focused.blocks.map(\.rolePath) == original.blocks.map(\.rolePath))
    let paragraph = try #require(focused.blocks.first)
    let oldParagraph = try #require(original.blocks.first)
    guard case .paragraph(let leaf) = paragraph.content,
          case .paragraph(let oldLeaf) = oldParagraph.content else {
        Issue.record("Expected original semantic paragraph"); return
    }
    #expect(paragraph.rolePath == [.body, .quote, .orderedList, .listItem, .paragraph])
    #expect(leaf.vertical.blockID == oldLeaf.vertical.blockID)
    #expect(leaf.vertical.paint.selection == selected)
    #expect(leaf.vertical.paint.text.accessibleText == oldLeaf.vertical.paint.text.accessibleText)
    #expect(leaf.vertical.geometry.requestedBaselinePoints == oldLeaf.vertical.geometry.requestedBaselinePoints)

    let nested = try #require(focused.blocks.first { if case .list = $0.content { true } else { false } })
    let originalNested = try #require(original.blocks.first { $0.id == nested.id })
    guard case .list(let expandedList) = nested.content,
          case .list(let oldList) = originalNested.content else {
        Issue.record("Expected original nested list"); return
    }
    #expect(expandedList.geometry == oldList.geometry)
    #expect(expandedList.availableWidth == 520)
    #expect(expandedList.childWidth > oldList.childWidth)
    #expect(expandedList.childWidth + expandedList.effectiveIndent == 520)
    let nestedItem = try #require(expandedList.items.first)
    let expandedChild = try #require(wide.sequence(nestedItem.sequence))
    let originalChild = try #require(document.sequence(nestedItem.sequence))
    #expect(expandedChild.availableWidth == expandedList.childWidth)
    #expect(expandedChild.breadcrumbs == originalChild.breadcrumbs)
    #expect(expandedChild.blocks.map(\.id) == originalChild.blocks.map(\.id))
    #expect(expandedChild.blocks.map(\.rolePath) == originalChild.blocks.map(\.rolePath))

    let sameImage = try placementImage(NativeSemanticFocusedSequenceView(preparation: same))
    let wideImage = try placementImage(NativeSemanticFocusedSequenceView(preparation: wide))
    let narrowPixels = try PlacementPixels(narrowImage)
    let samePixels = try PlacementPixels(sameImage)
    let widePixels = try PlacementPixels(wideImage)
    #expect(sameImage.width == narrowImage.width && sameImage.height == narrowImage.height)
    #expect(samePixels.bytes == narrowPixels.bytes)
    #expect(wideImage.width == 520 && wideImage.height < narrowImage.height)
    #expect(widePixels.bounds(0x663311) != .zero)
    let restored = try placementImage(beforeView)
    let restoredPixels = try PlacementPixels(restored)
    #expect(restoredPixels.bytes == narrowPixels.bytes)
    #expect(Array(display.document.source.utf8) == Array(source.utf8))
    try retainPlacementPNG(narrowImage, name: "focus-reflow-narrow")
    try retainPlacementPNG(wideImage, name: "focus-reflow-wide")
}

@Test @MainActor func nr09bExpandedFocusRemeasuresTableAndConservesCurrentScopedArt() throws {
    _ = NSApplication.shared
    let source = """
    ![outside](outside.png)

    > ![badge](asset.png)
    >
    > | Formula | Other |
    > | --- | --- |
    > | $y$ | z |
    """
    let display = PreparedDisplayDocument(try MarkdownPreparer().prepare(
        source, mathRecognition: .enabledIncludingTableCells))
    let selection = try placementSelection()
    let plan = try #require(SemanticCompoundCompositionPlan.prepare(display, selection: selection))
    let root = try #require(plan.sequence(plan.root))
    let outside = try #require(root.blocks.first)
    guard case .paragraph(let outsideText) = outside.block.content else {
        Issue.record("Expected outside image paragraph"); return
    }
    let outsideRun = try #require(outsideText.runs.first { $0.role == .imageFallback })
    let quote = try #require(root.blocks.first { if case .quote = $0.content { true } else { false } })
    let target = SemanticBlockSequenceID.quote(quote.id)
    let raw = try #require(plan.sequence(target))
    let paragraph = try #require(raw.blocks.first)
    guard case .paragraph(let text) = paragraph.block.content else {
        Issue.record("Expected quoted image paragraph"); return
    }
    let imageRun = try #require(text.runs.first { $0.role == .imageFallback })
    let table = try #require(raw.blocks.first { if case .table = $0.block.content { true } else { false } })
    guard case .table(let originalTable) = table.block.content else {
        Issue.record("Expected original quote table"); return
    }
    let cell = try #require(originalTable.rows.dropFirst().first?.cells.first)
    let formula = try #require(cell.content.runs.first { $0.role == .mathInline })
    func art(_ color: Color, width: Double, label: String) throws -> NativeInlineAttachment {
        let metrics = try #require(InlineAttachmentMetrics(width: width, ascent: 24, descent: 6))
        return try #require(NativeInlineAttachment(metrics: metrics,
            artwork: Image(size: CGSize(width: width, height: 30)) { cg in
                cg.fill(Path(CGRect(x: 0, y: 0, width: width, height: 30)), with: .color(color))
            }, accessibilityLabel: label))
    }
    let badge = try art(Color(.sRGB, red: 0, green: 1, blue: 0), width: 40, label: "badge")
    let math = try art(Color(.sRGB, red: 0, green: 0, blue: 1), width: 180, label: "$y$")
    let bindings = [imageRun.id: badge, formula.id: math]
    let document = try #require(try NativeSemanticSequenceRenderer.prepare(plan,
        availableWidth: 200, attachments: bindings))
    let old = try #require(document.sequence(target))
    let oldTableBlock = try #require(old.blocks.first { $0.id == table.id })
    guard case .table(let oldTable) = oldTableBlock.content else {
        Issue.record("Expected original measured table"); return
    }
    #expect(old.availableWidth == 184)
    #expect(oldTable.tracks.viewportWidth == 184 && oldTable.tracks.requiresHorizontalScroll)

    let wide = try #require(try NativeSemanticSequenceRenderer.prepareFocused(
        plan, focusing: target, availableWidth: 520, attachments: bindings))
    let focused = try #require(wide.sequence(target))
    let wideTableBlock = try #require(focused.blocks.first { $0.id == table.id })
    guard case .table(let wideTable) = wideTableBlock.content else {
        Issue.record("Expected expanded measured table"); return
    }
    #expect(wideTable.geometry == oldTable.geometry)
    #expect(wideTable.tracks.viewportWidth == 520 && !wideTable.tracks.requiresHorizontalScroll)
    #expect(wideTable.tracks.contentWidth == 520)
    #expect(wideTable.tracks.columnWidths != oldTable.tracks.columnWidths)
    let wideCell = try #require(wideTable.rows.dropFirst().first?.cells.first)
    #expect(wideCell.id == cell.id && wideCell.paint.text.attachmentCount == 1)
    #expect(wideCell.paint.text.accessibleText == "$y$")
    let wideParagraph = try #require(focused.blocks.first)
    guard case .paragraph(let leaf) = wideParagraph.content else {
        Issue.record("Expected expanded prepared paragraph"); return
    }
    #expect(leaf.vertical.paint.text.attachmentCount == 1)
    #expect(leaf.vertical.paint.text.accessibleText == "badge")
    #expect(wideParagraph.id == paragraph.id && wideParagraph.rolePath == paragraph.rolePath)
    let bound = try placementImage(NativeSemanticFocusedSequenceView(preparation: wide))
    let pixels = try PlacementPixels(bound)
    #expect(bound.width == 520)
    #expect(pixels.bounds(0x00FF00) != .zero && pixels.bounds(0x0000FF) != .zero)

    let revoked = try #require(try NativeSemanticSequenceRenderer.prepareFocused(
        plan, focusing: target, availableWidth: 520))
    let revokedSequence = try #require(revoked.sequence(target))
    let revokedBlock = try #require(revokedSequence.blocks.first)
    guard case .paragraph(let fallback) = revokedBlock.content else {
        Issue.record("Expected revoked paragraph"); return
    }
    #expect(revoked.revision == wide.revision && revokedBlock.id == wideParagraph.id)
    #expect(fallback.vertical.paint.text.attachmentCount == 0)
    #expect(fallback.vertical.paint.text.accessibleText == text.plainText)
    let revokedTableBlock = try #require(revokedSequence.blocks.first { $0.id == table.id })
    guard case .table(let revokedTable) = revokedTableBlock.content else {
        Issue.record("Expected revoked table"); return
    }
    let revokedCell = try #require(revokedTable.rows.dropFirst().first?.cells.first)
    #expect(revokedCell.id == cell.id && revokedCell.paint.text.attachmentCount == 0)
    #expect(revokedCell.paint.text.accessibleText == cell.content.plainText)
    let revokedImage = try placementImage(NativeSemanticFocusedSequenceView(preparation: revoked))
    let revokedPixels = try PlacementPixels(revokedImage)
    #expect(revokedPixels.bounds(0x00FF00) == .zero && revokedPixels.bounds(0x0000FF) == .zero)
    #expect(oldTable.tracks.requiresHorizontalScroll && wideTable.tracks.viewportWidth == 520)
    #expect(leaf.vertical.paint.text.attachmentCount == 1)

    var overbroad = bindings
    overbroad[outsideRun.id] = badge
    #expect(throws: InlineAttachmentBindingError.unknownOccurrence(outsideRun.id)) {
        try NativeSemanticSequenceRenderer.prepareFocused(
            plan, focusing: target, availableWidth: 520, attachments: overbroad)
    }
    #expect(Array(display.document.source.utf8) == Array(source.utf8))
    try retainPlacementPNG(bound, name: "focus-reflow-rich")
    try retainPlacementPNG(revokedImage, name: "focus-reflow-revoked")
}

@Test @MainActor func nr09bExpandedFocusAdmitsOnlyOriginalTargetsAndSkipsUnsupportedSiblings() throws {
    _ = NSApplication.shared
    let source = "> Readable quote.\n\n8. Outside item\n9. Other outside item\n"
    let display = PreparedDisplayDocument(try MarkdownPreparer().prepare(source))
    let selected = try placementSelection()
    let plan = try #require(SemanticCompoundCompositionPlan.prepare(display, selection: selected))
    let whole = try #require(try NativeSemanticSequenceRenderer.prepare(plan, availableWidth: 420))
    let explicitRoot = try #require(try NativeSemanticSequenceRenderer.prepareFocused(
        plan, focusing: plan.root, availableWidth: 420))
    #expect(explicitRoot.documentRoot == plan.root && explicitRoot.focus == plan.root)
    let wholeImage = try placementImage(NativeSemanticSequenceView(preparation: whole))
    let explicitImage = try placementImage(NativeSemanticFocusedSequenceView(preparation: explicitRoot))
    let wholePixels = try PlacementPixels(wholeImage)
    let explicitPixels = try PlacementPixels(explicitImage)
    #expect(wholeImage.width == explicitImage.width && wholeImage.height == explicitImage.height)
    #expect(wholePixels.bytes == explicitPixels.bytes)

    let root = try #require(plan.sequence(plan.root))
    let quote = try #require(root.blocks.first)
    let list = try #require(root.blocks.last)
    let target = SemanticBlockSequenceID.quote(quote.id)
    let inside = try placementSelection(position: .inside)
    let insidePlan = try #require(SemanticCompoundCompositionPlan.prepare(display, selection: inside))
    #expect(try NativeSemanticSequenceRenderer.prepare(insidePlan, availableWidth: 420) == nil)
    // Refusal of unrelated outside content must not prevent a valid
    // focused subtree from being prepared on its own.
    let isolated = try #require(try NativeSemanticSequenceRenderer.prepareFocused(
        insidePlan, focusing: target, availableWidth: 520))
    let actual = try #require(isolated.sequence(target))
    #expect(isolated.selection == inside && isolated.revision == display.revision)
    #expect(actual.availableWidth == 520 && actual.parent == plan.root)
    #expect(actual.breadcrumbs == [plan.root, target])
    #expect(isolated.sequence(plan.root) == nil)
    #expect(try NativeSemanticSequenceRenderer.prepareFocused(
        insidePlan, focusing: plan.root, availableWidth: 520) == nil)
    #expect(try NativeSemanticSequenceRenderer.prepareFocused(
        plan, focusing: .quote(list.id), availableWidth: 520) == nil)
    #expect(try NativeSemanticSequenceRenderer.prepareFocused(
        plan, focusing: target, availableWidth: 0) == nil)
    #expect(try NativeSemanticSequenceRenderer.prepareFocused(
        plan, focusing: target, availableWidth: .infinity) == nil)
    #expect(try NativeSemanticSequenceRenderer.prepareFocused(
        plan, focusing: target, availableWidth: SemanticTableTrackLayout.maximumExtent + 1) == nil)

    let foreign = PreparedDisplayDocument(try MarkdownPreparer().prepare("![foreign](x.png)"))
    let foreignBlock = try #require(foreign.blocks.first)
    guard case .paragraph(let foreignText) = foreignBlock.content else {
        Issue.record("Expected foreign image"); return
    }
    let foreignRun = try #require(foreignText.runs.first)
    #expect(try NativeSemanticSequenceRenderer.prepareFocused(
        plan, focusing: .document(foreign.revision), availableWidth: 520) == nil)
    let metrics = try #require(InlineAttachmentMetrics(width: 20, ascent: 15, descent: 5))
    let art = try #require(NativeInlineAttachment(metrics: metrics,
        artwork: Image(size: CGSize(width: 20, height: 20)) { _ in },
        accessibilityLabel: "foreign"))
    #expect(throws: InlineAttachmentBindingError.unknownOccurrence(foreignRun.id)) {
        try NativeSemanticSequenceRenderer.prepareFocused(
            plan, focusing: target, availableWidth: 520, attachments: [foreignRun.id: art])
    }
    let originalQuote = try #require(plan.sequence(target))
    let paragraph = try #require(originalQuote.blocks.first)
    guard case .paragraph(let text) = paragraph.block.content else {
        Issue.record("Expected ordinary paragraph"); return
    }
    let ordinary = try #require(text.runs.first { $0.role == .text })
    #expect(throws: InlineAttachmentBindingError.unsupportedRole(ordinary.id)) {
        try NativeSemanticSequenceRenderer.prepareFocused(
            plan, focusing: target, availableWidth: 520, attachments: [ordinary.id: art])
    }
    #expect(Array(display.document.source.utf8) == Array(source.utf8))
}
#endif

#if os(macOS)
// NR09B.6c.2c.3a: native semantic navigation session and button chrome.
// The actual renderer, prior witness file prefix and all gates are conserved.

@Test @MainActor func nr09bSemanticNavigationTraversesOriginalChildrenAndRejectsStaleActions() throws {
    _ = NSApplication.shared
    let source = "# Document\n\n> Introduction\n>\n> 8. First item with a substantial reading paragraph.\n>    - nested bullet\n> 9. Second item\n\n- Outside sibling\n"
    let display = PreparedDisplayDocument(try MarkdownPreparer().prepare(source))
    let selected = try placementSelection()
    let plan = try #require(SemanticCompoundCompositionPlan.prepare(display, selection: selected))
    let session = try #require(try NativeSemanticReaderNavigation(plan, availableWidth: 520))
    let initial = session.snapshot
    let rawRoot = try #require(plan.sequence(plan.root))
    let quote = try #require(rawRoot.blocks.first { if case .quote = $0.content { true } else { false } })
    let outside = try #require(rawRoot.blocks.first { if case .list = $0.content { true } else { false } })
    guard case .quote(_, let quoteID) = quote.content,
          case .list(_, let outsideIDs) = outside.content else {
        Issue.record("Expected original root containers"); return
    }
    let outsideID = try #require(outsideIDs.first)
    #expect(initial.preparation.focus == plan.root && initial.preparation.revision == display.revision)
    #expect(initial.preparation.selection == selected)
    #expect(initial.breadcrumbs.map(\.id) == [plan.root])
    #expect(initial.breadcrumbs.map(\.title) == ["Document"])
    #expect(initial.destinations.map(\.id) == [quoteID, outsideID])
    #expect(initial.destinations.map(\.containerBlockID) == [quote.id, outside.id])
    #expect(!initial.canGoBack)
    let rootImage = try placementImage(NativeSemanticFocusedSequenceView(preparation: initial.preparation))
    #expect(try !session.perform(.back, from: initial.token))
    #expect(session.snapshot.token == initial.token)

    #expect(try session.perform(.enter(quoteID), from: initial.token))
    let quoted = session.snapshot
    #expect(quoted.token != initial.token && quoted.preparation.focus == quoteID)
    #expect(quoted.breadcrumbs.map(\.id) == [plan.root, quoteID] && quoted.canGoBack)
    let quotedPlan = try #require(plan.sequence(quoteID))
    let list = try #require(quotedPlan.blocks.first { if case .list = $0.content { true } else { false } })
    guard case .list(let geometry, let itemIDs) = list.content else {
        Issue.record("Expected original ordered list"); return
    }
    try #require(itemIDs.count == 2)
    #expect(quoted.destinations.map(\.id) == itemIDs)
    #expect(quoted.destinations.map(\.containerBlockID) == [list.id, list.id])
    #expect(quoted.destinations.map(\.title) == geometry.items.map { "Item " + $0.originalMarker.text })
    #expect(try !session.perform(.enter(outsideID), from: quoted.token))
    #expect(try !session.perform(.ancestor(outsideID), from: quoted.token))
    #expect(try !session.perform(.enter(itemIDs[0]), from: initial.token))
    #expect(session.snapshot.token == quoted.token)

    #expect(try session.perform(.enter(itemIDs[0]), from: quoted.token))
    let item = session.snapshot
    #expect(item.preparation.focus == itemIDs[0])
    #expect(item.breadcrumbs.map(\.id) == [plan.root, quoteID, itemIDs[0]])
    #expect(item.breadcrumbs.last?.title == "Item 8.")
    let focused = try #require(item.preparation.sequence(itemIDs[0]))
    let original = try #require(plan.sequence(itemIDs[0]))
    #expect(focused.availableWidth == 520)
    #expect(focused.blocks.map(\.id) == original.blocks.map(\.id))
    #expect(focused.blocks.map(\.rolePath) == original.blocks.map(\.rolePath))
    #expect(item.preparation.sequence(itemIDs[1]) == nil)
    #expect(item.preparation.sequence(plan.root) == nil)
    let nested = try #require(original.blocks.first { if case .list = $0.content { true } else { false } })
    guard case .list(_, let nestedIDs) = nested.content else {
        Issue.record("Expected nested bullet"); return
    }
    #expect(item.destinations.map(\.id) == nestedIDs)
    #expect(try !session.perform(.enter(itemIDs[1]), from: item.token))
    #expect(try !session.perform(.ancestor(itemIDs[0]), from: item.token))
    #expect(session.snapshot.token == item.token)

    #expect(try session.perform(.back, from: item.token))
    let returnedQuote = session.snapshot
    #expect(returnedQuote.preparation.focus == quoteID && returnedQuote.token != quoted.token)
    // A previous action on the same focus ID still has the old generation.
    #expect(try !session.perform(.enter(itemIDs[0]), from: quoted.token))
    #expect(session.snapshot.token == returnedQuote.token)
    #expect(try session.perform(.enter(itemIDs[0]), from: returnedQuote.token))
    #expect(try session.perform(.ancestor(plan.root), from: session.snapshot.token))
    let restored = session.snapshot
    #expect(restored.preparation.focus == plan.root && !restored.canGoBack)
    #expect(restored.destinations == initial.destinations)
    let restoredImage = try placementImage(NativeSemanticFocusedSequenceView(preparation: restored.preparation))
    let rootPixels = try PlacementPixels(rootImage)
    let restoredPixels = try PlacementPixels(restoredImage)
    #expect(rootImage.width == restoredImage.width && rootImage.height == restoredImage.height)
    #expect(rootPixels.bytes == restoredPixels.bytes)
    #expect(Array(display.document.source.utf8) == Array(source.utf8))
}

@Test @MainActor func nr09bSemanticNavigationScopesAdmittedArtAndRejectsObsoleteSessions() throws {
    _ = NSApplication.shared
    let source = "![outside](outside.png)\n\n> ![inside](inside.png) and $x$\n"
    let display = PreparedDisplayDocument(try MarkdownPreparer().prepare(source, mathRecognition: .enabled))
    let selection = try placementSelection()
    let plan = try #require(SemanticCompoundCompositionPlan.prepare(display, selection: selection))
    let root = try #require(plan.sequence(plan.root))
    let outside = try #require(root.blocks.first)
    guard case .paragraph(let outsideText) = outside.block.content else {
        Issue.record("Expected root image"); return
    }
    let outsideRun = try #require(outsideText.runs.first { $0.role == .imageFallback })
    let quote = try #require(root.blocks.first { if case .quote = $0.content { true } else { false } })
    let target = SemanticBlockSequenceID.quote(quote.id)
    let quoted = try #require(plan.sequence(target))
    let original = try #require(quoted.blocks.first)
    guard case .paragraph(let text) = original.block.content else {
        Issue.record("Expected quoted inline art"); return
    }
    let insideRun = try #require(text.runs.first { $0.role == .imageFallback })
    let mathRun = try #require(text.runs.first { $0.role == .mathInline })
    func art(_ color: Color, label: String) throws -> NativeInlineAttachment {
        let metrics = try #require(InlineAttachmentMetrics(width: 40, ascent: 24, descent: 6))
        return try #require(NativeInlineAttachment(metrics: metrics,
            artwork: Image(size: CGSize(width: 40, height: 30)) { cg in
                cg.fill(Path(CGRect(x: 0, y: 0, width: 40, height: 30)), with: .color(color))
            }, accessibilityLabel: label))
    }
    let bindings = [
        outsideRun.id: try art(Color(.sRGB, red: 1, green: 0, blue: 1), label: "outside"),
        insideRun.id: try art(Color(.sRGB, red: 0, green: 1, blue: 0), label: "inside"),
        mathRun.id: try art(Color(.sRGB, red: 0, green: 0, blue: 1), label: "$x$")
    ]
    let session = try #require(try NativeSemanticReaderNavigation(plan, availableWidth: 520, attachments: bindings))
    let rootState = session.snapshot
    let initialImage = try placementImage(NativeSemanticFocusedSequenceView(preparation: rootState.preparation))
    let initialPixels = try PlacementPixels(initialImage)
    #expect(initialPixels.bounds(0xFF00FF) != .zero)
    #expect(try session.perform(.enter(target), from: rootState.token))
    let focused = session.snapshot
    let native = try #require(focused.preparation.sequence(target))
    let leaf = try #require(native.blocks.first)
    guard case .paragraph(let paragraph) = leaf.content else {
        Issue.record("Expected prepared quoted art"); return
    }
    #expect(leaf.id == original.id && leaf.rolePath == original.rolePath)
    #expect(paragraph.vertical.paint.text.attachmentCount == 2)
    #expect(paragraph.vertical.paint.text.accessibleText == "inside and $x$")
    let boundImage = try placementImage(NativeSemanticFocusedSequenceView(preparation: focused.preparation))
    let boundPixels = try PlacementPixels(boundImage)
    #expect(boundPixels.bounds(0x00FF00) != .zero && boundPixels.bounds(0x0000FF) != .zero)
    #expect(boundPixels.bounds(0xFF00FF) == .zero)
    #expect(focused.preparation.sequence(plan.root) == nil)

    // A new host input, even on the same semantic revision, is a new
    // session. The old snapshot remains immutable, not live resource state.
    let replacement = try #require(try NativeSemanticReaderNavigation(plan, availableWidth: 420))
    let fresh = replacement.snapshot
    #expect(fresh.token != rootState.token)
    #expect(try !replacement.perform(.enter(target), from: rootState.token))
    #expect(replacement.snapshot.token == fresh.token)
    #expect(try replacement.perform(.enter(target), from: fresh.token))
    let current = replacement.snapshot
    let currentSequence = try #require(current.preparation.sequence(target))
    let currentLeaf = try #require(currentSequence.blocks.first)
    guard case .paragraph(let revoked) = currentLeaf.content else {
        Issue.record("Expected literal fallback"); return
    }
    #expect(current.preparation.revision == focused.preparation.revision)
    #expect(currentSequence.availableWidth == 420 && native.availableWidth == 520)
    #expect(currentLeaf.id == leaf.id && revoked.vertical.paint.text.attachmentCount == 0)
    #expect(revoked.vertical.paint.text.accessibleText == text.plainText)
    let revokedImage = try placementImage(NativeSemanticFocusedSequenceView(preparation: current.preparation))
    let revokedPixels = try PlacementPixels(revokedImage)
    #expect(revokedPixels.bounds(0x00FF00) == .zero && revokedPixels.bounds(0x0000FF) == .zero)
    #expect(paragraph.vertical.paint.text.attachmentCount == 2)
    #expect(try session.perform(.back, from: focused.token))
    let restored = try placementImage(NativeSemanticFocusedSequenceView(preparation: session.snapshot.preparation))
    let restoredPixels = try PlacementPixels(restored)
    #expect(restoredPixels.bytes == initialPixels.bytes)
    #expect(Array(display.document.source.utf8) == Array(source.utf8))
}

@Test @MainActor func nr09bSemanticNavigationRendersNativeChromeAndCurrentReader() throws {
    _ = NSApplication.shared
    let source = "# Root\n\n> 8. Focused reading paragraph.\n> 9. Sibling item\n"
    let display = PreparedDisplayDocument(try MarkdownPreparer().prepare(source))
    let selection = try placementSelection()
    let plan = try #require(SemanticCompoundCompositionPlan.prepare(display, selection: selection))
    let session = try #require(try NativeSemanticReaderNavigation(plan, availableWidth: 520))
    let root = session.snapshot
    let target = try #require(root.destinations.first)
    let plainRoot = try placementImage(NativeSemanticFocusedSequenceView(preparation: root.preparation))
    let rootImage = try placementImage(NativeSemanticReaderNavigationView(session: session))
    let rootPixels = try PlacementPixels(rootImage)
    #expect(rootImage.width == 520 && rootImage.height > plainRoot.height)
    #expect(rootPixels.bounds(0xFF0000) != .zero && rootPixels.bounds(0xCCDDEE) != .zero)

    // Drive the same command boundary consumed by the native Buttons.
    // These are native raster and state witnesses, not simulated click/AX tests.
    #expect(try session.perform(.enter(target.id), from: root.token))
    let quote = session.snapshot
    let item = try #require(quote.destinations.first)
    #expect(try session.perform(.enter(item.id), from: quote.token))
    let focused = session.snapshot
    #expect(focused.breadcrumbs.last?.title == "Item 8.")
    #expect(focused.destinations.isEmpty && focused.canGoBack)
    let plainFocus = try placementImage(NativeSemanticFocusedSequenceView(preparation: focused.preparation))
    let itemImage = try placementImage(NativeSemanticReaderNavigationView(session: session))
    let itemPixels = try PlacementPixels(itemImage)
    #expect(itemImage.width == 520 && itemImage.height > plainFocus.height)
    #expect(itemPixels.bounds(0x663311) != .zero)
    #expect(try session.perform(.ancestor(plan.root), from: focused.token))
    let restoredImage = try placementImage(NativeSemanticReaderNavigationView(session: session))
    let restoredPixels = try PlacementPixels(restoredImage)
    #expect(restoredImage.width == rootImage.width && restoredImage.height == rootImage.height)
    #expect(restoredPixels.bytes == rootPixels.bytes)
    try retainPlacementPNG(rootImage, name: "navigation-root")
    try retainPlacementPNG(itemImage, name: "navigation-item")
    try retainPlacementPNG(restoredImage, name: "navigation-return")
}
#endif
