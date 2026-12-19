// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftGFM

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

/// The background a rendered artifact is drawn for.
///
/// A host may supply a light and a dark variant of the same picture, such as
/// a diagram drawn for a light and for a dark page. Writers that can switch
/// at display time (HTML) include both; all others use the light one.
public enum ArtifactAppearance: String, Sendable, Hashable, CaseIterable {
    /// Drawn for a light background.
    case light
    /// Drawn for a dark background.
    case dark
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
    /// The background the artifact is drawn for, or nil when it suits any.
    public let appearance: ArtifactAppearance?

    /// The largest width, height or baseline accepted, in points: 200 inches.
    public static let maximumLength = 14_400.0

    /// Creates an artifact.
    ///
    /// A size whose width or height is not finite and positive, or exceeds
    /// ``maximumLength``, is dropped, as is a baseline that is not finite or
    /// exceeds it in magnitude. Writers then treat them as unknown.
    public init(
        data: Data, format: Format, size: ArtifactSize? = nil, baseline: Double? = nil,
        appearance: ArtifactAppearance? = nil
    ) {
        let range = Double.leastNonzeroMagnitude...Self.maximumLength
        self.data = data
        self.format = format
        self.size = size.flatMap { range.contains($0.width) && range.contains($0.height) ? $0 : nil }
        self.baseline = baseline.flatMap { $0.isFinite && abs($0) <= Self.maximumLength ? $0 : nil }
        self.appearance = appearance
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

/// One place where a writer asks for an artifact: the request, the innermost
/// block that contains it, and its position among equal requests in that
/// block, in source order.
///
/// Requests key artifacts by what is written, so two equal spellings share
/// artwork. That is wrong when the same TeX means different things, for
/// example after a macro is redefined. A host that knows each use's context
/// binds artwork to the occurrence instead; writers look the occurrence up
/// first and fall back to the request.
///
/// Occurrences exist only for documents projected with source positions,
/// because the block is identified by its byte range.
public struct ArtifactOccurrence: Sendable, Hashable {
    /// What is asked for.
    public let request: ArtifactRequest
    /// The byte range of the innermost block containing the use.
    public let block: MarkdownByteRange
    /// Zero-based position among equal requests in the block, in source order.
    public let ordinal: Int

    /// Creates an occurrence.
    public init(request: ArtifactRequest, block: MarkdownByteRange, ordinal: Int) {
        self.request = request
        self.block = block
        self.ordinal = ordinal
    }
}

/// Counts occurrences while a writer walks a document.
///
/// A writer enters each block before writing it and asks for the next
/// occurrence exactly once per use. Entering a block starts its count again,
/// so a block written twice gets the same occurrences both times.
public struct ArtifactCursor: Sendable {
    /// The innermost block being written, if it has a byte range.
    public private(set) var block: MarkdownByteRange?
    private var counts: [MarkdownByteRange: [ArtifactRequest: Int]] = [:]

    /// Creates a cursor outside every block.
    public init() {}

    /// Enters a block and returns the block to restore afterwards.
    @discardableResult
    public mutating func enter(_ semanticBlock: SemanticBlock) -> MarkdownByteRange? {
        let previous = block
        if let range = semanticBlock.byteRange {
            block = range
            counts[range] = [:]
        }
        return previous
    }

    /// Returns to a block saved by ``enter(_:)`` without restarting its count.
    public mutating func restore(_ previous: MarkdownByteRange?) {
        block = previous
    }

    /// The occurrence of the next use of a request, or nil outside a positioned block.
    public mutating func next(_ request: ArtifactRequest) -> ArtifactOccurrence? {
        guard let block else { return nil }
        let ordinal = counts[block, default: [:]][request, default: 0]
        counts[block, default: [:]][request] = ordinal + 1
        return ArtifactOccurrence(request: request, block: block, ordinal: ordinal)
    }
}

/// Artifacts by request or by occurrence. A request may carry several
/// formats; each writer takes the first format it supports, in its own order
/// of preference.
public struct ArtifactStore: Sendable {
    private var storage: [ArtifactRequest: [Artifact]]
    private var bound: [ArtifactOccurrence: [Artifact]] = [:]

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

    /// Adds an artifact for one occurrence, after any already present. Once an
    /// occurrence has artifacts, lookups for it ignore the request's.
    public mutating func add(_ artifact: Artifact, for occurrence: ArtifactOccurrence) {
        bound[occurrence, default: []].append(artifact)
    }

    /// All artifacts for a request.
    public func artifacts(for request: ArtifactRequest) -> [Artifact] {
        storage[request] ?? []
    }

    /// The artifacts for an occurrence: its own if any were bound, else its request's.
    public func artifacts(for occurrence: ArtifactOccurrence) -> [Artifact] {
        bound[occurrence] ?? artifacts(for: occurrence.request)
    }

    /// The first artifact for a request in one of the given formats, tried in order.
    ///
    /// Dark variants are skipped: this is the picture for a light page or
    /// for a writer that cannot switch appearance.
    public func artifact(for request: ArtifactRequest, in formats: [Artifact.Format]) -> Artifact? {
        Self.first(in: artifacts(for: request), formats: formats, appearance: nil)
    }

    /// The first artifact for a request in one of the given formats, tried in
    /// order, that is drawn for exactly the given appearance.
    public func artifact(
        for request: ArtifactRequest, in formats: [Artifact.Format], appearance: ArtifactAppearance
    ) -> Artifact? {
        Self.first(in: artifacts(for: request), formats: formats, appearance: appearance)
    }

    /// The first artifact for a use in one of the given formats: the
    /// occurrence's own when bound, else the request's. Dark variants are
    /// skipped unless `appearance` asks for one.
    public func artifact(
        for request: ArtifactRequest, at occurrence: ArtifactOccurrence?, in formats: [Artifact.Format],
        appearance: ArtifactAppearance? = nil
    ) -> Artifact? {
        let available = occurrence.map { artifacts(for: $0) } ?? artifacts(for: request)
        return Self.first(in: available, formats: formats, appearance: appearance)
    }

    /// Without an appearance, any artifact that is not a dark variant.
    private static func first(
        in candidates: [Artifact], formats: [Artifact.Format], appearance: ArtifactAppearance?
    ) -> Artifact? {
        let available = candidates.filter { candidate in
            if let appearance { return candidate.appearance == appearance }
            return candidate.appearance != .dark
        }
        for format in formats {
            if let match = available.first(where: { $0.format == format }) { return match }
        }
        return nil
    }
}
