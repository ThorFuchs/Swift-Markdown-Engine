// SPDX-License-Identifier: Apache-2.0
import Foundation
import MarkdownEngineMath
import MarkdownSemantics
import MarkdownSession

/// What a live session does with one document, for the drawing "What one edit touches".
struct SessionStory: Encodable {
    struct Block: Encodable {
        var kind: String
        var level: Int?
        var lines: Int
        var text: String
        var state: String
    }
    struct Preview: Encodable {
        var bytes: Int
        var blocks: Int
        var provisional: Int
    }
    struct Move: Encodable {
        var moved: Int
        var kept: Int
        var changed: Int
    }
    var document: String
    var bytes: Int
    var chunk: Int
    var previews: [Preview]
    var find: String
    var replace: String
    var blocks: [Block]
    var changed: Int
    var kept: Int
    /// Formulas and pictures of the whole document, and how many the edit asked to draw again.
    var artwork: Int
    var redrawn: Int
    /// A result that arrived after its formula had changed.
    var late: String
    var move: Move

    static func tell(_ settings: Gallery.Session, source: SourceText, title: String) async throws -> SessionStory {
        let math = SwiftMathMLProvider()
        let session = MarkdownSession(options: .publication, providers: [math], mathContext: math)
        var previews: [Preview] = []
        _ = await session.beginStream()
        for offset in stride(from: 0, to: source.bytes.count, by: settings.chunk) {
            let end = min(offset + settings.chunk, source.bytes.count)
            guard let delta = try await session.append(Array(source.bytes[offset..<end])) else { continue }
            previews.append(
                Preview(
                    bytes: end, blocks: await session.snapshot?.blocks.count ?? 0,
                    provisional: delta.provisional.count))
        }
        try await session.finish()

        // Draw every formula once.
        guard let before = await session.snapshot else { throw GalleryError("the session has no document") }
        let artwork = before.occurrences.filter { math.accepts($0.kind) }
        for occurrence in artwork {
            guard let ticket = await session.requestRender(occurrence.id) else { continue }
            _ = await session.deliver(await session.run(ticket, providers: [math]), for: ticket)
        }

        // One formula changes, and twice in a row, so that the first result comes late.
        func edit(_ find: String, _ replace: String) async throws -> BlockDelta {
            guard let snapshot = await session.snapshot,
                let text = String(bytes: snapshot.source.bytes, encoding: .utf8), let range = text.range(of: find)
            else { throw GalleryError("the document doesn't contain \(find)") }
            let start = text[..<range.lowerBound].utf8.count
            return try await session.apply(
                SourceEdit(base: snapshot.revision, range: start..<(start + find.utf8.count), replacement: replace))
        }
        let delta = try await edit(settings.edit.find, settings.edit.replace)
        guard let after = await session.snapshot else { throw GalleryError("the session has no document") }
        var open: [RenderTicket] = []
        for occurrence in after.occurrences where math.accepts(occurrence.kind) {
            if let ticket = await session.requestRender(occurrence.id) { open.append(ticket) }
        }
        guard let ticket = open.first else { throw GalleryError("the edit asked for no formula") }
        let lateResult = await session.run(ticket, providers: [math])

        var blocks: [Block] = []
        for block in after.blocks {
            let text = await session.source(of: block.id) ?? ""
            blocks.append(
                Block(
                    kind: block.kind.rawValue, level: block.headingLevel, lines: block.lineCount,
                    text: String(text.split(separator: "\n").first?.prefix(80) ?? ""),
                    state: delta.changed.contains(block.id)
                        ? "changed" : delta.inserted.contains(block.id) ? "inserted" : "kept"))
        }
        _ = try await edit(settings.edit.replace, settings.edit.find)
        let late: String
        switch await session.deliver(lateResult, for: ticket) {
        case .accepted: late = "accepted"
        case .rejectedStale: late = "refused"
        }

        // The last section moves in front of the second heading. No block is written again.
        guard let current = await session.snapshot else { throw GalleryError("the session has no document") }
        let headings = current.blocks.filter { $0.headingLevel == 2 }
        guard headings.count > 2, let last = headings.last else { throw GalleryError("too few sections to move one") }
        let end = current.blocks[(last.index + 1)...].firstIndex { $0.headingLevel != nil || $0.kind == .footnoteDefinition }
            ?? current.blocks.endIndex
        let moved = try await session.apply(
            .move(current.blocks[last.index..<end].map(\.id), before: headings[1].id), base: current.revision)
        return SessionStory(
            document: title, bytes: source.bytes.count, chunk: settings.chunk, previews: previews,
            find: settings.edit.find, replace: settings.edit.replace, blocks: blocks,
            changed: delta.changed.count, kept: delta.unchanged.count, artwork: artwork.count, redrawn: open.count,
            late: late,
            move: Move(moved: moved.moved.count, kept: moved.unchanged.count, changed: moved.changed.count))
    }
}
