// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftUI
import SwiftUIMDCore
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

package enum NativeSemanticVerticalIssue: Equatable, Sendable {
    /// The requested ratio would require compression below native
    /// natural spacing. This slice never uses negative lineSpacing.
    case nativeMinimumRetained
    /// The homogeneous reference probe does not establish mixed-line metrics.
    case mixedLineMetricsDeferred
    case attachmentLineMetricsDeferred
    case legacyFallbackMetricsDeferred
}

/// A contextual unitless request and the native homogeneous-line estimate.
/// A nil natural/extra value is an explicit deferred measurement, not zero.
/// Actual individual rendered baseline locations are not stored here.
package struct NativeSemanticVerticalGeometry {
    package let leading: SemanticLeadingValue
    package let spacing: SemanticLocalBlockSpacing
    package let referenceFont: NativeSemanticFontResolution
    package let requestedBaselinePoints: Double
    package let naturalBaselinePoints: Double?
    package let additionalLineSpacingPoints: Double?
    /// The spacing drawn between lines: the reference line box's leading, also
    /// for text with mixed fonts or attachments. A line taller than the
    /// reference keeps its own height, so its baseline distance is larger.
    package let appliedLineSpacingPoints: Double
    /// NR09E: half of the reference line box's leading, placed above the
    /// first and below the last line (CSS half-leading). Zero when the
    /// request is below the native natural interval.
    package let halfLeadingPoints: Double
    package let diagnostics: [NativeSemanticVerticalIssue]
}

/// NR09E: a CSS line box for one homogeneous reference font: extra native
/// lineSpacing between lines and half-leading at the outer edges.
package struct NativeSemanticLineBox: Equatable, Sendable {
    package let requestedPoints: Double
    package let naturalPoints: Double
    package var lineSpacingPoints: Double { max(0, requestedPoints - naturalPoints) }
    package var halfLeadingPoints: Double { lineSpacingPoints / 2 }
}

/// One actual paragraph or heading occurrence and its qualified paint.
/// No source editing or new resource authority.
package struct NativeSemanticVerticalPreparation {
    package let blockID: PreparedNodeID
    package let role: SemanticStyleContract.DocumentStyleRole
    package let headingLevel: Int?
    package let paint: NativeSemanticPaintPreparation
    package let geometry: NativeSemanticVerticalGeometry
}

