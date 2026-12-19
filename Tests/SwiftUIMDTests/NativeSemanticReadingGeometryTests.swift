// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftUI
import SwiftUIMD
import SwiftUIMDCore
import Testing
#if os(macOS)
import AppKit
import CoreText
import CoreGraphics
#endif

private typealias RC = SemanticStyleContract

private func nativeReadingSelection(font: RC.ResolvedThemeFont = .systemSans,
    mode: RC.ResolvedThemeColorMode = .light, percent: Int = 100,
    width: RC.ReaderThemeAdjustments.Width = .themeDefault,
    leading: RC.ReaderThemeAdjustments.Leading = .themeDefault) throws -> SemanticStyleSelection {
    func px(_ n: Double) -> RC.ResolvedLength { .init(value: n, unit: .px)! }
    func rem(_ n: Double) -> RC.ResolvedLength { .init(value: n, unit: .rem)! }
    func resolved(_ mode: RC.ResolvedThemeColorMode) -> RC.ResolvedThemeMode {
        let dark = mode == .dark
        let paper = RC.ResolvedThemeColor(hex: dark ? "#101010" : "#FFFFFF")!
        let ink = RC.ResolvedThemeColor(hex: dark ? "#EEEEEE" : "#111111")!
        let accent = RC.ResolvedThemeColor(hex: dark ? "#99BBDD" : "#225577")!
        let baseLeading = RC.ResolvedLeading(ratio: dark ? 1.8 : 1.5)!
        let styles: [RC.ResolvedSemanticStyle] = RC.ThemeRoleProfile.markdownV2.roles.map { role in
            switch role {
            case .paper: return .init(role: role, foreground: paper)
            case .body: return .init(role: role, font: font, foreground: ink, size: px(20),
                layout: .init(leading: baseLeading))
            case .h1: return .init(role: role, layout: .init(leading: .init(ratio: 1.25), after: px(0)))
            case .strong: return .init(role: role, text: .init(weight: .bold))
            case .emphasis: return .init(role: role, text: .init(slant: .italic, decoration: .underline))
            case .link: return .init(role: role, foreground: accent)
            case .unorderedMarker: return .init(role: role, marker: .disc)
            case .orderedMarker: return .init(role: role, marker: .decimal)
            case .inlineCode: return .init(role: role, font: .monospace, size: px(15),
                surface: .solid(paper))
            case .thematicBreak: return .init(role: role, foreground: accent,
                layout: .init(before: px(0), after: px(8)))
            case .checkedMarker, .uncheckedMarker: return .init(role: role, foreground: ink,
                size: px(16), surface: .solid(paper))
            default: return .init(role: role)
            }
        }
        return .init(mode: mode, paper: paper, ink: ink, accent: accent, muted: ink,
            rule: accent, code: paper, layout: .init(leading: baseLeading,
                measure: dark ? px(640) : rem(45), paragraphSpacing: dark ? px(24) : rem(1.25)),
            styles: styles)
    }
    let theme = RC.ResolvedDocumentTheme(identity: .init(
        id: UUID(uuidString: "F9086C74-6F83-4825-A928-638D5F531BAB")!,
        revision: 1, name: "NR09B.5b.1 native reading witness"),
        profile: .markdownV2, light: resolved(.light), dark: resolved(.dark), diagnostics: [])
    return try SemanticStyleSelection(snapshot: .init(encodedTheme: JSONEncoder().encode(theme)),
        mode: mode, adjustments: .init(textPercent: percent, leading: leading, width: width))
}

#if os(macOS)
@MainActor
@Test func nr09bNativeReadingFixedMeasureConservesLogicalLengthsAndRefusesInvalidWidth() throws {
    for mode in [RC.ResolvedThemeColorMode.light, .dark] {
        for percent in [85, 100, 135] {
            let selection = try nativeReadingSelection(mode: mode, percent: percent, leading: .relaxed)
            let candidate = NativeSemanticReadingRenderer.prepare(selection: selection)
            let geometry = try #require(candidate)
            let requested: Double = mode == .light ? 720 : 640
            let paragraph: Double = mode == .light ? 20 : 24
            #expect(geometry.selection == selection)
            #expect(geometry.logical.measure == .logicalPixels(requested))
            #expect(geometry.logical.leading == 1.95)
            #expect(geometry.logical.paragraphSpacing == paragraph)
            #expect(geometry.metricSource == .fixedLogicalLength)
            #expect(geometry.zeroWidthPoints == nil)
            #expect(geometry.requestedWidthPoints == requested)
            #expect(geometry.bodyFont.plan.pointSize == 20 * Double(percent) / 100)
            #expect(geometry.width(fitting: nil) == requested)
            #expect(geometry.width(fitting: 214) == 214)
            #expect(geometry.width(fitting: 2000) == requested)
            for bad in [0.0, -1.0, Double.infinity, -Double.infinity, Double.nan] {
                #expect(geometry.width(fitting: bad) == nil)
            }
        }
    }
}

