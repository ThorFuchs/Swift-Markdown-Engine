// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftUI
@testable import SwiftUIMD
import SwiftUIMDCore
import Testing
#if os(macOS)
import AppKit
import CoreGraphics

private typealias LC = SemanticStyleContract

private func leafSelection(profile: LC.ThemeRoleProfile = .markdownV2) throws -> SemanticStyleSelection {
    func px(_ n: Double) -> LC.ResolvedLength { .init(value: n, unit: .px)! }
    func color(_ hex: String) -> LC.ResolvedThemeColor { .init(hex: hex)! }
    let leading = LC.ResolvedLeading(ratio: 1.5)!
    func mode(_ mode: LC.ResolvedThemeColorMode) -> LC.ResolvedThemeMode {
        let paper = color("#FFFFFF"), ink = color("#111111")
        let rule = color("#FF0000"), codeInk = color("#0000FF"), codeFill = color("#00FF00")
        let styles: [LC.ResolvedSemanticStyle] = profile.roles.map { role in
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
    let theme = LC.ResolvedDocumentTheme(identity: .init(
        id: UUID(uuidString: "7A0B6C39-5D35-4B8E-9E4B-6C3A0B1C2D3E")!, revision: 1,
        name: "NR09B.6c.3 semantic leaf witness"), profile: profile,
        light: mode(.light), dark: mode(.dark), diagnostics: [])
    return try SemanticStyleSelection(snapshot: .init(encodedTheme: JSONEncoder().encode(theme)),
        mode: .light, adjustments: .init(textPercent: 100))
}

private let leafSource = """
Intro paragraph.

```swift
let answer = 42
```

---

$$
x^2
$$

```mermaid
graph LR
A --> B
```

<div>inert html</div>
"""

private func leafPlan(_ selection: SemanticStyleSelection) throws
    -> (PreparedDisplayDocument, SemanticCompoundCompositionPlan) {
    let display = PreparedDisplayDocument(try MarkdownPreparer().prepare(
        leafSource, mathRecognition: .enabled))
    let plan = try #require(SemanticCompoundCompositionPlan.prepare(display, selection: selection))
    return (display, plan)
}

private func countPixels(_ image: CGImage, rgb: UInt32) throws -> Int {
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
private func leafImage<V: View>(_ view: V) throws -> CGImage {
    let renderer = ImageRenderer(content: view.fixedSize(horizontal: true, vertical: true)
        .background(Color.white).environment(\.colorScheme, .light)
        .environment(\.layoutDirection, .leftToRight))
    renderer.scale = 1
    renderer.isOpaque = true
    return try #require(renderer.cgImage)
}

private func retainLeafPNG(_ image: CGImage, name: String) throws {
    guard let path = ProcessInfo.processInfo.environment["SWIFTUIMD_NATIVE_EVIDENCE_DIR"] else { return }
    let dir = URL(fileURLWithPath: path, isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let png = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
    try png.write(to: dir.appendingPathComponent("nr09b6c3-" + name + ".png"), options: .atomic)
}

@Test @MainActor func nr09bSemanticCodeBlockProjectsAdmittedCodeRole() throws {
    _ = NSApplication.shared
    let selection = try leafSelection()
    let (display, plan) = try leafPlan(selection)
    let codes = display.blocks.filter { if case .code = $0.content { true } else { false } }
    try #require(codes.count == 2)

    let swift = try #require(NativeSemanticLeafRenderer.prepareCode(codes[0],
        context: plan.context, selection: selection))
    guard case .code(let original) = codes[0].content else { Issue.record("Expected code"); return }
    #expect(swift.blockID == codes[0].id && swift.rolePath == [.body, .code])
    #expect(swift.literal == original.literal && swift.info == "swift")
    let typography = try #require(SemanticTypographyProjection.resolve(selection: selection,
        rolePath: [.body, .code]))
    #expect(swift.font.plan.requested == typography)
    #expect(typography.font == .monospace && typography.logicalFontPixels == 14)
    #expect(swift.foreground.color.rgb == 0x0000FF && swift.foreground.sourceRole == .code)
    #expect(swift.surface == .explicit(.solid(.init(hex: "#00FF00")!)))
    // Code has no admitted local spacing property: canonical pre baseline.
    #expect(swift.spacing.before == 0 && swift.spacing.after == 20)
    // NR09B.7b.1: highlights bind at presentation; no deferred receipt.
    #expect(swift.diagnostics == [.codeInsetNotProjected])

    let mermaid = try #require(NativeSemanticLeafRenderer.prepareCode(codes[1],
        context: plan.context, selection: selection))
    #expect(mermaid.rolePath == [.body, .code, .diagram])
    // NR09B.7b.2: artwork binds at presentation to the exact typed fence.
    #expect(mermaid.diagnostics == [.codeInsetNotProjected])
    #expect(mermaid.artifact?.kind == .mermaid)
    #expect(swift.artifact == nil)

    // Wrong block kind and foreign revision are refused, never guessed.
    let paragraph = try #require(display.blocks.first)
    #expect(NativeSemanticLeafRenderer.prepareCode(paragraph, context: plan.context, selection: selection) == nil)
    // NR10.5 R2a: a foreign revision needs genuinely different input bytes.
    let foreign = PreparedDisplayDocument(try MarkdownPreparer().prepare(leafSource + "\n", mathRecognition: .enabled))
    let foreignContext = SemanticRoleContextIndex(foreign)
    #expect(NativeSemanticLeafRenderer.prepareCode(codes[0], context: foreignContext, selection: selection) == nil)
    #expect(Array(display.document.source.utf8) == Array(leafSource.utf8))
}

