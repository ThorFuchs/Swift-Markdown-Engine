// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftGFM
import Testing

@testable import SwiftMD

@Test func paragraphsHeadingsAndAnchors() throws {
    let document = try SemanticDocument(markdown: "# Hello *World*\n\nText.\n\n## Hello World\n\n# Grüße, Welt!\n")
    #expect(
        document.headings.map(\.anchor) == ["hello-world", "hello-world-1", "grüße-welt"])
    #expect(document.headings.map(\.text) == ["Hello World", "Hello World", "Grüße, Welt!"])
    guard case .heading(1, _, let inlines) = document.blocks[0].content else {
        Issue.record("expected a heading")
        return
    }
    #expect(inlines == [.text("Hello "), .emphasis([.text("World")])])
    #expect(document.blocks[1].content == .paragraph([.text("Text.")]))
}

@Test func anchorRepeatsSkipTakenNames() {
    var anchors = HeadingAnchors()
    #expect(["a", "a-1", "a", "a-1"].map { anchors.make($0) } == ["a", "a-1", "a-2", "a-1-1"])
}

@Test func byteRangesFollowTheSource() throws {
    let source = "Intro\n\n> quote\n"
    let document = try SemanticDocument(markdown: source)
    let ranges = document.blocks.map { $0.byteRange.map { $0.lowerBound..<$0.upperBound } }
    #expect(ranges == [0..<5, 7..<14])
}

@Test func alertsDropTheirMarker() throws {
    let document = try SemanticDocument(markdown: "> [!WARNING]\n> Back up *first*.\n\n> [!TIP]\n\n> plain\n")
    #expect(
        document.blocks[0].content
            == .alert(
                .warning,
                [
                    SemanticBlock(
                        .paragraph([.text("Back up "), .emphasis([.text("first")]), .text(".")]),
                        byteRange: document.blocks[0].contentFirstRange)
                ]))
    #expect(document.blocks[1].content == .alert(.tip, []))
    guard case .quote = document.blocks[2].content else {
        Issue.record("expected a plain quote")
        return
    }
}

@Test func mathFencesAndDiagrams() throws {
    let source =
        "Inline $x^2$.\n\n$$\n\\int f\n$$\n\n```math\na+b\n```\n\n```Mermaid\ngraph TD\n```\n\n```swift\nlet x = 1\n```\n"
    let document = try SemanticDocument(markdown: source)
    let contents = document.blocks.map(\.content)
    #expect(contents[0] == .paragraph([.text("Inline "), .math(tex: "x^2"), .text(".")]))
    #expect(contents[1] == .math(tex: "\\int f"))
    #expect(contents[2] == .math(tex: "a+b"))
    #expect(contents[3] == .diagram(language: "mermaid", source: "graph TD\n"))
    #expect(contents[4] == .code(language: "swift", literal: "let x = 1\n"))
    #expect(
        document.artifactRequests == [
            .math(tex: "x^2", display: false), .math(tex: "\\int f", display: true),
            .math(tex: "a+b", display: true), .diagram(language: "mermaid", source: "graph TD\n"),
        ])
}

@Test func footnotesAreNumberedByFirstReference() throws {
    let source = "B[^b] then A[^a] and B again[^b].\n\n[^a]: Alpha[^c].\n[^b]: Beta.\n[^c]: Gamma.\n[^unused]: Never.\n"
    let document = try SemanticDocument(markdown: source)
    #expect(
        document.blocks[0].content
            == .paragraph([
                .text("B"), .footnoteReference(1), .text(" then A"), .footnoteReference(2),
                .text(" and B again"), .footnoteReference(1), .text("."),
            ]))
    #expect(document.footnotes.map(\.label) == ["b", "a", "c"])
    #expect(document.footnotes.map(\.number) == [1, 2, 3])
    #expect(
        document.footnotes[1].blocks.first?.content == .paragraph([.text("Alpha"), .footnoteReference(3), .text(".")]))
}

