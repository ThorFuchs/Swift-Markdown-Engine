// SPDX-License-Identifier: Apache-2.0
import SwiftMD
import SwiftUIMDCore

#if Highlighting
import SwiftHighlight
#endif

/// Finds the words of code in exported documents with Swift-Highlight.
///
/// Pass ``tokenizer`` as `CompilationRequest.codeTokenizer`. Without the
/// package trait `Highlighting` it marks nothing.
public enum SwiftHighlightTokenizer {
    /// Code longer than this many UTF-16 units stays without marks.
    public static let maximumLength = 256 * 1024

    /// Marks code whose fence names a language that Swift-Highlight knows. It never guesses a language.
    public static let tokenizer: CodeTokenizer = { code, language in
        #if Highlighting
        // An info string may continue after the language, such as `swift title="A"`.
        guard let name = language?.split(whereSeparator: \.isWhitespace).first.map(String.init),
            Highlighter.shared.hasLanguage(named: name)
        else { return nil }
        let result = Highlighter.shared.highlight(
            code, as: name, budget: HighlightBudget(maximumUTF16Length: maximumLength))
        guard !result.illegal, !result.tokens.isEmpty else { return nil }
        // Token ranges are UTF-16 offsets.
        let units = Array(code.utf16)
        var runs: [CodeRun] = []
        var position = 0
        func append(to end: Int, _ kind: CodeRun.Kind?) {
            if end > position { runs.append(CodeRun(String(decoding: units[position..<end], as: UTF16.self), kind)) }
            position = max(position, end)
        }
        for token in result.tokens {
            let end = token.range.location + token.range.length
            guard token.range.location >= position, end <= units.count else { return nil }
            append(to: token.range.location, nil)
            append(to: end, CodeWordScopes.word(for: token.scopes).flatMap(CodeRun.Kind.init))
        }
        append(to: units.count, nil)
        return runs
        #else
        return nil
        #endif
    }
}