@Test @MainActor func nr09bSemanticRuleAndDisplayMathUseAdmittedContext() throws {
    _ = NSApplication.shared
    let selection = try leafSelection()
    let (display, plan) = try leafPlan(selection)
    let ruleBlock = try #require(display.blocks.first { if case .thematicBreak = $0.content { true } else { false } })
    let rule = try #require(NativeSemanticLeafRenderer.prepareRule(ruleBlock,
        context: plan.context, selection: selection))
    #expect(rule.blockID == ruleBlock.id)
    #expect(rule.foreground.color.rgb == 0xFF0000 && rule.foreground.sourceRole == .thematicBreak)
    #expect(rule.spacing.before == 6 && rule.spacing.after == 14)

    let mathBlock = try #require(display.blocks.first { if case .mathDisplay = $0.content { true } else { false } })
    guard case .mathDisplay(let formula) = mathBlock.content else { Issue.record("Expected formula"); return }
    let math = try #require(NativeSemanticLeafRenderer.prepareDisplayMath(mathBlock,
        context: plan.context, selection: selection))
    #expect(math.rolePath == [.body, .displayMath])
    #expect(math.source == formula.fallback)
    // Outside-profile rich role: inherited body context, disclosed spacing.
    #expect(math.foreground.color.rgb == 0x111111 && math.foreground.sourceRole == .body)
    #expect(math.font.plan.requested.logicalFontPixels == 18)
    #expect(math.spacing.before == 2 && math.spacing.after == 10)
    #expect(math.diagnostics == [.displayMathSpacingFromParagraph])
    #expect(math.artifact == RichArtifactSource(kind: .mathDisplay, source: formula.literal))

    #expect(NativeSemanticLeafRenderer.prepareRule(mathBlock, context: plan.context, selection: selection) == nil)
    #expect(NativeSemanticLeafRenderer.prepareDisplayMath(ruleBlock, context: plan.context, selection: selection) == nil)
}

