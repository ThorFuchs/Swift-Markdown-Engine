// SPDX-License-Identifier: Apache-2.0
import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import SwiftUIMDCore

public enum NativeImageAdmissionError: Error, Equatable, Sendable {
    case encodedBudget, unsupportedFormat, invalidDimensions, invalidImage, decodedBudget
}

/// Immutable decoded still-image artwork. Only host-supplied bytes enter
/// this API. No URL handling, filesystem lookup, network or SVG/HTML parser.
/// Decode outside SwiftUI body; limits are admission budgets, not a hard
/// process memory, decoder time or security sandbox guarantee.
public struct NativeRasterImage {
    public let pixelSize: MediaDisplaySize
    public let decodedBytes: Int
    let cgImage: CGImage

    public init(data: Data) throws {
        guard !data.isEmpty, data.count <= 8 * 1024 * 1024 else {
            throw NativeImageAdmissionError.encodedBudget
        }
        guard let source = CGImageSourceCreateWithData(data as CFData,
                [kCGImageSourceShouldCache: false] as CFDictionary),
              let type = CGImageSourceGetType(source),
              [UTType.png.identifier, UTType.jpeg.identifier].contains(type as String),
              CGImageSourceGetCount(source) == 1 else {
            throw NativeImageAdmissionError.unsupportedFormat
        }
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
              let width = properties[kCGImagePropertyPixelWidth as String] as? Int,
              let height = properties[kCGImagePropertyPixelHeight as String] as? Int,
              (1...8192).contains(width), (1...8192).contains(height),
              width <= (16 * 1024 * 1024) / height else {
            throw NativeImageAdmissionError.invalidDimensions
        }
        // Apply EXIF orientation once and bound the decoded thumbnail. Never
        // admit an unexpected enlargement beyond the encoded longest side.
        let maxSide = min(2048, max(width, height))
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxSide
        ] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options),
              CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete,
              (1...maxSide).contains(image.width), (1...maxSide).contains(image.height),
              let size = MediaDisplaySize(width: Double(image.width), height: Double(image.height)) else {
            throw NativeImageAdmissionError.invalidImage
        }
        let (bytes, overflow) = image.bytesPerRow.multipliedReportingOverflow(by: image.height)
        guard !overflow, bytes > 0, bytes <= 16 * 1024 * 1024 else {
            throw NativeImageAdmissionError.decodedBudget
        }
        self.cgImage = image
        pixelSize = size
        decodedBytes = bytes
    }

    @MainActor
    func attachment(label: String) -> NativeInlineAttachment? {
        guard let metrics = pixelSize.inlineMetrics else { return nil }
        return .init(metrics: metrics, artwork: Image(decorative: cgImage, scale: 1, orientation: .up),
                     accessibilityLabel: label)
    }
}

/// Host chooses a resource namespace for one exact Markdown source. Opaque
/// parsed destinations map to predecoded images. Relative paths, remote URLs
/// and data URLs have no special behavior: only explicitly supplied keys work.
/// Replace the immutable catalog to revoke or change its contents.
@MainActor
public final class NativeImageResources {
    let identity = UUID()
    private let sourceBytes: Data
    private let images: [MarkdownImageResourceKey: NativeRasterImage]

    public init?(source: String, images: [MarkdownImageResourceKey: NativeRasterImage]) {
        guard source.utf8.count <= MarkdownPreparer.maximumInputBytes,
              images.count <= 16 else { return nil }
        var bytes = 0
        for image in images.values {
            guard image.decodedBytes <= 32 * 1024 * 1024 - bytes else { return nil }
            bytes += image.decodedBytes
        }
        sourceBytes = Data(source.utf8)
        self.images = images
    }


    func matches(source: String) -> Bool {
        sourceBytes.elementsEqual(source.utf8)
    }

    func image(for reference: PreparedImageReference) -> NativeRasterImage? {
        guard let key = reference.key, reference.accessibilityLabel.utf8.count <= 4096 else { return nil }
        return images[key]
    }
}

/// A standalone raster image fits the available width without enlarging
/// beyond its intrinsic logical dimensions or the provisional 720pt cap.
package struct NativeRasterImageView: View {
    package let image: NativeRasterImage
    package let label: String

    package init(image: NativeRasterImage, label: String) {
        self.image = image
        self.label = label
    }

    package var body: some View {
        Image(decorative: image.cgImage, scale: 1, orientation: .up)
            .resizable()
            .aspectRatio(CGSize(width: image.pixelSize.width, height: image.pixelSize.height),
                         contentMode: .fit)
            .frame(maxWidth: min(720, CGFloat(image.pixelSize.width)))
            // NR09C.2: a decorative Image is ignored by accessibility, so
            // the labelled element is explicit and carries the image trait.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: label))
            .accessibilityAddTraits(.isImage)
    }
}
