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

private typealias VC = SemanticStyleContract

#if os(macOS)
private func verticalSelection(font: VC.ResolvedThemeFont = .systemSans,
    mode: VC.ResolvedThemeColorMode = .light, percent: Int = 100,
    leading: VC.ReaderThemeAdjustments.Leading = .themeDefault) throws -> SemanticStyleSelection {
    func px(_ n: Double) -> VC.ResolvedLength { .init(value: n, unit: .px)! }
    func rem(_ n: Double) -> VC.ResolvedLength { .init(value: n, unit: .rem)! }
    func ratio(_ n: Double) -> VC.ResolvedLeading { .init(ratio: n)! }
    func resolved(_ mode: VC.ResolvedThemeColorMode) -> VC.ResolvedThemeMode {
        let dark = mode == .dark
        let paper = VC.ResolvedThemeColor(hex: dark ? "#101010" : "#FFFFFF")!
        let ink = VC.ResolvedThemeColor(hex: dark ? "#EEEEEE" : "#111111")!
        let accent = VC.ResolvedThemeColor(hex: dark ? "#99BBDD" : "#225577")!
        let base = ratio(dark ? 1.8 : 1.5)
        let styles: [VC.ResolvedSemanticStyle] = VC.ThemeRoleProfile.markdownV2.roles.map { role in
            switch role {
            case .paper: return .init(role: role, foreground: paper)
            case .body: return .init(role: role, font: font, foreground: ink, size: px(20),
                layout: .init(leading: base))
            case .paragraph: return .init(role: role, layout: .init(
                leading: ratio(1.35), before: rem(0.5)))
            case .quote: return .init(role: role, layout: .init(leading: ratio(1.65)))
            case .h1: return .init(role: role, layout: .init(leading: ratio(0.8), after: px(0)))
            case .strong: return .init(role: role, size: px(24), text: .init(weight: .bold))
            case .emphasis: return .init(role: role, text: .init(slant: .italic, decoration: .underline))
            case .link: return .init(role: role, foreground: accent)
            case .unorderedMarker: return .init(role: role, marker: .disc)
            case .orderedMarker: return .init(role: role, marker: .decimal)
            case .inlineCode: return .init(role: role, font: .monospace, size: px(15), surface: .solid(paper))
            case .thematicBreak: return .init(role: role, foreground: accent,
                layout: .init(before: px(0), after: px(8)))
            case .checkedMarker, .uncheckedMarker: return .init(role: role, foreground: ink,
                size: px(16), surface: .solid(paper))
            default: return .init(role: role)
            }
        }
        return .init(mode: mode, paper: paper, ink: ink, accent: accent, muted: ink,
            rule: accent, code: paper, layout: .init(leading: base, measure: px(720),
                paragraphSpacing: dark ? px(24) : rem(1.25)), styles: styles)
    }
    let theme = VC.ResolvedDocumentTheme(identity: .init(
        id: UUID(uuidString: "DFEE647C-03C2-469F-B153-DC1A9C85592D")!,
        revision: 1, name: "NR09B.5b.2 vertical witness"),
        profile: .markdownV2, light: resolved(.light), dark: resolved(.dark), diagnostics: [])
    return try SemanticStyleSelection(snapshot: .init(encodedTheme: JSONEncoder().encode(theme)),
        mode: mode, adjustments: .init(textPercent: percent, leading: leading))
}

private enum VerticalFixtureError: Error { case missingBlock }

private func verticalInput(_ source: String) throws
    -> (PreparedDisplayDocument, BlockDisplayProjection, SemanticRoleContextIndex) {
    let doc = PreparedDisplayDocument(try MarkdownPreparer().prepare(source, mathRecognition: .enabled))
    let block = try #require(doc.blocks.first)
    return (doc, block, SemanticRoleContextIndex(doc))
}

@MainActor
private func verticalPrepare(_ block: BlockDisplayProjection,
    _ context: SemanticRoleContextIndex, _ selection: SemanticStyleSelection,
    attachments: [PreparedNodeID: NativeInlineAttachment] = [:]) throws -> NativeSemanticVerticalPreparation {
    let candidate = try NativeSemanticVerticalRenderer.prepare(block, context: context,
        selection: selection, attachments: attachments)
    return try #require(candidate)
}

