// SPDX-License-Identifier: Apache-2.0
import SwiftGFM
import SwiftUIMDCore
import Testing

private typealias Kind = SemanticStyleContract.StyleMarkerKind

@Test func nr09bMarkerLabelsConserveOrderedOrdinalDelimiterAndBoundedCounterFormats() throws {
    func expect(_ number: Int, _ kind: Kind, _ text: String,
                fallback: Bool = false, delimiter: MarkdownListDelimiter = .period) throws {
        let label = try #require(SemanticMarkerFormatter.label(
            .ordered(number: number, delimiter: delimiter), kind: kind))
        #expect(label == .counter(text, usedDecimalFallback: fallback))
    }
    try expect(7, .decimal, "7.", delimiter: .period)
    try expect(7, .decimal, "7)", delimiter: .parenthesis)
    try expect(7, .decimalLeadingZero, "07.")
    try expect(10, .decimalLeadingZero, "10.")
    try expect(0, .decimalLeadingZero, "00.")
    try expect(-1, .decimalLeadingZero, "-01.")
    try expect(1, .lowerAlpha, "a.")
    try expect(26, .lowerAlpha, "z.")
    try expect(27, .lowerAlpha, "aa.")
    try expect(52, .upperAlpha, "AZ.")
    try expect(703, .upperAlpha, "AAA.")
    try expect(9, .upperRoman, "IX.")
    try expect(944, .lowerRoman, "cmxliv.")
    try expect(3999, .upperRoman, "MMMCMXCIX.")
    try expect(4000, .upperRoman, "4000.", fallback: true)
    try expect(0, .lowerAlpha, "0.", fallback: true)
    try expect(-1, .lowerRoman, "-1.", fallback: true)
    try expect(Int.min, .decimalLeadingZero, String(Int.min) + ".")
    try expect(Int.max, .upperRoman, String(Int.max) + ".", fallback: true)
    #expect(SemanticMarkerFormatter.label(.ordered(number: 3, delimiter: .period), kind: .disc) == nil)
}


@Test func nr09bMarkerLabelsRetainBulletKindAndRefuseCrossKindRequests() throws {
    for kind in [Kind.disc, .circle, .square] {
        let label = try #require(SemanticMarkerFormatter.label(.bullet, kind: kind))
        #expect(label == .bullet(kind))
    }
    for kind in [Kind.decimal, .decimalLeadingZero, .lowerAlpha, .upperAlpha, .lowerRoman, .upperRoman] {
        #expect(SemanticMarkerFormatter.label(.bullet, kind: kind) == nil)
    }
}