/// Independent Core Text witness for the selected PostScript face.
/// It is not an assertion about arbitrary SwiftUI glyph runs.
private func namedZeroAdvance(_ name: String, size: Double) throws -> Double {
    let face = CTFontCreateWithName(name as CFString, CGFloat(size), nil)
    #expect((CTFontCopyPostScriptName(face) as String) == name)
    var character: UniChar = 0x30
    var glyph: CGGlyph = 0
    let hasGlyph = CTFontGetGlyphsForCharacters(face, &character, &glyph, 1)
    try #require(hasGlyph && glyph != 0)
    var advance = CGSize.zero
    let total = CTFontGetAdvancesForGlyphs(face, .horizontal, &glyph, &advance, 1)
    #expect(abs(total - Double(advance.width)) < 0.001)
    try #require(total.isFinite && total > 0)
    return total
}

@MainActor
@Test func nr09bNativeReadingNamedMeasureUsesResolvedPostScriptAndOnceScaledAdvance() throws {
    _ = NSApplication.shared
    let widths: [(RC.ReaderThemeAdjustments.Width, Int)] = [
        (.narrow, 52), (.standard, 68), (.wide, 84)
    ]
    var previousStandard: Double = 0
    for percent in [85, 100, 135] {
        for (width, units) in widths {
            let selection = try nativeReadingSelection(font: .menlo, percent: percent, width: width)
            let candidate = NativeSemanticReadingRenderer.prepare(selection: selection)
            let geometry = try #require(candidate)
            // A named-face lane must actually exercise a named face.
            // Missing Menlo is HOLD for this specific Apple witness.
            #expect(geometry.bodyFont.actualFamily == "Menlo")
            let name = try #require(geometry.bodyFont.actualPostScriptName)
            let pointSize = 20 * Double(percent) / 100
            #expect(geometry.bodyFont.plan.pointSize == pointSize)
            let measured = try namedZeroAdvance(name, size: pointSize)
            let retained = try #require(geometry.zeroWidthPoints)
            let expectedWidth = Double(units) * measured
            #expect(geometry.metricSource == .coreTextNamedFace(postScriptName: name))
            #expect(geometry.logical.measure == .zeroAdvanceUnits(units))
            #expect(abs(retained - measured) < 0.001)
            #expect(abs(geometry.requestedWidthPoints - expectedWidth) < 0.001)
            #expect(geometry.width(fitting: 100) == 100)
            if width == .standard {
                #expect(geometry.requestedWidthPoints > previousStandard)
                previousStandard = geometry.requestedWidthPoints
            }
            print("NR09B5B1_NAMED percent=\(percent) units=\(units) pointSize=\(pointSize) zero=\(retained) requested=\(geometry.requestedWidthPoints)")
        }
    }
}