@MainActor
@Test func nr09bNativeVerticalUsesContextualLeadingAndOnceScaledReference() throws {
    _ = NSApplication.shared
    let (doc, block, context) = try verticalInput("> H0H  \n> H0H  \n> H0H")
    guard case .quote(let children) = block.content else { throw VerticalFixtureError.missingBlock }
    let child = try #require(children.first)
    for font in [VC.ResolvedThemeFont.systemSans, .menlo] {
        for percent in [85, 100, 135] {
            for adjustment in [VC.ReaderThemeAdjustments.Leading.themeDefault, .relaxed] {
                let selection = try verticalSelection(font: font, percent: percent, leading: adjustment)
                let result = try verticalPrepare(child, context, selection)
                let g = result.geometry
                let size = 20 * Double(percent) / 100
                let ratio = adjustment == .themeDefault ? 1.65 : 1.95
                let requested = size * ratio
                let natural = try #require(g.naturalBaselinePoints)
                let extra = try #require(g.additionalLineSpacingPoints)
                #expect(result.blockID == child.id && result.role == .paragraph)
                #expect(result.headingLevel == nil)
                #expect(result.paint.selection == selection && result.paint.revision == doc.revision)
                #expect(g.leading.ratio == ratio)
                #expect(g.leading.source == (adjustment == .themeDefault ? .role(.quote) : .windowAdjustment))
                #expect(g.referenceFont.plan.pointSize == size)
                #expect(abs(g.requestedBaselinePoints - requested) < 0.001)
                #expect(natural.isFinite && natural > 0)
                #expect(abs(extra - max(0, requested - natural)) < 0.001)
                #expect(g.diagnostics.contains(.nativeMinimumRetained) == (requested < natural))
                #expect(g.spacing.before == 8 && g.spacing.after == 20)
                if font == .menlo {
                    #expect(g.referenceFont.actualFamily == "Menlo")
                    #expect(g.referenceFont.actualPostScriptName != nil)
                }
            }
        }
    }
}

@MainActor
@Test func nr09bNativeVerticalHeadingMinimumAndFixedLocalSpacingRemainExplicit() throws {
    _ = NSApplication.shared
    let (_, h1, c1) = try verticalInput("# Heading")
    let (_, h2, c2) = try verticalInput("## Heading")
    let (_, para, cp) = try verticalInput("Paragraph")
    let selection = try verticalSelection(leading: .relaxed)
    let first = try verticalPrepare(h1, c1, selection)
    let second = try verticalPrepare(h2, c2, selection)
    #expect(first.role == .h1 && first.headingLevel == 1)
    #expect(first.geometry.leading.ratio == 0.8 && first.geometry.leading.source == .role(.h1))
    #expect(first.geometry.requestedBaselinePoints == 16)
    let natural = try #require(first.geometry.naturalBaselinePoints)
    #expect(natural > 16)
    #expect(first.geometry.additionalLineSpacingPoints == 0)
    #expect(first.geometry.diagnostics.contains(.nativeMinimumRetained))
    #expect(first.geometry.spacing.before == 0 && first.geometry.spacing.after == 0)
    #expect(second.role == .h2 && second.headingLevel == 2)
    #expect(second.geometry.leading.ratio == 1.2)
    #expect(second.geometry.leading.source == .headingBaseline(.h2))
    #expect(second.geometry.spacing.before == 32 && second.geometry.spacing.after == 9.6)

    for mode in [VC.ResolvedThemeColorMode.light, .dark] {
        for percent in [85, 135] {
            let scaled = try verticalSelection(mode: mode, percent: percent)
            let result = try verticalPrepare(para, cp, scaled)
            #expect(result.geometry.spacing.before == 8)
            #expect(result.geometry.spacing.after == (mode == .light ? 20 : 24))
            #expect(result.geometry.leading.ratio == 1.35)
        }
    }
}

