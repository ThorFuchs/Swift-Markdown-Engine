// SPDX-License-Identifier: Apache-2.0

/// Explicit typographic geometry in logical points. The baseline is ascent
/// points below the top of the artwork; descent is positive below it.
/// Bounds are provisional admission limits, not a screen-width guarantee.
package struct InlineAttachmentMetrics: Sendable, Hashable {
    package let width: Double
    package let ascent: Double
    package let descent: Double

    package var height: Double { ascent + descent }
    package var baselineOffset: Double { -descent }

    package init?(width: Double, ascent: Double, descent: Double) {
        guard width.isFinite, ascent.isFinite, descent.isFinite,
              (1...1024).contains(width), ascent >= 0, descent >= 0,
              (1...1024).contains(ascent + descent) else { return nil }
        self.width = width
        self.ascent = ascent
        self.descent = descent
    }

    /// Providers choose the scale before presentation. No implicit stretching
    /// to fit the viewport or re-typesetting inside a SwiftUI body.
    package func scaled(by factor: Double) -> Self? {
        guard factor.isFinite, factor > 0 else { return nil }
        return .init(width: width * factor, ascent: ascent * factor, descent: descent * factor)
    }
}