@Test @MainActor func nr09bSemanticSequenceRendersCodeRuleAndMathWithoutLegacyLeaves() throws {
    _ = NSApplication.shared
    let selection = try leafSelection()
    let (display, plan) = try leafPlan(selection)
    let prepared = try #require(try NativeSemanticSequenceRenderer.prepare(plan, availableWidth: 480))
    let root = try #require(prepared.sequence(prepared.root))
    #expect(root.blocks.map(\.id) == display.blocks.map(\.id))
    var codes = 0, rules = 0, maths = 0, raw = 0, legacy = 0
    for entry in root.blocks {
        switch entry.content {
        case .code(let code): codes += 1; #expect(code.blockID == entry.id)
        case .rule(let rule): rules += 1; #expect(rule.blockID == entry.id)
        case .displayMath(let math): maths += 1; #expect(math.blockID == entry.id)
        // NR09B.6c.4: the raw HTML block is shown as exact source, no longer legacy.
        case .rawHTML(let html): raw += 1; #expect(html.blockID == entry.id)
        // NR09B.7c.2: deferred leaves are semantic text previews, not legacy.
        case .deferred(let preview):
            legacy += 1
            #expect(preview.blockID == entry.id)
        default: break
        }
    }
    #expect(codes == 2 && rules == 1 && maths == 1 && raw == 1 && legacy == 0)

    let image = try leafImage(NativeSemanticSequenceView(preparation: prepared))
    #expect(image.width == 480)
    #expect(try countPixels(image, rgb: 0x00FF00) > 2000)   // code surfaces
    #expect(try countPixels(image, rgb: 0x0000FF) > 20)     // code ink
    #expect(try countPixels(image, rgb: 0xFF0000) >= 400)   // full-width rule
    try retainLeafPNG(image, name: "leaves")

    // NR09B.7c.1: V1 is refused explicitly; no legacy leaf disposition.
    let v1 = try leafSelection(profile: .markdownV1)
    let v1Plan = try #require(SemanticCompoundCompositionPlan.prepare(display, selection: v1))
    #expect(throws: NativeSemanticProfileRefusal.markdownV1) {
        try NativeSemanticSequenceRenderer.prepare(v1Plan, availableWidth: 480)
    }
    #expect(Array(display.document.source.utf8) == Array(leafSource.utf8))
}
// NR09B.7c.2: a deferred leaf preview is prepared from the semantic
// paragraph context without any legacy style; source text is conserved.
@Test @MainActor func nr09b7DeferredLeafPreviewUsesSemanticParagraphContext() throws {
    _ = NSApplication.shared
    let selection = try leafSelection()
    let (display, plan) = try leafPlan(selection)
    let block = try #require(display.blocks.first {
        if case .deferred(let preview) = $0.content { preview.kind == .rawHTML } else { false }
    })
    guard case .deferred(let original) = block.content else { Issue.record("Expected deferred"); return }
    let candidate = NativeSemanticLeafRenderer.prepareDeferred(block, context: plan.context, selection: selection)
    let preview = try #require(candidate)
    #expect(preview.blockID == block.id && preview.kind == .rawHTML)
    #expect(preview.label == "Raw HTML · Text preview only")
    #expect(preview.text == original.text)
    let path = try #require(plan.context.rolePath(for: block.id))
    #expect(preview.rolePath == path)
    let paragraphPath = Array(path.dropLast()) + [.paragraph]
    let expectedInk = try #require(SemanticPaintProjection.foreground(selection: selection, rolePath: paragraphPath))
    #expect(preview.foreground == expectedInk)
    #expect(preview.diagnostics == [.deferredShownAsTextPreview])
    let rule = try #require(display.blocks.first { if case .thematicBreak = $0.content { true } else { false } })
    #expect(NativeSemanticLeafRenderer.prepareDeferred(rule, context: plan.context, selection: selection) == nil)
    let image = try leafImage(NativeSemanticDeferredView(preparation: preview).frame(width: 320))
    #expect(image.width == 320 && image.height > 0)
    try retainLeafPNG(image, name: "deferred-preview")
}
#endif
