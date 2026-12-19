// SPDX-License-Identifier: Apache-2.0
import DocumentStyles
import Foundation
import SwiftUIMDCore

/// The style inputs of rich-content artwork in one color mode, from the same
/// resolved theme as the text: formulas, diagrams and images. Artwork
/// engines draw with these values, and every artwork cache keys by
/// ``styleIdentity`` and the mode, so a theme change never shows stale ink.
public struct RichContentStyle: Sendable, Equatable {
    /// One kind of block or inline content and how the theme styles it.
    public struct Role: Sendable, Equatable {
        /// The family the content's text is set in, such as a math font;
        /// `nil` leaves the engine's own default.
        public let fontFamily: String?
        /// The ink, or `nil` for the text color around it.
        public let foreground: SemanticStyleContract.ResolvedThemeColor?
        /// The text size in points, or `nil` for the size around it.
        public let pointSize: Double?
        /// The background behind a block, if the theme sets one.
        public let background: SemanticStyleContract.ResolvedThemeColor?
        public let alignment: SemanticStyleContract.StyleAlignment?
        /// The widest the block may be, in points.
        public let maximumWidth: Double?
        /// Space above and below the block, in points.
        public let spaceBefore: Double?
        public let spaceAfter: Double?
    }

    /// A digest of the effective theme; part of every artwork cache key.
    public let styleIdentity: String
    public let mode: RichArtifactAppearance
    public let paper: SemanticStyleContract.ResolvedThemeColor
    public let ink: SemanticStyleContract.ResolvedThemeColor
    public let accent: SemanticStyleContract.ResolvedThemeColor
    public let rule: SemanticStyleContract.ResolvedThemeColor
    /// The colors of data series in charts and diagrams, in order.
    public let palette: [SemanticStyleContract.ResolvedThemeColor]
    public let inlineMath: Role
    public let displayMath: Role
    public let diagram: Role
    public let image: Role
    public let caption: Role

    /// The values of a resolved theme in one mode. Lengths become points the
    /// way the native renderer reads them: one CSS px is one point, a rem is
    /// 16 points.
    public init(_ theme: ResolvedTheme, mode: RichArtifactAppearance) {
        let values = theme.mode(mode == .light ? .light : .dark)
        func color(_ value: ThemeColorValue) -> SemanticStyleContract.ResolvedThemeColor {
            SemanticStyleContract.ResolvedThemeColor(hex: value.hex)!
        }
        func points(_ length: ThemeLength?) -> Double? {
            length.map { $0.unit == .rem ? $0.value * SemanticStyleContract.rootFontPixels : $0.value }
        }
        func role(_ role: DocumentStyleRole) -> Role {
            let style = values.style(for: role)
            let fill: ThemeColorValue? =
                switch style.surface {
                case .solid(let value)?: value
                // Artwork sits on one color: the gradient's first stop.
                case .linear(let first, _, _)?: first
                case nil: nil
                }
            return Role(
                fontFamily: style.font.flatMap { $0.isSystem ? nil : $0.family },
                foreground: style.foreground.map(color), pointSize: points(style.size),
                background: fill.map(color),
                alignment: style.layout.alignment.flatMap { .init(rawValue: $0.rawValue) },
                maximumWidth: points(style.layout.measure), spaceBefore: points(style.layout.before),
                spaceAfter: points(style.layout.after))
        }
        styleIdentity = theme.styleIdentity
        self.mode = mode
        paper = color(values.paper)
        ink = color(values.style(for: .body).foreground ?? values.ink)
        accent = color(values.accent)
        rule = color(values.rule)
        palette = values.palette.map(color)
        inlineMath = role(.inlineMath)
        displayMath = role(.displayMath)
        diagram = role(.diagram)
        image = role(.image)
        caption = role(.figureCaption)
    }

    /// The ink of a formula: its role's color, else the text color.
    public func mathInk(display: Bool) -> SemanticStyleContract.ResolvedThemeColor {
        (display ? displayMath : inlineMath).foreground ?? ink
    }

    /// A cache key part for artwork of this style: identity and mode.
    public var artworkKey: String { styleIdentity + "/" + mode.rawValue }
}
