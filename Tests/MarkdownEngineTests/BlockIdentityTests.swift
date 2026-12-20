// SPDX-License-Identifier: Apache-2.0
import Foundation
import MarkdownSemantics
import MarkdownSession
import Testing

/// Block identities follow their content when the block editor moves,
/// duplicates or undoes (Docs/BlockEditorSession.md, gaps 1 to 3).
@Suite struct BlockIdentityTests {
    /// Paragraph texts in snapshot order, keyed by block identity.
    func contents(_ session: MarkdownSession) async -> [BlockID: String] {
        var result: [BlockID: String] = [:]
        for block in await session.snapshot?.blocks ?? [] { result[block.id] = await session.source(of: block.id) }
        return result
    }

    /// One edit replacing the bytes of `old` in the current source with `new`.
    @discardableResult
    func replace(_ old: String, with new: String, in session: MarkdownSession) async throws -> BlockDelta {
        let snapshot = try #require(await session.snapshot)
        let text = String(decoding: snapshot.source.bytes, as: UTF8.self)
        let range = try #require(text.range(of: old))
        let lower = text.utf8.distance(from: text.startIndex, to: range.lowerBound)
        let edit = SourceEdit(base: snapshot.revision, range: lower..<(lower + old.utf8.count), replacement: new)
        return try await session.apply(edit)
    }

    /// The snapshot after the edits describes the same blocks as a fresh read.
    func expectFreshParseAgrees(_ session: MarkdownSession) async throws {
        let snapshot = try #require(await session.snapshot)
        let fresh = try DocumentSnapshot.read(snapshot.source, revision: snapshot.revision, profile: .viewMarkdownV1)
        #expect(snapshot.blocks.map(\.kind) == fresh.blocks.map(\.kind))
        #expect(snapshot.blocks.map(\.span) == fresh.blocks.map(\.span))
        #expect(snapshot.blocks.map(\.contentDigest) == fresh.blocks.map(\.contentDigest))
        #expect(snapshot.blocks.map(\.headingLevel) == fresh.blocks.map(\.headingLevel))
    }

    static let sections = "Intro.\n\n# A\n\nAlpha one.\n\nAlpha two.\n\n# B\n\nBeta.\n\n# C\n\nGamma.\n"

    @Test func movingASectionPastItsSiblingKeepsEveryIdentity() async throws {
        let session = MarkdownSession()
        try await session.open(SourceText(Self.sections))
        let before = await contents(session)
        let order = try #require(await session.snapshot).blocks.map(\.id)

        // The editor's section move: one edit swapping two adjacent runs.
        let delta = try await replace(
            "# A\n\nAlpha one.\n\nAlpha two.\n\n# B\n\nBeta.", with: "# B\n\nBeta.\n\n# A\n\nAlpha one.\n\nAlpha two.",
            in: session)

        #expect(await contents(session) == before, "every identity keeps its content")
        #expect(delta.inserted.isEmpty && delta.removed.isEmpty && delta.changed.isEmpty)
        #expect(Set(delta.unchanged) == Set(order))
        let b = order[4], beta = order[5]
        #expect(delta.moved == [b, beta], "the shorter section is the one that moved")
        let after = try #require(await session.snapshot).blocks.map(\.id)
        #expect(after == [order[0], b, beta, order[1], order[2], order[3], order[6], order[7]])
        try await expectFreshParseAgrees(session)
    }

    @Test func undoingAMoveRestoresOrderAndIdentities() async throws {
        let session = MarkdownSession()
        try await session.open(SourceText(Self.sections))
        let order = try #require(await session.snapshot).blocks.map(\.id)
        try await replace("Alpha one.\n\nAlpha two.", with: "Alpha two.\n\nAlpha one.", in: session)
        // The host's undo: the inverse bytes against the current revision.
        let undo = try await replace("Alpha two.\n\nAlpha one.", with: "Alpha one.\n\nAlpha two.", in: session)
        #expect(try #require(await session.snapshot).blocks.map(\.id) == order)
        #expect(undo.moved.count == 1 && undo.changed.isEmpty && undo.inserted.isEmpty)
    }

