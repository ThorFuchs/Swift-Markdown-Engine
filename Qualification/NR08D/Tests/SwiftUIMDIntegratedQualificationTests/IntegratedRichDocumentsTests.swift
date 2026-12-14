// SPDX-License-Identifier: Apache-2.0
#if os(macOS)
import AppKit
import CoreGraphics
import Foundation
import SwiftUI
@testable import SwiftUIMD
@testable import SwiftUIMDCore
import SwiftUIMDHighlight
import SwiftUIMDRich
import SwiftUIMDIntegratedQualification
import Testing

private enum IntegrationFailure: Error {
    case missingDocument(String), wrongHierarchy, missingHighlight
}

/// NR09B.7c.4: drive the one production semantic session used by the
/// source-driven views (canonical default style). Snapshots render the
/// exact presentation view. This is deliberately not a claim about
/// interactive SwiftUI task timing.
@MainActor
private final class IntegratedHarness {
    let rich = LegacyRichProvider()
    let analyzer = CodeHighlightPreparation()
    let session = NativeSemanticDocumentSession()

    func present(_ source: String, dark: Bool = false, width: Double = 640,
                 resources: NativeImageResources?, rich enabled: Bool = true,
                 adjustments: SemanticStyleContract.ReaderThemeAdjustments = .init(),
                 in session: NativeSemanticDocumentSession? = nil) async throws -> NativeSemanticPresentation {
        let session = session ?? self.session
        let highlighting = NativeCodeHighlightOptions(provider: analyzer)
        let request = SemanticMarkdownRequest(source: .init(source, mathRecognition: .enabled),
            style: try .canonicalDefault(), adjustments: adjustments)
        let provider: (any NativeRichArtifactProvider)? = enabled ? rich : nil
        let inputs = NativeSemanticSourceRequest.inputs(request, colorScheme: dark ? .dark : .light,
            width: width, resources: resources, highlighting: highlighting, richProvider: provider,
            mathPointSize: 18)
        await session.load(inputs, resources: resources, highlighting: highlighting, richProvider: provider)
        switch session.phase(for: inputs) {
        case .ready(let value): return value
        case .failed(let reason): throw IntegrationFailure.missingDocument(reason)
        default: throw IntegrationFailure.missingDocument("not ready")
        }
    }
}

private func text(_ block: NativeSemanticSequenceBlock) -> NativeInlineText? {
    if case .paragraph(let paragraph) = block.content { return paragraph.vertical.paint.text }
    return nil
}

private struct FixtureBlocks {
    let mixed: NativeSemanticSequenceBlock
    let cover: NativeSemanticSequenceBlock
    let nested: NativeSemanticSequenceBlock
    let swift: NativeSemanticCodeBlockPreparation
    let python: NativeSemanticCodeBlockPreparation
    let diagram: NativeSemanticCodeBlockPreparation
    let invalid: NativeSemanticSequenceBlock
    let unsupported: NativeSemanticCodeBlockPreparation
    let missing: NativeSemanticSequenceBlock
    let link: NativeSemanticSequenceBlock

    @MainActor init(_ presentation: NativeSemanticPresentation) throws {
        let preparation = presentation.preparation
        guard let blocks = preparation.sequence(preparation.root)?.blocks,
              blocks.count == 13,
              case .heading = blocks[0].content,
              case .paragraph = blocks[1].content,
              case .paragraph = blocks[2].content,
              case .displayMath = blocks[3].content,
              case .quote(let quote) = blocks[4].content,
              let quoted = preparation.sequence(quote.sequence)?.blocks, quoted.count == 2,
              case .paragraph = quoted[0].content,
              case .code(let python) = quoted[1].content, python.info == "python",
              case .code(let swift) = blocks[5].content, swift.info == "swift",
              case .list(let tasks) = blocks[6].content,
              tasks.items.map(\.geometry.checked) == [true, false],
              case .table(let table) = blocks[7].content, table.rows.count == 2,
              table.rows.allSatisfy({ $0.cells.count == 2 }),
              case .code(let diagram) = blocks[8].content, diagram.artifact?.kind == .mermaid,
              case .paragraph = blocks[9].content,
              case .code(let unsupported) = blocks[10].content, unsupported.info == "nr08d-unknown",
              case .paragraph = blocks[11].content,
              case .paragraph = blocks[12].content
        else { throw IntegrationFailure.wrongHierarchy }
        mixed = blocks[1]
        cover = blocks[2]
        nested = quoted[0]
        self.swift = swift
        self.python = python
        self.diagram = diagram
        invalid = blocks[9]
        self.unsupported = unsupported
        missing = blocks[11]
        link = blocks[12]
    }
}

