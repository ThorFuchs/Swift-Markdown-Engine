// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Corrects SVG that browsers draw but the EPUB rules refuse, without changing the picture.
///
/// - An `id` that an earlier element has is removed. References mean the first element anyway. PlantUML
///   repeats the one of each message, Mermaid those of some nested parts.
/// - A `p` inside a `span`, as in Mermaid's labels, becomes a `bdi`, which may stand there. The drawing's
///   styles for `p` go with it.
enum EPUBDrawing {
    private typealias Edit = (range: Range<Int>, text: String)

    /// The drawing, or the same bytes if nothing is wrong or the markup cannot be read.
    static func conforming(_ data: Data) -> Data {
        let bytes = [UInt8](data)
        guard let tags = Tag.all(in: bytes) else { return data }
        let edits = repeatedIdentifiers(tags, in: bytes) + paragraphs(tags, in: bytes)
        guard !edits.isEmpty else { return data }
        var result: [UInt8] = []
        result.reserveCapacity(bytes.count + 1024)
        var position = 0
        // Insertions at one place keep their order.
        for (_, edit) in edits.enumerated().sorted(by: {
            ($0.element.range.lowerBound, $0.offset) < ($1.element.range.lowerBound, $1.offset)
        }) {
            result += bytes[position..<edit.range.lowerBound]
            result += edit.text.utf8
            position = edit.range.upperBound
        }
        return Data(result + bytes[position...])
    }

    // MARK: Corrections

    private static func repeatedIdentifiers(_ tags: [Tag], in bytes: [UInt8]) -> [Edit] {
        let styles = styleSheets(tags).map { bytes[$0] }
        var seen: Set<ArraySlice<UInt8>> = []
        return tags.compactMap { tag in
            guard let id = tag.attribute("id") else { return nil }
            let value = bytes[id.value]
            guard !seen.insert(value).inserted else { return nil }
            // A style rule reaches every element with the id, so it stays where one names it.
            let selector = [UInt8(ascii: "#")] + value
            return styles.contains { $0.firstRange(of: selector) != nil } ? nil : (id.range, "")
        }
    }

    private static let className = "epub-paragraph"
    /// The HTML elements in a label that may hold text but no paragraphs.
    private static let phrasing: Set<String> = [
        "span", "b", "strong", "i", "em", "u", "s", "small", "sub", "sup", "code",
    ]

    private static func paragraphs(_ tags: [Tag], in bytes: [UInt8]) -> [Edit] {
        var open: [String] = []
        var found: [Tag] = []
        var isRefused = false
        for tag in tags {
            if tag.kind == .end { open.removeLast() }
            if tag.name == "p", let label = open.lastIndex(of: "foreignObject") {
                found.append(tag)
                if open[label...].contains(where: phrasing.contains) { isRefused = true }
            }
            if tag.kind == .start { open.append(tag.name) }
        }
        guard isRefused, let root = tags.first else { return [] }

        // What browsers give a `p`, before the drawing's own rules.
        var edits: [Edit] = [
            (root.range.upperBound..<root.range.upperBound, "<style>.\(className){display:block;margin:1em 0;}</style>")
        ]
        for tag in found {
            // `bdi` would guess the direction of the text, `p` does not.
            let direction = tag.kind == .end || tag.attribute("dir") != nil ? "" : " dir=\"ltr\""
            if let list = tag.attribute("class") {
                edits.append((tag.nameRange, "bdi" + direction))
                edits.append((list.value.lowerBound..<list.value.lowerBound, className + " "))
            } else {
                edits.append((tag.nameRange, "bdi" + direction + (tag.kind == .end ? "" : " class=\"\(className)\"")))
            }
        }
        for sheet in styleSheets(tags) {
            edits += paragraphSelectors(in: bytes, sheet).map { ($0, "." + className) }
        }
        return edits
    }

    /// The content of the `style` elements.
    private static func styleSheets(_ tags: [Tag]) -> [Range<Int>] {
        zip(tags, tags.dropFirst()).compactMap { start, end in
            start.name == "style" && start.kind == .start && end.kind == .end
                ? start.range.upperBound..<end.range.lowerBound : nil
        }
    }

