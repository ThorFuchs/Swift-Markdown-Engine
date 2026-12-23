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

private typealias MC = SemanticStyleContract

#if os(macOS)
private func markerSelection(profile: MC.ThemeRoleProfile = .markdownV2,
    kind: MC.StyleMarkerKind = .disc, percent: Int = 100) throws -> SemanticStyleSelection {
    func px(_ n: Double) -> MC.ResolvedLength { .init(value: n, unit: .px)! }
    func color(_ hex: String) -> MC.ResolvedThemeColor { .init(hex: hex)! }
    let leading = MC.ResolvedLeading(ratio: 1.5)!
    func mode(_ mode: MC.ResolvedThemeColorMode) -> MC.ResolvedThemeMode {
        let paper = color("#FFFFFF")
        let ink = color("#111111")
        let accent = color("#225577")
        let fill = color("#DDCCAA")
        let styles: [MC.ResolvedSemanticStyle] = profile.roles.map { role in
            switch role {
            case .paper: return .init(role: role, foreground: paper)
            case .body: return .init(role: role, font: .systemSans, foreground: ink,
                size: px(20), layout: .init(leading: leading))
            case .strong: return .init(role: role, text: .init(weight: .bold))
            case .emphasis: return .init(role: role, text: .init(slant: .italic))
            case .unorderedMarker: return .init(role: role, font: .systemSans,
                foreground: accent, size: px(20), marker: kind)
            case .orderedMarker: return .init(role: role, font: .monospace,
                foreground: accent, size: px(16), marker: .upperRoman)
            case .inlineCode: return .init(role: role, font: .monospace, size: px(15), surface: .solid(paper))
            case .thematicBreak: return .init(role: role, foreground: accent, layout: .init(before: px(0), after: px(8)))
            case .checkedMarker: return .init(role: role, foreground: accent, size: px(16), surface: .solid(fill))
            case .uncheckedMarker: return .init(role: role, foreground: accent, size: px(12), surface: .solid(fill))
            default: return .init(role: role)
            }
        }
        return .init(mode: mode, paper: paper, ink: ink, accent: accent, muted: ink, rule: accent,
            code: fill, layout: .init(leading: leading, measure: px(720), paragraphSpacing: px(20)), styles: styles)
    }
    let theme = MC.ResolvedDocumentTheme(identity: .init(
        id: UUID(uuidString: "D63B1BCE-04A6-48D3-9E12-67824A96F144")!, revision: 1,
        name: "NR09B.6b.2 marker witness"), profile: profile,
        light: mode(.light), dark: mode(.dark), diagnostics: [])
    return try SemanticStyleSelection(snapshot: .init(encodedTheme: JSONEncoder().encode(theme)),
        mode: .light, adjustments: .init(textPercent: percent))
}

private func markerInput(_ source: String, selection: SemanticStyleSelection) throws -> SemanticListGeometry {
    let doc = PreparedDisplayDocument(try MarkdownPreparer().prepare(source))
    let block = try #require(doc.blocks.first)
    let result = SemanticCompoundGeometry.list(block, context: SemanticRoleContextIndex(doc), selection: selection)
    let list = try #require(result)
    #expect(Array(doc.document.source.utf8) == Array(source.utf8))
    return list
}

@MainActor
private func prepareMarker(_ item: SemanticListItemGeometry) throws -> NativeSemanticMarkerPreparation {
    let candidate = NativeSemanticMarkerRenderer.prepare(item)
    return try #require(candidate)
}

@MainActor
@Test func nr09bNativeMarkersConserveTaskStateCounterAndQualifiedFontRequests() throws {
    _ = NSApplication.shared
    let source = "7. [x] checked\n8. [ ] unchecked\n9. ordinary\n"
    for profile in [MC.ThemeRoleProfile.markdownV1, .markdownV2] {
        let selection = try markerSelection(profile: profile, percent: 125)
        let list = try markerInput(source, selection: selection)
        try #require(list.items.count == 3)
        let checked = try prepareMarker(list.items[0])
        let unchecked = try prepareMarker(list.items[1])
        let ordinary = try prepareMarker(list.items[2])
        #expect([checked.itemID, unchecked.itemID, ordinary.itemID] == list.items.map(\.id))
        #expect(ordinary.ordinaryLabel == .counter("IX.", usedDecimalFallback: false))
        #expect(ordinary.ordinaryFont?.plan.pointSize == 20)
        #expect(ordinary.ordinaryFont?.plan.family == .systemMonospaced)
        #expect(ordinary.ordinaryForeground == list.items[2].ordinaryMarker?.foreground)
        #expect(ordinary.ordinaryGlyphSizePoints == nil && ordinary.taskMarker == nil)
        if profile == .markdownV2 {
            #expect(checked.ordinaryLabel == nil && unchecked.ordinaryLabel == nil)
            #expect(checked.ordinaryFont == nil && unchecked.ordinaryFont == nil)
            #expect(checked.taskMarker == list.items[0].taskMarker)
            #expect(unchecked.taskMarker == list.items[1].taskMarker)
        } else {
            #expect(checked.ordinaryLabel == .counter("VII.", usedDecimalFallback: false))
            #expect(unchecked.ordinaryLabel == .counter("VIII.", usedDecimalFallback: false))
            #expect(checked.taskMarker == .legacy(checked: true))
            #expect(unchecked.taskMarker == .legacy(checked: false))
        }
    }
}

