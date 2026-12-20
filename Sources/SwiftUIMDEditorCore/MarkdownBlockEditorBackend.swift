// SPDX-License-Identifier: Apache-2.0
import SwiftUIMDCore

/// One revision as a block editor shows it: the prepared document and,
/// when the backend reconciles block identities itself, one identity per
/// top-level block.
public struct MarkdownBlockEditorRevision: Sendable {
    /// The prepared document of the revision.
    public let document: PreparedMarkdownDocument
    /// The identity of each block of ``document``, in order; nil entries
    /// for blocks the backend does not track. Nil when the editor should
    /// reconcile identities itself by content key and position.
    public let identities: [UInt64?]?

    public init(document: PreparedMarkdownDocument, identities: [UInt64?]? = nil) {
        self.document = document
        self.identities = identities
    }
}

/// Applies a block editor's source edits and returns the next revision.
///
/// The editor builds every edit against the revision it shows and applies
/// edits one at a time, in order. A backend refuses an edit whose base is
/// not its current revision; the editor then keeps the draft and reports
/// the failure.
public protocol MarkdownBlockEditorBackend: Sendable {
    /// Applies `edit`, made against `base`, and returns the new revision.
    func apply(_ edit: MarkdownSourceEdit, to base: PreparedMarkdownDocument) async throws
        -> MarkdownBlockEditorRevision
}

/// The editor's own backend: windowed re-preparation of the document
/// (`MarkdownPreparer.prepare(_:applyingTo:)`) off the main actor, with
/// identities reconciled by the editor.
public struct MarkdownPreparerBackend: MarkdownBlockEditorBackend {
    public let preparer: MarkdownPreparer

    public init(preparer: MarkdownPreparer = MarkdownPreparer()) {
        self.preparer = preparer
    }

    public func apply(_ edit: MarkdownSourceEdit, to base: PreparedMarkdownDocument) async throws
        -> MarkdownBlockEditorRevision
    {
        let preparer = self.preparer
        let document = try await Task.detached(priority: .userInitiated) {
            try preparer.prepare(edit, applyingTo: base)
        }.value
        return MarkdownBlockEditorRevision(document: document)
    }
}

/// A structural command of a block editor by intent, over the backend's own
/// block identities (``MarkdownBlockEditorRevision/identities``). Every run
/// is contiguous and in document order.
public enum MarkdownBlockStructuralEdit: Sendable, Hashable {
    /// Moves the run before the block `before`, or to the end when nil.
    case move([UInt64], before: UInt64?)
    /// Inserts a copy of the run right after it.
    case duplicate([UInt64])
    /// Removes the run.
    case delete([UInt64])
}

/// A backend that applies structural commands by intent, so every block
/// keeps its identity with its content, also where blocks have the same
/// content (Docs/BlockEditorSession.md, gap 10). The editor sends move,
/// duplicate and delete here when every block involved has a backend
/// identity, and the byte edit of ``MarkdownBlockEditorBackend`` otherwise.
public protocol MarkdownStructuralEditorBackend: MarkdownBlockEditorBackend {
    /// Applies `edit`, made against `base`, and returns the new revision.
    func apply(_ edit: MarkdownBlockStructuralEdit, to base: PreparedMarkdownDocument) async throws
        -> MarkdownBlockEditorRevision
}
