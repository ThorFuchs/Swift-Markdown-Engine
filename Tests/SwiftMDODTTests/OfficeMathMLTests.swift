// SPDX-License-Identifier: Apache-2.0
import Testing

@testable import SwiftMDODT

/// What LibreOffice needs beside valid MathML. Each case showed `¿`, or lost
/// a sign, in LibreOffice 24.2 before.
@Suite struct OfficeMathMLTests {
    static let blank = "<mtext></mtext>"
    static let equals = "<mo form=\"infix\">=</mo>"
    static func fixed(_ sign: String) -> String { "<mo form=\"prefix\" stretchy=\"false\" fence=\"true\">\(sign)</mo>" }
    static func growing(_ sign: String) -> String { "<mo fence=\"true\" stretchy=\"true\">\(sign)</mo>" }

    @Test func operatorsGetTheOperandTheyLack() {
        // A line of aligned, whose left side stands in another cell.
        #expect(
            OfficeMathML.complete("<mtd><mrow></mrow><mspace width=\"1em\"></mspace>\(Self.equals)<mi>c</mi></mtd>")
                == "<mtd><mrow></mrow><mspace width=\"1em\"></mspace>\(Self.blank)\(Self.equals)<mi>c</mi></mtd>")
        // x^+, which a provider calls a prefix, and \int_0^1 alone.
        let plus = "<mo form=\"prefix\">+</mo>"
        #expect(
            OfficeMathML.complete("<msup><mi>x</mi>\(plus)</msup>")
                == "<msup><mi>x</mi><mrow>\(Self.blank)\(plus)\(Self.blank)</mrow></msup>")
        let integral = "<msub><mo largeop=\"true\">∫</mo><mn>0</mn></msub>"
        #expect(OfficeMathML.complete("<mrow>\(integral)</mrow>") == "<mrow>\(integral)\(Self.blank)</mrow>")
        #expect(OfficeMathML.complete("<mrow><mi>a</mi>\(Self.equals)</mrow>").hasSuffix("\(Self.equals)\(Self.blank)</mrow>"))
    }

    @Test(arguments: [
        "<mrow><mi>a</mi><mo form=\"infix\">=</mo><mo form=\"prefix\">-</mo><mi>b</mi></mrow>",
        "<msup><mi>f</mi><mo>′</mo></msup>",
        "<mrow><mo fence=\"true\" stretchy=\"true\">(</mo><mi>a</mi><mo fence=\"true\" stretchy=\"true\">)</mo></mrow>",
        "<mfrac a='1 > 0'><mi>a</mi><mi>&#x3B1; &amp;</mi></mfrac>",
    ])
    func completeMarkupStaysAsItIs(markup: String) {
        #expect(OfficeMathML.complete(markup) == markup)
    }

    @Test func bracketsStandInPairs() {
        // cases has a left brace only.
        let cases = OfficeMathML.complete("<mrow>\(Self.growing("{"))<mtable></mtable></mrow>")
        #expect(cases.hasSuffix("<mtable></mtable><mo fence=\"true\" stretchy=\"true\" form=\"postfix\"></mo></mrow>"))
        // \bigl( … \bigr) in a longer row.
        let pair = Self.growing("(") + "<mi>x</mi>" + Self.growing(")")
        #expect(
            OfficeMathML.complete("<mrow><mi>f</mi>\(pair)<mi>y</mi></mrow>")
                == "<mrow><mi>f</mi><mrow>\(pair)</mrow><mi>y</mi></mrow>")
        // [0,1) and |x| have no pair LibreOffice knows.
        #expect(
            OfficeMathML.complete("<mrow>\(Self.fixed("["))<mn>0</mn>\(Self.fixed(")"))</mrow>")
                == "<mrow><mtext>[</mtext><mn>0</mn><mtext>)</mtext></mrow>")
        let bar = "<mo form=\"prefix\" stretchy=\"false\">∣</mo>"
        #expect(OfficeMathML.complete("<mrow>\(bar)<mi>x</mi>\(bar)</mrow>") == "<mrow><mtext>|</mtext><mi>x</mi><mtext>|</mtext></mrow>")
    }

    @Test func accentsStaySigns() {
        #expect(
            OfficeMathML.complete("<mover accent=\"true\"><mi>x</mi><mo stretchy=\"false\">^</mo></mover>")
                == "<mrow><mover><mi>x</mi><mtext>^</mtext></mover></mrow>")
        // The arrow is a combining character, one `Character` with the `>` before it.
        #expect(
            OfficeMathML.complete("<mover accent=\"true\"><mi>v</mi><mo>\u{20D7}</mo></mover>")
                == "<mrow><mover><mi>v</mi><mtext>→</mtext></mover></mrow>")
    }

    @Test func lettersOfAWordAreJoined() {
        #expect(
            OfficeMathML.complete("<mrow><mtext a=\"1\">i</mtext><mtext a=\"1\">f</mtext><mtext>x</mtext></mrow>")
                == "<mrow><mtext a=\"1\">if</mtext><mtext>x</mtext></mrow>")
    }

    @Test(arguments: ["", "x", "<mi>", "<mi>x</mo>", "<mi>x</mi><mi>y</mi>", "<mrow><!-- a --></mrow>", "<mi a=\"></mi>"])
    func otherMarkupIsLeftAlone(markup: String) {
        #expect(OfficeMathML.complete(markup) == markup)
    }

    @Test func depthIsBounded() {
        let deep = String(repeating: "<mrow>", count: 100_000) + String(repeating: "</mrow>", count: 100_000)
        #expect(OfficeMathML.complete(deep) == deep)
    }
}
