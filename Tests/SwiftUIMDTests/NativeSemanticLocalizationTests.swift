// SPDX-License-Identifier: Apache-2.0
import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
@testable import SwiftUIMD
import SwiftUIMDCore
import Testing
import UniformTypeIdentifiers
#if os(macOS)
import AppKit

private let localizationSource = """
Badge ![Chart](badge.png) and ![](blank.png).

> - one
> - two
"""

private func localizationPNG() throws -> Data {
    let context = try #require(CGContext(data: nil, width: 16, height: 12,
        bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.setFillColor(CGColor(red: 0, green: 1, blue: 0, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: 16, height: 12))
    let image = try #require(context.makeImage())
    let data = NSMutableData()
    let destination = try #require(CGImageDestinationCreateWithData(data as CFMutableData,
        UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, nil)
    #expect(CGImageDestinationFinalize(destination))
    return data as Data
}

@MainActor
private func localizationCatalog() throws -> NativeImageResources {
    let badge = try #require(MarkdownImageResourceKey("badge.png"))
    let blank = try #require(MarkdownImageResourceKey("blank.png"))
    return try #require(NativeImageResources(source: localizationSource, images: [
        badge: try NativeRasterImage(data: localizationPNG()),
        blank: try NativeRasterImage(data: localizationPNG()),
    ]))
}

@MainActor
private func paragraphText(_ value: NativeSemanticPresentation) throws -> NativeInlineText {
    let root = try #require(value.preparation.sequence(value.preparation.root))
    guard case .paragraph(let paragraph) = try #require(root.blocks.first).content else {
        throw LocalizationFixtureError.missingParagraph
    }
    return paragraph.vertical.paint.text
}
private enum LocalizationFixtureError: Error { case missingParagraph, notReady }

@Test @MainActor func nr09c3bSessionPreparesSpokenLabelsInTheRequestedLanguage() async throws {
    _ = NSApplication.shared
    let catalog = try localizationCatalog()
    let request = SemanticMarkdownRequest(source: .init(localizationSource), style: try .canonicalDefault())
    let session = NativeSemanticDocumentSession()
    func key(_ language: SemanticAccessibilityStrings.Language) -> NativeSemanticPresentationInputs {
        .init(request: request, mode: .light, width: 480, imageCatalog: catalog.identity,
            highlightProvider: nil, codeTheme: nil, richProvider: nil, mathPointSize: 17,
            language: language)
    }
    func ready(_ inputs: NativeSemanticPresentationInputs) throws -> NativeSemanticPresentation {
        guard case .ready(let value) = session.phase(for: inputs) else { throw LocalizationFixtureError.notReady }
        return value
    }
    await session.load(key(.english), resources: catalog, highlighting: nil, richProvider: nil)
    #expect(try paragraphText(ready(key(.english))).accessibleText == "Badge Image, Chart and Image.")
    await session.load(key(.german), resources: catalog, highlighting: nil, richProvider: nil)
    #expect(try paragraphText(ready(key(.german))).accessibleText == "Badge Bild, Chart and Bild.")
    // The language selects labels, not a new document or plan.
    #expect(session.statistics().planBuilds == 1)
    #expect(session.statistics().nativePreparations == 2)
}

@Test @MainActor func nr09c3bReaderNavigationTitlesFollowTheSelectedStrings() throws {
    _ = NSApplication.shared
    let display = PreparedDisplayDocument(try MarkdownPreparer().prepare(localizationSource))
    let plan = try #require(SemanticCompoundCompositionPlan.prepare(display,
        selection: try .canonicalDefault(mode: .light)))
    let english = try #require(try NativeSemanticReaderNavigation(plan, availableWidth: 480))
    #expect(english.snapshot.breadcrumbs.map(\.title) == ["Document"])
    #expect(english.snapshot.destinations.map(\.title) == ["Quote"])
    let german = try #require(try NativeSemanticReaderNavigation(plan, availableWidth: 480,
        strings: SemanticAccessibilityStrings(localeIdentifier: "de_DE")))
    #expect(german.strings.language == .german)
    #expect(german.snapshot.breadcrumbs.map(\.title) == ["Dokument"])
    #expect(german.snapshot.destinations.map(\.title) == ["Zitat"])
    let quote = try #require(german.snapshot.destinations.first)
    #expect(try german.perform(.enter(quote.id), from: german.snapshot.token))
    #expect(german.snapshot.breadcrumbs.map(\.title) == ["Dokument", "Zitat"])
}
#endif