    @Test func aDuplicateIsNewAndKeepsItsIdentityWhenMoved() async throws {
        let session = MarkdownSession()
        try await session.open(SourceText("Top.\n\nCopy me.\n\nBottom.\n"))
        let order = try #require(await session.snapshot).blocks.map(\.id)

        let duplicate = try await replace("Copy me.", with: "Copy me.\n\nCopy me.", in: session)
        #expect(duplicate.inserted.count == 1 && duplicate.removed.isEmpty && duplicate.moved.isEmpty)
        let copy = try #require(duplicate.inserted.first)
        #expect(try #require(await session.snapshot).blocks.map(\.id) == [order[0], order[1], copy, order[2]])

        // Move the copy below "Bottom.".
        let move = try await replace("Copy me.\n\nBottom.", with: "Bottom.\n\nCopy me.", in: session)
        #expect(try #require(await session.snapshot).blocks.map(\.id) == [order[0], order[1], order[2], copy])
        #expect(move.changed.isEmpty && move.inserted.isEmpty && move.removed.isEmpty)
        #expect(move.moved.count == 1)
        try await expectFreshParseAgrees(session)
    }

    @Test func aBlockMovedAndEditedInOneStepKeepsItsIdentity() async throws {
        let session = MarkdownSession()
        try await session.open(SourceText("# H\n\nFirst.\n\nSecond.\n\nEnd.\n"))
        let order = try #require(await session.snapshot).blocks.map(\.id)
        let delta = try await replace("First.\n\nSecond.", with: "Second.\n\nFirst, edited.", in: session)
        #expect(try #require(await session.snapshot).blocks.map(\.id) == [order[0], order[2], order[1], order[3]])
        #expect(delta.changed == [order[1]])
        #expect(delta.moved.count == 1)
    }

    @Test func aPlainEditStillKeepsTheEditedBlock() async throws {
        let session = MarkdownSession()
        try await session.open(SourceText("One.\n\nTwo.\n\nThree.\n"))
        let order = try #require(await session.snapshot).blocks.map(\.id)
        let delta = try await replace("Two.", with: "Two, longer.", in: session)
        #expect(try #require(await session.snapshot).blocks.map(\.id) == order)
        #expect(delta.changed == [order[1]] && delta.moved.isEmpty)
    }

    @Test func aPendingRenderFollowsItsMovedBlock() async throws {
        let math = MathDouble()
        let session = MarkdownSession(providers: [math])
        try await session.open(SourceText("Plain.\n\nSee $x^2$.\n\nLast.\n"))
        let formula = try #require(await session.snapshot?.occurrences.first { $0.kind == .inlineMath })
        let ticket = try #require(await session.requestRender(formula.id))
        let delta = try await replace("Plain.\n\nSee $x^2$.", with: "See $x^2$.\n\nPlain.", in: session)
        #expect(delta.cancelledRequests.isEmpty, "the occurrence moved with its block")
        let result = await session.run(ticket, providers: [math])
        guard case .accepted(let bound) = await session.deliver(result, for: ticket) else {
            Issue.record("the moved block's result was refused")
            return
        }
        #expect(bound.map(\.block) == [formula.id.block])
    }

    @Test func headingLevelsDescribeSections() throws {
        let snapshot = try DocumentSnapshot.read(
            SourceText("# One\n\nText.\n\n## Two\n\nSetext\n---\n"), revision: DocumentRevision(1),
            profile: .viewMarkdownV1)
        #expect(snapshot.blocks.map(\.headingLevel) == [1, nil, 2, 2])
    }

    @Test func movedIsTheSmallestSetThatRestoresTheOrder() {
        let ids = (1...6).map { BlockID(UInt64($0)) }
        #expect(BlockOrder.moved(from: ids, to: ids).isEmpty)
        #expect(BlockOrder.moved(from: ids, to: [ids[5]] + ids[0..<5]) == [ids[5]])
        #expect(BlockOrder.moved(from: ids, to: ids.reversed()).count == 5)
        #expect(BlockOrder.moved(from: ids, to: [ids[1], ids[0], BlockID(9)]).count == 1, "inserted blocks are not moves")
    }

    // MARK: Structural edits with intent

    func ids(_ session: MarkdownSession) async throws -> [BlockID] {
        try #require(await session.snapshot).blocks.map(\.id)
    }