@MainActor
@Test func nr09bNativeVerticalDefersMixedAndAttachmentMetricsWithoutLosingPaint() throws {
    _ = NSApplication.shared
    let source = "**Large bold** [link](/manual) $x$ ![alt](/image)"
    let (doc, block, context) = try verticalInput(source)
    guard case .paragraph(let projection) = block.content else { throw VerticalFixtureError.missingBlock }
    let selection = try verticalSelection(leading: .relaxed)
    let first = try verticalPrepare(block, context, selection)
    #expect(first.geometry.diagnostics.contains(.mixedLineMetricsDeferred))
    #expect(first.geometry.diagnostics.contains(.legacyFallbackMetricsDeferred))
    #expect(first.geometry.naturalBaselinePoints == nil)
    #expect(first.geometry.additionalLineSpacingPoints == nil)
    let priorCandidate = try NativeSemanticPaintRenderer.prepare(projection, context: context, selection: selection)
    let prior = try #require(priorCandidate)
    #expect(first.paint.text.attributedString == prior.text.attributedString)
    #expect(first.paint.text.attributedString.runs.allSatisfy { $0.link == nil })

    let metrics = try #require(InlineAttachmentMetrics(width: 24, ascent: 16, descent: 4))
    let art = try #require(NativeInlineAttachment(metrics: metrics,
        artwork: Image(size: CGSize(width: 24, height: 20)) { cg in
            cg.fill(Path(CGRect(x: 0, y: 0, width: 24, height: 20)), with: .color(.red))
        }, accessibilityLabel: "art"))
    let ids = projection.runs.filter { $0.role == .mathInline || $0.role == .imageFallback }.map(\.id)
    #expect(ids.count == 2)
    let attachments = Dictionary(uniqueKeysWithValues: ids.map { ($0, art) })
    let bound = try verticalPrepare(block, context, selection, attachments: attachments)
    #expect(bound.geometry.diagnostics.contains(.attachmentLineMetricsDeferred))
    #expect(bound.geometry.additionalLineSpacingPoints == nil)
    // The exact metrics stay deferred; the lines still get the reference leading.
    #expect(first.geometry.appliedLineSpacingPoints > 0)
    #expect(first.geometry.appliedLineSpacingPoints == 2 * first.geometry.halfLeadingPoints)
    #expect(bound.geometry.appliedLineSpacingPoints == first.geometry.appliedLineSpacingPoints)
    #expect(bound.paint.text.attachmentCount == 2)
    #expect(bound.paint.text.accessibleText == "Large bold link art art")
    #expect(bound.paint.text.attributedString == prior.text.attributedString)
    #expect(Array(doc.document.source.utf8) == Array(source.utf8))
    // NR10.5 R2a: a foreign revision needs genuinely different input bytes.
    let (_, foreignBlock, foreignContext) = try verticalInput(source + "\n")
    let foreign = try NativeSemanticVerticalRenderer.prepare(block, context: foreignContext, selection: selection)
    #expect(foreign == nil)
    guard case .paragraph(let foreignProjection) = foreignBlock.content else {
        throw VerticalFixtureError.missingBlock
    }
    let foreignID = try #require(foreignProjection.runs.first { $0.role == .imageFallback }?.id)
    #expect(throws: InlineAttachmentBindingError.unknownOccurrence(foreignID)) {
        try NativeSemanticVerticalRenderer.prepare(block, context: context, selection: selection,
            attachments: [foreignID: art])
    }
    let (_, unsupported, unsupportedContext) = try verticalInput("---")
    let absent = try NativeSemanticVerticalRenderer.prepare(unsupported,
        context: unsupportedContext, selection: selection)
    #expect(absent == nil)
}

@MainActor
private func verticalImage<V: View>(_ view: V) throws -> CGImage {
    let renderer = ImageRenderer(content: view.background(Color.white))
    renderer.scale = 2
    renderer.isOpaque = true
    return try #require(renderer.cgImage)
}

/// Three identical glyph rows: ink-band top-to-top distances equal
/// baseline-to-baseline distances for this controlled specimen only.
/// Do not treat arbitrary mixed glyph bounds as baseline coordinates.
private func verticalInkBands(_ image: CGImage) throws -> [(start: Int, end: Int)] {
    let w = image.width
    let h = image.height
    let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    var bytes = [UInt8](repeating: 0, count: w * h * 4)
    try bytes.withUnsafeMutableBytes { raw in
        let info = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        let cg = try #require(CGContext(data: raw.baseAddress, width: w, height: h,
            bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: info))
        cg.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    }
    var bands: [(start: Int, end: Int)] = []
    var start: Int?
    for y in 0..<h {
        var ink = 0
        for x in 0..<w {
            let i = (y * w + x) * 4
            if bytes[i] >= 160 { continue }
            if bytes[i + 1] >= 160 { continue }
            if bytes[i + 2] >= 160 { continue }
            if bytes[i + 3] < 250 { continue }
            ink += 1
        }
        if ink >= 3 {
            if start == nil { start = y }
        } else if let first = start {
            bands.append((first, y - 1))
            start = nil
        }
    }
    if let first = start { bands.append((first, h - 1)) }
    return bands
}

