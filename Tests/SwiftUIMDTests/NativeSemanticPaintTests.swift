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

private typealias PC = SemanticStyleContract

private func fixtureColor(_ hex: String) -> PC.ResolvedThemeColor { .init(hex: hex)! }

private func nativePaintSelection(mode: PC.ResolvedThemeColorMode = .light,
    profile: PC.ThemeRoleProfile = .markdownV2,
    inlineGradient: Bool = false) throws -> SemanticStyleSelection {
    func px(_ n: Double) -> PC.ResolvedLength { .init(value: n, unit: .px)! }
    let leading = PC.ResolvedLeading(ratio: 1.5)!
    func resolved(_ mode: PC.ResolvedThemeColorMode) -> PC.ResolvedThemeMode {
        let dark = mode == .dark
        let paper = fixtureColor(dark ? "#101010" : "#FFFFFF")
        let ink = fixtureColor(dark ? "#EEEEEE" : "#111111")
        let accent = fixtureColor(dark ? "#99BBDD" : "#225577")
        let code = fixtureColor(dark ? "#303030" : "#EEEEEE")
        let red = fixtureColor(dark ? "#FF7755" : "#AA2200")
        let blue = fixtureColor(dark ? "#66BBFF" : "#005599")
        let fill = fixtureColor(dark ? "#665533" : "#DDCCAA")
        let styles: [PC.ResolvedSemanticStyle] = profile.roles.map { role in
            switch role {
            case .paper: return .init(role: role, foreground: paper)
            case .body: return .init(role: role, font: .systemSans, foreground: ink,
                size: px(20), layout: .init(leading: leading))
            case .strong: return .init(role: role, font: .monospace, foreground: red,
                text: .init(weight: .bold, slant: .normal, decoration: .some(.none)))
            case .emphasis: return .init(role: role, font: .serif, foreground: blue,
                text: .init(weight: .normal, slant: .italic, decoration: .underline))
            case .link: return .init(role: role, foreground: accent, text: .init(decoration: .underline))
            case .quote: return .init(role: role, foreground: accent, surface: .solid(code))
            case .inlineCode: return .init(role: role, font: .monospace, size: px(16),
                surface: inlineGradient ? .linearTwoStop(red, blue, degrees: -35) : .solid(fill))
            case .unorderedMarker: return .init(role: role, marker: .disc)
            case .orderedMarker: return .init(role: role, marker: .decimal)
            case .thematicBreak: return .init(role: role, foreground: accent,
                layout: .init(before: px(0), after: px(8)))
            case .checkedMarker, .uncheckedMarker: return .init(role: role, foreground: ink,
                size: px(16), surface: .solid(paper))
            default: return .init(role: role)
            }
        }
        return .init(mode: mode, paper: paper, ink: ink, accent: accent, muted: ink,
            rule: accent, code: code, layout: .init(leading: leading, measure: px(720),
                paragraphSpacing: px(16)), styles: styles)
    }
    let theme = PC.ResolvedDocumentTheme(
        identity: .init(id: UUID(uuidString: "B05EC171-A1D0-4B99-B2D3-85F259E6A19C")!,
            revision: 1, name: "NR09B.4b native paint witness"), profile: profile,
        light: resolved(.light), dark: resolved(.dark), diagnostics: [])
    return try SemanticStyleSelection(snapshot: .init(encodedTheme: JSONEncoder().encode(theme)), mode: mode)
}

private func nativePaintInput(_ source: String) throws -> (PreparedDisplayDocument, InlineTextProjection, SemanticRoleContextIndex) {
    let doc = PreparedDisplayDocument(try MarkdownPreparer().prepare(source, mathRecognition: .enabled))
    guard case .paragraph(let text) = try #require(doc.blocks.first).content else {
        throw PaintFixtureError.missingParagraph
    }
    return (doc, text, SemanticRoleContextIndex(doc))
}
private enum PaintFixtureError: Error { case missingParagraph }

