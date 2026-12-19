// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Presentation metadata only. No generated Markdown/source occurrence.
package enum SemanticMarkerLabel: Equatable, Sendable {
    case bullet(SemanticStyleContract.StyleMarkerKind)
    case counter(String, usedDecimalFallback: Bool)
}

/// Counter formatting for structural ordinals only. Bounded by Int
/// digit count or Roman range; no abs(Int.min), locale, or source scan.
package enum SemanticMarkerFormatter {
    private typealias Kind = SemanticStyleContract.StyleMarkerKind

    package static func label(_ marker: ListDisplayMarker,
        kind: SemanticStyleContract.StyleMarkerKind) -> SemanticMarkerLabel? {
        switch marker {
        case .bullet:
            guard kind.isAllowed(for: .unorderedMarker) else { return nil }
            return .bullet(kind)
        case .ordered(let number, let delimiter):
            guard kind.isAllowed(for: .orderedMarker) else { return nil }
            let text: String
            var fallback = false
            switch kind {
            case .decimal:
                text = String(number)
            case .decimalLeadingZero:
                if (0...9).contains(number) { text = "0" + String(number) }
                else if (-9 ... -1).contains(number) { text = "-0" + String(-number) }
                else { text = String(number) }
            case .lowerAlpha, .upperAlpha:
                if number > 0 {
                    text = alpha(number, uppercase: kind == .upperAlpha)
                } else {
                    text = String(number)
                    fallback = true
                }
            case .lowerRoman, .upperRoman:
                if (1...3999).contains(number) {
                    let upper = roman(number)
                    text = kind == .upperRoman ? upper : upper.lowercased()
                } else {
                    text = String(number)
                    fallback = true
                }
            case .disc, .circle, .square:
                return nil
            }
            return .counter(text + (delimiter == .period ? "." : ")"), usedDecimalFallback: fallback)
        }
    }

    private static func alpha(_ ordinal: Int, uppercase: Bool) -> String {
        var n = ordinal
        let alphabet = Array((uppercase ? "ABCDEFGHIJKLMNOPQRSTUVWXYZ" : "abcdefghijklmnopqrstuvwxyz").utf8)
        var bytes: [UInt8] = []
        while n > 0 {
            n -= 1
            bytes.append(alphabet[n % 26])
            n /= 26
        }
        return String(decoding: bytes.reversed(), as: UTF8.self)
    }

    private static func roman(_ ordinal: Int) -> String {
        let pairs: [(Int, String)] = [(1000,"M"), (900,"CM"), (500,"D"), (400,"CD"),
            (100,"C"), (90,"XC"), (50,"L"), (40,"XL"), (10,"X"), (9,"IX"),
            (5,"V"), (4,"IV"), (1,"I")]
        var n = ordinal
        var text = ""
        for (value, symbol) in pairs {
            while n >= value {
                text += symbol
                n -= value
            }
        }
        return text
    }
}
