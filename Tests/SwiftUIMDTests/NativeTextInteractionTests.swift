// SPDX-License-Identifier: Apache-2.0
import CoreGraphics
import Foundation
import SwiftGFM
import SwiftUI
@testable import SwiftUIMD
import SwiftUIMDCore
import Testing
#if os(macOS)
import AppKit

private let interactionSource = """
# Find me

Plain **bold** and *more* text that is long enough to wrap onto a second line here.

| Head | Other |
| --- | --- |
| cell | value |

```swift
let find = 1
```
"""

/// Pure colours, so a painted mark is easy to tell from text ink.
private let testColors = MarkdownTextMarkColors(match: Color(.sRGB, red: 0, green: 1, blue: 0),
    current: Color(.sRGB, red: 1, green: 0, blue: 1))

@MainActor private func present(_ document: PreparedMarkdownDocument, block: PreparedNodeID? = nil,
                                session: NativeSemanticDocumentSession) throws -> NativeSemanticPresentation {
    let request = SemanticMarkdownRequest(document: document, block: block, style: try .canonicalDefault())
    let inputs = NativeSemanticSourceRequest.inputs(request, colorScheme: .light, width: 360,
        resources: nil, highlighting: nil, richProvider: nil, mathPointSize: 0)
    session.present(inputs, resources: nil, highlighting: nil, richProvider: nil)
    guard case .ready(let presentation) = session.phase(for: inputs) else {
        throw InteractionFixtureError.notReady
    }
    return presentation
}

private enum InteractionFixtureError: Error { case notReady }

private struct Pixels {
    let width: Int, height: Int
    var match = 0, current = 0
    let bytes: [UInt8]

    @MainActor init(_ view: some View) throws {
        let renderer = ImageRenderer(content: view.fixedSize(horizontal: false, vertical: true)
            .background(Color.white).environment(\.colorScheme, .light))
        renderer.scale = 1
        let image = try #require(renderer.cgImage)
        width = image.width
        height = image.height
        let colorSpace = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        var data = [UInt8](repeating: 0, count: image.width * image.height * 4)
        try data.withUnsafeMutableBytes { raw in
            let context = try #require(CGContext(data: raw.baseAddress, width: image.width, height: image.height,
                bitsPerComponent: 8, bytesPerRow: image.width * 4,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        bytes = data
        for index in stride(from: 0, to: data.count, by: 4) {
            let (r, g, b) = (data[index], data[index + 1], data[index + 2])
            if g > 200, r < 90, b < 90 { match += 1 }
            if r > 200, b > 200, g < 90 { current += 1 }
        }
    }
}

@MainActor private func shown(_ presentation: NativeSemanticPresentation, block: PreparedNodeID? = nil,
                              marks: MarkdownTextMarks? = nil) throws -> Pixels {
    try Pixels(NativeSemanticPresentationView(presentation: presentation, layout: .eager)
        .modifier(NativeTextMarksBinding(block: block, preparation: presentation.preparation))
        .markdownTextMarks(marks, colors: testColors))
}

/// Every text a view shows equals its container's text, so offsets agree.
@Test @MainActor func containerTextsEqualTheDisplayedText() throws {
    let source = interactionSource + "\n\n- one[^n]\n- two\n\n<div>raw</div>\n\n[^n]: A *note*.\n"
    let document = try MarkdownPreparer().prepare(source,
        configuration: .init(extensions: .gfm, options: [.footnotes]))
    let presentation = try present(document, session: NativeSemanticDocumentSession())
    var displayed: [PreparedNodeID: String] = [:]
    var pending = [presentation.preparation.root]
    while let id = pending.popLast() {
        for block in try #require(presentation.preparation.sequence(id)).blocks {
            switch block.content {
            case .paragraph(let value):
                displayed[block.id] = String(value.vertical.paint.text.attributedString.characters)
            case .heading(let value): displayed[block.id] = String(value.paint.text.attributedString.characters)
            case .table(let value):
                for cell in value.rows.flatMap(\.cells) {
                    displayed[cell.id] = String(cell.paint.text.attributedString.characters)
                }
            case .code(let value), .rawHTML(let value): displayed[block.id] = value.displayLiteral
            case .quote(let value): pending.append(value.sequence)
            case .list(let value): pending.append(contentsOf: value.items.map(\.sequence))
            case .endnote(let value): pending.append(value.sequence)
            case .displayMath(let value): displayed[block.id] = value.source
            case .deferred(let value): displayed[block.id] = value.text
            case .rule: break
            }
        }
    }
    let containers = Dictionary(uniqueKeysWithValues: document.textContainers().map { ($0.id, $0.text) })
    #expect(containers == displayed)
    #expect(containers.values.contains("one1") && containers.values.contains("A note."))
}

@Test @MainActor func marksPaintOnlyTheBackgroundOfTheirContainer() throws {
    _ = NSApplication.shared
    let document = try MarkdownPreparer().prepare(interactionSource)
    let presentation = try present(document, session: NativeSemanticDocumentSession())
    let plain = try shown(presentation)
    #expect(plain.match == 0 && plain.current == 0)
    let hits = ["Find", "bold and more", "cell", "find"]
    for container in document.textContainers() {
        guard let range = hits.lazy.compactMap({ container.text.range(of: $0) }).first else { continue }
        let match = try shown(presentation, marks: .init(revision: document.revision, [.init(range, in: container)]))
        #expect(match.match > 40, "\(container.kind)")
        #expect(match.current == 0)
        #expect(match.width == plain.width && match.height == plain.height)
        let current = try shown(presentation,
            marks: .init(revision: document.revision, [.init(range, in: container, role: .current)]))
        #expect(current.current > 40 && current.match == 0, "\(container.kind)")
    }
}

