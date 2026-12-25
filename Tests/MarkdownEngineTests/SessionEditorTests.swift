// SPDX-License-Identifier: Apache-2.0
import Foundation
import MarkdownSemantics
import MarkdownSession
import MarkdownSessionEditing
import SwiftUIMDCore
import SwiftUIMDEditorCore
import Testing

/// The block editor core over a session (Docs/BlockEditorSession.md, step 5):
/// rows carry session identities, edits reach the original bytes.
@Suite @MainActor struct SessionEditorTests {
    static let text = "Intro.\n\n# Alpha\n\nAlpha text.\n\n# Beta\n\nBeta text.\n"

    func editor(_ bytes: [UInt8]) async throws -> (MarkdownSession, SessionEditorBackend, MarkdownBlockEditorModel) {
        let session = MarkdownSession()
        try await session.open(SourceText(bytes: bytes))
        let backend = SessionEditorBackend(session: session)
        let model = MarkdownBlockEditorModel(revision: try await backend.currentRevision(), backend: backend)
        return (session, backend, model)
    }

    func sessionIDs(_ session: MarkdownSession) async -> [UInt64] {
        await session.snapshot?.blocks.map(\.id.rawValue) ?? []
    }

    func rowValues(_ model: MarkdownBlockEditorModel) -> [String] { model.rows.map(\.id.description) }

    @Test func rowsAreTheSessionsBlocks() async throws {
        let (session, _, model) = try await editor(Array(Self.text.utf8))
        #expect(rowValues(model) == (await sessionIDs(session)).map { "block-\($0)" })
    }

    @Test func aCommittedDraftKeepsBOMAndCRLFAndItsRow() async throws {
        let bytes = [0xEF, 0xBB, 0xBF] + Array(Self.text.replacingOccurrences(of: "\n", with: "\r\n").utf8)
        let (session, _, model) = try await editor(bytes)
        let rows = model.rows.map(\.id)
        model.perform(.activate(rows[2], .end))
        model.draft += " More.\nSecond line."
        model.perform(.leaveContent)
        await model.settle()
        #expect(model.lastError == nil)
        let source = try #require(await session.snapshot).source
        let expected = "Intro.\r\n\r\n# Alpha\r\n\r\nAlpha text. More.\r\nSecond line.\r\n\r\n# Beta\r\n\r\nBeta text.\r\n"
        #expect(source.bytes == [0xEF, 0xBB, 0xBF] + Array(expected.utf8))
        #expect(model.rows.map(\.id) == rows, "the edited block keeps its row")
        #expect(await session.snapshot?.revision == DocumentRevision(2))
    }

