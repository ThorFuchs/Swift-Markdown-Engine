// SPDX-License-Identifier: Apache-2.0

/// XML 1.0 text helpers shared by the XML-based writers.
package enum XMLText {
    /// Whether every character is allowed in XML 1.0.
    package static func isValid(_ value: String) -> Bool {
        value.unicodeScalars.allSatisfy { scalar in
            switch scalar.value {
            case 0x9, 0xA, 0xD, 0x20...0xD7FF, 0xE000...0xFFFD, 0x10000...0x10FFFF: true
            default: false
            }
        }
    }

    /// Replaces characters XML cannot carry with U+FFFD and reports whether any were replaced.
    package static func sanitize(_ value: String) -> (text: String, replaced: Bool) {
        guard !isValid(value) else { return (value, false) }
        var scalars = String.UnicodeScalarView()
        for scalar in value.unicodeScalars {
            scalars.append(isValid(String(scalar)) ? scalar : "\u{FFFD}")
        }
        return (String(scalars), true)
    }

    /// Escapes `&`, `<`, `>`, `"` and `'` for element content and attribute values.
    ///
    /// The scan is by Unicode scalar: a combining mark after `<` forms one
    /// `Character` with it, but an XML parser still reads the `<`.
    package static func escape(_ value: String) -> String {
        var result = String.UnicodeScalarView()
        for scalar in value.unicodeScalars {
            switch scalar {
            case "&": result.append(contentsOf: "&amp;".unicodeScalars)
            case "<": result.append(contentsOf: "&lt;".unicodeScalars)
            case ">": result.append(contentsOf: "&gt;".unicodeScalars)
            case "\"": result.append(contentsOf: "&quot;".unicodeScalars)
            case "'": result.append(contentsOf: "&apos;".unicodeScalars)
            default: result.append(scalar)
            }
        }
        return String(result)
    }
}
