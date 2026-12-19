// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftUI
import SwiftUIMD
@testable import SwiftUIMDCore
import Testing
#if os(macOS)
import AppKit
import CoreGraphics
#endif

private typealias TypographyContract = SemanticStyleContract

// Direct admitted typography/plan seam for native font tests, independent
// of the new portable RED scaffold.
private func nativeFontPlan(_ font: TypographyContract.ResolvedThemeFont,
    family: SemanticNativeFontFamily, fallback: SemanticNativeFontFamily,
    unavailable: Bool = false, weight: Int = 700,
    slant: TypographyContract.StyleFontSlant = .italic
) -> SemanticNativeFontPlan {
    let value = SemanticTypographyValue(font: font, logicalFontPixels: 25, weight: weight, slant: slant)
    return .init(requested: value, family: family, fallbackFamily: fallback,
        pointSize: 25, usedFamilyFallback: unavailable)
}

@MainActor
@Test func nr09bNativeFontResolutionUsesGenericDesignAndReportsFallback() throws {
    let generic = nativeFontPlan(.systemSans, family: .systemSans, fallback: .systemSans)
    let resolved = try #require(NativeSemanticFontResolver.resolve(generic))
    #expect(resolved.plan == generic)
    #expect(resolved.font == Font.system(size: 25, weight: .bold).italic())
    #expect(!resolved.diagnostics.contains(.requestedFamilyUnavailable))

    let missing = nativeFontPlan(.menlo, family: .systemMonospaced,
        fallback: .systemMonospaced, unavailable: true, weight: 900, slant: .normal)
    let fallback = try #require(NativeSemanticFontResolver.resolve(missing))
    #expect(fallback.plan == missing)
    #expect(fallback.font == Font.system(size: 25, weight: .black, design: .monospaced))
    #expect(fallback.diagnostics.contains(.requestedFamilyUnavailable))
}

#if os(macOS)
@MainActor
@Test func nr09bNativeFontResolutionVerifiesActualInstalledNamedFamily() throws {
    _ = NSApplication.shared
    let families = Set(NSFontManager.shared.availableFontFamilies)
    let roster: [(TypographyContract.ResolvedThemeFont, String, SemanticNativeFontFamily)] = [
        (.georgia, "Georgia", .systemSerif),
        (.helveticaNeue, "Helvetica Neue", .systemSans),
        (.menlo, "Menlo", .systemMonospaced),
        (.avenirNext, "Avenir Next", .systemSans),
        (.timesNewRoman, "Times New Roman", .systemSerif),
        (.arial, "Arial", .systemSans)
    ]
    var verified = 0
    for (font, name, fallback) in roster {
        // Supply a named plan even if inventory is stale; native resolution
        // must verify the actual face, not trust this plan as a font grant.
        let plan = nativeFontPlan(font, family: .named(name), fallback: fallback,
            weight: 400, slant: .normal)
        let resolution = try #require(NativeSemanticFontResolver.resolve(plan))
        #expect(resolution.plan == plan)
        if families.contains(name) && resolution.actualFamily == name {
            verified += 1
            #expect(resolution.actualPostScriptName?.isEmpty == false)
            #expect(!resolution.diagnostics.contains(.namedFamilySubstituted))
        } else {
            #expect(resolution.actualFamily == nil)
            #expect(resolution.diagnostics.contains(.namedFamilySubstituted))
        }
    }
    #expect(verified > 0)
    print("NR09B3B_NAMED_FAMILIES_VERIFIED=\(verified)")
}
#endif

