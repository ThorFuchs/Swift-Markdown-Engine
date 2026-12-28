// SPDX-License-Identifier: Apache-2.0
import Foundation

extension Reference {
    /// The entries for a search, best first.
    ///
    /// Every word has to occur in an entry: in its title, syntax, keywords or summary. Somebody who types marks,
    /// such as `**` or `[^`, finds the entries whose syntax contains them.
    public func search(_ text: String) -> [Entry] {
        let words = text.split(whereSeparator: \.isWhitespace).map { Self.fold(String($0)) }
        guard !words.isEmpty else { return entries }
        let ranked = entries.enumerated().compactMap { position, entry -> (rank: Int, position: Int, entry: Entry)? in
            var rank = 0
            for word in words {
                guard let found = Self.rank(of: word, in: entry) else { return nil }
                rank += found
            }
            return (rank, position, entry)
        }
        return ranked.sorted { ($0.rank, $0.position) < ($1.rank, $1.position) }.map(\.entry)
    }

    /// Smaller is better; nil when the entry lacks the word.
    private static func rank(of word: String, in entry: Entry) -> Int? {
        let title = fold(entry.title)
        if title.hasPrefix(word) || fold(entry.syntax) == word { return 0 }
        let keywords = entry.keywords.map(fold)
        if keywords.contains(word) { return 1 }
        if title.contains(word) { return 2 }
        if fold(entry.syntax).contains(word) { return 3 }
        if keywords.contains(where: { $0.contains(word) }) { return 4 }
        if fold(entry.summary).contains(word) { return 5 }
        return nil
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}
