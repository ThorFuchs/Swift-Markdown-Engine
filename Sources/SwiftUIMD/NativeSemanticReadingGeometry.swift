// SPDX-License-Identifier: Apache-2.0
import Foundation
import CoreText
import SwiftUI
import SwiftUIMDCore
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

/// Metric authority is explicit. SwiftUI's generic Font is opaque;
/// an intrinsic zero-width probe is not a verified physical glyph advance.
package enum NativeSemanticReadingMetricSource: Equatable, Sendable {
    case fixedLogicalLength
    case coreTextNamedFace(postScriptName: String)
    case swiftUIIntrinsicZero
}

/// One selection, its already qualified body font and logical requests.
/// The measured width belongs to this exact selection, not a global cache.
/// Leading is still a logical ratio: not a native line-height receipt.
package struct NativeSemanticReadingGeometry {
    package let selection: SemanticStyleSelection
    package let logical: SemanticReadingGeometry
    package let bodyFont: NativeSemanticFontResolution
    package let metricSource: NativeSemanticReadingMetricSource
    /// Actual named-face advance or intrinsic SwiftUI zero probe width.
    /// Nil only for a fixed logical length.
    package let zeroWidthPoints: Double?
    package let requestedWidthPoints: Double

    /// Nil available width means an unconstrained host. Invalid/empty
    /// available width refuses; the host owns the surrounding layout.
    package func width(fitting availableWidth: Double?) -> Double? {
        guard requestedWidthPoints.isFinite, requestedWidthPoints > 0 else { return nil }
        guard let availableWidth else { return requestedWidthPoints }
        guard availableWidth.isFinite, availableWidth > 0 else { return nil }
        return min(requestedWidthPoints, availableWidth)
    }
}

/// Prepare one measured reading column from the admitted selection.
/// No font registration, guessed advance, repeated zoom or global cache.
/// All hosting/font measurement is outside the column's view body.
@MainActor
package enum NativeSemanticReadingRenderer {
    package static func prepare(selection: SemanticStyleSelection) -> NativeSemanticReadingGeometry? {
        guard let logical = SemanticGeometryProjection.reading(selection: selection),
              let typography = SemanticTypographyProjection.resolve(selection: selection, rolePath: [.body]) else {
            return nil
        }
        let installed = NativeSemanticFontResolver.installedFamilies()
        guard let plan = SemanticNativeFontPlan.resolve(typography, availableFamilies: installed),
              let bodyFont = NativeSemanticFontResolver.resolve(plan, installed: installed) else { return nil }

        let source: NativeSemanticReadingMetricSource
        let zero: Double?
        let requested: Double
        switch logical.measure {
        case .logicalPixels(let points):
            // Same logical-pixel to native-point policy as B.3b; fixed
            // lengths never receive the font's textPercent scaling.
            source = .fixedLogicalLength
            zero = nil
            requested = points
        case .zeroAdvanceUnits(let units):
            guard [52, 68, 84].contains(units) else { return nil }
            let measured: Double
            if let name = bodyFont.actualPostScriptName {
                guard let actual = namedAdvance(name: name, resolution: bodyFont) else { return nil }
                source = .coreTextNamedFace(postScriptName: name)
                measured = actual
            } else {
                // The generic SwiftUI font is opaque, including a named
                // family fallback. Do not guess a Core Text system face.
                guard let actual = intrinsicZero(font: bodyFont.font) else { return nil }
                source = .swiftUIIntrinsicZero
                measured = actual
            }
            zero = measured
            requested = Double(units) * measured
        }

        guard requested.isFinite, requested > 0 else { return nil }
        return .init(selection: selection, logical: logical, bodyFont: bodyFont,
            metricSource: source, zeroWidthPoints: zero, requestedWidthPoints: requested)
    }

    private static func namedAdvance(name: String, resolution: NativeSemanticFontResolution) -> Double? {
        guard let family = resolution.actualFamily, !name.isEmpty else { return nil }
        let face = CTFontCreateWithName(name as CFString, CGFloat(resolution.plan.pointSize), nil)
        guard (CTFontCopyPostScriptName(face) as String) == name,
              (CTFontCopyFamilyName(face) as String) == family else { return nil }
        var character: UniChar = 0x30
        var glyph: CGGlyph = 0
        guard CTFontGetGlyphsForCharacters(face, &character, &glyph, 1), glyph != 0 else { return nil }
        var advance = CGSize.zero
        let width = CTFontGetAdvancesForGlyphs(face, .horizontal, &glyph, &advance, 1)
        guard width.isFinite, width > 0, advance.width.isFinite,
              abs(width - Double(advance.width)) < 0.001 else { return nil }
        return width
    }

    /// Memoized per font (performance review P0-2).
    private static func intrinsicZero(font: Font) -> Double? {
        NativeSemanticMetricsCache.intrinsicZero(font) { measureIntrinsicZero(font: font) }
    }

    private static func measureIntrinsicZero(font: Font) -> Double? {
        let probe = Text(verbatim: "0").font(font).fixedSize()
        #if os(macOS)
        let host = NSHostingView(rootView: probe)
        let width = Double(host.fittingSize.width)
        #elseif os(iOS)
        let host = UIHostingController(rootView: probe)
        let width = Double(host.sizeThatFits(in: CGSize(width: 4096, height: 4096)).width)
        #else
        return nil
        #endif
        #if os(macOS) || os(iOS)
        guard width.isFinite, width > 0 else { return nil }
        return width
        #endif
    }
}

/// Opt-in reading-column boundary; not a MarkdownView replacement.
/// Host supplies a finite positive usable width (or nil for intrinsic).
/// No parsing, clipping, attachment rebinding or font work in body.
/// A frame offers the chosen width; it does not fix noncompliant children.
@MainActor
package struct NativeSemanticReadingColumn<Content: View>: View {
    package let widthPoints: Double
    private let content: Content

    package init?(geometry: NativeSemanticReadingGeometry, availableWidth: Double? = nil,
                 @ViewBuilder content: () -> Content) {
        guard let width = geometry.width(fitting: availableWidth) else { return nil }
        self.widthPoints = width
        self.content = content()
    }

    package var body: some View {
        content.frame(width: CGFloat(widthPoints), alignment: .leading)
    }
}