@MainActor
private func readyCode(_ code: NativeSemanticCodeBlockPreparation,
                       in highlights: NativeSemanticCodeHighlights) throws -> AttributedString {
    guard let styled = highlights.highlighted(code) else { throw IntegrationFailure.missingHighlight }
    #expect(String(styled.characters).utf8.elementsEqual(code.literal.utf8))
    #expect(styled.runs.allSatisfy { $0.link == nil })
    return styled
}

@MainActor
private func snapshot<V: View>(_ view: V, width: CGFloat, dark: Bool) throws -> CGImage {
    let renderer = ImageRenderer(content: view
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: width, alignment: .leading)
        .padding(12)
        .background(dark ? Color.black : Color.white)
        .environment(\.colorScheme, dark ? .dark : .light))
    renderer.scale = 1
    renderer.isOpaque = true
    return try #require(renderer.cgImage)
}

private struct InkCounts {
    var green = 0
    var red = 0
    var dark = 0
    var light = 0
}

private func ink(_ image: CGImage) throws -> InkCounts {
    let w = image.width, h = image.height
    guard w > 0, h > 0, w <= 4096, h <= 4096 else {
        throw IntegrationFailure.wrongHierarchy
    }
    var bytes = [UInt8](repeating: 0, count: w * h * 4)
    return try bytes.withUnsafeMutableBytes { buffer in
        let context = try #require(CGContext(data: buffer.baseAddress, width: w, height: h,
            bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let p = buffer.bindMemory(to: UInt8.self)
        var result = InkCounts()
        for i in stride(from: 0, to: p.count, by: 4) {
            let r = Int(p[i]), g = Int(p[i+1]), b = Int(p[i+2])
            if g > 100 && g > r + 40 && g > b + 25 { result.green += 1 }
            if r > 90 && r > g + 30 && r > b + 20 { result.red += 1 }
            if r < 100 && g < 100 && b < 100 { result.dark += 1 }
            if r > 200 && g > 200 && b > 200 { result.light += 1 }
        }
        return result
    }
}

@MainActor
private func checkRich(_ presentation: NativeSemanticPresentation, dark: Bool) throws {
    let occurrences = presentation.plan.richOccurrences
    #expect(occurrences.map(\.source.kind) == [
        .mathInline, .mathInline, .mathDisplay, .mathInline, .mermaid, .mathInline, .mathInline
    ])
    #expect(Set(occurrences.map(\.id)).count == 7)
    let artwork = try #require(presentation.richArtwork)
    // Six ready occurrences: four inline attachments and two blocks. The
    // invalid inline formula stays readable delimited source text.
    #expect(artwork.inlineAttachments.count == 4)
    #expect(artwork.blockIDs.count == 2)
    for occurrence in occurrences where occurrence.placement == .block {
        guard case .ready(let artifact)? = artwork.blocks.resolution(for: occurrence.id,
            source: occurrence.source) else {
            Issue.record("Missing rich block occurrence"); continue
        }
        #expect(artifact.request.content == occurrence.source)
        #expect(artifact.request.appearance == (dark ? .dark : .light))
    }
}

@MainActor
private func checkComposition(_ presentation: NativeSemanticPresentation) throws -> FixtureBlocks {
    let blocks = try FixtureBlocks(presentation)
    let images = try #require(presentation.images)
    let code = try #require(presentation.codeHighlights)
    let joined = try #require(text(blocks.mixed))
    #expect(joined.attachmentCount == 3)
    // NR09C.2: bound inline attachments announce their role.
    #expect(joined.accessibleText == #"A Image, badge and Formula, \frac{1}{2}, again Formula, \frac{1}{2}."#)
    #expect(images.inlineAttachments.count == 1)
    #expect(images.standaloneBlockIDs.count == 1)
    #expect(text(blocks.nested)?.attachmentCount == 1)
    let final = try #require(text(blocks.invalid))
    #expect(final.attachmentCount == 1)
    #expect(final.accessibleText.contains(#"$\thisCommandDoesNotExistNR08D$"#))
    #expect(images.standaloneImage(for: blocks.cover.id)?.label == "Cover")
    #expect(images.standaloneImage(for: blocks.missing.id) == nil)
    #expect(text(blocks.missing)?.accessibleText.contains("[Image: Missing resource]") == true)
    #expect(code.count == 2)
    _ = try readyCode(blocks.swift, in: code)
    _ = try readyCode(blocks.python, in: code)
    #expect(code.highlighted(blocks.unsupported) == nil)
    #expect(text(blocks.link)?.attributedString.runs.allSatisfy { $0.link == nil } == true)
    return blocks
}

