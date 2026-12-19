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

private typealias HC = SemanticStyleContract

#if os(macOS)
private func horizontalSelection(profile: HC.ThemeRoleProfile = .markdownV2,
    paragraphAlignment: HC.StyleAlignment? = .center, indent: Double? = 1.25,
    listAlignment: HC.StyleAlignment? = .end, taskAlignment: HC.StyleAlignment? = .start,
    percent: Int = 100) throws -> SemanticStyleSelection {
    func px(_ n: Double) -> HC.ResolvedLength { .init(value: n, unit: .px)! }
    func rem(_ n: Double) -> HC.ResolvedLength { .init(value: n, unit: .rem)! }
    let leading = HC.ResolvedLeading(ratio: 1.5)!
    func mode(_ mode: HC.ResolvedThemeColorMode) -> HC.ResolvedThemeMode {
        let paper = HC.ResolvedThemeColor(hex: "#FFFFFF")!
        let ink = HC.ResolvedThemeColor(hex: "#111111")!
        let accent = HC.ResolvedThemeColor(hex: "#225577")!
        let styles: [HC.ResolvedSemanticStyle] = profile.roles.map { role in
            switch role {
            case .paper: return .init(role: role, foreground: paper)
            case .body: return .init(role: role, font: .monospace, foreground: ink,
                size: px(20), layout: .init(leading: leading))
            case .paragraph: return .init(role: role, layout: .init(
                alignment: paragraphAlignment, firstLineIndent: indent.map(rem)))
            case .listItem: return .init(role: role, layout: .init(alignment: listAlignment))
            case .taskListItem: return .init(role: role, layout: .init(alignment: taskAlignment))
            case .strong: return .init(role: role, text: .init(weight: .bold))
            case .emphasis: return .init(role: role, text: .init(slant: .italic))
            case .link: return .init(role: role, foreground: accent)
            case .unorderedMarker: return .init(role: role, marker: .disc)
            case .orderedMarker: return .init(role: role, marker: .decimal)
            case .inlineCode: return .init(role: role, font: .monospace, size: px(15), surface: .solid(paper))
            case .thematicBreak: return .init(role: role, foreground: accent, layout: .init(before: px(0), after: px(8)))
            case .checkedMarker, .uncheckedMarker: return .init(role: role, foreground: ink, size: px(16), surface: .solid(paper))
            default: return .init(role: role)
            }
        }
        return .init(mode: mode, paper: paper, ink: ink, accent: accent, muted: ink, rule: accent,
            code: paper, layout: .init(leading: leading, measure: px(720), paragraphSpacing: px(20)), styles: styles)
    }
    let theme = HC.ResolvedDocumentTheme(identity: .init(
        id: UUID(uuidString: "042E692E-AB61-4784-B7AF-20557E29CB3B")!, revision: 1,
        name: "NR09B.6b.3 horizontal witness"), profile: profile,
        light: mode(.light), dark: mode(.dark), diagnostics: [])
    return try SemanticStyleSelection(snapshot: .init(encodedTheme: JSONEncoder().encode(theme)),
        mode: .light, adjustments: .init(textPercent: percent))
}


@MainActor
private func paragraphPreparation(_ source: String, _ selection: SemanticStyleSelection) throws -> NativeSemanticParagraphPreparation {
    let doc = PreparedDisplayDocument(try MarkdownPreparer().prepare(source, mathRecognition: .enabled))
    let block = try #require(doc.blocks.first)
    let candidate = try NativeSemanticParagraphRenderer.prepare(block,
        context: SemanticRoleContextIndex(doc), selection: selection)
    let result = try #require(candidate)
    #expect(result.vertical.blockID == block.id)
    #expect(result.vertical.paint.selection == selection && result.vertical.paint.revision == doc.revision)
    #expect(Array(doc.document.source.utf8) == Array(source.utf8))
    return result
}

private struct ParagraphInkBand {
    var minX: Int
    var maxX: Int
}

private func paragraphInkBands(_ image: CGImage) throws -> [ParagraphInkBand] {
    let w = image.width, h = image.height
    let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    var bytes = [UInt8](repeating: 0, count: w * h * 4)
    try bytes.withUnsafeMutableBytes { raw in
        let info = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        let cg = try #require(CGContext(data: raw.baseAddress, width: w, height: h,
            bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: info))
        cg.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    }
    var bands: [ParagraphInkBand] = []
    var current: ParagraphInkBand?
    for y in 0..<h {
        var first = w, last = -1
        for x in 0..<w {
            let i = (y * w + x) * 4
            if bytes[i] >= 160 { continue }
            if bytes[i + 1] >= 160 { continue }
            if bytes[i + 2] >= 160 { continue }
            if bytes[i + 3] < 250 { continue }
            first = min(first, x); last = max(last, x)
        }
        if last >= first {
            if let old = current {
                current = .init(minX: min(first, old.minX), maxX: max(last, old.maxX))
            } else {
                current = .init(minX: first, maxX: last)
            }
        } else if let old = current {
            bands.append(old); current = nil
        }
    }
    if let old = current { bands.append(old) }
    return bands
}

