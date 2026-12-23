// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftGFM
import SwiftUI
@testable import SwiftUIMD
import SwiftUIMDCore
import Testing
#if os(macOS)
import AppKit

private let selectionSource = """
# A heading

Plain **bold** and a [link](https://example.com/a) in a paragraph that is long enough to wrap onto a second line.

1. first item
2. second 😀 item with e\u{301}

   - nested

| Head | Other |
| --- | --- |
| cell | value |

> quoted text

```swift

let find = 1

  let next = "שלום"
```

The end.
"""

/// Block views in one stack, as a reader shows a message.
private struct BlockStack: View {
    let document: PreparedMarkdownDocument
    var links: (any NativeLinkAuthority)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(document.blocks) { MarkdownView(block: $0, in: document, links: links, edges: .documentFlow) }
        }
    }
}

@MainActor private final class Shown {
    /// SwiftUI stops updating a view whose window is gone.
    let window: NSWindow
    let host: NSView

    init(_ content: some View, width: CGFloat = 320) async throws {
        _ = NSApplication.shared
        let host = NSHostingView(rootView: content.frame(width: width, alignment: .topLeading)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(Color.white).environment(\.colorScheme, .light))
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: width, height: 900),
            styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        self.window = window
        self.host = host
        for _ in 0..<40 {
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(50))
            if let view = selection, !view.texts.isEmpty { break }
        }
    }

    var selection: NativeTextSelectionView? { find(host) }

    private func find(_ view: NSView) -> NativeTextSelectionView? {
        (view as? NativeTextSelectionView) ?? view.subviews.lazy.compactMap { self.find($0) }.first
    }

    func mouse(_ type: NSEvent.EventType, _ point: CGPoint, clicks: Int = 1) throws -> NSEvent {
        let view = try #require(selection)
        return try #require(NSEvent.mouseEvent(with: type, location: view.convert(point, to: nil), modifierFlags: [],
            timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1))
    }

    func bytes() throws -> [UInt8] {
        host.layoutSubtreeIfNeeded()
        let image = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: image)
        return Array(UnsafeBufferPointer(start: try #require(image.bitmapData), count: image.bytesPerRow * image.pixelsHigh))
    }
}

private func middle(_ text: SelectableText, _ offset: Int) throws -> CGPoint {
    for line in text.lines {
        if let cluster = line.clusters.first(where: { $0.range.contains(offset) }) {
            return CGPoint(x: (cluster.minX + cluster.maxX) / 2, y: (line.minY + line.maxY) / 2)
        }
    }
    throw SelectionTestError.noGlyph(offset)
}

private enum SelectionTestError: Error { case noGlyph(Int) }

