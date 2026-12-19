// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftUI
import SwiftUIMDCore

/// Scope styling independent of the tokenizer and Markdown document.
public struct NativeCodeScopeStyle: Equatable {
    public var color: Color?
    public var bold: Bool
    public var italic: Bool

    public init(color: Color? = nil, bold: Bool = false, italic: Bool = false) {
        self.color = color
        self.bold = bold
        self.italic = italic
    }
}

/// Explicit syntax palette. The host's document style remains responsible
/// for code font, spacing and wrapping. These two starter palettes are not
/// yet the full NR09 semantic Document Style projection.
public struct NativeCodeTheme: Equatable {
    public var foreground: Color
    public var background: Color
    public var scopes: [String: NativeCodeScopeStyle]

    public init(foreground: Color, background: Color, scopes: [String: NativeCodeScopeStyle]) {
        self.foreground = foreground
        self.background = background
        self.scopes = scopes
    }

    /// Most specific innermost scope, then dot ancestors, then outer scopes.
    public func style(for scopes: [String]) -> NativeCodeScopeStyle? {
        for scope in scopes.reversed() {
            var candidate = scope[...]
            while !candidate.isEmpty {
                if let result = self.scopes[String(candidate)] { return result }
                guard let dot = candidate.lastIndex(of: ".") else { break }
                candidate = candidate[..<dot]
            }
        }
        return nil
    }

    private static func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color {
        Color(red: r / 255, green: g / 255, blue: b / 255)
    }

    public static var light: Self {
        .init(foreground: rgb(31, 35, 40), background: rgb(246, 248, 250), scopes: [
            "keyword": .init(color: rgb(164, 14, 52)),
            "built_in": .init(color: rgb(97, 53, 150)),
            "type": .init(color: rgb(97, 53, 150)),
            "title": .init(color: rgb(97, 53, 150)),
            "string": .init(color: rgb(10, 48, 105)),
            "number": .init(color: rgb(5, 80, 174)),
            "literal": .init(color: rgb(5, 80, 174)),
            "comment": .init(color: rgb(87, 96, 106), italic: true),
            "meta": .init(color: rgb(149, 56, 0)),
            "attr": .init(color: rgb(5, 80, 174)),
            "variable.language": .init(color: rgb(164, 14, 52)),
            "strong": .init(bold: true),
            "emphasis": .init(italic: true),
        ])
    }

    public static var dark: Self {
        .init(foreground: rgb(230, 237, 243), background: rgb(22, 27, 34), scopes: [
            "keyword": .init(color: rgb(255, 123, 114)),
            "built_in": .init(color: rgb(210, 168, 255)),
            "type": .init(color: rgb(210, 168, 255)),
            "title": .init(color: rgb(210, 168, 255)),
            "string": .init(color: rgb(165, 214, 255)),
            "number": .init(color: rgb(121, 192, 255)),
            "literal": .init(color: rgb(121, 192, 255)),
            "comment": .init(color: rgb(150, 160, 170), italic: true),
            "meta": .init(color: rgb(255, 166, 87)),
            "attr": .init(color: rgb(121, 192, 255)),
            "variable.language": .init(color: rgb(255, 123, 114)),
            "strong": .init(bold: true),
            "emphasis": .init(italic: true),
        ])
    }
}

/// Opt-in dependency injection. Retain the provider instance across updates.
public struct NativeCodeHighlightOptions {
    public let provider: any CodeHighlightProvider
    public let light: NativeCodeTheme
    public let dark: NativeCodeTheme

    public init(provider: any CodeHighlightProvider,
                light: NativeCodeTheme = .light, dark: NativeCodeTheme = .dark) {
        self.provider = provider
        self.light = light
        self.dark = dark
    }
}
