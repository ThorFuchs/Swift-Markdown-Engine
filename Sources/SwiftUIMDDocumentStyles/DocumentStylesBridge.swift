// SPDX-License-Identifier: Apache-2.0
import DocumentStyles
import Foundation
import SwiftUIMDCore

/// DS01 (owner decision 2026-12-18): DocumentStyles is the one semantic
/// stylesheet of every view of a document. This bridge turns its resolved
/// theme into the native renderer's style snapshot, value for value, so the
/// native views, the Continuous view (CSS) and the pages (Typst) project the
/// same `ResolvedTheme`. It resolves nothing itself and adds no defaults.
public enum DocumentStylesBridge {
    private typealias Contract = SemanticStyleContract

    /// The native snapshot of a resolved theme, in the markdown-v2 profile.
    ///
    /// A theme that was never saved (revision 0) is admitted as a working
    /// value. Font families the native font vocabulary doesn't name fall
    /// back to their generic family, with a `fontFallback` diagnostic.
    public static func snapshot(_ theme: ResolvedTheme) throws -> SemanticStyleSnapshot {
        let resolved = try documentTheme(theme)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try SemanticStyleSnapshot(
            encodedTheme: encoder.encode(resolved), purpose: theme.revision >= 1 ? .saved : .working)
    }

    /// The resolved wire value of a theme, before admission.
    public static func documentTheme(_ theme: ResolvedTheme) throws -> SemanticStyleContract.ResolvedDocumentTheme {
        var diagnostics: [Contract.ThemeProjectionDiagnostic] = theme.diagnostics.compactMap { note in
            guard let role = Contract.DocumentStyleRole(rawValue: note.role.rawValue),
                  let issue = Contract.ThemeProjectionIssue(rawValue: note.issue.rawValue) else { return nil }
            return .init(issue, role: role, mode: note.mode == .light ? .light : .dark, detail: note.detail)
        }
        let profile = Contract.ThemeRoleProfile.markdownV2
        let light = try mode(theme.light, profile: profile, diagnostics: &diagnostics)
        let dark = try mode(theme.dark, profile: profile, diagnostics: &diagnostics)
        return .init(
            identity: .init(id: theme.id, revision: theme.revision, name: theme.name),
            profile: profile, light: light, dark: dark, diagnostics: Array(diagnostics.prefix(256)))
    }

    private static func mode(_ mode: ResolvedThemeMode, profile: Contract.ThemeRoleProfile,
                             diagnostics: inout [Contract.ThemeProjectionDiagnostic]) throws
        -> Contract.ResolvedThemeMode {
        let target: Contract.ResolvedThemeColorMode = mode.mode == .light ? .light : .dark
        guard let leading = Contract.ResolvedLeading(ratio: mode.leading) else {
            throw DocumentStylesBridgeError.unrepresentable("leading")
        }
        let layout = Contract.ResolvedReadingLayout(
            leading: leading, measure: try length(mode.measure, "measure"),
            paragraphSpacing: try length(mode.paragraphSpacing, "paragraph spacing"))
        var styles: [Contract.ResolvedSemanticStyle] = []
        for role in profile.roles {
            guard role.isEditableInCurrentProfile,
                  let source = DocumentStyleRole(rawValue: role.rawValue) else {
                // Reserved slots stay empty: the native renderer has no
                // projection for them yet (images, for instance).
                styles.append(.init(role: role))
                continue
            }
            styles.append(try style(mode.style(for: source), role: role, mode: target, diagnostics: &diagnostics))
        }
        return .init(
            mode: target, paper: color(mode.paper), ink: color(mode.ink), accent: color(mode.accent),
            muted: color(mode.muted), rule: color(mode.rule), code: color(mode.code), layout: layout,
            styles: styles)
    }