    func text(_ session: MarkdownSession) async throws -> String {
        String(decoding: try #require(await session.snapshot).source.bytes, as: UTF8.self)
    }

    @Test func aStructuralSectionMoveKeepsIdentitiesOfEqualBlocks() async throws {
        let session = MarkdownSession()
        try await session.open(SourceText("# A\n\nTODO.\n\n# B\n\nTODO.\n"))
        let order = try await ids(session)
        // Bytes alone are ambiguous here: both sections hold "TODO.".
        let delta = try await session.apply(.move([order[2], order[3]], before: order[0]), base: DocumentRevision(1))
        #expect(try await text(session) == "# B\n\nTODO.\n\n# A\n\nTODO.\n")
        #expect(try await ids(session) == [order[2], order[3], order[0], order[1]])
        #expect(delta.changed.isEmpty && delta.inserted.isEmpty && delta.removed.isEmpty)
        #expect(delta.moved.count == 2)
        try await expectFreshParseAgrees(session)
    }

    @Test func aStructuralMoveKeepsBOMCRLFAndTheTrailingBytes() async throws {
        let session = MarkdownSession()
        let source = [0xEF, 0xBB, 0xBF] + Array("One.\r\n\r\nTwo.\r\n\r\nThree.".utf8)
        try await session.open(SourceText(bytes: source))
        let order = try await ids(session)
        try await session.apply(.move([order[0]], before: nil), base: DocumentRevision(1))
        let bytes = try #require(await session.snapshot).source.bytes
        #expect(bytes == [0xEF, 0xBB, 0xBF] + Array("Two.\r\n\r\nThree.\r\n\r\nOne.".utf8))
        #expect(try await ids(session) == [order[1], order[2], order[0]])
        try await expectFreshParseAgrees(session)
    }

    @Test func structuralDuplicateDeleteAndInsertKeepUntouchedIdentities() async throws {
        let session = MarkdownSession()
        try await session.open(SourceText("A.\n\nB.\n\nC.\n"))
        let order = try await ids(session)

        let duplicate = try await session.apply(.duplicate([order[0], order[1]]), base: DocumentRevision(1))
        #expect(try await text(session) == "A.\n\nB.\n\nA.\n\nB.\n\nC.\n")
        #expect(duplicate.inserted.count == 2 && duplicate.moved.isEmpty)
        #expect(try await ids(session) == [order[0], order[1]] + duplicate.inserted + [order[2]])

        let delete = try await session.apply(.delete(duplicate.inserted), base: DocumentRevision(2))
        #expect(try await text(session) == "A.\n\nB.\n\nC.\n")
        #expect(Set(delete.removed) == Set(duplicate.inserted))
        #expect(try await ids(session) == order)

        let last = try await session.apply(.delete([order[2]]), base: DocumentRevision(3))
        #expect(try await text(session) == "A.\n\nB.\n")
        #expect(last.removed == [order[2]])

        let insert = try await session.apply(.insert("# New\n\nText.", after: order[0]), base: DocumentRevision(4))
        #expect(try await text(session) == "A.\n\n# New\n\nText.\n\nB.\n")
        #expect(insert.inserted.count == 2)
        #expect(try await ids(session) == [order[0]] + insert.inserted + [order[1]])

        let first = try await session.apply(.insert("Zero.", after: nil), base: DocumentRevision(5))
        #expect(try await text(session) == "Zero.\n\nA.\n\n# New\n\nText.\n\nB.\n")
        #expect(first.inserted.count == 1)
        try await expectFreshParseAgrees(session)
    }

    @Test func structuralEditsRefuseUnknownRunsAndStaleBases() async throws {
        let session = MarkdownSession()
        try await session.open(SourceText("A.\n\nB.\n\nC.\n"))
        let order = try await ids(session)
        await #expect(throws: SessionError.invalidBlocks) {
            try await session.apply(.move([order[0], order[2]], before: nil), base: DocumentRevision(1))
        }
        await #expect(throws: SessionError.invalidBlocks) {
            try await session.apply(.move([order[0], order[1]], before: order[1]), base: DocumentRevision(1))
        }
        await #expect(throws: SessionError.invalidBlocks) {
            try await session.apply(.delete([BlockID(99)]), base: DocumentRevision(1))
        }
        await #expect(throws: SessionError.staleBase(expected: DocumentRevision(1), actual: DocumentRevision(7))) {
            try await session.apply(.delete([order[0]]), base: DocumentRevision(7))
        }
        #expect(try await ids(session) == order)
    }

    @Test func insertingIntoAnEmptyDocumentWritesOneBlock() async throws {
        let session = MarkdownSession()
        try await session.open(SourceText(""))
        let delta = try await session.apply(.insert("Hello.", after: nil), base: DocumentRevision(1))
        #expect(try await text(session) == "Hello.\n")
        #expect(delta.inserted.count == 1)
    }
}