    /// Where the selectors of a style sheet name the element `p`.
    private static func paragraphSelectors(in bytes: [UInt8], _ sheet: Range<Int>) -> [Range<Int>] {
        // A `;` ends an entity such as `&gt;`.
        let before = Set(" \n\r\t,>+~(;{}".utf8)
        let after = Set(" \n\r\t,>+~.:[{&)".utf8)
        var result: [Range<Int>] = []
        var candidates: [Range<Int>] = []
        for index in sheet {
            switch bytes[index] {
            case UInt8(ascii: "{"):
                // The text up to here was a selector.
                result += candidates
                candidates = []
            case UInt8(ascii: "}"):
                candidates = []
            case UInt8(ascii: "p"):
                if index == sheet.lowerBound || before.contains(bytes[index - 1]), after.contains(bytes[index + 1]) {
                    candidates.append(index..<index + 1)
                }
            default: break
            }
        }
        return result
    }
}

/// A tag of an XML document and where it stands.
private struct Tag {
    enum Kind { case start, end, empty }
    struct Attribute {
        let name: String
        /// The attribute with the space before it.
        let range: Range<Int>
        /// The value without quotes.
        let value: Range<Int>
    }

    let kind: Kind
    let name: String
    let range: Range<Int>
    let nameRange: Range<Int>
    let attributes: [Attribute]

    func attribute(_ name: String) -> Attribute? { attributes.first { $0.name == name } }

    /// Every tag in order, or nil unless they nest properly.
    static func all(in bytes: [UInt8]) -> [Tag]? {
        var tags: [Tag] = []
        var open: [String] = []
        var index = 0
        func end(of text: String, from start: Int) -> Int? {
            bytes[start...].firstRange(of: Array(text.utf8))?.upperBound
        }
        while let start = bytes[index...].firstIndex(of: UInt8(ascii: "<")) {
            let rest = bytes[start...]
            let skipped: Int?
            if rest.starts(with: "<!--".utf8) {
                skipped = end(of: "-->", from: start + 4)
            } else if rest.starts(with: "<![CDATA[".utf8) {
                skipped = end(of: "]]>", from: start)
            } else if rest.starts(with: "<?".utf8) {
                skipped = end(of: "?>", from: start)
            } else if rest.starts(with: "<!".utf8) {
                // A document type may hold declarations of its own; none of the engines writes one.
                skipped = end(of: ">", from: start)
                if let skipped, bytes[start..<skipped].contains(UInt8(ascii: "[")) { return nil }
            } else {
                guard let tag = Tag(in: bytes, at: start) else { return nil }
                if tag.kind == .end, open.popLast() != tag.name { return nil }
                if tag.kind == .start { open.append(tag.name) }
                tags.append(tag)
                skipped = tag.range.upperBound
            }
            guard let skipped else { return nil }
            index = skipped
        }
        return open.isEmpty && !tags.isEmpty ? tags : nil
    }

    private init?(in bytes: [UInt8], at start: Int) {
        let space = Set(" \n\r\t".utf8)
        let slash = UInt8(ascii: "/")
        let close = UInt8(ascii: ">")
        var index = start + 1
        let isEnd = index < bytes.count && bytes[index] == slash
        if isEnd { index += 1 }
        let nameStart = index
        while index < bytes.count, !space.contains(bytes[index]), bytes[index] != slash, bytes[index] != close { index += 1 }
        guard index > nameStart else { return nil }
        nameRange = nameStart..<index
        name = String(decoding: bytes[nameRange], as: UTF8.self)
        var attributes: [Attribute] = []
        while true {
            let gap = index
            while index < bytes.count, space.contains(bytes[index]) { index += 1 }
            guard index < bytes.count else { return nil }
            if bytes[index] == close {
                kind = isEnd ? .end : .start
                index += 1
                break
            }
            if bytes[index] == slash {
                guard !isEnd, index + 1 < bytes.count, bytes[index + 1] == close else { return nil }
                kind = .empty
                index += 2
                break
            }
            guard let equals = bytes[index...].firstIndex(of: UInt8(ascii: "=")) else { return nil }
            let key = String(decoding: bytes[index..<equals], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            index = equals + 1
            while index < bytes.count, space.contains(bytes[index]) { index += 1 }
            guard index < bytes.count, bytes[index] == UInt8(ascii: "\"") || bytes[index] == UInt8(ascii: "'"),
                let quote = bytes[(index + 1)...].firstIndex(of: bytes[index])
            else { return nil }
            attributes.append(Attribute(name: key, range: gap..<quote + 1, value: index + 1..<quote))
            index = quote + 1
        }
        self.attributes = attributes
        range = start..<index
    }
}
