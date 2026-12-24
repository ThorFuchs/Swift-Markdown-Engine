// SPDX-License-Identifier: Apache-2.0
// Compiled only with the `Diagrams` package trait (on by default).
#if Diagrams
import Diagrams
import DocumentStyles
import Foundation
import SwiftUIMDCore
import SwiftUIMDDocumentStyles

/// The document style diagrams take on in light and dark mode, from the one
/// stylesheet (DocumentStyles): the `diagram` role's font, size, ink and
/// background, the rule color for lines, the accent and the data palette.
/// The roles `diagram.node` to `diagram.legend` style the parts of a diagram.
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
        self.identity = "style-" + SHA256Digest.hash(Array(data)).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    /// The style of a resolved DocumentStyles theme, document overrides
    /// included.
    public init(_ theme: ResolvedTheme) {
        func style(_ mode: RichArtifactAppearance) -> DiagramStyle {
            var style = Self.style(RichContentStyle(theme, mode: mode))
            style.parts = Self.parts(theme.mode(mode == .light ? .light : .dark))
            return style
        }
        self.init(light: style(.light), dark: style(.dark))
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

    /// The parts of a diagram that one mode of a theme styles. A part without
    /// a style is left out and follows the general values, so a theme that
    /// styles none keeps its identity. A gradient gives its first color, and
    /// a dashed or dotted line is drawn solid, because the engines' contract
    /// has neither.
    static func parts(_ mode: ResolvedThemeMode) -> [DiagramPart: DiagramPartStyle] {
        func color(_ value: ThemeColorValue?) -> DiagramColor? { value.flatMap { DiagramColor(hex: $0.hex) } }
        // The scale of the general font size: a CSS pixel is a point.
        func points(_ length: ThemeLength?) -> Double? {
            length.map { $0.unit == .rem ? $0.value * SemanticStyleContract.rootFontPixels : $0.value }
        }
        var parts: [DiagramPart: DiagramPartStyle] = [:]
        for role in DocumentStyleRole.allCases {
            guard let name = role.diagramPart else { continue }
            let resolved = mode.style(for: role)
            var part = DiagramPartStyle(
                fontFamily: resolved.font.flatMap { $0.isSystem ? nil : $0.family }, fontSize: points(resolved.size),
                bold: resolved.text.weight.map { [.semibold, .bold, .bolder].contains($0) },
                italic: resolved.text.slant.map { $0 == .italic }, ink: color(resolved.foreground),
                radius: points(resolved.box.radius))
            switch resolved.surface {
            case .solid(let fill)?: part.fill = color(fill)
            case .linear(let first, _, _)?: part.fill = color(first)
            case nil: break
            }
            switch resolved.box.line {
            case .line(let width, let line, _)?:
                part.lineWidth = points(width)
                part.lineColor = color(line)
            case .zero?: part.lineWidth = 0
            case nil: break
            }
            // Engines refuse a request with an invalid value, so a value out of range follows the general one.
            func isValid(_ part: DiagramPartStyle) -> Bool {
                (try? DiagramStyle(parts: [DiagramPart(rawValue: name): part]).validate()) != nil
            }
            if !isValid(DiagramPartStyle(fontFamily: part.fontFamily)) { part.fontFamily = nil }
            if !isValid(DiagramPartStyle(fontSize: part.fontSize)) { part.fontSize = nil }
            if !isValid(DiagramPartStyle(lineWidth: part.lineWidth)) { part.lineWidth = nil }
            if !isValid(DiagramPartStyle(radius: part.radius)) { part.radius = nil }
            if !part.isEmpty { parts[DiagramPart(rawValue: name)] = part }
        }
        return parts
    }
}
#endif