@Test @MainActor func actualIntegratedDocumentPreservesProviderCompositionAcrossAppearanceAndStyle() async throws {
    _ = NSApplication.shared
    let source = IntegratedReadingFixture.markdown
    let artwork = try IntegratedReadingFixture.artwork()
    let catalog = try IntegratedReadingFixture.resources(source: source, artwork: artwork)
    let harness = IntegratedHarness()
    let light = try await harness.present(source, resources: catalog)
    #expect(light.display.document.source.utf8.elementsEqual(source.utf8))
    try checkRich(light, dark: false)
    let blocks = try checkComposition(light)
    #expect(harness.rich.statistics().producerCalls == 6)
    // 0.2.0 (P0-2): the content-keyed engine host answers repeats, so the
    // provider's own cache is not asked.
    #expect(harness.rich.statistics().hits == 0)
    #expect(harness.session.statistics().analysisAttempts == 1)
    // Image-only publication of the same source never carries math.
    let imageOnly = try await harness.present(source, resources: catalog, rich: false,
        in: NativeSemanticDocumentSession())
    #expect(imageOnly.richArtwork == nil)
    #expect(text(try FixtureBlocks(imageOnly).mixed)?.attachmentCount == 1)
    let wide = try snapshot(NativeSemanticPresentationView(presentation: light, layout: .eager),
        width: 640, dark: false)
    let narrowDocument = try await harness.present(source, width: 240, resources: catalog)
    let narrow = try snapshot(NativeSemanticPresentationView(presentation: narrowDocument, layout: .eager),
        width: 240, dark: false)
    let wideInk = try ink(wide)
    let narrowInk = try ink(narrow)
    #expect(wideInk.green > 1000 && wideInk.red > 5)
    #expect(narrowInk.green > 1000 && narrowInk.red > 5)
    #expect(narrow.height > wide.height)
    let codeOnly = try snapshot(NativeSemanticCodeBlockView(preparation: blocks.swift)
        .environment(\.nativeSemanticCodeHighlights, light.codeHighlights), width: 520, dark: false)
    #expect(try ink(codeOnly).red > 5)
    #expect(harness.rich.statistics().producerCalls == 6)

    let dark = try await harness.present(source, dark: true, resources: catalog)
    #expect(dark.display.revision == light.display.revision)
    #expect(dark.plan.selection.mode == .dark)
    try checkRich(dark, dark: true)
    let darkBlocks = try checkComposition(dark)
    // Each presentation carries the code theme of its own mode.
    let lightSwift = try #require(light.codeHighlights?.highlighted(blocks.swift))
    let darkSwift = try #require(dark.codeHighlights?.highlighted(darkBlocks.swift))
    #expect(String(lightSwift.characters) == String(darkSwift.characters))
    #expect(lightSwift != darkSwift)
    let darkImage = try snapshot(NativeSemanticPresentationView(presentation: dark, layout: .eager),
        width: 640, dark: true)
    let darkInk = try ink(darkImage)
    #expect(darkInk.green > 1000 && darkInk.red > 5)
    #expect(harness.rich.statistics().producerCalls == 12)
    #expect(harness.rich.statistics().hits == 0)
    #expect(harness.session.statistics().planBuilds == 2)

    // A host reading adjustment selects another plan of the same revision.
    // The rich key (revision, appearance, size, provider) is unchanged, so
    // no producer work repeats; analysis is per revision and provider.
    let adjusted = SemanticStyleContract.ReaderThemeAdjustments(textPercent: 110)
    let styled = try await harness.present(source, dark: true, resources: catalog, adjustments: adjusted)
    #expect(styled.display.revision == light.display.revision)
    try checkRich(styled, dark: true)
    _ = try checkComposition(styled)
    #expect(harness.rich.statistics().producerCalls == 12)
    #expect(harness.session.statistics().analysisAttempts == 1)
    #expect(harness.session.statistics().planBuilds == 3)

    // Revocation leaves math/highlight valid but removes all image artwork.
    let empty = try #require(NativeImageResources(source: source, images: [:]))
    let revokedDocument = try await harness.present(source, dark: true, resources: empty,
        adjustments: adjusted)
    let revokedImages = try #require(revokedDocument.images)
    #expect(revokedImages.inlineAttachments.isEmpty && revokedImages.standaloneBlockIDs.isEmpty)
    let revokedBlocks = try FixtureBlocks(revokedDocument)
    #expect(text(revokedBlocks.mixed)?.attachmentCount == 2)
    let revokedImage = try snapshot(NativeSemanticPresentationView(presentation: revokedDocument,
        layout: .eager), width: 640, dark: true)
    #expect(try ink(revokedImage).green < darkInk.green - 1000)
    #expect(try ink(revokedImage).red > 5)
    #expect(harness.rich.statistics().producerCalls == 12)
    #expect(harness.session.statistics().analysisAttempts == 1)

    if let path = ProcessInfo.processInfo.environment["SWIFTUIMD_INTEGRATED_EVIDENCE_DIR"] {
        let dir = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for (name, image) in [("nr08d-light-wide", wide), ("nr08d-light-narrow", narrow),
                              ("nr08d-dark-wide", darkImage), ("nr08d-revoked", revokedImage),
                              ("nr08d-code", codeOnly)] {
            let png = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
            try png.write(to: dir.appendingPathComponent(name + ".png"))
        }
        let receipt = "richOccurrences=7\nrichReady=6\nrichRefused=1\ninlineAttachments=3\n" +
            "standaloneImages=1\nhighlightedBlocks=2\nplanBuilds=\(harness.session.statistics().planBuilds)\n" +
            "analysisAttempts=\(harness.session.statistics().analysisAttempts)\nnativePreparations=\(harness.session.statistics().nativePreparations)\n" +
            "producerCalls=\(harness.rich.statistics().producerCalls)\ncacheHits=\(harness.rich.statistics().hits)\n" +
            "wide=\(wide.width)x\(wide.height)\nnarrow=\(narrow.width)x\(narrow.height)\n" +
            "wideGreen=\(wideInk.green)\nwideRed=\(wideInk.red)\ndarkGreen=\(darkInk.green)\ndarkRed=\(darkInk.red)\n"
        try Data(receipt.utf8).write(to: dir.appendingPathComponent("nr08d-integrated-receipt.txt"))
        try Data(source.utf8).write(to: dir.appendingPathComponent("nr08d-fixture.md"))
    }
}

