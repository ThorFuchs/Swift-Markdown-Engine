// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Closed Apple-facing family/design vocabulary, not a font file locator.
package enum SemanticNativeFontFamily: Equatable, Sendable {
    case named(String)
    case systemSans, systemSerif, systemMonospaced
}

/// Logical native font request. No font is loaded here. Availability is
/// supplied by the host's installed-family inventory; the native resolver
/// must independently verify any actual named face before using it.
package struct SemanticNativeFontPlan: Equatable, Sendable {
    package let requested: SemanticTypographyValue
    package let family: SemanticNativeFontFamily
    package let fallbackFamily: SemanticNativeFontFamily
    package let pointSize: Double
    package let usedFamilyFallback: Bool

    /// One already-scaled logical CSS px maps to one native logical point.
    /// No physical conversion, backing-scale or Dynamic Type scaling.
    package static func resolve(_ typography: SemanticTypographyValue,
        availableFamilies: Set<String>) -> Self? {
        guard typography.logicalFontPixels.isFinite,
              typography.logicalFontPixels > 0,
              typography.logicalFontPixels <= 128 * 1.35,
              [400, 500, 600, 700, 900].contains(typography.weight) else { return nil }
        let vocabularyName: String?
        let fallback: SemanticNativeFontFamily
        switch typography.font {
        case .georgia: vocabularyName = "Georgia"; fallback = .systemSerif
        case .helveticaNeue: vocabularyName = "Helvetica Neue"; fallback = .systemSans
        case .menlo: vocabularyName = "Menlo"; fallback = .systemMonospaced
        case .avenirNext: vocabularyName = "Avenir Next"; fallback = .systemSans
        case .timesNewRoman: vocabularyName = "Times New Roman"; fallback = .systemSerif
        case .arial: vocabularyName = "Arial"; fallback = .systemSans
        case .systemSans, .sansSerif: vocabularyName = nil; fallback = .systemSans
        case .serif: vocabularyName = nil; fallback = .systemSerif
        case .monospace: vocabularyName = nil; fallback = .systemMonospaced
        }
        // DS01: a named family takes the place of the vocabulary's own
        // name; the vocabulary entry stays its fallback.
        let name = typography.family ?? vocabularyName
        let installed = name.flatMap { availableFamilies.contains($0) ? $0 : nil }
        return .init(requested: typography,
            family: installed.map(SemanticNativeFontFamily.named) ?? fallback,
            fallbackFamily: fallback, pointSize: typography.logicalFontPixels,
            usedFamilyFallback: name != nil && installed == nil)
    }
}