// Actual host-encoded admitted theme, not a stored Style Studio record.
private func nativeTypographySelection(percent: Int = 100) throws -> SemanticStyleSelection {
    func px(_ size: Double) -> TypographyContract.ResolvedLength { .init(value: size, unit: .px)! }
    let leading = TypographyContract.ResolvedLeading(ratio: 1.5)!
    func mode(_ mode: TypographyContract.ResolvedThemeColorMode) -> TypographyContract.ResolvedThemeMode {
        let paper = TypographyContract.ResolvedThemeColor(hex: mode == .light ? "#FFFFFF" : "#101010")!
        let ink = TypographyContract.ResolvedThemeColor(hex: mode == .light ? "#111111" : "#EEEEEE")!
        let accent = TypographyContract.ResolvedThemeColor(hex: "#4488AA")!
        let styles: [TypographyContract.ResolvedSemanticStyle] = TypographyContract.ThemeRoleProfile.markdownV2.roles.map { role in
            switch role {
            case .paper: return .init(role: role, foreground: paper)
            case .body: return .init(role: role, font: .systemSans, foreground: ink, size: px(20),
                layout: .init(leading: leading))
            case .strong: return .init(role: role, font: .monospace, text: .init(weight: .bold, slant: .normal))
            case .emphasis: return .init(role: role, font: .serif, text: .init(weight: .normal, slant: .italic))
            case .link: return .init(role: role, foreground: accent)
            case .inlineCode: return .init(role: role, font: .monospace, size: px(15), surface: .solid(paper))
            case .unorderedMarker: return .init(role: role, marker: .disc)
            case .orderedMarker: return .init(role: role, marker: .decimal)
            case .thematicBreak: return .init(role: role, foreground: accent, layout: .init(before: px(0), after: px(8)))
            case .checkedMarker, .uncheckedMarker: return .init(role: role, foreground: ink, size: px(16), surface: .solid(paper))
            default: return .init(role: role)
            }
        }
        return .init(mode: mode, paper: paper, ink: ink, accent: accent, muted: ink,
            rule: accent, code: paper, layout: .init(leading: leading, measure: px(720), paragraphSpacing: px(16)),
            styles: styles)
    }
    let theme = TypographyContract.ResolvedDocumentTheme(
        identity: .init(id: UUID(uuidString: "26C05DD9-F536-42C5-933D-F6F350E2DC58")!, revision: 1,
            name: "NR09B.3b native witness"), profile: .markdownV2,
        light: mode(.light), dark: mode(.dark), diagnostics: [])
    return try SemanticStyleSelection(snapshot: .init(encodedTheme: JSONEncoder().encode(theme)),
        mode: .light, adjustments: .init(textPercent: percent))
}

private func nativeTypographyInput(_ source: String) throws
    -> (PreparedDisplayDocument, InlineTextProjection, SemanticRoleContextIndex) {
    let doc = PreparedDisplayDocument(try MarkdownPreparer().prepare(source, mathRecognition: .enabled))
    guard case .paragraph(let text) = try #require(doc.blocks.first).content else {
        throw NativeTypographyFixtureError.missingParagraph
    }
    return (doc, text, SemanticRoleContextIndex(doc))
}
private enum NativeTypographyFixtureError: Error { case missingParagraph }

@MainActor
@Test func nr09bNativeTypographyAttributesUseOrderedComputedFontsWithoutReapplyingTraits() throws {
    let source = "**outer *first* end** and *outer **second** end* [read](/manual) \u{60}code\u{60}"
    let (doc, projection, context) = try nativeTypographyInput(source)
    let selection = try nativeTypographySelection(percent: 125)
    let candidate = try NativeSemanticTypographyRenderer.prepare(projection,
        context: context, selection: selection)
    let rendered = try #require(candidate)
    #expect(rendered.selection == selection && rendered.revision == doc.revision)
    #expect(Set(rendered.fonts.keys) == Set(projection.runs.map(\.id)))
    #expect(Array(String(rendered.text.attributedString.characters).utf8) == Array(projection.plainText.utf8))
    #expect(rendered.text.attributedString.runs.allSatisfy { $0.link == nil })
    let first = try #require(projection.runs.first { $0.text == "first" })
    let second = try #require(projection.runs.first { $0.text == "second" })
    let a = try #require(rendered.fonts[first.id])
    let b = try #require(rendered.fonts[second.id])
    #expect(a.plan.pointSize == 25 && b.plan.pointSize == 25)
    #expect(a.plan.requested.weight == 400 && a.plan.requested.slant == .italic)
    #expect(b.plan.requested.weight == 700 && b.plan.requested.slant == .normal)
    let firstRun = try #require(rendered.text.attributedString.runs.first {
        String(rendered.text.attributedString[$0.range].characters) == "first"
    })
    let secondRun = try #require(rendered.text.attributedString.runs.first {
        String(rendered.text.attributedString[$0.range].characters) == "second"
    })
    #expect(firstRun.swiftUI.font == a.font)
    #expect(secondRun.swiftUI.font == b.font)
    #expect(a.font != b.font)
    #expect(Array(doc.document.source.utf8) == Array(source.utf8))
}