@MainActor
private func paragraphImage(_ preparation: NativeSemanticParagraphPreparation) throws -> CGImage {
    let view = NativeSemanticParagraphView(preparation: preparation)
        .frame(width: 220)
        .environment(\.layoutDirection, .leftToRight)
        .background(Color.white)
    let renderer = ImageRenderer(content: view)
    renderer.scale = 2
    renderer.isOpaque = true
    return try #require(renderer.cgImage)
}

private func retainParagraphPNG(_ image: CGImage, name: String) throws {
    guard let path = ProcessInfo.processInfo.environment["SWIFTUIMD_NATIVE_EVIDENCE_DIR"] else { return }
    let directory = URL(fileURLWithPath: path, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let png = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
    try png.write(to: directory.appendingPathComponent("nr09b6b3-" + name + ".png"), options: .atomic)
}

@MainActor
@Test func nr09bNativeParagraphAlignmentMovesActualInkAndDisclosesJustification() throws {
    _ = NSApplication.shared
    let source = "H0H  \nH0H  \nH0H"
    for alignment in [HC.StyleAlignment.start, .center, .end] {
        let selection = try horizontalSelection(paragraphAlignment: alignment, indent: 0)
        let preparation = try paragraphPreparation(source, selection)
        #expect(preparation.appliedAlignment == alignment)
        #expect(preparation.appliedFirstLineIndentPoints == 0)
        #expect(preparation.diagnostics.isEmpty)
        #expect(preparation.vertical.paint.text.accessibleText == "H0H\nH0H\nH0H")
        let image = try paragraphImage(preparation)
        let bands = try paragraphInkBands(image)
        try #require(image.width == 440 && bands.count == 3)
        for band in bands {
            switch alignment {
            case .start: #expect(band.minX < 16)
            case .center: #expect(abs(band.minX + band.maxX - 439) <= 12)
            case .end: #expect(band.maxX > 423)
            case .justify: Issue.record("Unexpected alignment")
            }
        }
        try retainParagraphPNG(image, name: alignment.rawValue)
        print("NR09B6B3_ALIGNMENT mode=\(alignment.rawValue) image=\(image.width)x\(image.height) ink=\(bands[0].minX),\(bands[0].maxX)")
    }
    let justified = try horizontalSelection(paragraphAlignment: .justify, indent: 0)
    let fallback = try paragraphPreparation(source, justified)
    #expect(fallback.horizontal.alignment == .justify)
    #expect(fallback.appliedAlignment == .start)
    #expect(fallback.diagnostics.contains(.justificationDeferred))
}

@MainActor
@Test func nr09bNativeParagraphFirstLineIndentMovesOnlyFirstLineAndPreservesSource() throws {
    _ = NSApplication.shared
    let source = "H0H  \nH0H  \nH0H"
    let bareSelection = try horizontalSelection(paragraphAlignment: .start, indent: 0)
    let indentedSelection = try horizontalSelection(paragraphAlignment: .start, indent: 1.25)
    let bare = try paragraphPreparation(source, bareSelection)
    let indented = try paragraphPreparation(source, indentedSelection)
    #expect(indented.horizontal.firstLineIndent == 20)
    #expect(indented.appliedFirstLineIndentPoints == 20)
    #expect(indented.diagnostics.isEmpty)
    #expect(indented.vertical.paint.text.attributedString == bare.vertical.paint.text.attributedString)
    let originalImage = try paragraphImage(bare)
    let indentedImage = try paragraphImage(indented)
    let a = try paragraphInkBands(originalImage)
    let b = try paragraphInkBands(indentedImage)
    try #require(a.count == 3 && b.count == 3)
    #expect(originalImage.width == 440 && indentedImage.width == 440)
    #expect(originalImage.height == indentedImage.height)
    // CGContext bitmap row order can be inverted. Exactly one end row
    // shifts 40px at 2x, the other two stay in their original columns.
    // Independent visual review must confirm it is the first view row.
    let deltas = zip(a, b).map { pair in pair.1.minX - pair.0.minX }
    let shifted = deltas.filter { abs($0 - 40) <= 2 }
    #expect(shifted.count == 1)
    #expect(deltas.filter { abs($0) <= 2 }.count == 2)
    #expect(abs(deltas[1]) <= 2)
    try retainParagraphPNG(indentedImage, name: "first-line-indent")
    print("NR09B6B3_INDENT image=\(indentedImage.width)x\(indentedImage.height) deltas=\(deltas.map { String($0) }.joined(separator: ","))")
    let unsupported = try horizontalSelection(paragraphAlignment: .center, indent: 1.25)
    let deferred = try paragraphPreparation(source, unsupported)
    #expect(deferred.horizontal.firstLineIndent == 20 && deferred.appliedFirstLineIndentPoints == 0)
    #expect(deferred.diagnostics.contains(.firstLineIndentDeferred))
    let rich = try paragraphPreparation("H0H $x$ ![alt](/image)", indentedSelection)
    #expect(rich.appliedFirstLineIndentPoints == 0)
    #expect(rich.diagnostics.contains(.firstLineIndentDeferred))
    #expect(rich.vertical.paint.text.accessibleText.contains("[Image: alt]"))
}
#endif
