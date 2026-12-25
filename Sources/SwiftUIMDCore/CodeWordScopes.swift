// SPDX-License-Identifier: Apache-2.0

/// Which words of code the scopes of a highlighter stand for, in the names of
/// the theme roles `code.keyword` to `code.name`. Native views and exported
/// documents share it, so both color the same words.
package enum CodeWordScopes {
    /// The word for each scope. A scope with a dot that is missing here
    /// follows its ancestor; nil keeps the text between words plain.
    package static let words: [String: String?] = [
        "keyword": "keyword", "variable.language": "keyword", "selector-pseudo": "keyword",
        "string": "string", "regexp": "string", "regex": "string", "char.escape": "string", "link": "string",
        "number": "number", "literal": "number", "symbol": "number",
        "comment": "comment", "quote": "comment", "doctag": "comment",
        "title": "name", "type": "name", "built_in": "name", "name": "name", "attr": "name", "attribute": "name",
        "meta": "name", "section": "name", "property": "name", "selector-tag": "name", "selector-class": "name",
        "selector-id": "name", "selector-attr": "name",
        // Code inside a string, and the prompt of a shell session.
        "subst": nil, "meta.prompt": nil,
    ]

    /// The word of a run: the innermost scope that has one decides.
    package static func word(for scopes: [String]) -> String? {
        for scope in scopes.reversed() {
            var candidate = scope[...]
            while true {
                if let word = words[String(candidate)] { return word }
                guard let dot = candidate.lastIndex(of: ".") else { break }
                candidate = candidate[..<dot]
            }
        }
        return nil
    }
}
