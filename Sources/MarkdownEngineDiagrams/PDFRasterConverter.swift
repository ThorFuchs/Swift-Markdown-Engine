// SPDX-License-Identifier: Apache-2.0
import Foundation
import MarkdownSemantics

#if canImport(CoreGraphics) && canImport(ImageIO)
import CoreGraphics
import ImageIO

/// Rasterizes vector PDF artwork (the Diagram Engine's PDF output) to PNG
/// for writers that need a picture, such as DOCX. Apple platforms only.
///
/// The engine keeps the drawing's frame on the converted artifact, so a PNG
/// drawn at `scale` times the size is still placed at the drawing's size.
public enum PDFRasterConverter {
    /// `application/pdf` to `image/png` at twice the size on white paper,
    /// for documents without a theme.
    public static let pdfToPNG = converter(scale: 2, whiteBackground: true)

    /// `application/pdf` to `image/png` at twice the size without a background,
    /// for documents with a theme: the page or the box behind the drawing
    /// shows through.
    public static let pdfToTransparentPNG = converter(scale: 2, whiteBackground: false)

    /// A converter with explicit scale and background.
    public static func converter(scale: Double, whiteBackground: Bool) -> ArtifactConverter {
        ArtifactConverter(
            from: "application/pdf", to: "image/png",
            identity: ProviderIdentity(
                name: "PDFRasterConverter", version: "1-scale\(scale)" + (whiteBackground ? "-white" : ""))
        ) { bytes in
            png(fromPDF: Data(bytes), scale: CGFloat(scale), whiteBackground: whiteBackground).map { Array($0) }
        }
    }

    /// The first page of a PDF as PNG, nil when it cannot be drawn or would
    /// exceed 64 million pixels.
    public static func png(fromPDF pdf: Data, scale: CGFloat, whiteBackground: Bool) -> Data? {
        guard let provider = CGDataProvider(data: pdf as CFData),
            let document = CGPDFDocument(provider), let page = document.page(at: 1)
        else { return nil }
        let box = page.getBoxRect(.mediaBox)
        let width = Int((box.width * scale).rounded(.up))
        let height = Int((box.height * scale).rounded(.up))
        guard width > 0, height > 0, width * height <= 64_000_000,
            let space = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        if whiteBackground {
            context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -box.minX, y: -box.minY)
        context.drawPDFPage(page)
        guard let image = context.makeImage() else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, "public.png" as CFString, 1, nil)
        else { return nil }
        let dpi = 72 * scale
        CGImageDestinationAddImage(
            destination, image, [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? output as Data : nil
    }
}
#endif