@Test @MainActor func actualIntegratedSourceEditRequiresNewImageAuthorityAndCodeAnalysis() async throws {
    _ = NSApplication.shared
    let harness = IntegratedHarness()
    let oldSource = "A ![badge](sample.png) and $x^2$.\n\n```swift\nlet answer = 42\n```"
    let newSource = "A ![badge](sample.png) and $x^3$.\n\n```swift\nlet answer = 43\n```"
    let artwork = try IntegratedReadingFixture.artwork()
    let oldCatalog = try IntegratedReadingFixture.resources(source: oldSource, artwork: artwork)
    let first = try await harness.present(oldSource, resources: oldCatalog)
    guard let firstRoot = first.preparation.sequence(first.preparation.root)?.blocks,
          let firstText = firstRoot.first.flatMap(text),
          let last = firstRoot.last, case .code(let firstBlock) = last.content else {
        throw IntegrationFailure.wrongHierarchy
    }
    #expect(firstText.attachmentCount == 2)
    #expect(first.codeHighlights?.highlighted(firstBlock) != nil)
    let firstOccurrence = try #require(first.plan.richOccurrences.first)

    // The old catalog is source-exact for the old source only.
    let second = try await harness.present(newSource, resources: oldCatalog)
    #expect(second.display.revision != first.display.revision)
    let secondOccurrence = try #require(second.plan.richOccurrences.first)
    #expect(secondOccurrence.id != firstOccurrence.id)
    #expect(secondOccurrence.source.source == "x^3")
    guard let secondRoot = second.preparation.sequence(second.preparation.root)?.blocks,
          let secondText = secondRoot.first.flatMap(text),
          let secondLast = secondRoot.last, case .code(let secondBlock) = secondLast.content else {
        throw IntegrationFailure.wrongHierarchy
    }
    let refused = try #require(second.images)
    #expect(refused.inlineAttachments.isEmpty && refused.standaloneBlockIDs.isEmpty)
    #expect(secondText.attachmentCount == 1)
    #expect(first.codeHighlights?.highlighted(secondBlock) == nil)
    #expect(first.images?.standaloneImage(for: secondRoot[0].id) == nil)

    let secondCatalog = try IntegratedReadingFixture.resources(source: newSource, artwork: artwork)
    let admitted = try await harness.present(newSource, resources: secondCatalog)
    #expect(admitted.display.revision == second.display.revision)
    let admittedText = try #require(admitted.preparation.sequence(admitted.preparation.root)?.blocks
        .first.flatMap(text))
    #expect(admittedText.attachmentCount == 2)
    let newValue = try #require(admitted.codeHighlights?.highlighted(secondBlock))
    #expect(String(newValue.characters) == "let answer = 43\n")
    #expect(admitted.codeHighlights?.highlighted(firstBlock) == nil)
    #expect(harness.session.statistics().analysisAttempts == 2)
    #expect(harness.rich.statistics().producerCalls == 2)
}
#endif
