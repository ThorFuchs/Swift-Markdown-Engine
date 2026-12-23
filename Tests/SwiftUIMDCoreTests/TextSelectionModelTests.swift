// SPDX-License-Identifier: Apache-2.0
import Foundation
@testable import SwiftUIMDCore
import Testing

private let revision = UUID()
private func id(_ path: Int...) -> PreparedNodeID { .init(revision: revision, path: path) }

/// Every character is 10 wide; every line 20 high, `width` characters long.
private func text(_ id: PreparedNodeID, _ string: String, y: Double, x: Double = 0, width: Int = 100,
                  flow: TextSelectionFlow = .init(), links: [SelectableText.Link] = []) -> SelectableText {
    var lines: [TextSelectionLine] = []
    var clusters: [TextSelectionCluster] = []
    var offset = 0
    func close() {
        lines.append(.init(minY: y + Double(lines.count) * 20, maxY: y + Double(lines.count) * 20 + 20, clusters: clusters))
        clusters = []
    }
    for character in string {
        let count = String(character).utf16.count
        if character.isNewline { close(); offset += count; continue }
        if clusters.count == width { close() }
        let left = x + Double(clusters.count) * 10
        clusters.append(.init(range: offset..<(offset + count), minX: left, maxX: left + 10))
        offset += count
    }
    close()
    return .init(id: id, text: string, flow: flow, links: links, lines: lines)
}

private func range(_ a: PreparedNodeID, _ from: Int, _ b: PreparedNodeID, _ to: Int) -> TextSelectionRange {
    .init(anchor: .init(id: a, offset: from), head: .init(id: b, offset: to))
}

@Suite struct TextSelectionModelTests {
    private let two = TextSelectionModel(texts: [
        text(id(0), "Hello world", y: 0, width: 6), text(id(1), "Next one", y: 60),
    ])

    @Test func pointsFindTheNearestGlyphEdge() throws {
        #expect(two.position(x: 12, y: 10) == .init(id: id(0), offset: 1))
        #expect(two.position(x: 18, y: 10) == .init(id: id(0), offset: 2))
        // Second line, beside it, above and below everything.
        #expect(two.position(x: 500, y: 30) == .init(id: id(0), offset: 11))
        #expect(two.position(x: 0, y: -50) == .init(id: id(0), offset: 0))
        #expect(two.position(x: 500, y: 900) == .init(id: id(1), offset: 8))
        #expect(two.cluster(x: 500, y: 10) == nil)
        #expect(TextSelectionModel(texts: []).position(x: 0, y: 0) == nil)
    }

    @Test func aSelectionCoversSeveralTextsInBothDirections() {
        let down = range(id(0), 6, id(1), 4), up = range(id(1), 4, id(0), 6)
        #expect(two.string(down) == "world\n\nNext")
        #expect(two.string(up) == "world\n\nNext")
        #expect(two.selectedRanges(up) == [id(0): 6..<11, id(1): 0..<4])
        #expect(two.string(range(id(0), 3, id(0), 3)) == "")
        #expect(two.all.map(two.string) == "Hello world\n\nNext one")
    }

    @Test func aRangeOfAGoneTextIsNotContained() {
        #expect(two.contains(range(id(0), 0, id(1), 8)))
        #expect(!two.contains(range(id(0), 0, id(7), 0)))
        #expect(!two.contains(range(id(0), 0, id(1), 9)))
        #expect(two.string(range(id(0), 0, id(7), 0)).isEmpty)
    }

    @Test func wordsAndContainers() throws {
        let word = try #require(two.word(x: 25, y: 30))
        #expect(two.string(word) == "world")
        let other = try #require(two.word(x: 5, y: 70))
        #expect(two.string(other) == "Next")
        #expect(try #require(two.union(word, other)).head == .init(id: id(1), offset: 4))
        let back = try #require(two.union(other, word))
        #expect(back.anchor == .init(id: id(1), offset: 4) && back.head == .init(id: id(0), offset: 6))
        #expect(two.container(x: 0, y: 70).map(two.string) == "Next one")
    }