@MainActor
@Test func nr09bNativeTypographyAttachmentRebindingConservesFontsAndRefusesForeignContext() throws {
    let source = "A **bold** $x$ B ![alt](/image) C"
    let (_, projection, context) = try nativeTypographyInput(source)
    // NR10.5 R2a: a foreign revision needs genuinely different input bytes.
    let (_, foreign, foreignContext) = try nativeTypographyInput(source + "\n")
    let selection = try nativeTypographySelection()
    let candidate = try NativeSemanticTypographyRenderer.prepare(projection,
        context: context, selection: selection)
    let first = try #require(candidate)
    let metrics = try #require(InlineAttachmentMetrics(width: 24, ascent: 16, descent: 4))
    let art = try #require(NativeInlineAttachment(
        metrics: metrics,
        artwork: Image(size: CGSize(width: 24, height: 20)) { context in
            context.fill(Path(CGRect(x: 0, y: 0, width: 24, height: 20)), with: .color(.red))
        }, accessibilityLabel: "art"))
    let rich = projection.runs.filter { $0.role == .mathInline || $0.role == .imageFallback }
    #expect(rich.count == 2)
    let bindings = Dictionary(uniqueKeysWithValues: rich.map { ($0.id, art) })
    let boundCandidate = try NativeSemanticTypographyRenderer.prepare(projection,
        context: context, selection: selection, attachments: bindings)
    let bound = try #require(boundCandidate)
    #expect(bound.text.attachmentCount == 2)
    #expect(bound.text.accessibleText == "A bold art B art C")
    #expect(first.text.attributedString == bound.text.attributedString)
    #expect(Set(first.fonts.keys) == Set(bound.fonts.keys))
    let foreignCandidate = try NativeSemanticTypographyRenderer.prepare(projection,
        context: foreignContext, selection: selection)
    #expect(foreignCandidate == nil)
    let old = try #require(foreign.runs.first { $0.role == .imageFallback })
    #expect(throws: InlineAttachmentBindingError.unknownOccurrence(old.id)) {
        try NativeSemanticTypographyRenderer.prepare(projection, context: context,
            selection: selection, attachments: [old.id: art])
    }
}

#if os(macOS)
@MainActor
@Test func nr09bNativeTypographyProducesActualInkAndReflowsAtTwoWidths() throws {
    _ = NSApplication.shared
    let (_, projection, context) = try nativeTypographyInput(
        "Native typography **has weight** and *has emphasis*. The same document wraps naturally at two widths.")
    let selection = try nativeTypographySelection(percent: 125)
    let candidate = try NativeSemanticTypographyRenderer.prepare(projection,
        context: context, selection: selection,
        style: .init(foreground: .black, codeForeground: .black))
    let prepared = try #require(candidate)
    func render(_ width: CGFloat) throws -> CGImage {
        let renderer = ImageRenderer(content: MarkdownInlineView(content: prepared.text)
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: width, alignment: .leading).padding(12)
            .background(Color.white).environment(\.colorScheme, .light))
        renderer.scale = 1
        renderer.isOpaque = true
        return try #require(renderer.cgImage)
    }
    func ink(_ image: CGImage) throws -> Bool {
        let w = image.width, h = image.height
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        return try pixels.withUnsafeMutableBytes { raw in
            let cg = try #require(CGContext(data: raw.baseAddress, width: w, height: h,
                bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
            cg.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            let p = raw.bindMemory(to: UInt8.self)
            return stride(from: 0, to: p.count, by: 4).contains {
                p[$0] < 160 && p[$0 + 1] < 160 && p[$0 + 2] < 160 && p[$0 + 3] > 200
            }
        }
    }
    let wide = try render(640), narrow = try render(190)
    #expect(wide.width == 664 && narrow.width == 214)
    #expect(narrow.height > wide.height)
    #expect(try ink(wide))
    #expect(try ink(narrow))
    if let path = ProcessInfo.processInfo.environment["SWIFTUIMD_NATIVE_EVIDENCE_DIR"] {
        let url = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        for (name, image) in [("nr09b3b-wide", wide), ("nr09b3b-narrow", narrow)] {
            let png = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
            try png.write(to: url.appendingPathComponent(name + ".png"), options: .atomic)
        }
        let receipt = "wide=\(wide.width)x\(wide.height)\nnarrow=\(narrow.width)x\(narrow.height)\nink=true\n"
        try Data(receipt.utf8).write(to: url.appendingPathComponent("nr09b3b-layout.txt"), options: .atomic)
    }
}
#endif