    @Test func movingASectionInTheOutlineKeepsEveryRow() async throws {
        let (session, _, model) = try await editor(Array(Self.text.utf8))
        let rows = model.rows.map(\.id)
        model.perform(.focus(rows[1]))
        model.perform(.zoomOut)
        model.perform(.focusNext)
        #expect(model.handle(.up, modifiers: .option))
        await model.settle()
        #expect(model.lastError == nil)
        let text = String(decoding: try #require(await session.snapshot).source.bytes, as: UTF8.self)
        #expect(text == "Intro.\n\n# Beta\n\nBeta text.\n\n# Alpha\n\nAlpha text.\n")
        #expect(model.rows.map(\.id) == [rows[0], rows[3], rows[4], rows[1], rows[2]])
        #expect(rowValues(model) == (await sessionIDs(session)).map { "block-\($0)" })
        #expect(model.source(of: rows[3]) == "# Beta")
    }

    /// More nodes than the editor can show: the edit is refused as a whole and editing goes on.
    @Test func anEditOverTheNodeLimitLeavesTheSessionUnchanged() async throws {
        let (session, _, model) = try await editor(Array(Self.text.utf8))
        let rows = model.rows.map(\.id)
        model.perform(.activate(rows[2], .end))
        model.draft = String(repeating: "*a* ", count: MarkdownPreparer.maximumNodes / 3)
        model.perform(.leaveContent)
        await model.settle()
        guard case .commitFailed = model.lastError else {
            Issue.record("the edit was accepted: \(String(describing: model.lastError))")
            return
        }
        let kept = try #require(await session.snapshot)
        #expect(kept.revision == DocumentRevision(1) && kept.source.bytes == Array(Self.text.utf8))
        #expect(model.rows.map(\.id) == rows)
        model.dismissError()
        model.draft = "Alpha text, short."
        model.perform(.leaveContent)
        await model.settle()
        #expect(model.lastError == nil)
        #expect(await session.snapshot?.source.parserText.contains("Alpha text, short.") == true)
        #expect(model.rows.map(\.id) == rows)
    }

    @Test func anInsertedBlockTakesTheSessionsNewIdentity() async throws {
        let (session, _, model) = try await editor(Array(Self.text.utf8))
        let rows = model.rows.map(\.id)
        model.perform(.focus(rows[0]))
        model.perform(.insert(before: false))
        model.perform(.edit(.end))
        model.draft = "New block."
        model.perform(.leaveContent)
        await model.settle()
        #expect(model.lastError == nil)
        #expect(model.rows.count == rows.count + 1)
        #expect(Array(model.rows.map(\.id).dropFirst(2)) == Array(rows.dropFirst()))
        #expect(rowValues(model) == (await sessionIDs(session)).map { "block-\($0)" })
    }

    @Test func anEditAfterAHostChangeKeepsItsDraft() async throws {
        let (session, _, model) = try await editor(Array(Self.text.utf8))
        let rows = model.rows.map(\.id)
        // The host changes the session behind the editor's back.
        try await session.apply(SourceEdit(base: DocumentRevision(1), range: 0..<0, replacement: "Host. "))
        model.perform(.activate(rows[2], .end))
        model.draft += " Mine."
        model.perform(.leaveContent)
        await model.settle()
        guard case .commitFailed(_, let draft, _) = model.lastError else {
            Issue.record("expected a refused commit, got \(String(describing: model.lastError))")
            return
        }
        #expect(draft == "Alpha text. Mine.")
        #expect(await session.snapshot?.revision == DocumentRevision(2), "the session took only the host edit")
    }

    // Gap 10: structural commands reach the session by intent.

    static let twins = "# Alpha\n\nSame.\n\n# Beta\n\nSame.\n"

    @Test func swappingSectionsWithTheSameParagraphMovesEveryRowWithItsContent() async throws {
        let (session, _, model) = try await editor(Array(Self.twins.utf8))
        let rows = model.rows.map(\.id)
        model.perform(.focus(rows[2]))
        model.perform(.zoomOut)
        model.perform(.focusNext)
        #expect(model.handle(.up, modifiers: .option))
        await model.settle()
        #expect(model.lastError == nil)
        let text = String(decoding: try #require(await session.snapshot).source.bytes, as: UTF8.self)
        #expect(text == "# Beta\n\nSame.\n\n# Alpha\n\nSame.\n")
        // A byte edit leaves the two equal paragraphs at their positions;
        // by intent, Beta's paragraph travels with Beta.
        #expect(model.rows.map(\.id) == [rows[2], rows[3], rows[0], rows[1]])
        #expect(rowValues(model) == (await sessionIDs(session)).map { "block-\($0)" })
    }

    @Test func movingABlockPastItsTwinKeepsBothRows() async throws {
        let (session, _, model) = try await editor(Array("Same.\n\nSame.\n\nOther.\n".utf8))
        let rows = model.rows.map(\.id)
        model.perform(.focus(rows[0]))
        #expect(model.handle(.down, modifiers: .option))
        await model.settle()
        #expect(model.lastError == nil)
        #expect(model.rows.map(\.id) == [rows[1], rows[0], rows[2]])
        #expect(model.focus == rows[0], "the moved block stays focused")
        #expect(rowValues(model) == (await sessionIDs(session)).map { "block-\($0)" })
    }

    @Test func movingToTheEndAndDuplicatingAndDeletingKeepBOMAndCRLF() async throws {
        let crlf = "One.\r\n\r\nTwo.\r\n\r\nThree.\r\n"
        let (session, _, model) = try await editor([0xEF, 0xBB, 0xBF] + Array(crlf.utf8))
        let rows = model.rows.map(\.id)
        model.perform(.focus(rows[1]))
        #expect(model.handle(.down, modifiers: .option))
        await model.settle()
        #expect(model.rows.map(\.id) == [rows[0], rows[2], rows[1]])
        #expect(model.handle(.character("d"), modifiers: .command))
        await model.settle()
        #expect(model.rows.count == 4)
        #expect(Array(model.rows.map(\.id).prefix(3)) == [rows[0], rows[2], rows[1]])
        #expect(model.handle(.delete))
        await model.settle()
        #expect(model.lastError == nil)
        let bytes = try #require(await session.snapshot).source.bytes
        #expect(bytes == [0xEF, 0xBB, 0xBF] + Array("One.\r\n\r\nThree.\r\n\r\nTwo.\r\n".utf8))
        #expect(rowValues(model) == (await sessionIDs(session)).map { "block-\($0)" })
    }
}
