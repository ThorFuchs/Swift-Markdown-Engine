// SPDX-License-Identifier: Apache-2.0
import Foundation

/// The exact parser-provided destination is an opaque lookup key.
/// Constructing it grants no URL, file, network or sandbox authority.
public struct MarkdownImageResourceKey: Sendable, Hashable {
    public let utf8: Data

    public init?(_ destination: String) {
        let bytes = Data(destination.utf8)
        guard !bytes.isEmpty, bytes.count <= 4096 else { return nil }
        utf8 = bytes
    }

    public var destination: String { String(decoding: utf8, as: UTF8.self) }
}

/// Read-only image metadata retained in the portable display projection.
/// Nested image descriptions contribute text only, never resource requests.
package struct PreparedImageReference: Sendable {
    package let destination: String
    package let title: String
    package let altText: String

    package var key: MarkdownImageResourceKey? { .init(destination) }
    package var accessibilityLabel: String { altText.isEmpty ? "Image" : altText }
}

/// Positive finite logical geometry. Scaling only shrinks; no aspect
/// distortion, fabricated baseline or implicit change to resource identity.
public struct MediaDisplaySize: Sendable, Equatable {
    public let width: Double
    public let height: Double

    public init?(width: Double, height: Double) {
        guard width.isFinite, height.isFinite,
              width > 0, height > 0, width <= 8192, height <= 8192 else { return nil }
        self.width = width
        self.height = height
    }

    public func fitting(maximumWidth: Double, maximumHeight: Double = 8192) -> MediaDisplaySize? {
        guard maximumWidth.isFinite, maximumHeight.isFinite,
              maximumWidth > 0, maximumHeight > 0 else { return nil }
        let scale = min(1, min(maximumWidth / width, maximumHeight / height))
        return .init(width: width * scale, height: height * scale)
    }

    /// Images inside native Text use a bounded fixed reservation, with their
    /// bottom aligned to the text baseline. Width changes reflow the Text;
    /// do not stretch an attachment independently of its reservation.
    package var inlineMetrics: InlineAttachmentMetrics? {
        guard let size = fitting(maximumWidth: 96, maximumHeight: 64) else { return nil }
        return .init(width: size.width, ascent: size.height, descent: 0)
    }
}

/// Diagram policy is layout-only, never a new typesetting/cache key.
public enum NativeDiagramLayout: Sendable, Equatable {
    /// Preserve the existing vector fit-to-width behavior.
    case fit
    /// Keep intrinsic vector dimensions and allow horizontal overflow scrolling.
    case naturalWidth
}
