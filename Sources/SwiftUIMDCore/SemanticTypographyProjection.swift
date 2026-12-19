// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Logical typography after contextual declaration resolution, before any
/// installed-font lookup or conversion to native geometry. Logical pixels
/// are not physical display pixels or a claim of native point parity.
package struct SemanticTypographyValue: Equatable, Sendable {
    package let font: SemanticStyleContract.ResolvedThemeFont
    /// DS01: the named family, with `font` as its generic fallback.
    package let family: String?
    package let logicalFontPixels: Double
    /// Absolute requested CSS-style weight (400/500/600/700/900 for the
    /// admitted vocabulary and relative bolder resolution).
    package let weight: Int
    package let slant: SemanticStyleContract.StyleFontSlant

    package init(font: SemanticStyleContract.ResolvedThemeFont, family: String? = nil,
                 logicalFontPixels: Double, weight: Int, slant: SemanticStyleContract.StyleFontSlant) {
        self.font = font
        self.family = family
        self.logicalFontPixels = logicalFontPixels
        self.weight = weight
        self.slant = slant
    }
}

/// Computed logical typography for one ordered semantic context. The
/// canonical snapshot has already admitted both modes and required body
/// values. This projection does not install fonts or build native views.
/// Only the body-root/paper path boundary is validated here; callers use
/// actual paths from SemanticRoleContextIndex for document occurrences.
package enum SemanticTypographyProjection {
    private typealias Contract = SemanticStyleContract

    package static func resolve(selection: SemanticStyleSelection,
        rolePath: [SemanticStyleContract.DocumentStyleRole]) -> SemanticTypographyValue? {
        guard rolePath.first == .body,
              !rolePath.dropFirst().contains(.body),
              !rolePath.contains(.paper) else { return nil }

        let cascade = SemanticTextContextCascade(selection: selection)
        guard let body = cascade.styles[.body],
              var font = body.font, var size = body.size else { return nil }
        var family = body.fontFamily

        // Canonical MarkdownStyleBaseline baseWeight/baseSlant from the
        // pinned donor; :root is normal before applying the body style.
        var weight = 400
        var slant: Contract.StyleFontSlant = .normal
        cascade.forEachStep(in: rolePath) { step in
            func localStyle(_ property: Contract.DocumentStyleProperty)
                -> Contract.ResolvedSemanticStyle? {
                // The effective value is already computed on the parent.
                // Never apply an inherited relative weight a second time.
                guard !step.inheritedFromParent.contains(property),
                      let role = step.owners[property] else { return nil }
                return cascade.styles[role]
            }

            if let style = localStyle(.font), let value = style.font {
                font = value
                family = style.fontFamily
            }
            if let value = localStyle(.size)?.size { size = value }
            if let value = localStyle(.slant)?.text.slant { slant = value }
            if let value = localStyle(.weight)?.text.weight {
                weight = absoluteWeight(value, inherited: weight)
            } else if step.role == .tableHeader,
                      cascade.styles[.tableHeader] != nil {
                // The donor emits 700 for an admitted header cell with
                // nil weight. This is a baseline, not explicit provenance.
                weight = 700
            }
        }

        let logicalPixels = size.value * (size.unit == .rem ? Contract.rootFontPixels : 1)
        let scale = Double(selection.adjustments.textPercent) / 100
        return .init(font: font, family: family, logicalFontPixels: logicalPixels * scale,
                     weight: weight, slant: slant)
    }

    /// Fixed reader policy for an admitted numbered endnote reference:
    /// 75 % of its actual contextual size. The footnote-reference role is
    /// outside the canonical profile; this is a disclosed native choice.
    package static let endnoteReferenceScale = 0.75

    package static func endnoteReference(_ value: SemanticTypographyValue) -> SemanticTypographyValue {
        .init(font: value.font, family: value.family,
              logicalFontPixels: value.logicalFontPixels * endnoteReferenceScale,
              weight: value.weight, slant: value.slant)
    }

    private static func absoluteWeight(_ value: Contract.StyleFontWeight, inherited: Int) -> Int {
        switch value {
        case .normal: 400
        case .medium: 500
        case .semibold: 600
        case .bold: 700
        case .bolder:
            if inherited < 350 { 400 }
            else if inherited < 550 { 700 }
            else { 900 }
        }
    }
}