@Test func listsTasksTablesImagesAndHTML() throws {
    let source = """
        3) three
        4) four

        - [x] done
        - [ ] open

        | a | b |
        | :- | -: |
        | ![alt *text*](p.png "T") | `c` |

        <div>raw</div>

        ---
        """
    let document = try SemanticDocument(markdown: source)
    let contents = document.blocks.map(\.content)
    guard case .list(.ordered(3, .parenthesis), true, let ordered) = contents[0] else {
        Issue.record("expected an ordered list")
        return
    }
    #expect(ordered.count == 2)
    guard case .list(.bullet, _, let tasks) = contents[1] else {
        Issue.record("expected a task list")
        return
    }
    #expect(tasks.map(\.task) == [true, false])
    guard case .table(let alignments, let rows) = contents[2] else {
        Issue.record("expected a table")
        return
    }
    #expect(alignments == [.left, .right])
    #expect(rows.map(\.isHeader) == [true, false])
    #expect(rows[1].cells[0] == [.image(destination: "p.png", title: "T", alt: "alt text")])
    #expect(contents[3] == .html("<div>raw</div>\n"))
    #expect(contents[4] == .rule)
    #expect(document.artifactRequests == [.image(destination: "p.png")])
}

@Test func unclosedDisplayMathIsReported() throws {
    let document = try SemanticDocument(markdown: "Before $a$.\n\n$$\nx\n")
    #expect(document.diagnostics.map(\.code) == [.unclosedDisplayMath])
    #expect(document.blocks[0].content == .paragraph([.text("Before "), .math(tex: "a"), .text(".")]))
}

@Test func artifactStorePrefersTheWritersOrder() {
    let request = ArtifactRequest.math(tex: "x", display: false)
    var store = ArtifactStore()
    store.add(Artifact(data: Data("p".utf8), format: .png), for: request)
    store.add(Artifact(data: Data("s".utf8), format: .svg), for: request)
    #expect(store.artifact(for: request, in: [.svg, .png])?.format == .svg)
    #expect(store.artifact(for: request, in: [.mathML]) == nil)
    #expect(ArtifactStore.empty.artifacts(for: request).isEmpty)
}

@Test func storedZIPIsDeterministicAndRejectsUnsafeNames() throws {
    let entries = [(name: "mimetype", data: Data("x".utf8)), (name: "[Content_Types].xml", data: Data())]
    let first = try StoredZIPArchive.encode(entries)
    #expect(first == (try StoredZIPArchive.encode(entries)))
    #expect(first.prefix(4) == Data([0x50, 0x4b, 0x03, 0x04]))
    for name in ["", "../x", "a//b", "a b", "A", "a"] where name != "A" && name != "a" {
        #expect(throws: StoredZIPArchive.Failure.self) { try StoredZIPArchive.encode([(name: name, data: Data())]) }
    }
    #expect(throws: StoredZIPArchive.Failure.self) {
        try StoredZIPArchive.encode([(name: "A", data: Data()), (name: "a", data: Data())])
    }
    #expect(throws: StoredZIPArchive.Failure.tooLarge) {
        try StoredZIPArchive.encode([(name: "a", data: Data(count: 100))], maximumBytes: 50)
    }
    // The bytes the engine's own writer gave before Swift-ZIP took over.
    #expect(first.base64EncodedString() == "UEsDBBQAAAgAAAAAIQCDFtyMAQAAAAEAAAAIAAAAbWltZXR5cGV4UEsDBBQAAAgAAAAAIQAAAAAAAAAAAAAAAAATAAAAW0NvbnRlbnRfVHlwZXNdLnhtbFBLAQIUABQAAAgAAAAAIQCDFtyMAQAAAAEAAAAIAAAAAAAAAAAAAAAAAAAAAABtaW1ldHlwZVBLAQIUABQAAAgAAAAAIQAAAAAAAAAAAAAAAAATAAAAAAAAAAAAAAAAACcAAABbQ29udGVudF9UeXBlc10ueG1sUEsFBgAAAAACAAIAdwAAAFgAAAAAAA==")
}

extension SemanticBlock {
    /// The byte range of an alert's first paragraph, for comparisons in tests.
    fileprivate var contentFirstRange: MarkdownByteRange? {
        guard case .alert(_, let blocks) = content else { return nil }
        return blocks.first?.byteRange
    }
}

