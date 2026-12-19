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
