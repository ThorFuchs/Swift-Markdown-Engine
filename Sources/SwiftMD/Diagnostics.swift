// SPDX-License-Identifier: Apache-2.0
import SwiftGFM

/// A problem found while projecting or writing a document. Diagnostics never
/// stop output; errors are thrown instead.
public struct SemanticDiagnostic: Sendable, Hashable {
    /// What happened. New codes may be added in minor versions.
    public struct Code: RawRepresentable, Sendable, Hashable {
        /// The stable, kebab-case identifier.
        public let rawValue: String
        /// Creates a code from its identifier.
        public init(rawValue: String) { self.rawValue = rawValue }

        /// A `$$` opener without a closer was read as ordinary text.
        public static let unclosedDisplayMath = Self(rawValue: "unclosed-display-math")
        /// Recognition of multi-line display math stopped after repeated unclosed openers.
        public static let displayMathStopped = Self(rawValue: "display-math-stopped")
        /// The source contains a NUL byte; it was replaced with U+FFFD.
        public static let nulInSource = Self(rawValue: "nul-in-source")
        /// A character XML cannot carry was replaced with U+FFFD.
        public static let invalidCharacter = Self(rawValue: "invalid-character")
        /// Content was written in a simpler form; see ``SemanticDiagnostic/Fallback``.
        public static let fallback = Self(rawValue: "fallback")
        /// A formula was written as native math that only approximates its TeX,
        /// or part of it, such as an inline formula's tag, was left out.
        public static let mathApproximated = Self(rawValue: "math-approximated")
        /// The host's math function failed for a formula; the message says why.
        /// The formula then falls back to an artifact or its source.
        public static let mathConversionFailed = Self(rawValue: "math-conversion-failed")
        /// A comment that marks pages has no effect, or another one than it seems; see ``PagePart``.
        public static let pageMark = Self(rawValue: "page-mark")
    }

    /// How a writer simplified content it could not represent.
    public struct Fallback: RawRepresentable, Sendable, Hashable {
        /// The stable, kebab-case identifier.
        public let rawValue: String
        /// Creates a fallback from its identifier.
        public init(rawValue: String) { self.rawValue = rawValue }

        /// Math without an artifact was written as its TeX source.
        public static let mathAsSource = Self(rawValue: "math-as-source")
        /// A diagram without an artifact was written as its source code.
        public static let diagramAsSource = Self(rawValue: "diagram-as-source")
        /// An image without an artifact was written as its alternative text.
        public static let imageAsText = Self(rawValue: "image-as-text")
        /// Raw HTML was written as text.
        public static let htmlAsText = Self(rawValue: "html-as-text")
        /// Raw HTML was left out.
        public static let htmlOmitted = Self(rawValue: "html-omitted")
        /// A link was written as text with its destination.
        public static let linkAsText = Self(rawValue: "link-as-text")
        /// A part with pages of its own stands on the pages of the text.
        public static let pagePartAsText = Self(rawValue: "page-part-as-text")
    }

    /// What happened.
    public let code: Code
    /// For ``Code/fallback``, how the content was simplified.
    public let fallback: Fallback?
    /// A short, human-readable explanation.
    public let message: String
    /// The affected source bytes, when known.
    public let byteRange: MarkdownByteRange?

    /// Creates a diagnostic.
    public init(code: Code, fallback: Fallback? = nil, message: String, byteRange: MarkdownByteRange? = nil) {
        self.code = code
        self.fallback = fallback
        self.message = message
        self.byteRange = byteRange
    }

    /// A fallback diagnostic.
    public static func fallback(
        _ fallback: Fallback, _ message: String,
        byteRange: MarkdownByteRange? = nil
    ) -> Self {
        Self(code: .fallback, fallback: fallback, message: message, byteRange: byteRange)
    }
}