private struct MarkerPixels {
    let width: Int
    let height: Int
    let bytes: [UInt8]

    init(_ image: CGImage) throws {
        let w = image.width, h = image.height
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        var data = [UInt8](repeating: 0, count: w * h * 4)
        try data.withUnsafeMutableBytes { raw in
            let flags = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
            let context = try #require(CGContext(data: raw.baseAddress, width: w, height: h,
                bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: flags))
            context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        width = w; height = h; bytes = data
    }

    func near(_ rgb: UInt32, x: Int, y: Int) -> Bool {
        let i = (y * width + x) * 4
        let red = Int((rgb >> 16) & 255)
        let green = Int((rgb >> 8) & 255)
        let blue = Int(rgb & 255)
        if abs(Int(bytes[i]) - red) > 12 { return false }
        if abs(Int(bytes[i + 1]) - green) > 12 { return false }
        if abs(Int(bytes[i + 2]) - blue) > 12 { return false }
        return bytes[i + 3] >= 250
    }

    /// The rows from the first to the last that are not all white.
    var inkRows: Range<Int> {
        let rows = (0..<height).filter { y in (0..<width).contains { !near(0xFFFFFF, x: $0, y: y) } }
        guard let first = rows.first, let last = rows.last else { return 0..<0 }
        return first..<last + 1
    }

    func interiorCount(_ rgb: UInt32) -> Int {
        var count = 0
        for y in height / 4 ..< 3 * height / 4 {
            for x in width / 4 ..< 3 * width / 4 {
                if near(rgb, x: x, y: y) { count += 1 }
            }
        }
        return count
    }
}

@MainActor
private func markerImage(_ marker: NativeSemanticMarkerPreparation) throws -> CGImage {
    let renderer = ImageRenderer(content: NativeSemanticMarkerView(preparation: marker).background(Color.white))
    renderer.scale = 2
    renderer.isOpaque = true
    return try #require(renderer.cgImage)
}

private func retainMarkerPNG(_ image: CGImage, name: String) throws {
    guard let path = ProcessInfo.processInfo.environment["SWIFTUIMD_NATIVE_EVIDENCE_DIR"] else { return }
    let directory = URL(fileURLWithPath: path, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let png = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
    try png.write(to: directory.appendingPathComponent("nr09b6b2-" + name + ".png"), options: .atomic)
}

@MainActor
@Test func nr09bNativeMarkersRenderDistinctBulletShapesAndReadOnlyTaskPixels() throws {
    _ = NSApplication.shared
    for kind in [MC.StyleMarkerKind.disc, .circle, .square] {
        let selection = try markerSelection(kind: kind)
        let list = try markerInput("- one\n", selection: selection)
        let item = try #require(list.items.first)
        let marker = try prepareMarker(item)
        #expect(marker.ordinaryLabel == .bullet(kind))
        #expect(marker.ordinaryGlyphSizePoints == 8)
        let image = try markerImage(marker)
        let pixels = try MarkerPixels(image)
        // The marker is as high as its line; the 8-point glyph sits inside it.
        let rows = pixels.inkRows
        try #require(pixels.width == 16 && pixels.height > 16 && abs(rows.count - 16) <= 1,
            "\(pixels.width)x\(pixels.height), glyph rows \(rows)")
        let top = rows.lowerBound
        let center = pixels.near(0x225577, x: 8, y: top + 8)
        #expect(center == (kind != .circle))
        if kind == .square {
            #expect(pixels.near(0x225577, x: 1, y: top + 1))
        } else {
            #expect(!pixels.near(0x225577, x: 1, y: top + 1))
        }
        try retainMarkerPNG(image, name: kind.rawValue)
    }
    let selection = try markerSelection(percent: 125)
    let list = try markerInput("- [x] done\n- [ ] todo\n", selection: selection)
    try #require(list.items.count == 2)
    let checked = try prepareMarker(list.items[0])
    let unchecked = try prepareMarker(list.items[1])
    let checkedImage = try markerImage(checked)
    let uncheckedImage = try markerImage(unchecked)
    let a = try MarkerPixels(checkedImage)
    let b = try MarkerPixels(uncheckedImage)
    try #require(a.width == 40 && a.height == 40)
    try #require(b.width == 30 && b.height == 30)
    let checkInk = a.interiorCount(0x225577)
    let uncheckedInk = b.interiorCount(0x225577)
    #expect(checkInk > 8 && uncheckedInk == 0)
    #expect(a.interiorCount(0xDDCCAA) > 20 && b.interiorCount(0xDDCCAA) > 20)
    try retainMarkerPNG(checkedImage, name: "checked")
    try retainMarkerPNG(uncheckedImage, name: "unchecked")
    print("NR09B6B2_MARKERS checked=\(a.width)x\(a.height) unchecked=\(b.width)x\(b.height) interiorInk=\(checkInk),\(uncheckedInk)")
}
#endif
