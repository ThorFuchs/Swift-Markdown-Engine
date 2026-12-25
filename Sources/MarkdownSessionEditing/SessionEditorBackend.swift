// SPDX-License-Identifier: Apache-2.0
import Foundation
import MarkdownSemantics
import MarkdownSession
import SwiftUIMDCore
import SwiftUIMDEditorCore

/// Why the session backend refused an edit. The session is unchanged.
public enum SessionEditorBackendError: Error, Sendable, Hashable {
    /// The edit was built against a document this backend did not hand
    /// out, or not its latest one.
    case unknownBase
    /// The session has no document yet.
    case noDocument
}

/// A block editor backend over a ``MarkdownSession`` (Docs/BlockEditorSession.md).
///
/// The session owns the original bytes, revisions and block identities;
/// the editor keeps mode, focus, drafts and slots. Every row of the editor
/// takes the session's ``BlockID`` as its identity, so moved blocks keep
/// their rows. The editor's offsets are offsets into the prepared parser
/// text; the backend maps them to original bytes and writes inserted line
/// endings in the document's style, so a BOM and CRLF stay intact.
public actor SessionEditorBackend: MarkdownStructuralEditorBackend {
    public let session: MarkdownSession
    private let preparer: MarkdownPreparer
    private var handedOut: (document: UUID, revision: DocumentRevision)?

    /// A backend over an open session.
    public init(session: MarkdownSession, preparer: MarkdownPreparer = MarkdownPreparer()) {
        self.session = session
        self.preparer = preparer
    }

    /// The session's current revision, prepared for the editor.
    public func currentRevision() async throws -> MarkdownBlockEditorRevision {
        try handOut(await session.nativePreparation(using: preparer))
    }

    private func handOut(_ preparation: NativePreparation?) throws -> MarkdownBlockEditorRevision {
        guard let preparation else { throw SessionEditorBackendError.noDocument }
        // The editor computes byte ranges from its blocks, so it gets the
        // fresh document of this revision; the identities come from the
        // session's reconciliation.
        handedOut = (preparation.document.revision, preparation.revision)
        return MarkdownBlockEditorRevision(
            document: preparation.document, identities: preparation.blocks.map { $0.blockID?.rawValue })
    }

    public func apply(_ edit: MarkdownSourceEdit, to base: PreparedMarkdownDocument) async throws
        -> MarkdownBlockEditorRevision
    {
        guard let handedOut, handedOut.document == base.revision else { throw SessionEditorBackendError.unknownBase }
        guard let snapshot = await session.snapshot else { throw SessionEditorBackendError.noDocument }
        let source = snapshot.source
        let range = source.originalRange(ofParserRange: edit.utf8Range)
        return try handOut(
            await session.apply(
                SourceEdit(base: handedOut.revision, range: range, replacement: Self.lineEndings(edit.replacement, source)),
                preparingWith: preparer))
    }

    /// Moves, duplicates and deletes by intent (`StructuralEdit`): the
    /// session writes the bytes from its own spans and every block keeps its
    /// identity with its content, also where blocks have the same content.
    public func apply(_ edit: MarkdownBlockStructuralEdit, to base: PreparedMarkdownDocument) async throws
        -> MarkdownBlockEditorRevision
    {
        guard let handedOut, handedOut.document == base.revision else { throw SessionEditorBackendError.unknownBase }
        let structural: StructuralEdit = switch edit {
        case .move(let run, let before): .move(run.map(BlockID.init), before: before.map(BlockID.init))
        case .duplicate(let run): .duplicate(run.map(BlockID.init))
        case .delete(let run): .delete(run.map(BlockID.init))
        }
        return try handOut(await session.apply(structural, base: handedOut.revision, preparingWith: preparer))
    }

    /// LF in editor text becomes the document's own line ending.
    static func lineEndings(_ text: String, _ source: SourceText) -> String {
        switch source.lineEndings {
        case .crlf: text.replacingOccurrences(of: "\n", with: "\r\n")
        case .cr: text.replacingOccurrences(of: "\n", with: "\r")
        default: text
        }
    }
}
