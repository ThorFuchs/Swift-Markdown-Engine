// SPDX-License-Identifier: Apache-2.0
import DocumentStyles
import SwiftUIMDCore

extension CodeTokenPalette {
    /// The colors of a theme's roles `code.keyword` to `code.name` in one mode, or nil if it sets none of them.
    ///
    /// Pass it to the native views with `NativeCodeTheme(palette:base:)` and `markdownCodeThemes(light:dark:)`.
    /// Exported documents color the same words. A weight from semibold on is bold.
    public init?(_ theme: ResolvedTheme, mode: RichArtifactAppearance) {
        let roles = theme.assignedProperties.filter { $0.key.isCodeToken && !$0.value.isEmpty }.keys
        guard !roles.isEmpty else { return nil }
        let values = theme.mode(mode == .light ? .light : .dark)
        var styles: [String: Style] = [:]
        for role in roles {
            guard let word = role.codeToken else { continue }
            let style = values.style(for: role)
            styles[word] = Style(
                color: style.foreground.flatMap { SemanticStyleContract.ResolvedThemeColor(hex: $0.hex) },
                bold: ![nil, .normal, .medium].contains(style.text.weight), italic: style.text.slant == .italic)
        }
        // A word without a role is plain. It must not take the color of a scope around it.
        self.init(scopes: CodeWordScopes.words.mapValues { $0.flatMap { styles[$0] } ?? Style() })
    }
}