    @Test func keyboardStepsCrossTexts() {
        let end = TextSelectionPosition(id: id(0), offset: 11), start = TextSelectionPosition(id: id(1), offset: 0)
        #expect(two.moved(end, by: .character, forward: true) == start)
        #expect(two.moved(start, by: .character, forward: false) == end)
        #expect(two.moved(end, by: .word, forward: true) == .init(id: id(1), offset: 4))
        #expect(two.moved(start, by: .word, forward: false) == .init(id: id(0), offset: 6))
        #expect(two.moved(.init(id: id(0), offset: 2), by: .line, forward: true) == .init(id: id(0), offset: 8))
        #expect(two.moved(.init(id: id(0), offset: 8), by: .line, forward: true) == .init(id: id(1), offset: 2))
        #expect(two.moved(.init(id: id(1), offset: 2), by: .line, forward: false) == .init(id: id(0), offset: 8))
        #expect(two.moved(.init(id: id(0), offset: 2), by: .line, forward: false) == .init(id: id(0), offset: 0))
        #expect(two.moved(start, by: .document, forward: true) == .init(id: id(1), offset: 8))
        #expect(two.moved(.init(id: id(1), offset: 8), by: .word, forward: true) == .init(id: id(1), offset: 8))
        #expect(two.moved(.init(id: id(0), offset: 3), by: .container, forward: true) == end)
    }

    @Test func charactersStayWhole() {
        let model = TextSelectionModel(texts: [text(id(0), "a😀e\u{301}b", y: 0)])
        var position = TextSelectionPosition(id: id(0), offset: 0)
        var offsets: [Int] = []
        for _ in 0..<5 {
            position = model.moved(position, by: .character, forward: true) ?? position
            offsets.append(position.offset)
        }
        #expect(offsets == [1, 3, 5, 6, 6])
        #expect(model.string(range(id(0), 1, id(0), 5)) == "😀e\u{301}")
    }

