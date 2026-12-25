// SPDX-License-Identifier: Apache-2.0

/// A part of a code block: words of one kind, or the text between them.
public struct CodeRun: Sendable, Hashable {
    /// The kinds of words a theme can style.
    public enum Kind: String, Sendable, Hashable, CaseIterable {
        /// A word of the language, such as `let` or `return`.
        case keyword
        /// Text in quotes.
        case string
        /// A number or fixed value, such as `42` or `true`.
        case number
        /// A comment.
        case comment
        /// The name of a function, type, tag or attribute.
        case name
    }

    /// The text, exactly as in the code.
    public var text: String
    /// The kind of the words, nil for everything else.
    public var kind: Kind?

    /// Creates a run.
    public init(_ text: String, _ kind: Kind? = nil) {
        self.text = text
        self.kind = kind
    }
}

/// Finds the words of a code block for writers that mark them.
///
/// The runs must join to exactly the code; a writer ignores any others.
/// Return nil to write the code without marks. `language` is the info string
/// of the fence, nil if it names none.
public typealias CodeTokenizer = @Sendable (_ code: String, _ language: String?) -> [CodeRun]?

extension CodeRun {
    /// The runs of a code block, with neighbors of one kind joined, or nil if nothing is marked.
    package static func runs(of code: String, language: String?, tokenizer: CodeTokenizer?) -> [CodeRun]? {
        guard let runs = tokenizer?(code, language), runs.contains(where: { $0.kind != nil && !$0.text.isEmpty }),
            runs.map(\.text).joined().utf8.elementsEqual(code.utf8)
        else { return nil }
        return runs.reduce(into: []) { result, run in
            if run.text.isEmpty { return }
            if let last = result.last, last.kind == run.kind {
                result[result.count - 1].text += run.text
            } else {
                result.append(run)
            }
        }
    }
}