private func verticalIntervals(_ bands: [(start: Int, end: Int)]) throws -> [Double] {
    try #require(bands.count == 3)
    return [Double(bands[1].start - bands[0].start) / 2,
            Double(bands[2].start - bands[1].start) / 2]
}

private func writeVerticalPNG(_ image: CGImage, name: String) throws {
    guard let dir = ProcessInfo.processInfo.environment["SWIFTUIMD_NATIVE_EVIDENCE_DIR"] else { return }
    let url = URL(fileURLWithPath: dir, isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    let png = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
    try png.write(to: url.appendingPathComponent(name + ".png"), options: .atomic)
}

@MainActor
@Test func nr09bNativeVerticalActualBaselineIntervalsAndLocalPadding() throws {
    _ = NSApplication.shared
    let source = "H0H  \nH0H  \nH0H"
    let (doc, block, context) = try verticalInput(source)
    var previousInterval = 0.0
    for adjustment in [VC.ReaderThemeAdjustments.Leading.tight, .normal, .relaxed] {
        let selection = try verticalSelection(font: .monospace, leading: adjustment)
        let result = try verticalPrepare(block, context, selection)
        let g = result.geometry
        let natural = try #require(g.naturalBaselinePoints)
        let extra = try #require(g.additionalLineSpacingPoints)
        #expect(result.paint.text.accessibleText == "H0H\nH0H\nH0H")
        let plain = try verticalImage(MarkdownInlineView(content: result.paint.text)
            .lineSpacing(0).fixedSize(horizontal: false, vertical: true)
            .frame(width: 220, alignment: .leading))
        let naturalBands = try verticalInkBands(plain)
        let naturalIntervals = try verticalIntervals(naturalBands)
        for interval in naturalIntervals {
            #expect(abs(interval - natural) <= 1.5)
        }
        // NR09E: the line box's edge half-leading belongs to the text, not to
        // the local block spacing measured below.
        #expect(g.halfLeadingPoints == extra / 2)
        let unpadded = try verticalImage(MarkdownInlineView(content: result.paint.text)
            .lineSpacing(CGFloat(extra)).fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, CGFloat(g.halfLeadingPoints))
            .frame(width: 220, alignment: .leading))
        let actual = try verticalImage(NativeSemanticVerticalBlockView(preparation: result)
            .frame(width: 220, alignment: .leading))
        let bands = try verticalInkBands(actual)
        let intervals = try verticalIntervals(bands)
        let unpaddedBands = try verticalInkBands(unpadded)
        let unpaddedIntervals = try verticalIntervals(unpaddedBands)
        let effective = max(natural, g.requestedBaselinePoints)
        for interval in intervals {
            #expect(abs(interval - effective) <= 1.5)
        }
        #expect(intervals == unpaddedIntervals)
        #expect(intervals[0] > previousInterval)
        previousInterval = intervals[0]
        #expect(actual.width == 440 && unpadded.width == 440)
        #expect(actual.height - unpadded.height == 56)
        // Bitmap row order may differ from view coordinates. Verify both
        // opposite edge expansions (8pt and 20pt), independent of order.
        let paddedFirst = try #require(bands.first)
        let paddedLast = try #require(bands.last)
        let bareFirst = try #require(unpaddedBands.first)
        let bareLast = try #require(unpaddedBands.last)
        let firstExpansion = paddedFirst.start - bareFirst.start
        let lastExpansion = actual.height - 1 - paddedLast.end - (unpadded.height - 1 - bareLast.end)
        #expect([firstExpansion, lastExpansion].sorted() == [16, 40])
        #expect(Array(doc.document.source.utf8) == Array(source.utf8))
        try writeVerticalPNG(actual, name: "nr09b5b2-leading-" + adjustment.rawValue)
        print("NR09B5B2_LEADING mode=\(adjustment.rawValue) natural=\(natural) requested=\(g.requestedBaselinePoints) extra=\(extra) intervals=\(intervals[0]),\(intervals[1]) image=\(actual.width)x\(actual.height) unpadded=\(unpadded.height) edge=\(firstExpansion),\(lastExpansion)")
    }
}
#endif
