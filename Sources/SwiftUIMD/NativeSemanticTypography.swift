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

package enum NativeSemanticFontIssue: Equatable, Sendable {
    case requestedFamilyUnavailable
    case namedFamilySubstituted
    /// A requested weight/slant is not proof of a matching physical face.
    case faceNotVerified
    case legacyFallbackTypography
}

package struct NativeSemanticFontResolution {
    package let plan: SemanticNativeFontPlan
    package let font: Font
    /// Installed Core Text family and face verified at preparation and
    /// addressed by PostScript name, not inspected SwiftUI glyph runs.
    package let actualFamily: String?
    package let actualPostScriptName: String?
    package let diagnostics: [NativeSemanticFontIssue]
}

/// No font registration, download, arbitrary file or URL resolution.
@MainActor
package enum NativeSemanticFontResolver {
    /// Built once per font environment (performance review P0-2).
    static func installedFamilies() -> Set<String> {
        NativeSemanticMetricsCache.installedFamilies {
            #if os(macOS)
            return Set(NSFontManager.shared.availableFontFamilies)
            #elseif os(iOS)
            return Set(UIFont.familyNames)
            #else
            return []
            #endif
        }
    }

    package static func resolve(_ plan: SemanticNativeFontPlan) -> NativeSemanticFontResolution? {
        resolve(plan, installed: installedFamilies())
    }

    static func resolve(_ plan: SemanticNativeFontPlan,
                        installed: Set<String>) -> NativeSemanticFontResolution? {
        let assumed: Set<String>
        switch plan.family {
        case .named(let name): assumed = [name]
        default: assumed = []
        }
        guard SemanticNativeFontPlan.resolve(plan.requested, availableFamilies: assumed) == plan else { return nil }
        var diagnostics: [NativeSemanticFontIssue] = [.faceNotVerified]
        if plan.usedFamilyFallback { diagnostics.append(.requestedFamilyUnavailable) }
        if case .named(let family) = plan.family {
            if installed.contains(family),
               let postScript = namedFace(family: family, plan: plan) {
                return .init(plan: plan, font: .custom(postScript, fixedSize: CGFloat(plan.pointSize)),
                    actualFamily: family, actualPostScriptName: postScript, diagnostics: diagnostics)
            }
            diagnostics.append(.namedFamilySubstituted)
        }
        let weight: Font.Weight
        switch plan.requested.weight {
        case 400: weight = .regular
        case 500: weight = .medium
        case 600: weight = .semibold
        case 700: weight = .bold
        case 900: weight = .black
        default: return nil
        }
        // Use SwiftUI's ordinary system-font request for sans, rather
        // than explicitly supplying .default as a design override.
        // Preserve the explicit serif and monospaced designs.
        let size = CGFloat(plan.pointSize)
        var font: Font
        switch plan.fallbackFamily {
        case .systemSans: font = .system(size: size, weight: weight)
        case .systemSerif: font = .system(size: size, weight: weight, design: .serif)
        case .systemMonospaced: font = .system(size: size, weight: weight, design: .monospaced)
        case .named: return nil
        }
        if plan.requested.slant == .italic { font = font.italic() }
        return .init(plan: plan, font: font, actualFamily: nil, actualPostScriptName: nil, diagnostics: diagnostics)
    }

    private static func namedFace(family: String, plan: SemanticNativeFontPlan) -> String? {
        // Approximate requested CSS weights with normalized Core Text traits.
        // A family need not contain an exact physical weight/slant face.
        let weight: Double
        switch plan.requested.weight {
        case 400: weight = 0
        case 500: weight = 0.23
        case 600: weight = 0.30
        case 700: weight = 0.40
        case 900: weight = 0.62
        default: return nil
        }
        let traits: [String: Any] = [
            kCTFontWeightTrait as String: weight,
            kCTFontSlantTrait as String: plan.requested.slant == .italic ? 0.2 : 0.0
        ]
        let attributes: [String: Any] = [
            kCTFontFamilyNameAttribute as String: family,
            kCTFontTraitsAttribute as String: traits
        ]
        let descriptor = CTFontDescriptorCreateWithAttributes(attributes as CFDictionary)
        let size = CGFloat(plan.pointSize)
        let face = CTFontCreateWithFontDescriptor(descriptor, size, nil)
        guard (CTFontCopyFamilyName(face) as String) == family else { return nil }
        let postScript = CTFontCopyPostScriptName(face) as String
        guard !postScript.isEmpty else { return nil }
        let byName = CTFontCreateWithName(postScript as CFString, size, nil)
        guard (CTFontCopyFamilyName(byName) as String) == family,
              (CTFontCopyPostScriptName(byName) as String) == postScript else { return nil }
        return postScript
    }
}

