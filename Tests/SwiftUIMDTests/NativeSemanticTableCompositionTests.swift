// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftUI
@testable import SwiftUIMD
import SwiftUIMDCore
import Testing
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#endif

private typealias TNC = SemanticStyleContract

private func compositionTableStyle(explicitCells: Bool = false,
    profile: TNC.ThemeRoleProfile = .markdownV2) throws -> SemanticStyleSelection {
    func px(_ n: Double) -> TNC.ResolvedLength { .init(value: n, unit: .px)! }
    func c(_ hex: String) -> TNC.ResolvedThemeColor { .init(hex: hex)! }
    let paper = c("#FFFFFF"), ink = c("#111111"), rule = c("#445566")
    let red = c("#FF0000"), blue = c("#0000FF"), green = c("#22AA44"), yellow = c("#FFDD55")
    let leading = TNC.ResolvedLeading(ratio: 1.5)!
    func mode(_ mode: TNC.ResolvedThemeColorMode) -> TNC.ResolvedThemeMode {
        let styles: [TNC.ResolvedSemanticStyle] = profile.roles.map { role in
            switch role {
            case .paper: return .init(role: role, foreground: paper)
            case .body: return .init(role: role, font: .monospace, foreground: ink,
                size: px(20), layout: .init(leading: leading))
            case .strong: return .init(role: role, text: .init(weight: .bold))
            case .emphasis: return .init(role: role, text: .init(slant: .italic))
            case .unorderedMarker: return .init(role: role, marker: .disc)
            case .orderedMarker: return .init(role: role, marker: .decimal)
            case .inlineCode: return .init(role: role, font: .monospace, size: px(15), surface: .solid(paper))
            case .thematicBreak: return .init(role: role, foreground: rule, layout: .init(before: px(0), after: px(8)))
            case .checkedMarker, .uncheckedMarker: return .init(role: role, foreground: ink, size: px(16), surface: .solid(paper))
            case .table: return .init(role: role, surface: .solid(green), layout: .init(before: px(8), after: px(0)))
            case .tableHeaderRow: return .init(role: role, surface: .solid(paper))
            case .tableHeader: return .init(role: role, foreground: ink)
            case .tableBodyRow: return .init(role: role, surface: .linearTwoStop(red, blue, degrees: 0))
            case .tableBodyCell: return .init(role: role, surface: explicitCells ? .solid(yellow) : nil)
            default: return .init(role: role)
            }
        }
        return .init(mode: mode, paper: paper, ink: ink, accent: rule, muted: ink, rule: rule,
            code: paper, layout: .init(leading: leading, measure: px(720), paragraphSpacing: px(20)), styles: styles)
    }
    let theme = TNC.ResolvedDocumentTheme(identity: .init(
        id: UUID(uuidString: "4B2D3EE9-8C38-4B77-854E-E830B57843AA")!, revision: 1,
        name: "NR09B native table composition witness"), profile: profile,
        light: mode(.light), dark: mode(.dark), diagnostics: [])
    return try SemanticStyleSelection(snapshot: .init(encodedTheme: JSONEncoder().encode(theme)), mode: .light)
}

@MainActor
private func tableCompositionImage(_ table: NativeSemanticTablePreparation) throws -> CGImage {
    let renderer = ImageRenderer(content: NativeSemanticTableContentView(preparation: table)
        .environment(\.layoutDirection, .rightToLeft).background(Color.white))
    renderer.scale = 1
    renderer.isOpaque = true
    return try #require(renderer.cgImage)
}

private struct TableCompositionPixels {
    let width: Int
    let height: Int
    let data: [UInt8]