    @Test func listsAndTablesKeepTheirShape() {
        func item(_ path: [Int], _ marker: String, depth: Int = 0) -> TextSelectionFlow {
            var flow = TextSelectionFlow()
            flow.list = id(1)
            flow.item = .init(id: .init(revision: revision, path: path), marker: marker, depth: depth)
            return flow
        }
        func cell(_ row: Int) -> TextSelectionFlow {
            var flow = TextSelectionFlow()
            flow.table = id(2)
            flow.row = id(2, row)
            return flow
        }
        let model = TextSelectionModel(texts: [
            text(id(0), "Intro", y: 0),
            text(id(1, 0, 0), "one", y: 20, flow: item([1, 0], "1.")),
            text(id(1, 0, 1, 0, 0), "inner", y: 40, flow: item([1, 0, 1, 0], "•", depth: 1)),
            text(id(1, 0, 2), "more", y: 60, flow: item([1, 0], "1.")),
            text(id(1, 1, 0), "two", y: 80, flow: item([1, 1], "2.")),
            text(id(2, 0, 0), "a", y: 100, flow: cell(0)), text(id(2, 0, 1), "b", y: 100, x: 100, flow: cell(0)),
            text(id(2, 1, 0), "c", y: 120, flow: cell(1)), text(id(2, 1, 1), "d", y: 120, x: 100, flow: cell(1)),
        ])
        #expect(model.all.map(model.string)
            == "Intro\n\n1. one\n  • inner\nmore\n2. two\n\na\tb\nc\td")
        // A part of one item is only its text, and a cut item has no marker.
        #expect(model.string(range(id(1, 0, 0), 0, id(1, 0, 0), 3)) == "one")
        #expect(model.string(range(id(1, 0, 0), 1, id(1, 1, 0), 3)) == "ne\n  • inner\nmore\n2. two")
        // Down and up stay in the column.
        #expect(model.moved(.init(id: id(2, 0, 1), offset: 0), by: .line, forward: true) == .init(id: id(2, 1, 1), offset: 0))
        #expect(model.position(x: 95, y: 110) == .init(id: id(2, 0, 1), offset: 0))
    }

    @Test func highlightsMergeNeighboursPerLine() {
        let rects = TextSelectionModel.rects(2..<8, lines: two.texts[0].lines)
        #expect(rects == [.init(minX: 20, minY: 0, maxX: 60, maxY: 20), .init(minX: 0, minY: 20, maxX: 20, maxY: 40)])
        // A bidirectional line may need two.
        let line = TextSelectionLine(minY: 0, maxY: 20, clusters: [
            .init(range: 0..<1, minX: 0, maxX: 10), .init(range: 2..<3, minX: 10, maxX: 20, isRightToLeft: true),
            .init(range: 1..<2, minX: 20, maxX: 30, isRightToLeft: true),
        ])
        #expect(TextSelectionModel.rects(0..<2, lines: [line]).count == 2)
        #expect(TextSelectionModel.rects(0..<3, lines: [line]).count == 1)
    }

    @Test func rightToLeftGlyphsAreReadFromTheRight() {
        let model = TextSelectionModel(texts: [.init(id: id(0), text: "אב", lines: [
            .init(minY: 0, maxY: 20, clusters: [.init(range: 1..<2, minX: 0, maxX: 10, isRightToLeft: true),
                                                .init(range: 0..<1, minX: 10, maxX: 20, isRightToLeft: true)]),
        ])])
        #expect(model.position(x: 19, y: 5)?.offset == 0)
        #expect(model.position(x: 1, y: 5)?.offset == 2)
        #expect(model.caret(.init(id: id(0), offset: 1))?.minX == 10)
    }

    @Test func linksAreFoundAtTheirGlyphs() throws {
        let token = try #require(URL(string: "token://1"))
        let model = TextSelectionModel(texts: [text(id(0), "go there", y: 0, links: [.init(range: 3..<8, token: token)])])
        #expect(model.link(x: 45, y: 5) == token)
        #expect(model.link(x: 5, y: 5) == nil && model.link(x: 95, y: 5) == nil)
    }

    @Test func artworkStandsForItsText() {
        // "ab $x^2$ cd" with a drawn formula: one placeholder for five units.
        let map = TextSelectionLayoutMap([.artwork(0), .text(3), .artwork(5), .text(3)])
        #expect(map.range(0..<1) == nil)
        #expect(map.range(1..<3) == 0..<2)
        #expect(map.range(4..<5) == 3..<8)
        #expect(map.range(5..<8) == 8..<11)
        #expect(map.range(3..<6) == 2..<9)
        #expect(TextSelectionLayoutMap(text: "a😀").range(1..<3) == 1..<3)
    }

    /// Values measured on macOS 27: the count starts again after each break.
    @Test func nativeLinesCountFromEveryHardBreak() {
        func line(_ y: Double, _ starts: [Int]) -> TextSelectionLayoutMap.NativeLine {
            .init(minY: y, maxY: y + 17, glyphs: starts.enumerated().map {
                .init(start: $1, minX: Double($0) * 10, maxX: Double($0) * 10 + 10)
            })
        }
        func ranges(_ text: String, _ lines: [TextSelectionLayoutMap.NativeLine],
                    _ map: TextSelectionLayoutMap? = nil) -> [[Range<Int>]] {
            (map ?? .init(text: text)).lines(lines, text: text).map { $0.clusters.map(\.range) }
        }
        #expect(ranges("a\n\n  b😀c\nde\u{301}f", [line(0, [0]), line(17, []), line(44, [0, 1, 2, 3, 5]), line(66, [0, 1, 3])])
            == [[0..<1], [], [3..<4, 4..<5, 5..<6, 6..<8, 8..<9], [10..<11, 11..<13, 13..<14]])
        #expect(ranges("\nabc\n\nd", [line(0, []), line(17, [0, 1, 2]), line(34, []), line(51, [0])])
            == [[], [1..<2, 2..<3, 3..<4], [], [6..<7]])
        // A wrapped line goes on; its blank has no glyph and joins the one before.
        #expect(ranges("ab cd\nef", [line(0, [0, 1]), line(17, [3, 4]), line(34, [0, 1])])
            == [[0..<1, 1..<3], [3..<4, 4..<5], [6..<7, 7..<8]])
        #expect(ranges("a\r\nb", [line(0, [0]), line(17, [0])]) == [[0..<1], [3..<4]])
        // A formula's own line break is no line of the layout.
        #expect(ranges("a$x\ny$b", [line(0, [0, 1, 2])], .init([.text(1), .artwork(5), .text(1)]))
            == [[0..<1, 1..<6, 6..<7]])
        #expect(ranges("ab", [line(0, [0, 1]), line(17, [0])]).isEmpty)
        #expect(TextSelectionLayoutMap(text: "a\nb").lines([line(0, [0]), line(22, [0])], text: "a\nb").map(\.minY) == [0, 17])
    }
}