@MainActor
@Test func nr09bNativeFontResolutionRejectsInconsistentPlan() throws {
    let request = SemanticTypographyValue(font: .georgia, logicalFontPixels: 25, weight: 400, slant: .normal)
    let forged = SemanticNativeFontPlan(requested: request, family: .named("Unrelated"),
        fallbackFamily: .systemSerif, pointSize: 25, usedFamilyFallback: false)
    #expect(NativeSemanticFontResolver.resolve(forged) == nil)
    let badSize = SemanticNativeFontPlan(requested: request, family: .named("Georgia"),
        fallbackFamily: .systemSerif, pointSize: 24, usedFamilyFallback: false)
    #expect(NativeSemanticFontResolver.resolve(badSize) == nil)
}

@MainActor
@Test func nr09bNativeTypographyDisclosesLegacyFallbackFontsAndRetainsV1Code() throws {
    let (_, projection, context) = try nativeTypographyInput("ordinary \u{60}code\u{60} $x$ ![alt](/image) <b>")
    let selection = try nativeTypographySelection()
    let hostStyle = NativeInlineStyle(font: .system(size: 11), codeFont: .system(size: 13, design: .monospaced))
    let result = try NativeSemanticTypographyRenderer.prepare(projection,
        context: context, selection: selection, style: hostStyle)
    let rendered = try #require(result)
    for run in projection.runs where run.isFallback {
        let resolved = try #require(rendered.fonts[run.id])
        #expect(resolved.diagnostics.contains(.legacyFallbackTypography))
        #expect(resolved.actualFamily == nil)
        #expect(resolved.font == (run.role == .rawHTML ? hostStyle.codeFont : hostStyle.font))
    }
    let code = try #require(projection.runs.first { $0.role == .code })
    let activeCode = try #require(rendered.fonts[code.id])
    #expect(activeCode.plan.pointSize == 15)
    #expect(!activeCode.diagnostics.contains(.legacyFallbackTypography))
    let original = selection.snapshot.theme
    func v1Mode(_ mode: TypographyContract.ResolvedThemeMode) -> TypographyContract.ResolvedThemeMode {
        .init(mode: mode.mode, paper: mode.paper, ink: mode.ink, accent: mode.accent, muted: mode.muted,
            rule: mode.rule, code: mode.code, layout: mode.layout,
            styles: mode.styles.filter { TypographyContract.ThemeRoleProfile.markdownV1.roles.contains($0.role) })
    }
    let v1 = TypographyContract.ResolvedDocumentTheme(identity: original.identity, profile: .markdownV1,
        light: v1Mode(original.light), dark: v1Mode(original.dark), diagnostics: original.diagnostics)
    let old = try SemanticStyleSelection(snapshot: .init(encodedTheme: JSONEncoder().encode(v1)), mode: .light)
    let oldCandidate = try NativeSemanticTypographyRenderer.prepare(projection,
        context: context, selection: old, style: hostStyle)
    let oldRendered = try #require(oldCandidate)
    let oldCode = try #require(oldRendered.fonts[code.id])
    #expect(oldCode.font == hostStyle.codeFont)
    #expect(oldCode.diagnostics.contains(.legacyFallbackTypography))
    #expect(Array(String(oldRendered.text.attributedString.characters).utf8) == Array(projection.plainText.utf8))
    #expect(oldRendered.text.attributedString.runs.allSatisfy { $0.link == nil })
}
