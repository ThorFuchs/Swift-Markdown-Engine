// SPDX-License-Identifier: Apache-2.0

/// A deterministic, line-oriented description of a snapshot: what every path
/// agreed the source means. Tests compare traces instead of screen geometry.
public enum SemanticTrace {
    /// What to include beyond the meaning itself.
    public struct Detail: OptionSet, Sendable, Hashable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        /// Original byte ranges. Differ between LF, CRLF and BOM variants.
        public static let spans = Self(rawValue: 1 << 0)
        /// Block identities and revisions. Differ between histories.
        public static let identities = Self(rawValue: 1 << 1)
        /// Source digest and encoding facts.
        public static let source = Self(rawValue: 1 << 2)
        /// Everything.
        public static let all: Self = [.spans, .identities, .source]
    }

    /// The trace of a snapshot.
    public static func render(_ snapshot: DocumentSnapshot, detail: Detail = .all) -> String {
        var lines = ["swift-markdown-engine trace 1", "profile \(snapshot.profileIdentity)"]
        lines.append("options \(snapshot.options.identity)")
        if detail.contains(.source) {
            let source = snapshot.source
            lines.append(
                "source sha256=\(source.sha256) bytes=\(source.bytes.count) bom=\(source.hasByteOrderMark) "
                    + "endings=\(source.lineEndings.rawValue)")
        }
        if detail.contains(.identities) { lines.append("revision \(snapshot.revision.number)") }
        if snapshot.isProvisional { lines.append("provisional") }
        if let frontMatter = snapshot.frontMatter {
            var line = "front-matter"
            if detail.contains(.spans) { line += " span=\(frontMatter.span.lowerBound)..\(frontMatter.span.upperBound)" }
            line += " fields=" + frontMatter.fields.map(\.key).joined(separator: ",")
            lines.append(line)
        }
        var start = 0
        for block in snapshot.blocks {
            let occurrences = snapshot.occurrences[start..<(start + block.occurrenceCount)]
            start += block.occurrenceCount
            var line = "block \(block.index) \(block.kind.rawValue)"
            if detail.contains(.identities) { line += " id=\(block.id)" }
            if detail.contains(.spans) { line += " span=\(block.span.lowerBound)..\(block.span.upperBound)" }
            line += " lines=\(block.lineCount) digest=\(block.contentDigest.prefix(16))"
            lines.append(line)
            for occurrence in occurrences {
                var entry = "  occ \(block.index).\(occurrence.id.ordinal) \(occurrence.kind.name)"
                switch occurrence.kind {
                case .heading(let level, _): entry += " level=\(level)"
                case .footnoteReference(let number): entry += " number=\(number)"
                default: break
                }
                if detail.contains(.spans) {
                    if let span = occurrence.span {
                        entry += " span=\(span.lowerBound)..\(span.upperBound)/\(occurrence.precision.rawValue)"
                    } else {
                        entry += " span=none"
                    }
                }
                entry += " payload=\(quote(occurrence.payload))"
                lines.append(entry)
            }
        }
        for footnote in snapshot.semantic.footnotes {
            lines.append("footnote \(footnote.number) label=\(quote(footnote.label)) blocks=\(footnote.blocks.count)")
        }
        for heading in snapshot.semantic.headings {
            lines.append("heading \(heading.level) anchor=\(quote(heading.anchor))")
        }
        if snapshot.diagnostics.isEmpty {
            lines.append("diagnostics none")
        } else {
            for diagnostic in snapshot.diagnostics {
                var line = "diagnostic \(diagnostic.severity.rawValue) \(diagnostic.code)"
                if detail.contains(.spans), let span = diagnostic.span {
                    line += " span=\(span.lowerBound)..\(span.upperBound)"
                }
                lines.append(line)
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// A JSON-safe quoted string with control characters escaped.
    public static func quote(_ text: String) -> String {
        var result = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": result += "\\\""
            case "\\": result += "\\\\"
            case "\n": result += "\\n"
            case "\r": result += "\\r"
            case "\t": result += "\\t"
            default:
                if scalar.value < 0x20 {
                    let hex = String(scalar.value, radix: 16)
                    result += "\\u" + String(repeating: "0", count: 4 - hex.count) + hex
                } else {
                    result.unicodeScalars.append(scalar)
                }
            }
        }
        return result + "\""
    }
}