@Test func artifactsDropUnusableSizes() {
    let data = Data([0])
    #expect(Artifact(data: data, format: .png, size: ArtifactSize(width: .infinity, height: 1)).size == nil)
    #expect(Artifact(data: data, format: .png, size: ArtifactSize(width: 0, height: 1)).size == nil)
    #expect(Artifact(data: data, format: .png, size: ArtifactSize(width: 20_000, height: 1)).size == nil)
    #expect(Artifact(data: data, format: .png, baseline: .nan).baseline == nil)
    #expect(Artifact(data: data, format: .png, size: ArtifactSize(width: 10, height: 5), baseline: -2).baseline == -2)
}

@Test func footnotesAreFoundAndOrderedThroughNotes() throws {
    let document = try SemanticDocument(markdown: "A[^b].\n\n[^a]: Only from b.\n\n[^b]: See[^a].\n\n[^c]: Unused.\n")
    #expect(document.referencedFootnotes.count == 2)
    #expect(document.footnote(document.referencedFootnotes[1])?.blocks.isEmpty == false)
    #expect(document.footnote(99) == nil)
}

@Test func occurrenceBindingsWinOverTheRequestAndCursorsCountPerBlock() throws {
    let document = try SemanticDocument(markdown: "$x$ and $x$\n\n> $x$\n")
    let request = ArtifactRequest.math(tex: "x", display: false)
    var cursor = ArtifactCursor()
    let outside = cursor.next(request)
    #expect(outside == nil, "outside every positioned block")
    cursor.enter(document.blocks[0])
    let next = (cursor.next(request), cursor.next(request))
    let first = try #require(next.0)
    let second = try #require(next.1)
    #expect((first.ordinal, second.ordinal) == (0, 1))
    #expect(first.block == document.blocks[0].byteRange)
    guard case .quote(let children) = document.blocks[1].content else {
        Issue.record("expected a quote")
        return
    }
    let saved = cursor.enter(document.blocks[1])
    cursor.enter(children[0])
    let nested = cursor.next(request)?.ordinal
    #expect(nested == 0, "a nested block counts on its own")
    cursor.restore(saved)
    let outer = cursor.next(request)?.ordinal
    #expect(outer == 2, "restoring keeps the outer count")
    cursor.enter(document.blocks[0])
    let again = cursor.next(request)?.ordinal
    #expect(again == 0, "entering again starts over")

    var store = ArtifactStore()
    let shared = Artifact(data: Data("s".utf8), format: .svg)
    let own = Artifact(data: Data("o".utf8), format: .svg)
    store.add(shared, for: request)
    store.add(own, for: second)
    #expect(store.artifact(for: request, at: first, in: [.svg]) == shared, "unbound occurrences use the request")
    #expect(store.artifact(for: request, at: second, in: [.svg]) == own)
    #expect(store.artifact(for: request, at: second, in: [.png]) == nil, "a bound occurrence ignores the request")
    #expect(store.artifact(for: request, at: nil, in: [.svg]) == shared)
}

@Test func artifactStoreKeepsDarkVariantsApart() {
    let request = ArtifactRequest.diagram(language: "mermaid", source: "A")
    var store = ArtifactStore()
    store.add(Artifact(data: Data("dark".utf8), format: .svg, appearance: .dark), for: request)
    store.add(Artifact(data: Data("png".utf8), format: .png), for: request)
    store.add(Artifact(data: Data("light".utf8), format: .svg, appearance: .light), for: request)
    // Writers that cannot switch appearance never see a dark variant.
    #expect(store.artifact(for: request, in: [.svg, .png])?.data == Data("light".utf8))
    #expect(store.artifact(for: request, in: [.svg, .png], appearance: .dark)?.data == Data("dark".utf8))
    #expect(store.artifact(for: request, in: [.png], appearance: .dark) == nil)
    #expect(store.artifact(for: request, in: [.png], appearance: .light) == nil)
    #expect(store.artifact(for: request, in: [.png])?.data == Data("png".utf8))
}
