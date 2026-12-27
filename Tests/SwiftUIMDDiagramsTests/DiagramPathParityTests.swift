// SPDX-License-Identifier: Apache-2.0
// One document through both paths, with the real engines: the native preview (document session, engine host,
// DiagramArtworkProvider) and the document compiler (DiagramRuntimeProvider).
#if os(macOS) && Diagrams
import AppKit
import CoreGraphics
import DiagramEngines
import DiagramRuntime
import Diagrams
import Foundation
import MarkdownArtifacts
import MarkdownEngineDiagrams
import MarkdownSemantics
@testable import SwiftUIMD
@testable import SwiftUIMDCore
import SwiftUIMDDiagrams
import Testing

private let document = """
    ```mermaid
    graph LR
      A[Source] --> B[Preview]
      A --> C[Export]
    ```

    ```echarts
    {"xAxis": {"data": ["A", "B"]}, "yAxis": {}, "series": [{"type": "bar", "data": [2, 5]}]}
    ```

    """

private func color(_ hex: String) throws -> DiagramColor { try #require(DiagramColor(hex: hex)) }

/// A document style with a font that every Mac has.
private func makeStyle(fontSize: Double, accent: String) throws -> DiagramDocumentStyle {
    func mode(_ ink: String, _ paper: String) throws -> DiagramStyle {
        DiagramStyle(
            fontFamily: "Georgia", fontSize: fontSize, ink: try color(ink), background: try color(paper),
            lineColor: try color(accent), accent: try color(accent), palette: [try color(accent), try color(ink)])
    }
    return DiagramDocumentStyle(light: try mode("#102030", "#FFFFFF"), dark: try mode("#E0E8F0", "#101418"))
}

/// The preview of one document, as a view loads it.
@MainActor private struct Preview {
    let session: NativeSemanticDocumentSession
    let prepared: PreparedMarkdownDocument

    init(host: MarkdownEngineHost) throws {
        _ = NSApplication.shared
        session = NativeSemanticDocumentSession(engines: host)
        prepared = try MarkdownPreparer().prepare(document, mathRecognition: .enabled)
    }

    func resolutions(
        _ engine: MarkdownArtworkEngineRegistration, dark: Bool = false
    ) async throws -> [String: NativeRichResolution] {
        var inputs = NativeSemanticPresentationInputs(
            request: SemanticMarkdownRequest(document: prepared, style: try .canonicalDefault()),
            mode: dark ? .dark : .light, width: 480, imageCatalog: nil, highlightProvider: nil, codeTheme: nil,
            richProvider: nil, mathPointSize: 0, engineCatalog: try MarkdownEngineCatalog.none.adding(engine))
        inputs.admission = .standardWithDiagrams
        await session.load(inputs, resources: nil, highlighting: nil, richProvider: nil)
        guard case .ready(let value) = session.phase(for: inputs) else {
            Issue.record("The preview is not ready")
            return [:]
        }
        let blocks = try #require(value.richArtwork).blocks.values.values
        return Dictionary(uniqueKeysWithValues: blocks.map { ($0.source.kind.diagramLanguage?.id ?? "", $0) })
    }

    func artwork(_ style: DiagramDocumentStyle, dark: Bool = false) async throws -> [String: NativeRichPDF] {
        try await resolutions(.diagrams(style: style), dark: dark).mapValues {
            guard case .ready(let art) = $0 else { throw RichArtifactError.invalidArtwork }
            return art
        }
    }
}

/// The artwork of the document compiler, by fence language.
private func resolve(
    _ runtime: DiagramRuntime, _ style: DiagramDocumentStyle?, dark: Bool = false, format: String = "application/pdf",
    reusing: [RenderKey: Result<RenderedArtifact, ArtifactFailure>] = [:]
) async throws -> (resolution: ArtifactResolution, results: [String: Result<RenderedArtifact, ArtifactFailure>]) {
    let provider = await DiagramRuntimeProvider(runtime: runtime, documentStyle: style)
    let snapshot = try DocumentSnapshot.read(
        SourceText(document), revision: DocumentRevision(1), profile: .viewMarkdownV1)
    let resolution = await ArtifactResolver.resolve(
        snapshot, providers: [provider], parameters: RenderParameters(width: 480, appearance: dark ? .dark : .light),
        preferredFormats: [format], policy: .strict, reusing: reusing)
    var results: [String: Result<RenderedArtifact, ArtifactFailure>] = [:]
    for occurrence in snapshot.occurrences {
        guard case .diagram(let language) = occurrence.kind else { continue }
        results[language] = resolution.result(for: occurrence.id)
    }
    return (resolution, results)
}

/// The first page at its own size on white paper, four bytes a pixel.
private func pixels(_ pdf: Data) throws -> [UInt8] {
    let page = try #require(CGDataProvider(data: pdf as CFData).flatMap(CGPDFDocument.init)?.page(at: 1))
    let box = page.getBoxRect(.mediaBox)
    let width = Int(box.width.rounded(.up)), height = Int(box.height.rounded(.up))
    let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let context = try #require(CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    context.translateBy(x: -box.minX, y: -box.minY)
    context.drawPDFPage(page)
    return Array(UnsafeRawBufferPointer(start: try #require(context.data), count: width * height * 4))
}

/// The share of pixels that differ from the first one, the background.
private func drawn(_ pixels: [UInt8]) -> Double {
    let count = pixels.count / 4
    let marks = (0..<count).count { pixel in (0..<4).contains { pixels[pixel * 4 + $0] != pixels[$0] } }
    return Double(marks) / Double(max(count, 1))
}

@Test @MainActor func previewAndCompilerDrawTheSameDiagrams() async throws {
    let preview = try Preview(host: MarkdownEngineHost())
    let runtime = DiagramRuntime.standard()
    let style = try makeStyle(fontSize: 14, accent: "#C2410C")
    for dark in [false, true] {
        let shown = try await preview.artwork(style, dark: dark)
        let printed = try await resolve(runtime, style, dark: dark)
        let web = try await resolve(runtime, style, dark: dark, format: "image/svg+xml")
        #expect(printed.resolution.blockingProblems.isEmpty)
        for language in ["mermaid", "echarts"] {
            let native = try #require(shown[language])
            let artifact = try #require(printed.results[language]).get()
            let size = try #require(artifact.size)
            #expect(artifact.format == "application/pdf")
            #expect(native.width == size.width && native.height == size.height, "\(language) dark: \(dark)")
            let picture = try pixels(native.pdf)
            #expect(picture == (try pixels(Data(artifact.data))), "\(language) dark: \(dark)")
            #expect(drawn(picture) > 0.01, "\(language) dark: \(dark) is empty")
            // The web gets a vector drawing in the font of the style.
            let svg = try #require(web.results[language]).get()
            #expect(svg.format == "image/svg+xml")
            #expect(String(decoding: svg.data, as: UTF8.self).contains("Georgia"), "\(language) font")
        }
    }
}

@Test @MainActor func anotherStyleReplacesTheArtworkInBothPaths() async throws {
    // One session and one host, as when the theme of an open document changes.
    let preview = try Preview(host: MarkdownEngineHost())
    let runtime = DiagramRuntime.standard()
    let small = try makeStyle(fontSize: 12, accent: "#C2410C"), large = try makeStyle(fontSize: 24, accent: "#1D4ED8")
    let first = try await preview.artwork(small), second = try await preview.artwork(large)
    let before = try await resolve(runtime, small)
    let after = try await resolve(runtime, large, reusing: before.resolution.results)
    #expect(Set(before.resolution.results.keys).isDisjoint(with: after.resolution.results.keys))
    for language in ["mermaid", "echarts"] {
        let old = try pixels(#require(first[language]).pdf), new = try pixels(#require(second[language]).pdf)
        #expect(old != new, "\(language) keeps the old artwork in the preview")
        #expect(try pixels(Data(#require(before.results[language]).get().data)) == old, "\(language)")
        #expect(try pixels(Data(#require(after.results[language]).get().data)) == new, "\(language)")
    }
    // The boxes of a flowchart grow with their labels. Mermaid gives short labels a minimum width, so compare the height.
    let smallChart = try #require(first["mermaid"]), largeChart = try #require(second["mermaid"])
    #expect(largeChart.height > smallChart.height)
    // The first style again is the first artwork again.
    let again = try await preview.artwork(small)
    #expect(try pixels(#require(again["mermaid"]).pdf) == pixels(#require(first["mermaid"]).pdf))
}

@Test @MainActor func aMissingBackendKeepsTheSourceInBothPaths() async throws {
    let empty = try DiagramRegistry([])
    let engine = try #require(MarkdownArtworkEngineRegistration(
        identity: "no-backends", kinds: [.mermaid, .diagram(.echarts)]) { DiagramArtworkProvider(registry: empty) })
    let shown = try await Preview(host: MarkdownEngineHost()).resolutions(engine)
    #expect(shown.count == 2)
    for (language, resolution) in shown {
        guard case .failed(let source, let reason) = resolution else {
            Issue.record("\(language) should fail without a backend")
            continue
        }
        #expect(document.contains(source.source.trimmingCharacters(in: .newlines)) && !reason.isEmpty)
    }
    let compiled = try await resolve(DiagramRuntime(registry: empty), nil)
    #expect(compiled.results.count == 2 && !compiled.resolution.blockingProblems.isEmpty)
    for (language, result) in compiled.results {
        guard case .failure(.missingCapability(let reason)) = result else {
            Issue.record("\(language) should be a missing capability")
            continue
        }
        #expect(reason.contains(language), "\(reason)")
    }
}
#endif