private func srgb(_ rgb: UInt32) -> Color {
    Color(.sRGB, red: Double((rgb >> 16) & 255) / 255,
        green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
}

@MainActor
@Test func nr09bNativePaintUsesContextualColorsDecorationAndQualifiedFonts() throws {
    let source = "**outer *first* end** and *outer **second** end* [**linked** ~~strike~~](/manual) **alone**"
    let (doc, projection, context) = try nativePaintInput(source)
    for mode in [PC.ResolvedThemeColorMode.light, .dark] {
        let selection = try nativePaintSelection(mode: mode)
        let result = try NativeSemanticPaintRenderer.prepare(projection, context: context, selection: selection)
        let painted = try #require(result)
        let priorCandidate = try NativeSemanticTypographyRenderer.prepare(projection, context: context, selection: selection)
        let prior = try #require(priorCandidate)
        #expect(painted.selection == selection && painted.revision == doc.revision)
        #expect(Set(painted.paints.keys) == Set(projection.runs.map(\.id)))
        #expect(Set(painted.fonts.keys) == Set(prior.fonts.keys))
        #expect(Array(String(painted.text.attributedString.characters).utf8) == Array(projection.plainText.utf8))
        #expect(painted.text.attributedString.runs.allSatisfy { $0.link == nil })
        for (word, role, color) in [("first", PC.DocumentStyleRole.emphasis, mode == .light ? UInt32(0x005599) : 0x66BBFF),
                                    ("second", .strong, mode == .light ? UInt32(0xAA2200) : 0xFF7755)] {
            let run = try #require(projection.runs.first { $0.text == word })
            let receipt = try #require(painted.paints[run.id])
            let attr = try #require(painted.text.attributedString.runs.first {
                String(painted.text.attributedString[$0.range].characters) == word
            })
            #expect(receipt.foreground?.sourceRole == role)
            #expect(receipt.foreground?.color.rgb == color)
            #expect(attr.swiftUI.foregroundColor == srgb(color))
            #expect(attr.swiftUI.font == prior.fonts[run.id]?.font)
            #expect(attr.swiftUI.underlineStyle != nil)
            #expect(receipt.diagnostics.contains(.decorationFlattened))
        }
        let linked = try #require(painted.text.attributedString.runs.first {
            String(painted.text.attributedString[$0.range].characters) == "linked"
        })
        let strike = try #require(painted.text.attributedString.runs.first {
            String(painted.text.attributedString[$0.range].characters) == "strike"
        })
        let alone = try #require(painted.text.attributedString.runs.first {
            String(painted.text.attributedString[$0.range].characters) == "alone"
        })
        #expect(linked.swiftUI.underlineStyle != nil)
        #expect(strike.swiftUI.underlineStyle != nil && strike.swiftUI.strikethroughStyle != nil)
        #expect(alone.swiftUI.underlineStyle == nil)
        #expect(Array(doc.document.source.utf8) == Array(source.utf8))
    }
}

@MainActor
@Test func nr09bNativePaintInlineSolidGradientAndLegacyFallbackAreExplicit() throws {
    let (_, projection, context) = try nativePaintInput("plain \u{60}code\u{60} $x$ ![alt](/image) <b>")
    let code = try #require(projection.runs.first { $0.role == .code })
    let style = NativeInlineStyle(codeForeground: .green, fallbackForeground: .purple)
    let selection = try nativePaintSelection()
    let candidate = try NativeSemanticPaintRenderer.prepare(projection, context: context, selection: selection, style: style)
    let solid = try #require(candidate)
    let codeReceipt = try #require(solid.paints[code.id])
    let attr = try #require(solid.text.attributedString.runs.first {
        String(solid.text.attributedString[$0.range].characters) == "code"
    })
    #expect(codeReceipt.surface == .explicit(.solid(fixtureColor("#DDCCAA"))))
    #expect(attr.swiftUI.backgroundColor == srgb(0xDDCCAA))
    #expect(attr.swiftUI.foregroundColor == srgb(0x111111))
    #expect(codeReceipt.diagnostics.contains(.inlineBoxGeometryDeferred))
    for run in projection.runs where run.isFallback {
        let receipt = try #require(solid.paints[run.id])
        #expect(receipt.foreground == nil)
        #expect(receipt.diagnostics.contains(.legacyFallbackPaint))
    }
    #expect(solid.text.attributedString.runs.contains { $0.swiftUI.foregroundColor == .purple })

    let gradientSelection = try nativePaintSelection(inlineGradient: true)
    let gradientCandidate = try NativeSemanticPaintRenderer.prepare(projection, context: context,
        selection: gradientSelection, style: style)
    let gradient = try #require(gradientCandidate)
    let gradientReceipt = try #require(gradient.paints[code.id])
    #expect(gradientReceipt.surface == .explicit(.linearTwoStop(fixtureColor("#AA2200"), fixtureColor("#005599"), degrees: -35)))
    #expect(gradientReceipt.diagnostics.contains(.inlineGradientUnsupported))
    let gradientRun = try #require(gradient.text.attributedString.runs.first {
        String(gradient.text.attributedString[$0.range].characters) == "code"
    })
    #expect(gradientRun.swiftUI.backgroundColor == nil)

    let v1 = try nativePaintSelection(profile: .markdownV1)
    let oldCandidate = try NativeSemanticPaintRenderer.prepare(projection, context: context, selection: v1, style: style)
    let old = try #require(oldCandidate)
    let oldCode = try #require(old.paints[code.id])
    #expect(oldCode.surface == .outsideProfile && oldCode.foreground == nil)
    #expect(oldCode.diagnostics.contains(.legacyFallbackPaint))
    let oldAttr = try #require(old.text.attributedString.runs.first {
        String(old.text.attributedString[$0.range].characters) == "code"
    })
    #expect(oldAttr.swiftUI.foregroundColor == .green && oldAttr.swiftUI.backgroundColor == nil)
}