    init(_ image: CGImage) throws {
        let w = image.width, h = image.height
        let color = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        try bytes.withUnsafeMutableBytes { raw in
            let flags = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
            let context = try #require(CGContext(data: raw.baseAddress, width: w, height: h,
                bitsPerComponent: 8, bytesPerRow: w * 4, space: color, bitmapInfo: flags))
            context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        width = w; height = h; data = bytes
    }
    func rgb(x: Int, y: Int) -> (Int, Int, Int) {
        let i = (y * width + x) * 4
        return (Int(data[i]), Int(data[i + 1]), Int(data[i + 2]))
    }
    func countNear(_ expected: (Int, Int, Int), tolerance: Int = 8) -> Int {
        var count = 0
        for y in 0..<height {
            for x in 0..<width {
                let value = rgb(x: x, y: y)
                if abs(value.0 - expected.0) <= tolerance &&
                    abs(value.1 - expected.1) <= tolerance &&
                    abs(value.2 - expected.2) <= tolerance { count += 1 }
            }
        }
        return count
    }
}

private func retainTableCompositionPNG(_ image: CGImage, name: String) throws {
    guard let path = ProcessInfo.processInfo.environment["SWIFTUIMD_NATIVE_EVIDENCE_DIR"] else { return }
    let dir = URL(fileURLWithPath: path, isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let url = dir.appendingPathComponent("nr09b6c1-" + name + ".png")
    let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, nil)
    #expect(CGImageDestinationFinalize(destination))
}

#if os(macOS)

@Test @MainActor func nr09bNativeTableMeasuresSharedTracksAndAdmitsExactCellImageBindings() throws {
    _ = NSApplication.shared
    let source = "| Left | Center | Right |\n| :--- | :---: | ---: |\n| [read](/manual) | ![alt](/image) | $x^2$ |\n| a | | b |\n"
    let doc = PreparedDisplayDocument(try MarkdownPreparer().prepare(source, mathRecognition: .enabled))
    let block = try #require(doc.blocks.first)
    let context = SemanticRoleContextIndex(doc)
    guard case .table(let original) = block.content else { Issue.record("Expected table"); return }
    let row = try #require(original.rows.dropFirst().first)
    try #require(row.cells.count == 3)
    let image = try #require(row.cells[1].content.runs.first { $0.role == .imageFallback })
    // The pinned producer still excludes cell math. Do not silently
    // manufacture formula occurrences from dollar text.
    #expect(row.cells[2].content.plainText == "$x^2$")
    #expect(row.cells[2].content.runs.allSatisfy { $0.role != .mathInline })
    let metrics = try #require(InlineAttachmentMetrics(width: 60, ascent: 24, descent: 6))
    let art = try #require(NativeInlineAttachment(metrics: metrics,
        artwork: // Fixed sRGB primary keeps pixel witnesses independent of semantic Color.green.
        Image(size: CGSize(width: 60, height: 30)) { cg in
            cg.fill(Path(CGRect(x: 0, y: 0, width: 60, height: 30)), with: .color(Color(.sRGB, red: 0, green: 1, blue: 0)))
        }, accessibilityLabel: "cell artwork"))
    let selection = try compositionTableStyle()
    let candidate = try NativeSemanticTableRenderer.prepare(block, context: context,
        selection: selection, availableWidth: 90, attachments: [image.id: art])
    let table = try #require(candidate)
    #expect(table.geometry.blockID == block.id && table.revision == doc.revision && table.selection == selection)
    #expect(table.rows.map(\.id) == original.rows.map(\.id))
    #expect(table.geometry.columns == [.left, .center, .right])
    #expect(table.tracks.viewportWidth == 90 && table.tracks.requiresHorizontalScroll)
    #expect(table.tracks.columnWidths[1] >= 60 + 19.2)
    for (prepared, raw) in zip(table.rows, original.rows) {
        #expect(prepared.cells.map(\.id) == raw.cells.map(\.id))
        #expect(prepared.cells.map(\.widthPoints) == table.tracks.columnWidths)
        #expect(prepared.cells.allSatisfy { $0.measuredHeightPoints + 16 <= prepared.heightPoints + 0.000001 })
    }
    let cells = try #require(table.rows.dropFirst().first).cells
    try #require(cells.count == 3)
    #expect(cells[1].paint.text.attachmentCount == 1)
    #expect(cells[1].paint.text.accessibleText == "cell artwork")
    #expect(cells[0].paint.text.attributedString.runs.allSatisfy { $0.link == nil })
    #expect(cells[2].paint.text.accessibleText == "$x^2$")
    let rendered = try tableCompositionImage(table)
    let pixels = try TableCompositionPixels(rendered)
    #expect(abs(Double(rendered.width) - table.tracks.contentWidth) <= 1)
    #expect(pixels.countNear((0, 255, 0), tolerance: 20) > 500)
    try retainTableCompositionPNG(rendered, name: "image-overflow")
    print("NR09B6C1_RICH viewport=\(table.tracks.viewportWidth) content=\(table.tracks.contentWidth) image=\(rendered.width)x\(rendered.height)")
    let foreign = PreparedDisplayDocument(try MarkdownPreparer().prepare(source))
    let foreignBlock = try #require(foreign.blocks.first)
    let wrong = try NativeSemanticTableRenderer.prepare(foreignBlock, context: context,
        selection: selection, availableWidth: 300)
    #expect(wrong == nil)
    #expect(throws: InlineAttachmentBindingError.unknownOccurrence(foreignBlock.id)) {
        try NativeSemanticTableRenderer.prepare(block, context: context,
            selection: selection, availableWidth: 300, attachments: [foreignBlock.id: art])
    }
    let v1 = try compositionTableStyle(profile: .markdownV1)
    let legacy = try NativeSemanticTableRenderer.prepare(block, context: context, selection: v1, availableWidth: 300)
    #expect(legacy == nil)
    #expect(Array(doc.document.source.utf8) == Array(source.utf8))
}

