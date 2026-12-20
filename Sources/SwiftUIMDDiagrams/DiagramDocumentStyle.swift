// SPDX-License-Identifier: Apache-2.0
// Compiled only with the `Diagrams` package trait (on by default).
#if Diagrams
import CryptoKit
import Diagrams
import DocumentStyles
import Foundation
import SwiftUIMDCore
import SwiftUIMDDocumentStyles

/// The document style diagrams take on in light and dark mode, from the one
/// stylesheet (DocumentStyles): the `diagram` role's font, size, ink and
/// background, the rule color for lines, the accent and the data palette.
public struct DiagramDocumentStyle: Sendable, Hashable {
    /// The style for light mode.
    public let light: DiagramStyle
    /// The style for dark mode.
    public let dark: DiagramStyle
    /// `style-` and 16 hex digits of the SHA-256 of both styles: part of the
    /// artwork identity.
    public let identity: String

    /// A style from explicit values for each mode.
    public init(light: DiagramStyle, dark: DiagramStyle) {
        self.light = light
        self.dark = dark
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = (try? encoder.encode([light, dark])) ?? Data()
        self.identity = "style-" + SHA256.hash(data: data).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    /// The style of a resolved DocumentStyles theme, document overrides
    /// included.
    public init(_ theme: ResolvedTheme) {
        self.init(light: Self.style(RichContentStyle(theme, mode: .light)),
                  dark: Self.style(RichContentStyle(theme, mode: .dark)))
    }

    /// The style for an appearance.
    public func style(for appearance: RichArtifactAppearance) -> DiagramStyle {
        appearance == .dark ? dark : light
    }

    /// The diagram style of one mode of the stylesheet. The interface font
    /// (`system-ui`) leaves the engines' own font, which is the system font;
    /// a palette of one color is dropped, one of more than 16 is cut.
    public static func style(_ content: RichContentStyle) -> DiagramStyle {
        func color(_ value: SemanticStyleContract.ResolvedThemeColor?) -> DiagramColor? {
            value.flatMap { DiagramColor(hex: $0.hex) }
        }
        let role = content.diagram
        let family = role.fontFamily.flatMap { $0 == "system-ui" || $0.isEmpty ? nil : $0 }
        let palette = content.palette.prefix(16).compactMap { DiagramColor(hex: $0.hex) }
        var style = DiagramStyle(fontFamily: family, fontSize: role.pointSize,
                                 ink: color(role.foreground ?? content.ink), background: color(role.background),
                                 lineColor: color(content.rule), accent: color(content.accent),
                                 palette: palette.count >= 2 ? palette : [])
        // A family the engines can't quote safely falls back to their own.
        if (try? style.validate()) == nil { style.fontFamily = nil }
        if (try? style.validate()) == nil { style.fontSize = nil }
        return style
    }
}
#endif