package struct NativeSemanticTypographyPreparation {
    package let text: NativeInlineText
    package let fonts: [PreparedNodeID: NativeSemanticFontResolution]
    package let selection: SemanticStyleSelection
    package let revision: UUID
}

/// Opt-in inline bridge. No parse, resource grant or automatic legacy
/// rebind plan; full document lifecycle integration remains a later wave.
@MainActor
package enum NativeSemanticTypographyRenderer {
    private struct FontKey: Hashable {
        let family: String
        let size: Double
        let weight: Int
        let slant: String
        init(_ value: SemanticTypographyValue) {
            family = value.family.map { "named:" + $0 } ?? value.font.rawValue
            size = value.logicalFontPixels
            weight = value.weight
            slant = value.slant.rawValue
        }
    }

    package static func prepare(_ projection: InlineTextProjection,
        context: SemanticRoleContextIndex, selection: SemanticStyleSelection,
        style: NativeInlineStyle = .init(),
        attachments: [PreparedNodeID: NativeInlineAttachment] = [:]
    ) throws -> NativeSemanticTypographyPreparation? {
        guard let fonts = try resolveFonts(projection, context: context, selection: selection,
                                           style: style, attachments: attachments) else { return nil }
        let text = try NativeInlineTextRenderer.assemble(projection, attachments: attachments) { run in
            NativeInlineTextRenderer.styled(run, style: style, fontOverride: fonts[run.id]?.font)
        }
        return .init(text: text, fonts: fonts, selection: selection, revision: context.revision)
    }

    /// Shared exact B.3b font resolution, used by both opt-in paths.
    /// Does not assemble text, activate links or load attachments.
    static func resolveFonts(_ projection: InlineTextProjection,
        context: SemanticRoleContextIndex, selection: SemanticStyleSelection,
        style: NativeInlineStyle,
        attachments: [PreparedNodeID: NativeInlineAttachment]
    ) throws -> [PreparedNodeID: NativeSemanticFontResolution]? {
        guard attachments.count <= 128 else { throw InlineAttachmentBindingError.tooManyOccurrences }
        let installed = NativeSemanticFontResolver.installedFamilies()
        var typographyByPath: [[SemanticStyleContract.DocumentStyleRole]: SemanticTypographyValue] = [:]
        var resolvedByFont: [FontKey: NativeSemanticFontResolution] = [:]
        var fonts: [PreparedNodeID: NativeSemanticFontResolution] = [:]
        for run in projection.runs {
            guard let path = context.rolePath(for: run.id) else { return nil }
            guard fonts[run.id] == nil else {
                if attachments[run.id] != nil { throw InlineAttachmentBindingError.duplicateOccurrence(run.id) }
                return nil
            }
            var value: SemanticTypographyValue
            if let cached = typographyByPath[path] {
                value = cached
            } else {
                guard let computed = SemanticTypographyProjection.resolve(selection: selection, rolePath: path) else { return nil }
                value = computed
                typographyByPath[path] = computed
            }
            // An admitted numbered endnote reference is native superscript
            // text, not a fallback label (NR09B.6c.4).
            let endnote = run.role == .footnoteFallback ? context.endnoteReference(for: run.id) : nil
            if endnote != nil { value = SemanticTypographyProjection.endnoteReference(value) }
            let key = FontKey(value)
            let legacy = (run.isFallback && endnote == nil) ||
                (run.role == .code && selection.snapshot.theme.profile == .markdownV1)
            if legacy {
                guard let plan = SemanticNativeFontPlan.resolve(value, availableFamilies: installed) else { return nil }
                fonts[run.id] = .init(plan: plan, font: NativeInlineTextRenderer.legacyFont(run, style: style),
                    actualFamily: nil, actualPostScriptName: nil,
                    diagnostics: [.legacyFallbackTypography, .faceNotVerified])
            } else if let cached = resolvedByFont[key] {
                fonts[run.id] = cached
            } else {
                guard let plan = SemanticNativeFontPlan.resolve(value, availableFamilies: installed),
                      let resolved = NativeSemanticFontResolver.resolve(plan, installed: installed) else { return nil }
                resolvedByFont[key] = resolved
                fonts[run.id] = resolved
            }
        }
        return fonts
    }
}