/// Opt-in vertical preparation. The contextual leading ratio is a
/// request, not an observed baseline distance. Measure outside view body
/// using the same resolved Font request and native text representation.
@MainActor
package enum NativeSemanticVerticalRenderer {
    private typealias Role = SemanticStyleContract.DocumentStyleRole

    package static func prepare(_ block: BlockDisplayProjection,
        context: SemanticRoleContextIndex, selection: SemanticStyleSelection,
        style: NativeInlineStyle = .init(),
        attachments: [PreparedNodeID: NativeInlineAttachment] = [:]
    ) throws -> NativeSemanticVerticalPreparation? {
        let role: Role
        let headingLevel: Int?
        let projection: InlineTextProjection
        switch block.content {
        case .paragraph(let text):
            role = .paragraph
            headingLevel = nil
            projection = text
        case .heading(let level, let text):
            let headings: [Role] = [.h1, .h2, .h3, .h4, .h5, .h6]
            guard (1...headings.count).contains(level) else { return nil }
            role = headings[level - 1]
            headingLevel = level
            projection = text
        default:
            return nil
        }

        guard let path = context.rolePath(for: block.id), path.last == role else { return nil }
        // Use the actual block's indexed occurrence, not an unrelated
        // paragraph/heading or a caller-authored role path.
        for run in projection.runs {
            guard context.rolePath(for: run.id) == path + run.semanticRolePath else { return nil }
        }
        guard let leading = SemanticGeometryProjection.leading(selection: selection, rolePath: path),
              let spacing = SemanticGeometryProjection.blockSpacing(selection: selection, role: role),
              let typography = SemanticTypographyProjection.resolve(selection: selection, rolePath: path) else {
            return nil
        }
        let installed = NativeSemanticFontResolver.installedFamilies()
        guard let plan = SemanticNativeFontPlan.resolve(typography, availableFamilies: installed),
              let reference = NativeSemanticFontResolver.resolve(plan, installed: installed),
              let paint = try NativeSemanticPaintRenderer.prepare(projection, context: context,
                selection: selection, style: style, attachments: attachments) else { return nil }

        let requested = reference.plan.pointSize * leading.ratio
        guard requested.isFinite, requested > 0,
              spacing.before.isFinite, spacing.before >= 0,
              spacing.after.isFinite, spacing.after >= 0 else { return nil }

        var diagnostics: [NativeSemanticVerticalIssue] = []
        if paint.fonts.values.contains(where: { !matchesReference($0, reference) }) {
            diagnostics.append(.mixedLineMetricsDeferred)
        }
        if paint.fonts.values.contains(where: { $0.diagnostics.contains(.legacyFallbackTypography) }) {
            diagnostics.append(.legacyFallbackMetricsDeferred)
        }
        if paint.text.attachmentCount > 0 {
            diagnostics.append(.attachmentLineMetricsDeferred)
        }

        let natural: Double?
        let extra: Double?
        // Estimate homogeneous natural baseline spacing from intrinsic
        // heights of one and three identical lines. This does not
        // inspect arbitrary mixed glyph runs or fallback glyph faces.
        guard let interval = naturalInterval(font: reference.font) else { return nil }
        // NR09E: half-leading and line spacing follow the reference line box,
        // also where the exact mixed metrics stay deferred.
        let box = NativeSemanticLineBox(requestedPoints: requested, naturalPoints: interval)
        if diagnostics.isEmpty {
            natural = interval
            extra = max(0, requested - interval)
            if requested < interval { diagnostics.append(.nativeMinimumRetained) }
        } else {
            natural = nil
            extra = nil
        }

        let geometry = NativeSemanticVerticalGeometry(leading: leading, spacing: spacing,
            referenceFont: reference, requestedBaselinePoints: requested,
            naturalBaselinePoints: natural, additionalLineSpacingPoints: extra,
            appliedLineSpacingPoints: box.lineSpacingPoints, halfLeadingPoints: box.halfLeadingPoints, diagnostics: diagnostics)
        return .init(blockID: block.id, role: role, headingLevel: headingLevel,
            paint: paint, geometry: geometry)
    }

    private static func matchesReference(_ run: NativeSemanticFontResolution,
        _ reference: NativeSemanticFontResolution) -> Bool {
        // Be conservative even when two logical requests happen to
        // resolve to similar metrics. Equality is not glyph-face proof.
        run.plan == reference.plan && run.font == reference.font &&
            run.actualFamily == reference.actualFamily &&
            run.actualPostScriptName == reference.actualPostScriptName
    }

    /// NR09E: the line box of an actual role path's resolved reference font.
    static func lineBox(selection: SemanticStyleSelection,
        rolePath: [SemanticStyleContract.DocumentStyleRole]) -> NativeSemanticLineBox? {
        let installed = NativeSemanticFontResolver.installedFamilies()
        guard let leading = SemanticGeometryProjection.leading(selection: selection, rolePath: rolePath),
              let value = SemanticTypographyProjection.resolve(selection: selection, rolePath: rolePath),
              let plan = SemanticNativeFontPlan.resolve(value, availableFamilies: installed),
              let reference = NativeSemanticFontResolver.resolve(plan, installed: installed) else { return nil }
        return lineBox(font: reference.font, pointSize: reference.plan.pointSize, ratio: leading.ratio)
    }

    /// NR09E: the line box of a homogeneous font at a unitless ratio.
    static func lineBox(font: Font, pointSize: Double, ratio: Double) -> NativeSemanticLineBox? {
        let requested = pointSize * ratio
        guard requested.isFinite, requested > 0, let natural = naturalInterval(font: font) else { return nil }
        return .init(requestedPoints: requested, naturalPoints: natural)
    }

    /// Memoized per font (performance review P0-2): the probes below build
    /// two hosting views.
    private static func naturalInterval(font: Font) -> Double? {
        NativeSemanticMetricsCache.naturalInterval(font) { measureNaturalInterval(font: font) }
    }

    private static func measureNaturalInterval(font: Font) -> Double? {
        guard let single = intrinsicHeight("H0H", font: font),
              let triple = intrinsicHeight("H0H\nH0H\nH0H", font: font) else { return nil }
        let interval = (triple - single) / 2
        guard interval.isFinite, interval > 0 else { return nil }
        return interval
    }

    private static func intrinsicHeight(_ string: String, font: Font) -> Double? {
        // Match the attributed Font used by MarkdownInlineView. A
        // fixed-size hard-line specimen avoids width-dependent wrapping.
        var value = AttributedString(string)
        value.swiftUI.font = font
        let probe = Text(value).lineSpacing(0).fixedSize()
        #if os(macOS)
        let host = NSHostingView(rootView: probe)
        let height = Double(host.fittingSize.height)
        #elseif os(iOS)
        let host = UIHostingController(rootView: probe)
        let height = Double(host.sizeThatFits(in: CGSize(width: 4096, height: 4096)).height)
        #else
        return nil
        #endif
        #if os(macOS) || os(iOS)
        guard height.isFinite, height > 0 else { return nil }
        return height
        #endif
    }
}

/// Opt-in paragraph/heading boundary: local before/after padding only.
/// The host owns surrounding sibling/container placement and width.
/// No native measurement, margin collapse or resource lookup in body.
@MainActor
package struct NativeSemanticVerticalBlockView: View {
    package let preparation: NativeSemanticVerticalPreparation

    package init(preparation: NativeSemanticVerticalPreparation) {
        self.preparation = preparation
    }

    package var body: some View {
        blockContent
            .lineSpacing(CGFloat(preparation.geometry.appliedLineSpacingPoints))
            .padding(.vertical, CGFloat(preparation.geometry.halfLeadingPoints))
            .padding(.top, CGFloat(preparation.geometry.spacing.before))
            .padding(.bottom, CGFloat(preparation.geometry.spacing.after))
    }

    @ViewBuilder private var blockContent: some View {
        if let level = preparation.headingLevel {
            HeadingView(level: level, text: preparation.paint.text, containerID: preparation.blockID)
        } else {
            MarkdownInlineView(content: preparation.paint.text, containerID: preparation.blockID)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
