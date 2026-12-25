// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftGFM
import SwiftUI
import SwiftUIMD
import SwiftUIMDCore
import Testing
#if os(macOS)
import AppKit
import CoreGraphics

private typealias EN = SemanticStyleContract

private func endnoteNativeSelection(profile: EN.ThemeRoleProfile = .markdownV2) throws -> SemanticStyleSelection {
    func px(_ n: Double) -> EN.ResolvedLength { .init(value: n, unit: .px)! }
    func color(_ hex: String) -> EN.ResolvedThemeColor { .init(hex: hex)! }
    let leading = EN.ResolvedLeading(ratio: 1.5)!
    func mode(_ mode: EN.ResolvedThemeColorMode) -> EN.ResolvedThemeMode {
        let paper = color("#FFFFFF"), ink = color("#111111")
        let rule = color("#FF0000"), codeInk = color("#0000FF"), codeFill = color("#00FF00")
        let styles: [EN.ResolvedSemanticStyle] = profile.roles.map { role in
            switch role {
            case .paper: return .init(role: role, foreground: paper)
            case .body: return .init(role: role, font: .systemSans, foreground: ink,
                size: px(18), layout: .init(leading: leading))
            case .paragraph: return .init(role: role, layout: .init(before: px(2), after: px(10)))
            case .code: return .init(role: role, font: .monospace, foreground: codeInk,
                size: px(14), surface: .solid(codeFill))
            case .thematicBreak: return .init(role: role, foreground: rule,
                layout: .init(before: px(6), after: px(14)))
            case .strong: return .init(role: role, text: .init(weight: .bold))
            case .emphasis: return .init(role: role, text: .init(slant: .italic))
            case .unorderedMarker: return .init(role: role, font: .systemSans,
                foreground: ink, size: px(18), marker: .disc)
            case .orderedMarker: return .init(role: role, font: .systemSans,
                foreground: ink, size: px(18), marker: .decimal)
            case .inlineCode: return .init(role: role, font: .monospace, size: px(15), surface: .solid(paper))
            case .checkedMarker, .uncheckedMarker:
                return .init(role: role, foreground: ink, size: px(14), surface: .solid(paper))
            default: return .init(role: role)
            }
        }
        return .init(mode: mode, paper: paper, ink: ink, accent: rule, muted: ink, rule: rule,
            code: codeFill, layout: .init(leading: leading, measure: px(720), paragraphSpacing: px(20)),
            styles: styles)
    }
    let theme = EN.ResolvedDocumentTheme(identity: .init(
        id: UUID(uuidString: "8C1D2E3F-4A5B-4C6D-8E7F-9A0B1C2D3E4F")!, revision: 1,
        name: "NR09B.6c.4 endnote and raw HTML witness"), profile: profile,
        light: mode(.light), dark: mode(.dark), diagnostics: [])
    return try SemanticStyleSelection(snapshot: .init(encodedTheme: JSONEncoder().encode(theme)),
        mode: .light, adjustments: .init(textPercent: 100))
}

private let endnoteNativeSource = """
Alpha[^a] and beta[^b].

<div class="x">raw</div>

[^b]: Second note.

[^a]: First note with a quote.

    > Quoted in note.
"""

private func endnoteNativePlan(_ selection: SemanticStyleSelection) throws
    -> (PreparedDisplayDocument, SemanticCompoundCompositionPlan) {
    let display = PreparedDisplayDocument(try MarkdownPreparer().prepare(endnoteNativeSource,
        configuration: MarkdownConfiguration(extensions: .gfm, options: [.footnotes])))
    let plan = try #require(SemanticCompoundCompositionPlan.prepare(display, selection: selection))
    return (display, plan)
}

private func endnoteCountPixels(_ image: CGImage, rgb: UInt32) throws -> Int {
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
    for i in stride(from: 0, to: data.count, by: 4) where data[i + 3] >= 250 &&
        abs(Int(data[i]) - Int((rgb >> 16) & 255)) <= 10 &&
        abs(Int(data[i + 1]) - Int((rgb >> 8) & 255)) <= 10 &&
        abs(Int(data[i + 2]) - Int(rgb & 255)) <= 10 {
        count += 1
    }
    return count
}

@MainActor
private func endnoteImage<V: View>(_ view: V) throws -> CGImage {
    let renderer = ImageRenderer(content: view.fixedSize(horizontal: true, vertical: true)
        .background(Color.white).environment(\.colorScheme, .light)
        .environment(\.layoutDirection, .leftToRight))
    renderer.scale = 1
    renderer.isOpaque = true
    return try #require(renderer.cgImage)
}