@Test @MainActor func nr09bNativeTablePaintsOneWholeRowGradientAndIndependentCellLayers() throws {
    _ = NSApplication.shared
    let source = "| L | C | R |\n| :--- | :---: | ---: |\n| | | |\n| | | |\n"
    let doc = PreparedDisplayDocument(try MarkdownPreparer().prepare(source))
    let block = try #require(doc.blocks.first)
    let context = SemanticRoleContextIndex(doc)
    let selection = try compositionTableStyle()
    let candidate = try NativeSemanticTableRenderer.prepare(block, context: context,
        selection: selection, availableWidth: 302)
    let table = try #require(candidate)
    try #require(table.rows.count == 3)
    #expect(table.tracks.viewportWidth == 302 && table.tracks.contentWidth == 302)
    #expect(!table.tracks.requiresHorizontalScroll)
    #expect(table.rows.map(\.geometry.bodyOrdinal) == [nil, 1, 2])
    let png = try tableCompositionImage(table)
    let pixels = try TableCompositionPixels(png)
    try #require(png.width == 302 && abs(Double(png.height) - table.contentHeightPoints) <= 1)
    let odd = table.rows[1], even = table.rows[2]
    func matches(_ inverted: Bool) -> Bool {
        let oddY = Int(odd.originY + odd.heightPoints / 2)
        let evenY = Int(even.originY + even.heightPoints / 2)
        let y = inverted ? pixels.height - 1 - oddY : oddY
        let ey = inverted ? pixels.height - 1 - evenY : evenY
        guard (0..<pixels.height).contains(y), (0..<pixels.height).contains(ey) else { return false }
        let left = pixels.rgb(x: 20, y: y)
        let middle = pixels.rgb(x: 151, y: y)
        let right = pixels.rgb(x: 281, y: y)
        let background = pixels.rgb(x: 151, y: ey)
        // Sample across all tracks, not within a single cell.
        return left.0 > 200 && left.2 < 90 && right.0 < 90 && right.2 > 200 &&
            left.0 > middle.0 && middle.0 > right.0 &&
            left.2 < middle.2 && middle.2 < right.2 &&
            abs(background.0 - 34) <= 8 && abs(background.1 - 170) <= 8 && abs(background.2 - 68) <= 8
    }
    #expect(matches(false) || matches(true))
    let selected = try compositionTableStyle(explicitCells: true)
    let opaque = try #require(try NativeSemanticTableRenderer.prepare(block, context: context,
        selection: selected, availableWidth: 302))
    let opaquePNG = try tableCompositionImage(opaque)
    let opaquePixels = try TableCompositionPixels(opaquePNG)
    #expect(opaquePixels.countNear((255, 221, 85)) > 1000)
    #expect(opaque.rows[1].geometry.surface == odd.geometry.surface)
    try retainTableCompositionPNG(png, name: "row-gradient")
    try retainTableCompositionPNG(opaquePNG, name: "cell-layer")
    print("NR09B6C1_LAYERS gradient=\(png.width)x\(png.height) cells=\(opaquePNG.width)x\(opaquePNG.height)")
}
#endif

