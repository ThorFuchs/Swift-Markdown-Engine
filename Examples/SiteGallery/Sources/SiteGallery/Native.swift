// SPDX-License-Identifier: Apache-2.0
#if os(macOS)
import AppKit
import CoreText
import DocumentStyles
import Foundation
import MarkdownEngineDiagrams
import MarkdownSemantics
import SwiftUI
import SwiftUIMD
import SwiftUIMDCore
import SwiftUIMDDiagrams
import SwiftUIMDDocumentStyles
import SwiftUIMDHighlight
import SwiftUIMDMath
import MarkdownSession

/// The documents in `MarkdownView`, the SwiftUI view of the package.
@MainActor
enum NativeViews {
    static let size = CGSize(width: 760, height: 1080)

    static func draw(gallery: Gallery, fonts: URL, root: URL, to out: URL) async throws -> [String] {
        _ = NSApplication.shared
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let files = try FileManager.default.contentsOfDirectory(at: fonts, includingPropertiesForKeys: nil)
        for file in files where ["ttf", "otf"].contains(file.pathExtension) {
            CTFontManagerRegisterFontsForURL(file as CFURL, .process, nil)
        }
        var names: [String] = []
        // The view typesets each formula on its own, so a macro that one formula defines does not
        // reach the next. gallery.json leaves such a document out.
        for document in gallery.documents where document.native ?? true {
            let theme = try SiteTheme(named: document.theme, gallery: gallery).resolved
            let url = root.appendingPathComponent(document.file)
            let source = try SourceText(bytes: Array(Data(contentsOf: url)))
            let snapshot = try DocumentSnapshot.read(
                source, revision: DocumentRevision(1), profile: .viewMarkdownV1, options: .publication)
            let prepared = try snapshot.prepared()
            let images = try resources(for: snapshot, source: prepared.source, base: url.deletingLastPathComponent())
            let style = try DocumentStylesBridge.snapshot(theme)
            let catalog = try MarkdownEngineCatalog()
                .adding(MarkdownArtworkEngineRegistration.swiftMathEngine)
                .adding(MarkdownArtworkEngineRegistration.diagrams(style: DiagramDocumentStyle(theme)))
                .adding(MarkdownAnnotationEngineRegistration.swiftHighlight)
            for (mode, scheme) in [("light", ColorScheme.light), ("dark", ColorScheme.dark)] {
                let paper = theme.mode(mode == "light" ? .light : .dark).paper.hex
                let view = MarkdownView(document: prepared, style: style)
                    .markdownEngineCatalog(catalog)
                    .markdownSpecialContentAdmission(.standardWithDiagrams)
                    .markdownCodeThemes(light: code(theme, .light), dark: code(theme, .dark))
                    .nativeImageResources(images)
                    // Its own height, as in a scroll view. In a fixed height, formulas and diagrams
                    // give way first and shrink to nothing.
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(36)
                    .frame(width: size.width, height: size.height, alignment: .top)
                    .background(color(paper))
                    .clipped()
                    .environment(\.colorScheme, scheme)
                let name = "\(document.id)-\(mode).png"
                try await photograph(view, dark: mode == "dark").write(to: out.appendingPathComponent(name))
                names.append(name)
            }
        }
        return names
    }

    private static func code(_ theme: ResolvedTheme, _ mode: RichArtifactAppearance) -> NativeCodeTheme {
        let base: NativeCodeTheme = mode == .light ? .light : .dark
        return CodeTokenPalette(theme, mode: mode).map { NativeCodeTheme(palette: $0, base: base) } ?? base
    }

    private static func color(_ hex: String) -> Color {
        let value = UInt32(hex.dropFirst(), radix: 16) ?? 0xFFFFFF
        return Color(
            .sRGB, red: Double(value >> 16 & 255) / 255, green: Double(value >> 8 & 255) / 255,
            blue: Double(value & 255) / 255)
    }

    /// The host admits the images: the view never opens a file itself.
    private static func resources(for snapshot: DocumentSnapshot, source: String, base: URL) throws
        -> NativeImageResources?
    {
        var images: [MarkdownImageResourceKey: NativeRasterImage] = [:]
        for occurrence in snapshot.occurrences where occurrence.kind == .image {
            guard let key = MarkdownImageResourceKey(occurrence.payload) else { continue }
            images[key] = try NativeRasterImage(data: Data(contentsOf: base.appendingPathComponent(occurrence.payload)))
        }
        return NativeImageResources(source: source, images: images)
    }

    /// Waits until formulas, diagrams and code have arrived and the picture stops changing.
    private static func photograph(_ view: some View, dark: Bool) async throws -> Data {
        let host = NSHostingView(rootView: view)
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        host.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        var last: Data?
        var calm = 0
        for _ in 0..<60 {
            try await Task.sleep(for: .milliseconds(250))
            host.layoutSubtreeIfNeeded()
            guard
                let bitmap = NSBitmapImageRep(
                    bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2,
                    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
            else { throw GalleryError("no bitmap for the native view") }
            bitmap.size = size
            host.cacheDisplay(in: host.bounds, to: bitmap)
            guard let png = bitmap.representation(using: .png, properties: [:]) else {
                throw GalleryError("no PNG of the native view")
            }
            calm = png == last ? calm + 1 : 0
            last = png
            if calm == 8 { return png }
        }
        throw GalleryError("a native view did not come to rest")
    }
}
#endif
