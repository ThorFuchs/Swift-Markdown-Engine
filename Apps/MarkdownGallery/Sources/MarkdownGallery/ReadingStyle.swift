// SPDX-License-Identifier: Apache-2.0
import DocumentStyles
import SwiftUI
import SwiftUIMD
import SwiftUIMDCore
import SwiftUIMDDiagrams
import SwiftUIMDDocumentStyles
import SwiftUIMDHighlight
import SwiftUIMDMath

/// A theme of Swift-Style-Engine with everything that `MarkdownView` needs to draw in it.
@MainActor
struct ReadingStyle: Identifiable {
    let name: String
    /// Nil when the theme can't be resolved. The view then draws in the engine's own style.
    let snapshot: SemanticStyleSnapshot?
    /// The engines for formulas, diagrams and the colours of code.
    let engines: MarkdownEngineCatalog
    let lightCode: NativeCodeTheme
    let darkCode: NativeCodeTheme
    private let lightPaper: Color
    private let darkPaper: Color

    nonisolated var id: String { name }

    func paper(for scheme: ColorScheme) -> Color { scheme == .dark ? darkPaper : lightPaper }

    static let all: [ReadingStyle] = (BuiltinThemes.readerPresets + BuiltinThemes.all).map { ReadingStyle($0) }
    static let standard = all[0]

    static func named(_ name: String) -> ReadingStyle { all.first { $0.name == name } ?? standard }

    private init(_ theme: StyleTheme) {
        name = theme.name
        let resolved = try? ResolvedTheme(theme)
        snapshot = resolved.flatMap { try? DocumentStylesBridge.snapshot($0) }
        engines = Self.engines(for: resolved)
        lightCode = Self.code(resolved, .light)
        darkCode = Self.code(resolved, .dark)
        lightPaper = resolved.flatMap { Color(hex: $0.mode(.light).paper.hex) } ?? .white
        darkPaper = resolved.flatMap { Color(hex: $0.mode(.dark).paper.hex) } ?? .black
    }

    private static func engines(for theme: ResolvedTheme?) -> MarkdownEngineCatalog {
        let diagrams = theme.map { MarkdownArtworkEngineRegistration.diagrams(style: DiagramDocumentStyle($0)) }
        do {
            return try MarkdownEngineCatalog()
                .adding(MarkdownArtworkEngineRegistration.swiftMathEngine)
                .adding(diagrams ?? .diagrams)
                .adding(MarkdownAnnotationEngineRegistration.swiftHighlight)
        } catch {
            // Only two engines for the same kind fail, which is a mistake in this function.
            preconditionFailure("The engines exclude each other: \(error)")
        }
    }

    private static func code(_ theme: ResolvedTheme?, _ mode: RichArtifactAppearance) -> NativeCodeTheme {
        let base: NativeCodeTheme = mode == .light ? .light : .dark
        guard let theme, let palette = CodeTokenPalette(theme, mode: mode) else { return base }
        return NativeCodeTheme(palette: palette, base: base)
    }
}

extension Color {
    /// A colour such as `#FAF7F0`.
    init?(hex: String) {
        guard hex.count == 7, hex.hasPrefix("#"), let value = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        self.init(
            .sRGB, red: Double(value >> 16 & 255) / 255, green: Double(value >> 8 & 255) / 255,
            blue: Double(value & 255) / 255)
    }
}
