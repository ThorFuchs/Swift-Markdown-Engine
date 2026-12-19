// SPDX-License-Identifier: Apache-2.0
import CoreGraphics
import Foundation
import SwiftUI
import SwiftUIMDCore

public enum RichArtifactError: Error, Equatable, Sendable {
    case invalidRequest, invalidArtwork, invalidInlineMetrics, busy
}

/// Validated, bounded, immutable PDF artwork. No HTML or resource authority.
/// Baseline is measured from the top in logical points.
public struct NativeRichPDF: Sendable {
    public let request: RichArtifactRequest
    public let pdf: Data
    public let width: Double
    public let height: Double
    public let baseline: Double
    /// The decoded page, parsed once at admission and shared by every copy,
    /// so drawing never decodes the PDF again (performance review P0-4).
    private let parsed: NativeRichPDFPage

    public init(request: RichArtifactRequest, pdf: Data, width: Double,
                height: Double, baseline: Double) throws {
        guard !pdf.isEmpty, pdf.count <= 8 * 1024 * 1024,
              width.isFinite, height.isFinite, baseline.isFinite,
              (1...4096).contains(width), (1...4096).contains(height),
              (0...height).contains(baseline),
              let provider = CGDataProvider(data: pdf as CFData),
              let document = CGPDFDocument(provider), document.numberOfPages == 1,
              let page = document.page(at: 1) else {
            throw RichArtifactError.invalidArtwork
        }
        let box = page.getBoxRect(.mediaBox)
        guard box.origin.x.isFinite, box.origin.y.isFinite,
              box.width.isFinite, box.height.isFinite,
              box.width > 0, box.height > 0 else { throw RichArtifactError.invalidArtwork }
        self.request = request
        self.pdf = pdf
        self.width = width
        self.height = height
        self.baseline = baseline
        self.parsed = NativeRichPDFPage(document: document, page: page, box: box)
    }

    /// The existing NR06 reservation convention, using measured top baseline.
    /// No fabricated math axis or ink bounds. PDF box is the artwork envelope.
    package var inlineMetrics: InlineAttachmentMetrics? {
        guard request.content.kind.placement.contains(.inline) else { return nil }
        return .init(width: width, ascent: baseline, descent: height - baseline)
    }

    @MainActor
    package func inlineAttachment(label: String) throws -> NativeInlineAttachment {
        guard let metrics = inlineMetrics else { throw RichArtifactError.invalidInlineMetrics }
        let size = CGSize(width: width, height: height)
        let image = Image(size: size) { context in
            draw(in: context, size: size)
        }
        guard let attachment = NativeInlineAttachment(metrics: metrics, artwork: image,
                                                       accessibilityLabel: label) else {
            throw RichArtifactError.invalidInlineMetrics
        }
        return attachment
    }

    /// Draw the admitted PDF's page in a native graphics context. The page
    /// was decoded once at admission; no producer invocation, source parsing
    /// or PDF decoding per frame.
    fileprivate func draw(in context: GraphicsContext, size: CGSize) {
        let page = parsed.page, box = parsed.box
        context.withCGContext { cg in
            cg.saveGState()
            defer { cg.restoreGState() }
            cg.translateBy(x: 0, y: size.height)
            cg.scaleBy(x: size.width / box.width, y: -size.height / box.height)
            cg.translateBy(x: -box.minX, y: -box.minY)
            cg.drawPDFPage(page)
        }
    }
}

/// The immutable decoded page of one admitted PDF. Core Graphics PDF
/// objects are not annotated `Sendable`; this box never mutates them and
/// only reads them to draw.
private final class NativeRichPDFPage: @unchecked Sendable {
    /// Keeps the document that owns `page` alive.
    let document: CGPDFDocument
    let page: CGPDFPage
    let box: CGRect

    init(document: CGPDFDocument, page: CGPDFPage, box: CGRect) {
        self.document = document
        self.page = page
        self.box = box
    }
}

package struct NativeRichPDFView: View {
    package let artwork: NativeRichPDF

    package init(artwork: NativeRichPDF) { self.artwork = artwork }

    package var body: some View {
        Canvas { context, size in artwork.draw(in: context, size: size) }
            .aspectRatio(CGSize(width: artwork.width, height: artwork.height), contentMode: .fit)
            .frame(maxWidth: CGFloat(artwork.width))
            .accessibilityLabel(Text(verbatim: artwork.request.content.source))
    }
}

/// Provider boundary; production providers are opt-in and externally owned.
///
/// 0.2.0 (P0-2): the views run every provider through the process-wide
/// engine host. Results are cached by the provider's ``NativeRichArtifactProvider/artworkIdentity``
/// and the exact request (kind, UTF-8 source, appearance, point size and
/// ink), never by the document revision; identical concurrent requests
/// share one render. Throw ``RichArtifactError/busy`` to ask for a retry;
/// it is never recorded as a failure.
@MainActor
public protocol NativeRichArtifactProvider: AnyObject {
    func render(_ request: RichArtifactRequest) async throws -> NativeRichPDF
    /// A stable identity of this provider's output, for example its
    /// producer and profile versions. Providers with equal identities must
    /// render equal requests identically, so their results are shared
    /// across instances, documents and views. Nil (the default) shares
    /// results only for this instance.
    var artworkIdentity: String? { get }
}

extension NativeRichArtifactProvider {
    public var artworkIdentity: String? { nil }
}

/// Keeps a host-supplied provider on the main actor for a registration.
@MainActor
final class NativeRichProviderHandle {
    let provider: any NativeRichArtifactProvider
    init(_ provider: any NativeRichArtifactProvider) { self.provider = provider }
}
