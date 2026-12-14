// SPDX-License-Identifier: Apache-2.0
import Foundation

/// 0.2.0 (P0-7): a portable syntax token palette that travels with a style,
/// for example the code colours of a host's document theme in one colour
/// mode. Scopes are the producer's scope names (`keyword`, `string`,
/// `comment`, …); lookup tries the innermost scope, then its dot ancestors,
/// then outer scopes. It colours tokens only: the code font, default ink and
/// surface stay with the semantic style.
public struct CodeTokenPalette: Hashable, Sendable, Codable {
    public struct Style: Hashable, Sendable, Codable {
        public var color: SemanticStyleContract.ResolvedThemeColor?
        public var bold: Bool
        public var italic: Bool

        public init(color: SemanticStyleContract.ResolvedThemeColor? = nil, bold: Bool = false,
                    italic: Bool = false) {
            self.color = color
            self.bold = bold
            self.italic = italic
        }
    }

    public var scopes: [String: Style]

    public init(scopes: [String: Style]) {
        self.scopes = scopes
    }
}
