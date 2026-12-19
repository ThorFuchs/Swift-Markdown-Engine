// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftUI
import SwiftUIMDCore

package enum NativeSemanticPaintIssue: Equatable, Sendable {
    case legacyFallbackPaint
    case inlineGradientUnsupported
    case inlineBoxGeometryDeferred
    /// Run-local native line painting approximates ancestor decoration
    /// coverage; no promise of exact CSS line color or continuity.
    case decorationFlattened
    /// Admitted endnote reference shown as its resolved number with a
    /// fixed superscript offset; activation belongs to NR09C.
    case endnoteReferenceSuperscript
}

package struct NativeSemanticInlinePaintReceipt {
    /// Nil for a deliberately retained legacy fallback, not an unknown color.
    package let foreground: SemanticForegroundValue?
    package let surface: SemanticSurfacePaint
    package let decoration: SemanticInlineDecoration?
    package let diagnostics: [NativeSemanticPaintIssue]
}

package struct NativeSemanticPaintPreparation {
    package let text: NativeInlineText
    package let fonts: [PreparedNodeID: NativeSemanticFontResolution]
    package let paints: [PreparedNodeID: NativeSemanticInlinePaintReceipt]
    package let selection: SemanticStyleSelection
    package let revision: UUID
}

/// Convert admitted opaque RGB channels explicitly in native sRGB.
/// Not a color-scheme-dependent semantic system color.
func nativePaintColor(_ color: SemanticStyleContract.ResolvedThemeColor) -> Color {
    let rgb = color.rgb
    return Color(.sRGB, red: Double((rgb >> 16) & 255) / 255,
        green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
}

/// Opt-in paint on the qualified font resolution and shared text assembly.
/// No implicit link or resource authority; no automatic document rebind.
@MainActor
package enum NativeSemanticPaintRenderer {
    package static func prepare(_ projection: InlineTextProjection,
        context: SemanticRoleContextIndex, selection: SemanticStyleSelection,
        style: NativeInlineStyle = .init(),
        attachments: [PreparedNodeID: NativeInlineAttachment] = [:]
    ) throws -> NativeSemanticPaintPreparation? {
        guard let fonts = try NativeSemanticTypographyRenderer.resolveFonts(projection,
            context: context, selection: selection, style: style, attachments: attachments) else { return nil }
        var receipts: [PreparedNodeID: NativeSemanticInlinePaintReceipt] = [:]
        var byPath: [[SemanticStyleContract.DocumentStyleRole]: NativeSemanticInlinePaintReceipt] = [:]
        for run in projection.runs {
            guard let path = context.rolePath(for: run.id), let resolvedFont = fonts[run.id] else { return nil }
            // Block/row/cell surfaces belong to their geometry owners;
            // never copy them into inline attributed text.
            let surface: SemanticSurfacePaint
            if run.role == .code {
                surface = SemanticPaintProjection.surface(selection: selection, role: .inlineCode)
            } else if run.isFallback, let leaf = path.last {
                surface = SemanticPaintProjection.surface(selection: selection, role: leaf)
            } else {
                surface = .notApplicable
            }
            if resolvedFont.diagnostics.contains(.legacyFallbackTypography) {
                receipts[run.id] = .init(foreground: nil, surface: surface,
                    decoration: nil, diagnostics: [.legacyFallbackPaint])
                continue
            }
            if let cached = byPath[path], cached.surface == surface {
                receipts[run.id] = cached
                continue
            }
            guard let foreground = SemanticPaintProjection.foreground(selection: selection, rolePath: path),
                  let decoration = SemanticDecorationProjection.resolve(selection: selection, rolePath: path) else {
                return nil
            }
            var diagnostics: [NativeSemanticPaintIssue] = []
            if run.role == .footnoteFallback { diagnostics.append(.endnoteReferenceSuperscript) }
            if !decoration.underlineSources.isEmpty || decoration.strike {
                diagnostics.append(.decorationFlattened)
            }
            if run.role == .code {
                switch surface {
                case .explicit(.solid):
                    diagnostics.append(.inlineBoxGeometryDeferred)
                case .explicit(.linearTwoStop):
                    diagnostics.append(.inlineGradientUnsupported)
                    diagnostics.append(.inlineBoxGeometryDeferred)
                default: break
                }
            }
            let receipt = NativeSemanticInlinePaintReceipt(foreground: foreground, surface: surface,
                decoration: decoration, diagnostics: diagnostics)
            byPath[path] = receipt
            receipts[run.id] = receipt
        }

        let text = try NativeInlineTextRenderer.assemble(projection, attachments: attachments) { run in
            var segment: AttributedString
            if run.role == .footnoteFallback, let reference = context.endnoteReference(for: run.id),
               let font = fonts[run.id] {
                // Exact resolved number; the original literal and backlink
                // identity stay in the prepared projection and index.
                segment = AttributedString(String(reference.number))
                segment.swiftUI.font = font.font
                segment.swiftUI.baselineOffset = CGFloat(font.plan.pointSize * 0.5)
                if let token = style.noteTokens[run.id] { segment.link = token }
            } else {
                segment = NativeInlineTextRenderer.styled(run, style: style, fontOverride: fonts[run.id]?.font)
            }
            if let receipt = receipts[run.id], let foreground = receipt.foreground {
                segment.swiftUI.foregroundColor = nativePaintColor(foreground.color)
                if let decoration = receipt.decoration {
                    segment.swiftUI.underlineStyle = decoration.underlineSources.isEmpty ? nil : .single
                    segment.swiftUI.strikethroughStyle = decoration.strike ? .single : nil
                }
                // Only the admitted local inline solid has this mapping.
                // Gradient stops remain in the receipt, not silently reduced.
                if case .explicit(.solid(let color)) = receipt.surface {
                    segment.swiftUI.backgroundColor = nativePaintColor(color)
                }
            }
            return segment
        }
        return .init(text: text, fonts: fonts, paints: receipts,
            selection: selection, revision: context.revision)
    }
}

/// Geometry-owned local surface. No host theme lookup, layout feedback,
/// resource request or table-row composition in this view.
package struct NativeSemanticSurfaceView: View {
    package let paint: SemanticSurfacePaint

    fileprivate init(paint: SemanticSurfacePaint) { self.paint = paint }

    @ViewBuilder package var body: some View {
        switch paint {
        case .documentPaper(let color), .paletteDefault(let color), .explicit(.solid(let color)):
            nativePaintColor(color)
        case .explicit(.linearTwoStop(let first, let last, let degrees)):
            Canvas { context, size in
                guard let axis = SemanticGradientAxis.resolve(width: Double(size.width),
                    height: Double(size.height), degrees: degrees) else { return }
                let start = CGPoint(x: CGFloat(axis.startX), y: CGFloat(axis.startY))
                let end = CGPoint(x: CGFloat(axis.endX), y: CGFloat(axis.endY))
                let gradient = Gradient(colors: [nativePaintColor(first), nativePaintColor(last)])
                context.fill(Path(CGRect(origin: .zero, size: size)),
                    with: .linearGradient(gradient, startPoint: start, endPoint: end))
            }
        case .transparent, .outsideProfile, .reserved, .notApplicable:
            // Inactive cases cannot be constructed through prepare.
            Color.clear
        }
    }
}

@MainActor
package enum NativeSemanticSurfaceRenderer {
    package static func prepare(_ paint: SemanticSurfacePaint) -> NativeSemanticSurfaceView? {
        // Public wire values can be constructed/decoded independently of
        // snapshot admission, so validate this direct paint boundary too.
        switch paint {
        case .documentPaper(let color), .paletteDefault(let color), .explicit(.solid(let color)):
            guard color.rgb <= 0xFFFFFF else { return nil }
        case .explicit(.linearTwoStop(let first, let last, let degrees)):
            guard first.rgb <= 0xFFFFFF, last.rgb <= 0xFFFFFF,
                  degrees.isFinite, (-360...360).contains(degrees) else { return nil }
        case .transparent: break
        case .outsideProfile, .reserved, .notApplicable: return nil
        }
        return .init(paint: paint)
    }
}
