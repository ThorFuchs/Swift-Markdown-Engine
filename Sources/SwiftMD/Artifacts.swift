// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Content that a writer cannot produce from Markdown alone: rendered math,
/// rendered diagrams and image bytes.
///
/// Swift-MD never renders, fetches or reads these itself. A host collects
/// ``SemanticDocument/artifactRequests``, renders or loads each one (for
/// example with Swift-KaTeX, Swift-Mermaid or its own captured media) and
/// passes the results to a writer in an ``ArtifactStore``. A request without
/// an artifact falls back to a writer-specific, reported degradation.
public enum ArtifactRequest: Sendable, Hashable {
    /// A formula in TeX notation.
    case math(tex: String, display: Bool)
    /// A diagram in a diagram language such as `mermaid`.
    case diagram(language: String, source: String)
    /// The image at a Markdown image destination, exactly as written.
    case image(destination: String)
}

/// A rendered or loaded artifact.
public struct Artifact: Sendable, Hashable {
    /// The encoding of an artifact's bytes.
    public struct Format: RawRepresentable, Sendable, Hashable {
        /// The media type, such as `image/svg+xml`.
        public let rawValue: String
        /// Creates a format from its media type.
        public init(rawValue: String) { self.rawValue = rawValue }

        /// Scalable Vector Graphics.
        public static let svg = Self(rawValue: "image/svg+xml")
        /// Portable Network Graphics.
        public static let png = Self(rawValue: "image/png")
        /// JPEG.
        public static let jpeg = Self(rawValue: "image/jpeg")
        /// Portable Document Format.
        public static let pdf = Self(rawValue: "application/pdf")
        /// MathML, as a `<math>` element.
        public static let mathML = Self(rawValue: "application/mathml+xml")
        /// Office Math Markup, as one `<m:oMath>` element in the
        /// `http://schemas.openxmlformats.org/officeDocument/2006/math` namespace.
        /// DOCX writes it as a native, editable equation.
        public static let omml = Self(rawValue: "application/omml+xml")

        /// The conventional file extension, without a dot.
        public var fileExtension: String {
            switch self {
            case .svg: "svg"
            case .png: "png"
            case .jpeg: "jpg"
            case .pdf: "pdf"
            case .mathML: "mml"
            case .omml: "omml"
            default: "bin"
            }
        }
    }

    /// The artifact's bytes.
    public let data: Data
    /// The bytes' format.
    public let format: Format
    /// The intrinsic size in points, if known. Writers use it for layout.
    public let size: ArtifactSize?
    /// For math, the distance from the bottom edge up to the text baseline, in points.
    public let baseline: Double?

    /// The largest width, height or baseline accepted, in points: 200 inches.
    public static let maximumLength = 14_400.0

    /// Creates an artifact.
    ///
    /// A size whose width or height is not finite and positive, or exceeds
    /// ``maximumLength``, is dropped, as is a baseline that is not finite or
    /// exceeds it in magnitude. Writers then treat them as unknown.
    public init(data: Data, format: Format, size: ArtifactSize? = nil, baseline: Double? = nil) {
        let range = Double.leastNonzeroMagnitude...Self.maximumLength
        self.data = data
        self.format = format
        self.size = size.flatMap { range.contains($0.width) && range.contains($0.height) ? $0 : nil }
        self.baseline = baseline.flatMap { $0.isFinite && abs($0) <= Self.maximumLength ? $0 : nil }
    }
}

/// A size in points.
public struct ArtifactSize: Sendable, Hashable {
    /// The width in points.
    public let width: Double
    /// The height in points.
    public let height: Double

    /// Creates a size.
    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }
}

/// Artifacts by request. A request may carry several formats; each writer
/// takes the first format it supports, in its own order of preference.
public struct ArtifactStore: Sendable {
    private var storage: [ArtifactRequest: [Artifact]]

    /// An empty store: every writer uses its fallbacks.
    public static let empty = ArtifactStore()

    /// Creates a store.
    public init(_ artifacts: [ArtifactRequest: [Artifact]] = [:]) {
        storage = artifacts
    }

    /// Adds an artifact for a request, after any already present.
    public mutating func add(_ artifact: Artifact, for request: ArtifactRequest) {
        storage[request, default: []].append(artifact)
    }

    /// All artifacts for a request.
    public func artifacts(for request: ArtifactRequest) -> [Artifact] {
        storage[request] ?? []
    }

    /// The first artifact for a request in one of the given formats, tried in order.
    public func artifact(for request: ArtifactRequest, in formats: [Artifact.Format]) -> Artifact? {
        let available = artifacts(for: request)
        for format in formats {
            if let match = available.first(where: { $0.format == format }) { return match }
        }
        return nil
    }
}
