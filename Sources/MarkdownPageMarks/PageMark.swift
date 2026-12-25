// SPDX-License-Identifier: Apache-2.0

/// A comment that says on which pages the text after it stands.
package enum PageMark: Sendable, Hashable {
    /// What the pages are for.
    package enum Kind: String, Sendable, Hashable, CaseIterable {
        case landscape, index
    }

    case start(Kind)
    case end
    /// A comment that was meant as a mark, with its words.
    case unknown(String)

    /// Whether raw HTML consists of comments with at least one mark.
    package static func isMark(_ html: String) -> Bool { !marks(in: html).isEmpty }

    /// The marks in raw HTML, or none if there is anything but comments.
    package static func marks(in html: String) -> [PageMark] {
        guard html.utf8.starts(with: "<!--".utf8) || html.first?.isWhitespace ?? false else { return [] }
        var result: [PageMark] = []
        var rest = html[...].drop(while: \.isWhitespace)
        while !rest.isEmpty {
            guard rest.hasPrefix("<!--"), let end = rest.firstRange(of: "-->") else { return [] }
            let opening = rest.index(rest.startIndex, offsetBy: 4)
            guard opening <= end.lowerBound else { return [] }
            if let mark = PageMark(comment: rest[opening..<end.lowerBound]) { result.append(mark) }
            rest = rest[end.upperBound...].drop(while: \.isWhitespace)
        }
        return result
    }

    /// Reads the words of a comment. Comments about something else give nil, also page numbers such as `page: 12`.
    private init?(comment: Substring) {
        // Longer comments are text.
        guard comment.utf8.count <= 80 else { return nil }
        let words = comment.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
        let parts = words.split(separator: ":", maxSplits: 1).map { $0.split(separator: " ").joined(separator: " ") }
        if parts.count == 2, parts[0] == "page" {
            if let kind = Kind(rawValue: parts[1]) {
                self = .start(kind)
            } else if parts[1] == "end" {
                self = .end
            } else if parts[1].allSatisfy({ $0.isNumber || $0.isPunctuation || $0 == " " }), !parts[1].isEmpty {
                return nil
            } else {
                self = .unknown(words)
            }
            return
        }
        // `pgae: landscape`, `page landscape` or `page = index`.
        let loose = words.split(whereSeparator: { " :=".contains($0) }).map(String.init)
        guard loose.count == 2, Self.values.contains(loose[1]), loose[0] == "page" || Self.isNearly(loose[0], "page")
        else { return nil }
        self = .unknown(words)
    }

    private static let values = Kind.allCases.map(\.rawValue) + ["end"]

    /// Whether one letter is missing, too many, wrong or changed places with the next.
    private static func isNearly(_ word: String, _ other: String) -> Bool {
        let (a, b) = (Array(word), Array(other))
        guard abs(a.count - b.count) <= 1, let first = zip(a, b).enumerated().first(where: { $1.0 != $1.1 })?.offset
        else { return abs(a.count - b.count) == 1 }
        if a.count > b.count { return a[(first + 1)...] == b[first...] }
        if a.count < b.count { return a[first...] == b[(first + 1)...] }
        return a[(first + 1)...] == b[(first + 1)...]
            || first + 1 < a.count && a[first] == b[first + 1] && a[first + 1] == b[first]
                && a[(first + 2)...] == b[(first + 2)...]
    }
}