private func retainEndnotePNG(_ image: CGImage, name: String) throws {
    guard let path = ProcessInfo.processInfo.environment["SWIFTUIMD_NATIVE_EVIDENCE_DIR"] else { return }
    let dir = URL(fileURLWithPath: path, isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let png = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
    try png.write(to: dir.appendingPathComponent("nr09b6c4-" + name + ".png"), options: .atomic)
}

@Test @MainActor func nr09bSemanticEndnotesRenderNumberedBodiesAndSuperscriptReferences() throws {
    _ = NSApplication.shared
    let selection = try endnoteNativeSelection()
    let (display, plan) = try endnoteNativePlan(selection)
    let endnotes = try #require(plan.context.endnotes)
    let prepared = try #require(try NativeSemanticSequenceRenderer.prepare(plan, availableWidth: 480))
    let root = try #require(prepared.sequence(prepared.root))
    #expect(root.blocks.map(\.id) == display.blocks.map(\.id))

    var numbers: [Int] = []
    for entry in root.blocks {
        guard case .endnote(let note) = entry.content else { continue }
        numbers.append(note.number)
        #expect(note.blockID == entry.id && note.sequence == .footnote(entry.id))
        #expect(note.gutterWidth > 0 && note.childWidth + note.gutterWidth == 480)
        #expect(note.diagnostics.contains(.endnoteNavigationDeferred))
        let body = try #require(prepared.sequence(note.sequence))
        #expect(body.availableWidth == note.childWidth && body.parent == prepared.root)
        let original = try #require(endnotes.note(number: note.number))
        #expect(body.blocks.map(\.id) == original.blocks.map(\.id))
        if note.number == 1 {
            #expect(body.blocks.contains { if case .quote = $0.content { true } else { false } })
        }
        // Endnote bodies are not focus targets.
        #expect(NativeSemanticSequenceView(preparation: prepared, focusing: note.sequence) == nil)
        #expect(try NativeSemanticSequenceRenderer.prepareFocused(plan, focusing: note.sequence,
            availableWidth: 480) == nil)
    }
    #expect(numbers == [1, 2])

    let first = try #require(root.blocks.first)
    guard case .paragraph(let paragraph) = first.content,
          case .paragraph(let text) = first.block.content else {
        Issue.record("Expected semantic paragraph"); return
    }
    let paint = paragraph.vertical.paint
    #expect(String(paint.text.attributedString.characters) == "Alpha1 and beta2.")
    let refs = text.runs.filter { $0.role == .footnoteFallback }
    try #require(refs.count == 2)
    for ref in refs {
        let font = try #require(paint.fonts[ref.id])
        #expect(font.plan.requested.logicalFontPixels == 18 * 0.75)
        #expect(!font.diagnostics.contains(.legacyFallbackTypography))
        #expect(paint.paints[ref.id]?.diagnostics.contains(.endnoteReferenceSuperscript) == true)
    }

    let image = try endnoteImage(NativeSemanticSequenceView(preparation: prepared))
    #expect(image.width == 480)
    #expect(try endnoteCountPixels(image, rgb: 0x111111) > 50)
    try retainEndnotePNG(image, name: "endnotes")
    #expect(Array(display.document.source.utf8) == Array(endnoteNativeSource.utf8))
}

@Test @MainActor func nr09bSemanticRawHTMLBlockShowsExactSourceInCodeTypography() throws {
    _ = NSApplication.shared
    let selection = try endnoteNativeSelection()
    let (display, plan) = try endnoteNativePlan(selection)
    let html = try #require(display.blocks.first {
        if case .deferred(let preview) = $0.content { return preview.kind == .rawHTML }
        return false
    })
    let source = try #require(plan.context.rawHTMLSource(for: html.id))
    let code = try #require(NativeSemanticLeafRenderer.prepareRawHTML(html,
        context: plan.context, selection: selection))
    #expect(code.blockID == html.id && code.rolePath == [.body, .unsupportedContent])
    #expect(code.literal == source.source && code.info.isEmpty)
    let typography = try #require(SemanticTypographyProjection.resolve(selection: selection,
        rolePath: [.body, .code]))
    #expect(code.font.plan.requested == typography)
    #expect(code.foreground.color.rgb == 0x0000FF)
    #expect(code.diagnostics.contains(.rawHTMLShownAsSource))

    let prepared = try #require(try NativeSemanticSequenceRenderer.prepare(plan, availableWidth: 480))
    let root = try #require(prepared.sequence(prepared.root))
    let entry = try #require(root.blocks.first { $0.id == html.id })
    guard case .rawHTML(let shown) = entry.content else {
        Issue.record("Expected semantic raw HTML source block"); return
    }
    #expect(shown.literal == source.source)
    let image = try endnoteImage(NativeSemanticSequenceView(preparation: prepared))
    #expect(try endnoteCountPixels(image, rgb: 0x00FF00) > 2000)
    #expect(try endnoteCountPixels(image, rgb: 0x0000FF) > 20)
    try retainEndnotePNG(image, name: "raw-html")

    // A non-HTML block is refused; a V1 document is refused explicitly.
    #expect(NativeSemanticLeafRenderer.prepareRawHTML(try #require(display.blocks.first),
        context: plan.context, selection: selection) == nil)
    let v1 = try endnoteNativeSelection(profile: .markdownV1)
    let v1Plan = try #require(SemanticCompoundCompositionPlan.prepare(display, selection: v1))
    #expect(throws: NativeSemanticProfileRefusal.markdownV1) {
        try NativeSemanticSequenceRenderer.prepare(v1Plan, availableWidth: 480)
    }
}

@Test @MainActor func commentsThatMarkPagesStayOutOfTheWholeDocumentOnly() throws {
    _ = NSApplication.shared
    let document = try MarkdownPreparer().prepare(
        "Before.\n\n<!-- page: landscape -->\n\nWide.\n\n<!-- page: end -->\n\n<!-- a note -->\n")
    let plan = try #require(SemanticCompoundCompositionPlan.prepare(
        PreparedDisplayDocument(document), selection: endnoteNativeSelection()))
    let whole = try #require(try NativeSemanticSequenceRenderer.prepare(plan, availableWidth: 480))
    #expect(whole.sequence(whole.root)?.blocks.map(\.id)
        == document.blocks.filter { !$0.isPageMark }.map(\.id))
    #expect(whole.sequence(whole.root)?.blocks.count == 3)
    // An editor shows one block at a time and needs the comment.
    let mark = document.blocks[1].id
    let single = try #require(try NativeSemanticSequenceRenderer.prepare(plan, availableWidth: 480, block: mark))
    #expect(single.sequence(single.root)?.blocks.map(\.id) == [mark])
}
#endif