    private static func style(_ style: ResolvedRoleStyle, role: Contract.DocumentStyleRole,
                              mode: Contract.ResolvedThemeColorMode,
                              diagnostics: inout [Contract.ThemeProjectionDiagnostic]) throws
        -> Contract.ResolvedSemanticStyle {
        let allowed = role.properties
        func keep(_ property: Contract.DocumentStyleProperty) -> Bool { allowed.contains(property) }
        func spacing(_ value: ThemeLength?, _ property: Contract.DocumentStyleProperty) throws
            -> Contract.ResolvedLength? {
            guard keep(property), let value else { return nil }
            return try length(value, "\(role.rawValue) \(property.rawValue)")
        }

        var font: Contract.ResolvedThemeFont?
        if keep(.font), let value = style.font {
            font = nativeFont(value)
            if font == nil {
                font = generic(value.generic)
                diagnostics.append(.init(
                    .fontFallback, role: role, mode: mode,
                    detail: "\(value.family) isn’t in the native font vocabulary; \(value.generic.rawValue) is used."))
            }
        }
        var size: Contract.ResolvedLength?
        if keep(.size), let value = style.size { size = try length(value, "\(role.rawValue) size") }

        let text = Contract.SemanticTextOverrides(
            weight: keep(.weight) ? style.text.weight.flatMap { .init(rawValue: $0.rawValue) } : nil,
            slant: keep(.slant) ? style.text.slant.flatMap { .init(rawValue: $0.rawValue) } : nil,
            // The native vocabulary has no line-through decoration: the
            // strikethrough role draws its line by itself.
            decoration: keep(.decoration) ? style.text.decoration.flatMap { .init(rawValue: $0.rawValue) } : nil)

        let source = style.layout
        var leading: Contract.ResolvedLeading?
        if keep(.leading), let ratio = source.leading {
            guard let value = Contract.ResolvedLeading(ratio: ratio) else {
                throw DocumentStylesBridgeError.unrepresentable("\(role.rawValue) leading")
            }
            leading = value
        }
        let layout = Contract.ResolvedRoleLayout(
            leading: leading,
            alignment: keep(.alignment) ? source.alignment.flatMap { .init(rawValue: $0.rawValue) } : nil,
            firstLineIndent: try spacing(source.firstLineIndent, .firstLineIndent),
            before: try spacing(source.before, .before),
            after: try spacing(source.after, .after),
            indent: try spacing(source.indent, .indent),
            itemSpacing: try spacing(source.itemSpacing, .itemSpacing),
            markerPosition: keep(.markerPosition) ? source.markerPosition.flatMap { .init(rawValue: $0.rawValue) } : nil,
            measure: role == .table ? try spacing(source.measure, .measure) : nil)

        var surface: Contract.ResolvedThemeSurface?
        if keep(.surface) {
            switch style.surface {
            case .solid(let fill)?: surface = .solid(color(fill))
            case .linear(let a, let b, let degrees)?: surface = .linearTwoStop(color(a), color(b), degrees: degrees)
            case nil: break
            }
        }
        return .init(
            role: role, font: font, foreground: keep(.foreground) ? style.foreground.map(color) : nil, size: size,
            surface: surface, text: text, layout: layout,
            marker: keep(.markerKind) ? style.marker.flatMap { .init(rawValue: $0.rawValue) } : nil)
    }

    /// The native family of a theme font, if the vocabulary names it.
    static func nativeFont(_ font: ResolvedFont) -> SemanticStyleContract.ResolvedThemeFont? {
        if font.isSystem { return .systemSans }
        let named: [(String, Contract.ResolvedThemeFont)] = [
            ("Georgia", .georgia), ("Helvetica Neue", .helveticaNeue), ("Menlo", .menlo),
            ("Avenir Next", .avenirNext), ("Times New Roman", .timesNewRoman), ("Arial", .arial),
        ]
        return named.first { $0.0.caseInsensitiveCompare(font.family) == .orderedSame }?.1
    }

    private static func generic(_ family: GenericFontFamily) -> Contract.ResolvedThemeFont {
        switch family {
        case .serif: .serif
        case .sansSerif: .sansSerif
        case .monospace: .monospace
        }
    }

    private static func color(_ value: ThemeColorValue) -> Contract.ResolvedThemeColor {
        // Both sides hold 24-bit RGB; the hex text always parses.
        Contract.ResolvedThemeColor(hex: value.hex)!
    }

    private static func length(_ value: ThemeLength, _ what: String) throws -> Contract.ResolvedLength {
        guard let length = Contract.ResolvedLength(value: value.value, unit: value.unit == .rem ? .rem : .px) else {
            throw DocumentStylesBridgeError.unrepresentable(what)
        }
        return length
    }
}

/// Why a resolved theme has no native snapshot.
public enum DocumentStylesBridgeError: Error, Equatable, Sendable {
    /// A value lies outside what the native renderer admits.
    case unrepresentable(String)
}
