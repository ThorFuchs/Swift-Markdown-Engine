// SPDX-License-Identifier: Apache-2.0
import AppKit
import MarkdownReference
import SwiftUI
import SwiftUIMD
import SwiftUIMDCore
import SwiftUIMDDiagrams
import SwiftUIMDMath
import Testing

@testable import MarkdownGallery

/// Draws what the app shows. With `GALLERY_PICTURES` set to a folder, the pictures are kept there.
@MainActor @Suite(.serialized) struct DrawingTests {
    /// Every formula and every diagram of the reference becomes artwork. In the view, one that fails would show its
    /// source instead.
    @Test func everyFormulaAndDiagramDraws() async throws {
        let math = SwiftMathEngineProvider()
        let diagrams = DiagramArtworkProvider()
        var drawn = 0
        for example in try Reference.bundled().entries.flatMap(\.examples) {
            let document = try ReadDocument(example.source)
            var sources: [RichArtifactSource] = document.occurrences.compactMap { occurrence in
                switch occurrence.kind {
                case .inlineMath: RichArtifactSource(kind: .mathInline, source: occurrence.payload)
                case .displayMath: RichArtifactSource(kind: .mathDisplay, source: occurrence.payload)
                default: nil
                }
            }
            for block in document.prepared.blocks {
                guard case .code(let code) = block.content,
                    let source = RichArtifactSource(code: code, admission: .standardWithDiagrams),
                    source.kind.diagramLanguage != nil
                else { continue }
                sources.append(source)
            }
            for source in sources {
                let request = try #require(RichArtifactRequest(content: source), "\(example.id)")
                do {
                    if source.kind.diagramLanguage == nil {
                        _ = try await math.render(request)
                    } else {
                        _ = try await diagrams.render(request)
                    }
                    drawn += 1
                } catch {
                    Issue.record("\(example.id): \(error)")
                }
            }
        }
        #expect(drawn >= 14)
    }

    @Test func everyEntryIsShown() async throws {
        let model = try model()
        for entry in model.reference.entries {
            try await draw(EntryView(model: model, entry: entry), width: 1000, as: "entry-\(entry.id)")
        }
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func theWindow(_ scheme: ColorScheme) async throws {
        let model = try model()
        for (name, page) in [("overview", Page.overview), ("playground", .playground), ("tables", .entry("tables"))] {
            model.page = page
            try await draw(
                GalleryView(model: model), width: 1280, height: 820, scheme: scheme, as: "window-\(name)-\(scheme)")
        }
    }

    /// As wide as an iPhone.
    @Test func narrowPages() async throws {
        let model = try model()
        let entry = try #require(model.reference.entry("tables"))
        try await draw(EntryView(model: model, entry: entry), width: 390, as: "narrow-tables")
        try await draw(OverviewView(model: model), width: 390, as: "narrow-overview")
        try await draw(PlaygroundView(model: model), width: 390, as: "narrow-playground")
    }

    private func model() throws -> GalleryModel {
        GalleryModel(defaults: try #require(UserDefaults(suiteName: "MarkdownGalleryTests-\(UUID().uuidString)")))
    }

    /// Waits until formulas, diagrams and colours have arrived, and expects that the engine refused nothing.
    private func draw(
        _ view: some View, width: CGFloat, height: CGFloat = 1400, scheme: ColorScheme = .light, as name: String
    ) async throws {
        _ = NSApplication.shared
        let refusals = Refusals()
        let size = CGSize(width: width, height: height)
        let host = NSHostingView(
            rootView: view.onMarkdownRefusal { _, reason in refusals.reasons.append(reason) }
                .environment(\.colorScheme, scheme))
        host.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        host.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(
            contentRect: host.frame, styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = host.appearance
        window.contentView = host
        defer { window.close() }
        var last: Data?
        var calm = 0
        for _ in 0..<80 where calm < 5 {
            try await Task.sleep(for: .milliseconds(120))
            host.layoutSubtreeIfNeeded()
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            let picture = try #require(bitmap.tiffRepresentation)
            calm = picture == last ? calm + 1 : 0
            last = picture
        }
        #expect(calm == 5, "\(name) did not come to rest")
        #expect(refusals.reasons.isEmpty, "\(name): \(refusals.reasons)")
        guard let folder = ProcessInfo.processInfo.environment["GALLERY_PICTURES"], let last else { return }
        let png = try #require(NSBitmapImageRep(data: last)?.representation(using: .png, properties: [:]))
        let url = URL(filePath: folder, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try png.write(to: url.appending(path: "\(name).png"))
    }
}

@MainActor private final class Refusals {
    var reasons: [String] = []
}