@MainActor
@Test func nr09bNativePaintKeepsExplicitAttachmentBindingsAndRefusesForeignContext() throws {
    let source = "**bold** $x$ ![alt](/image)"
    let (_, projection, context) = try nativePaintInput(source)
    // NR10.5 R2a: a foreign revision needs genuinely different input bytes.
    let (_, foreign, foreignContext) = try nativePaintInput(source + "\n")
    let selection = try nativePaintSelection()
    let firstCandidate = try NativeSemanticPaintRenderer.prepare(projection, context: context, selection: selection)
    let first = try #require(firstCandidate)
    let metrics = try #require(InlineAttachmentMetrics(width: 24, ascent: 16, descent: 4))
    let art = try #require(NativeInlineAttachment(metrics: metrics,
        artwork: Image(size: CGSize(width: 24, height: 20)) { cg in
            cg.fill(Path(CGRect(x: 0, y: 0, width: 24, height: 20)), with: .color(.red))
        }, accessibilityLabel: "art"))
    let ids = projection.runs.filter { $0.role == .mathInline || $0.role == .imageFallback }.map(\.id)
    #expect(ids.count == 2)
    let boundCandidate = try NativeSemanticPaintRenderer.prepare(projection, context: context,
        selection: selection, attachments: Dictionary(uniqueKeysWithValues: ids.map { ($0, art) }))
    let bound = try #require(boundCandidate)
    #expect(bound.text.attachmentCount == 2)
    #expect(bound.text.accessibleText == "bold art art")
    #expect(bound.text.attributedString == first.text.attributedString)
    #expect(Set(bound.paints.keys) == Set(first.paints.keys))
    let foreignCandidate = try NativeSemanticPaintRenderer.prepare(projection, context: foreignContext, selection: selection)
    #expect(foreignCandidate == nil)
    let old = try #require(foreign.runs.first { $0.role == .imageFallback })
    #expect(throws: InlineAttachmentBindingError.unknownOccurrence(old.id)) {
        try NativeSemanticPaintRenderer.prepare(projection, context: context,
            selection: selection, attachments: [old.id: art])
    }
}