@Test @MainActor func nr09bNativeTableConsumesExactResolvedMathPresentation() throws {
    #if os(macOS)
    _ = NSApplication.shared
    #endif
    let source = "| Formula | Other |\n| --- | --- |\n| Before $x^2$ after | literal |\n"
    let doc = PreparedDisplayDocument(try MarkdownPreparer().prepare(
        source, mathRecognition: .enabledIncludingTableCells))
    let block = try #require(doc.blocks.first)
    let context = SemanticRoleContextIndex(doc)
    guard case .table(let raw) = block.content else {
        Issue.record("Expected an actual typed table")
        return
    }
    let cell = try #require(raw.rows.dropFirst().first?.cells.first)
    let formulaRun = try #require(cell.content.runs.first { $0.role == .mathInline })
    let formula = try #require(formulaRun.formula)
    #expect(formula.origin == .decodedTableCell)
    #expect(formula.literal == "x^2")
    let metrics = try #require(InlineAttachmentMetrics(width: 60, ascent: 24, descent: 6))
    let artwork = try #require(NativeInlineAttachment(metrics: metrics,
        artwork: // Fixed sRGB primary keeps pixel witnesses independent of semantic Color.green.
        Image(size: CGSize(width: 60, height: 30)) { cg in
            cg.fill(Path(CGRect(x: 0, y: 0, width: 60, height: 30)), with: .color(Color(.sRGB, red: 0, green: 1, blue: 0)))
        }, accessibilityLabel: formula.fallback))
    let selection = try compositionTableStyle()
    let prepared = try #require(try NativeSemanticTableRenderer.prepare(block,
        context: context, selection: selection, availableWidth: 302, attachments: [formulaRun.id: artwork]))
    let preparedCell = try #require(prepared.rows.dropFirst().first?.cells.first)
    #expect(preparedCell.paint.text.attachmentCount == 1)
    #expect(preparedCell.paint.text.accessibleText == cell.content.plainText)
    #expect(preparedCell.paint.text.attachmentPresentation?.attachments[formulaRun.id] != nil)

    let rendered = try tableCompositionImage(prepared)
    let pixels = try TableCompositionPixels(rendered)
    #expect(pixels.countNear((0, 255, 0), tolerance: 20) > 500)
    try retainTableCompositionPNG(rendered, name: "math-attachment")

    // NR09B.7c.4: an attachment of another semantic revision is refused
    // explicitly; the second document retains its literal formula fallback.
    // NR10.5 R2a: a foreign revision needs genuinely different input bytes.
    let foreign = PreparedDisplayDocument(try MarkdownPreparer().prepare(
        source + "\n", mathRecognition: .enabledIncludingTableCells))
    let foreignBlock = try #require(foreign.blocks.first)
    let foreignContext = SemanticRoleContextIndex(foreign)
    #expect(throws: InlineAttachmentBindingError.unknownOccurrence(formulaRun.id)) {
        try NativeSemanticTableRenderer.prepare(foreignBlock, context: foreignContext,
            selection: selection, availableWidth: 302, attachments: [formulaRun.id: artwork])
    }
    let foreignTable = try #require(try NativeSemanticTableRenderer.prepare(foreignBlock,
        context: foreignContext, selection: selection, availableWidth: 302))
    let foreignCell = try #require(foreignTable.rows.dropFirst().first?.cells.first)
    #expect(foreignCell.paint.text.attachmentCount == 0)
    #expect(foreignCell.paint.text.accessibleText.contains("$x^2$"))
}