@Test @MainActor func noMarksAndMarksOfAnotherRevisionLeaveEveryPixel() throws {
    _ = NSApplication.shared
    let document = try MarkdownPreparer().prepare(interactionSource)
    let other = try MarkdownPreparer().prepare(interactionSource + "\nMore.\n")
    let presentation = try present(document, session: NativeSemanticDocumentSession())
    let plain = try Pixels(NativeSemanticPresentationView(presentation: presentation, layout: .eager))
    let foreign = MarkdownTextMarks(revision: other.revision, other.textContainers().map {
        .init(containerID: $0.id, utf8Range: 0..<$0.text.utf8.count)
    })
    #expect(try shown(presentation).bytes == plain.bytes)
    #expect(try shown(presentation, marks: foreign).bytes == plain.bytes)
}

@Test @MainActor func aKeptBlockViewDrawsTheMarksOfTheNewRevision() throws {
    _ = NSApplication.shared
    let old = try MarkdownPreparer().prepare("Intro.\n\nFind this text.")
    let new = try MarkdownPreparer().prepare("Intro.\n\nInserted.\n\nFind this text.")
    let oldBlock = try #require(old.blocks.last).id, newBlock = try #require(new.blocks.last).id
    let session = NativeSemanticDocumentSession()
    _ = try present(old, block: oldBlock, session: session)
    let kept = try present(new, block: newBlock, session: session)
    #expect(session.statistics().keptPresentations == 1)
    let container = try #require(new.textContainers().last)
    let range = try #require(container.text.range(of: "this"))
    let pixels = try shown(kept, block: newBlock,
        marks: .init(revision: new.revision, [.init(range, in: container)]))
    #expect(pixels.match > 40)
}

@Test @MainActor func marksReachTextAndArtworkOfAnInlineAttachmentLayout() throws {
    _ = NSApplication.shared
    let document = try MarkdownPreparer().prepare("Before ![art](/a.png) after")
    let container = try #require(document.textContainers().first)
    guard case .paragraph(let runs) = try #require(document.blocks.first).content else {
        Issue.record("Expected a paragraph"); return
    }
    let projection = InlineTextProjection(runs, configuration: document.configuration)
    let image = try #require(projection.runs.first { $0.role == .imageFallback }).id
    let metrics = try #require(InlineAttachmentMetrics(width: 30, ascent: 14, descent: 4))
    // Transparent artwork: the mark behind it stays visible.
    let art = Image(size: CGSize(width: 30, height: 18)) { _ in }
    let attachment = try #require(NativeInlineAttachment(metrics: metrics, artwork: art, accessibilityLabel: "art"))
    let text = try NativeInlineTextRenderer.prepare(projection,
        style: .init(font: .system(size: 16), foreground: .black),
        attachments: [image: attachment])
    func render(_ marks: [MarkdownTextMark]) throws -> Pixels {
        let set = MarkdownTextMarks(revision: document.revision, marks)
        return try Pixels(MarkdownInlineView(content: text, containerID: container.id).frame(width: 300, alignment: .leading)
            .environment(\.nativeTextMarks, .init(segments: set.segments(in: nil, presentedAs: nil), colors: testColors)))
    }
    let plain = try render([])
    #expect(plain.match == 0)
    let after = try #require(container.text.range(of: "after"))
    let label = try #require(container.text.range(of: "art"))
    let word = try render([.init(after, in: container)])
    #expect(word.match > 100)
    let artwork = try render([.init(label, in: container, role: .current)])
    #expect(artwork.current > 300)
    for marked in [word, artwork] {
        #expect(marked.width == plain.width && marked.height == plain.height)
    }
}

/// Hidden, a fence with a language looks exactly like one without.
@Test @MainActor func theCodeInfoLabelCanBeHidden() throws {
    _ = NSApplication.shared
    func pixels(_ source: String, label: Bool) throws -> Pixels {
        let presentation = try present(try MarkdownPreparer().prepare(source), session: NativeSemanticDocumentSession())
        return try Pixels(NativeSemanticPresentationView(presentation: presentation, layout: .eager)
            .markdownCodeInfoLabel(label))
    }
    let bare = try pixels("```\nlet a = 1\n```", label: true)
    let hidden = try pixels("```swift\nlet a = 1\n```", label: false)
    let shown = try pixels("```swift\nlet a = 1\n```", label: true)
    #expect(hidden.height == bare.height && hidden.bytes == bare.bytes)
    #expect(shown.height > bare.height)
}

@Test @MainActor func textSelectionIsOptInAndKeepsTheSize() throws {
    _ = NSApplication.shared
    #expect(EnvironmentValues().markdownTextSelection == false)
    let document = try MarkdownPreparer().prepare(interactionSource)
    let presentation = try present(document, session: NativeSemanticDocumentSession())
    let view = NativeSemanticPresentationView(presentation: presentation, layout: .eager)
    func size(_ content: some View) -> CGSize {
        NSHostingView(rootView: content.fixedSize(horizontal: false, vertical: true)).fittingSize
    }
    let plain = size(view)
    #expect(plain.height > 100)
    #expect(size(view.markdownTextSelection()) == plain)
    #expect(size(view.markdownTextSelection(false)) == plain)
}
#endif