/// The whole feature rests on this: every shown character is found again at
/// its glyph, in the order of the document, across separate block views.
@Test @MainActor func everyShownCharacterHasItsGlyph() async throws {
    let document = try MarkdownPreparer().prepare(selectionSource)
    let shown = try await Shown(BlockStack(document: document).markdownSharedTextSelection())
    let model = try #require(shown.selection).model
    #expect(model.texts.map(\.text) == document.textContainers().map(\.text))
    var lastBottom = -Double.infinity
    for text in model.texts {
        let units = Array(text.text.utf16)
        var covered = Set<Int>()
        for line in text.lines {
            #expect(line.maxY > line.minY)
            for cluster in line.clusters {
                #expect(cluster.maxX >= cluster.minX)
                #expect(covered.isDisjoint(with: cluster.range), "\(text.text)")
                covered.formUnion(cluster.range)
            }
        }
        let missing = units.indices.filter { !covered.contains($0) }
        // Only line breaks, and a blank where a line wraps, have no glyph.
        #expect(missing.allSatisfy { [0x0A, 0x20].contains(units[$0]) }, "\(text.text): \(missing)")
        let top = try #require(text.lines.first).minY
        if text.flow.table == nil { #expect(top >= lastBottom - 1, "\(text.text)") }
        lastBottom = try #require(text.lines.last).maxY
    }
}

@Test @MainActor func aDragSelectsAcrossBlockViewsAndCopies() async throws {
    let document = try MarkdownPreparer().prepare(selectionSource)
    let shown = try await Shown(BlockStack(document: document).markdownSharedTextSelection())
    let view = try #require(shown.selection)
    let heading = try #require(view.model.texts.first { $0.text == "A heading" })
    let nested = try #require(view.model.texts.first { $0.text == "nested" })
    var start = try middle(heading, 2), end = try middle(nested, 3)
    start.x -= 2
    end.x -= 2
    view.mouseDown(with: try shown.mouse(.leftMouseDown, start))
    #expect(view.selectedString == nil)
    view.mouseDragged(with: try shown.mouse(.leftMouseDragged, end))
    view.mouseUp(with: try shown.mouse(.leftMouseUp, end))
    let forward = view.selectedString
    #expect(forward == """
        heading

        Plain bold and a link in a paragraph that is long enough to wrap onto a second line.

        1. first item
        2. second 😀 item with e\u{301}
          • nes
        """)
    // Backwards gives the same text.
    view.mouseDown(with: try shown.mouse(.leftMouseDown, end))
    view.mouseDragged(with: try shown.mouse(.leftMouseDragged, start))
    #expect(view.selectedString == forward)

    let pasteboard = NSPasteboard(name: .init("SwiftUIMDSelectionTests"))
    defer { pasteboard.releaseGlobally() }
    #expect(view.writeSelection(to: pasteboard, types: [.string]))
    #expect(pasteboard.string(forType: .string) == forward)

    view.selectAll(nil)
    let all = try #require(view.selectedString)
    #expect(all.contains("Head\tOther\ncell\tvalue\n\nquoted text\n\n\nlet find = 1\n\n  let next = \"שלום\"\n\nThe end."))
}

@Test @MainActor func clicksSelectWordsAndContainersAndShiftExtends() async throws {
    let document = try MarkdownPreparer().prepare(selectionSource)
    let shown = try await Shown(BlockStack(document: document).markdownSharedTextSelection())
    let view = try #require(shown.selection)
    let paragraph = try #require(view.model.texts.first { $0.text.hasPrefix("Plain") })
    let end = try #require(view.model.texts.last)
    let bold = try middle(paragraph, 8)
    view.mouseDown(with: try shown.mouse(.leftMouseDown, bold, clicks: 2))
    #expect(view.selectedString == "bold")
    view.mouseDragged(with: try shown.mouse(.leftMouseDragged, try middle(end, 5)))
    #expect(view.selectedString?.hasPrefix("bold and") == true && view.selectedString?.hasSuffix("The end") == true)
    view.mouseDown(with: try shown.mouse(.leftMouseDown, bold, clicks: 3))
    #expect(view.selectedString == paragraph.text)

    var start = try middle(end, 0)
    start.x -= 2
    view.mouseDown(with: try shown.mouse(.leftMouseDown, start))
    view.moveWordRightAndModifySelection(nil)
    #expect(view.selectedString == "The")
    view.moveRightAndModifySelection(nil)
    #expect(view.selectedString == "The ")
    #expect(view.resignFirstResponder())
    #expect(view.selectedString == nil)
}

@MainActor private final class LinkRecorder: NativeLinkAuthority {
    var opened: [URL] = []
    func admits(_ link: SemanticLinkOccurrence) -> Bool { true }
    func activate(_ link: SemanticLinkOccurrence) { if let url = link.url { opened.append(url) } }
}

@Test @MainActor func aClickOpensALinkAndADragDoesNot() async throws {
    let document = try MarkdownPreparer().prepare(selectionSource)
    let links = LinkRecorder()
    let shown = try await Shown(BlockStack(document: document, links: links).markdownSharedTextSelection())
    let view = try #require(shown.selection)
    let paragraph = try #require(view.model.texts.first { $0.text.hasPrefix("Plain") })
    let point = try middle(paragraph, 18)
    view.mouseDown(with: try shown.mouse(.leftMouseDown, point))
    view.mouseUp(with: try shown.mouse(.leftMouseUp, point))
    #expect(links.opened.map(\.absoluteString) == ["https://example.com/a"])
    view.mouseDown(with: try shown.mouse(.leftMouseDown, point))
    view.mouseDragged(with: try shown.mouse(.leftMouseDragged, CGPoint(x: point.x + 20, y: point.y)))
    view.mouseUp(with: try shown.mouse(.leftMouseUp, point))
    #expect(links.opened.count == 1)
}

@Test @MainActor func theHighlightIsDrawnAndNothingMoves() async throws {
    let document = try MarkdownPreparer().prepare(selectionSource)
    let shared = try await Shown(BlockStack(document: document).markdownSharedTextSelection())
    let plain = try await Shown(BlockStack(document: document))
    #expect(plain.selection == nil)
    let before = try shared.bytes()
    #expect(before == (try plain.bytes()))
    let view = try #require(shared.selection)
    view.selectAll(nil)
    try await Task.sleep(for: .milliseconds(200))
    let changed = zip(before, try shared.bytes()).filter { $0 != $1 }.count
    #expect(changed > 5000)
    view.select(nil)
    try await Task.sleep(for: .milliseconds(200))
    #expect(try shared.bytes() == before)
}

@Test @MainActor func onlyTheTextsTakeTheMouse() async throws {
    let document = try MarkdownPreparer().prepare("One line.\n\n---\n\nAnother line.")
    let shown = try await Shown(BlockStack(document: document).padding(60).markdownSharedTextSelection(), width: 500)
    let view = try #require(shown.selection)
    let text = try #require(view.model.texts.first)
    #expect(view.takes(try middle(text, 2)))
    #expect(!view.takes(CGPoint(x: 5, y: 5)))
    #expect(!view.takes(CGPoint(x: 480, y: 70)))
}

/// Drawn artwork is one glyph and is copied as its text, also after a break.
@Test @MainActor func artworkIsSelectedAsItsText() async throws {
    let document = try MarkdownPreparer().prepare("Line one\\\nbefore ![art](/a.png) after")
    let container = try #require(document.textContainers().first)
    guard case .paragraph(let runs) = try #require(document.blocks.first).content else {
        Issue.record("Expected a paragraph"); return
    }
    let projection = InlineTextProjection(runs, configuration: document.configuration)
    let image = try #require(projection.runs.first { $0.role == .imageFallback }).id
    let metrics = try #require(InlineAttachmentMetrics(width: 30, ascent: 14, descent: 4))
    let art = Image(size: CGSize(width: 30, height: 18)) { _ in }
    let attachment = try #require(NativeInlineAttachment(metrics: metrics, artwork: art, accessibilityLabel: "art"))
    let text = try NativeInlineTextRenderer.prepare(projection, attachments: [image: attachment])
    let shown = try await Shown(MarkdownInlineView(content: text, containerID: container.id).markdownSharedTextSelection())
    let view = try #require(shown.selection)
    let selectable = try #require(view.model.texts.first)
    #expect(selectable.text == container.text)
    let artwork = try #require(container.artworkRanges.first)
    let cluster = try #require(selectable.lines.flatMap(\.clusters).first { $0.range == artwork })
    #expect(abs(cluster.maxX - cluster.minX - 30) < 1)
    var start = try middle(selectable, 11), end = try middle(selectable, artwork.upperBound + 2)
    start.x -= 2
    end.x -= 2
    view.mouseDown(with: try shown.mouse(.leftMouseDown, start))
    view.mouseDragged(with: try shown.mouse(.leftMouseDragged, end))
    #expect(view.selectedString.map { container.text.contains($0) && $0.contains("art") && $0.hasSuffix(" a") } == true)
}
#endif