@MainActor
@Test func nr09bNativeReadingGenericMeasureUsesActualIntrinsicZeroAndDisclosesMetricSource() throws {
    _ = NSApplication.shared
    for font in [RC.ResolvedThemeFont.systemSans, .serif, .monospace] {
        var previous: Double = 0
        for percent in [85, 135] {
            let selection = try nativeReadingSelection(font: font, percent: percent, width: .standard)
            let candidate = NativeSemanticReadingRenderer.prepare(selection: selection)
            let geometry = try #require(candidate)
            #expect(geometry.bodyFont.actualPostScriptName == nil)
            #expect(geometry.metricSource == .swiftUIIntrinsicZero)
            let retained = try #require(geometry.zeroWidthPoints)
            try #require(retained.isFinite && retained > 0)
            let expectedWidth = retained * 68
            #expect(abs(geometry.requestedWidthPoints - expectedWidth) < 0.001)
            // Independent SwiftUI rendering of the same actual opaque Font
            // request. Allow at most one point of intrinsic-size rounding.
            let probe = Text(verbatim: "0").font(geometry.bodyFont.font).fixedSize()
            let renderer = ImageRenderer(content: probe)
            renderer.scale = 4
            let image = try #require(renderer.cgImage)
            let independentWidth = Double(image.width) / 4
            #expect(abs(retained - independentWidth) <= 1.0)
            #expect(geometry.requestedWidthPoints > previous)
            previous = geometry.requestedWidthPoints
            print("NR09B5B1_GENERIC font=\(font.rawValue) percent=\(percent) zero=\(retained) rendered=\(independentWidth) requested=\(geometry.requestedWidthPoints)")
        }
    }
}

private enum ReadingFixtureError: Error { case missingParagraph }

private func writeReadingPNG(_ image: CGImage, name: String) throws {
    guard let dir = ProcessInfo.processInfo.environment["SWIFTUIMD_NATIVE_EVIDENCE_DIR"] else { return }
    let url = URL(fileURLWithPath: dir, isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    let png = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
    try png.write(to: url.appendingPathComponent(name + ".png"), options: .atomic)
}

private func readingInkCount(_ image: CGImage) throws -> Int {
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
    var count = 0
    for i in stride(from: 0, to: bytes.count, by: 4) {
        if bytes[i] >= 160 { continue }
        if bytes[i + 1] >= 160 { continue }
        if bytes[i + 2] >= 160 { continue }
        if bytes[i + 3] < 250 { continue }
        count += 1
    }
    return count
}

@MainActor
@Test func nr09bNativeReadingColumnReflowsQualifiedPaintAtActualConstrainedWidths() throws {
    _ = NSApplication.shared
    let source = "A native reading column preserves **semantic weight** and *emphasis* with [inert links](/manual). The same content wraps at different available widths."
    let doc = PreparedDisplayDocument(try MarkdownPreparer().prepare(source, mathRecognition: .enabled))
    guard case .paragraph(let projection) = try #require(doc.blocks.first).content else {
        throw ReadingFixtureError.missingParagraph
    }
    let context = SemanticRoleContextIndex(doc)
    let selection = try nativeReadingSelection(font: .monospace, width: .wide)
    let geometryCandidate = NativeSemanticReadingRenderer.prepare(selection: selection)
    let geometry = try #require(geometryCandidate)
    let paintCandidate = try NativeSemanticPaintRenderer.prepare(projection, context: context, selection: selection)
    let paint = try #require(paintCandidate)
    #expect(paint.selection == geometry.selection && paint.revision == doc.revision)
    let original = paint.text.attributedString
    #expect(String(original.characters) == projection.plainText)
    #expect(original.runs.allSatisfy { $0.link == nil })
    #expect(geometry.requestedWidthPoints > 640)

    func render(_ available: Double) throws -> CGImage {
        let columnCandidate = NativeSemanticReadingColumn(geometry: geometry, availableWidth: available) {
            MarkdownInlineView(content: paint.text).fixedSize(horizontal: false, vertical: true)
        }
        let column = try #require(columnCandidate)
        #expect(column.widthPoints == available)
        let renderer = ImageRenderer(content: column.background(Color.white))
        renderer.scale = 1
        renderer.isOpaque = true
        return try #require(renderer.cgImage)
    }

    let wide = try render(640)
    let narrow = try render(214)
    #expect(wide.width == 640 && narrow.width == 214)
    #expect(narrow.height > wide.height)
    let wideInk = try readingInkCount(wide)
    let narrowInk = try readingInkCount(narrow)
    #expect(wideInk > 500 && narrowInk > 500)
    #expect(paint.text.attributedString == original)
    #expect(Array(doc.document.source.utf8) == Array(source.utf8))
    try writeReadingPNG(wide, name: "nr09b5b1-reading-wide")
    try writeReadingPNG(narrow, name: "nr09b5b1-reading-narrow")
    print("NR09B5B1_COLUMN=\(wide.width)x\(wide.height),\(narrow.width)x\(narrow.height) ink=\(wideInk),\(narrowInk)")
}
#endif