#if os(macOS)
private struct PaintPixels {
    let width: Int
    let height: Int
    let data: [UInt8]
    init(_ image: CGImage) throws {
        let w = image.width, h = image.height
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        try bytes.withUnsafeMutableBytes { raw in
            let cg = try #require(CGContext(data: raw.baseAddress, width: w, height: h,
                bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
            cg.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        width = w; height = h; data = bytes
    }
    func pixel(_ x: Int, _ y: Int) -> (Int, Int, Int, Int) {
        let i = (y * width + x) * 4
        return (Int(data[i]), Int(data[i+1]), Int(data[i+2]), Int(data[i+3]))
    }
    func countNear(_ rgb: UInt32, tolerance: Int = 8) -> Int {
        let r = Int((rgb >> 16) & 255), g = Int((rgb >> 8) & 255), b = Int(rgb & 255)
        var count = 0
        for i in stride(from: 0, to: data.count, by: 4) {
            let redDifference: Int = abs(Int(data[i]) - r)
            let greenDifference: Int = abs(Int(data[i + 1]) - g)
            let blueDifference: Int = abs(Int(data[i + 2]) - b)
            let alpha: UInt8 = data[i + 3]
            if redDifference > tolerance { continue }
            if greenDifference > tolerance { continue }
            if blueDifference > tolerance { continue }
            if alpha < 250 { continue }
            count += 1
        }
        return count
    }
}

@MainActor private func paintImage<V: View>(_ view: V) throws -> CGImage {
    let renderer = ImageRenderer(content: view)
    renderer.scale = 1
    renderer.isOpaque = true
    return try #require(renderer.cgImage)
}

private func writePaintPNG(_ image: CGImage, name: String) throws {
    guard let dir = ProcessInfo.processInfo.environment["SWIFTUIMD_NATIVE_EVIDENCE_DIR"] else { return }
    let url = URL(fileURLWithPath: dir, isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    let png = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
    try png.write(to: url.appendingPathComponent(name + ".png"), options: .atomic)
}

@MainActor
@Test func nr09bNativePaintSurfacePixelsPreserveSolidAndGradientOrientation() throws {
    _ = NSApplication.shared
    let solid = try #require(NativeSemanticSurfaceRenderer.prepare(.explicit(.solid(fixtureColor("#225577")))))
    let solidImage = try paintImage(solid.frame(width: 160, height: 80))
    let solidPixels = try PaintPixels(solidImage)
    #expect(solidPixels.width == 160 && solidPixels.height == 80)
    #expect(solidPixels.countNear(0x225577) > 12_000)
    let gradient = try #require(NativeSemanticSurfaceRenderer.prepare(.explicit(
        .linearTwoStop(fixtureColor("#FF0000"), fixtureColor("#0000FF"), degrees: 0))))
    let wide = try paintImage(gradient.frame(width: 160, height: 80))
    let tall = try paintImage(gradient.frame(width: 80, height: 160))
    for image in [wide, tall] {
        let p = try PaintPixels(image)
        let left = p.pixel(4, p.height / 2)
        let right = p.pixel(p.width - 5, p.height / 2)
        #expect(left.0 > 200 && left.2 < 100 && left.3 > 250)
        #expect(right.2 > 200 && right.0 < 100 && right.3 > 250)
    }
    let reverse = try #require(NativeSemanticSurfaceRenderer.prepare(.explicit(
        .linearTwoStop(fixtureColor("#FF0000"), fixtureColor("#0000FF"), degrees: 180))))
    let reversedImage = try paintImage(reverse.frame(width: 160, height: 80))
    let reversedPixels = try PaintPixels(reversedImage)
    #expect(reversedPixels.pixel(4, 40).2 > 200)
    #expect(reversedPixels.pixel(155, 40).0 > 200)
    let diagonal = try #require(NativeSemanticSurfaceRenderer.prepare(.explicit(
        .linearTwoStop(fixtureColor("#FF0000"), fixtureColor("#0000FF"), degrees: 45))))
    let diagonalImage = try paintImage(diagonal.frame(width: 160, height: 80))
    let d = try PaintPixels(diagonalImage)
    #expect(d.pixel(4, 40).0 > d.pixel(155, 40).0)
    #expect(abs(d.pixel(80, 4).0 - d.pixel(80, 75).0) > 25)
    #expect(NativeSemanticSurfaceRenderer.prepare(.transparent) != nil)
    #expect(NativeSemanticSurfaceRenderer.prepare(.outsideProfile) == nil)
    #expect(NativeSemanticSurfaceRenderer.prepare(.reserved) == nil)
    #expect(NativeSemanticSurfaceRenderer.prepare(.notApplicable) == nil)
    for (name, image) in [("solid", solidImage), ("wide", wide), ("tall", tall),
                          ("reverse", reversedImage), ("diagonal", diagonalImage)] {
        try writePaintPNG(image, name: "nr09b4b-surface-" + name)
    }
    print("NR09B4B_SURFACE_PIXELS_PASS")
}

@MainActor
@Test func nr09bNativePaintActualTextPixelsInLightAndDarkModes() throws {
    _ = NSApplication.shared
    let (_, projection, context) = try nativePaintInput("Reading **strong words** and *emphasized words* with \u{60}code\u{60}. The same text wraps across lines.")
    for mode in [PC.ResolvedThemeColorMode.light, .dark] {
        let selection = try nativePaintSelection(mode: mode)
        let candidate = try NativeSemanticPaintRenderer.prepare(projection, context: context, selection: selection)
        let rendered = try #require(candidate)
        let paper = try #require(NativeSemanticSurfaceRenderer.prepare(
            SemanticPaintProjection.surface(selection: selection, role: .paper)))
        func render(_ width: CGFloat) throws -> CGImage {
            try paintImage(MarkdownInlineView(content: rendered.text)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: width, alignment: .leading).padding(12)
                .background(paper)
                .environment(\.colorScheme, mode == .light ? .light : .dark))
        }
        let wide = try render(640), narrow = try render(190)
        #expect(wide.width == 664 && narrow.width == 214)
        #expect(narrow.height > wide.height)
        for image in [wide, narrow] {
            let p = try PaintPixels(image)
            let dark = mode == .dark
            #expect(p.countNear(dark ? 0x101010 : 0xFFFFFF) > 1000)
            #expect(p.countNear(dark ? 0xFF7755 : 0xAA2200) > 20)
            #expect(p.countNear(dark ? 0x66BBFF : 0x005599) > 20)
            #expect(p.countNear(dark ? 0x665533 : 0xDDCCAA) > 20)
        }
        try writePaintPNG(wide, name: "nr09b4b-text-" + mode.rawValue + "-wide")
        try writePaintPNG(narrow, name: "nr09b4b-text-" + mode.rawValue + "-narrow")
        print("NR09B4B_TEXT_\(mode.rawValue.uppercased())=\(wide.width)x\(wide.height),\(narrow.width)x\(narrow.height)")
    }
}
#endif
