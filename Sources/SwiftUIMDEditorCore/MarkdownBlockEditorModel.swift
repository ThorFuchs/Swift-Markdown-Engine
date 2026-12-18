// SPDX-License-Identifier: Apache-2.0
import Foundation
import Observation
import SwiftUIMDCore

/// Why a block editor could not apply a draft. The draft is never lost: it
/// is carried here and, where possible, bound to the editor again.
public enum MarkdownBlockEditorError: Error, Sendable, Equatable {
    /// Preparing the edited document failed (for example, it grew past
    /// ``MarkdownPreparer/maximumInputBytes``). `draft` is the unapplied
    /// source of `block`.
    case commitFailed(block: MarkdownBlockID, draft: String, reason: String)
    /// The block being edited was merged into another block by an earlier
    /// commit that finished while it was edited. `draft` is its unapplied
    /// source.
    case editedBlockReplaced(draft: String)
}

/// A request to put the caret of the source editor somewhere. A new
/// `generation` is a new request, even for the same block and placement.
public struct BlockCaretRequest: Sendable, Hashable {
    public let block: MarkdownBlockID
    public let placement: BlockCaretPlacement
    public let generation: Int
}

/// A request to scroll a block into view, by the smallest distance.
public struct BlockRevealRequest: Sendable, Hashable {
    public let block: MarkdownBlockID
    public let generation: Int
}

/// The state of a block editor: the document, one row per top-level block
/// with a stable identity, the structural responder (mode, focus, range;
/// ADR ED-02) and the draft of the block whose source is being edited.
///
/// Portable and independent of rendering. Every command is decided and
/// applied synchronously on the main actor; leaving a block never waits for
/// its edit to be applied. The edit is applied in the background, in order,
/// with the windowed re-preparation of the document
/// (`MarkdownPreparer.prepare(_:applyingTo:)`); until then the block shows
/// its draft (``source(of:)``). Nothing is parsed while typing, and nothing
/// is parsed when a block is left unchanged.
@MainActor
@Observable
public final class MarkdownBlockEditorModel {
    /// The current document; changes only when an edit is applied or the
    /// host replaces it.
    public private(set) var document: PreparedMarkdownDocument
    /// One row per top-level block, with identities stable across edits.
    public private(set) var rows: [MarkdownBlockRow]
    /// Mode, focus and range.
    public private(set) var navigator: BlockNavigator
    /// The key bindings of the structural responder.
    public var keymap = BlockKeymap()
    /// The source of the block being edited, as edited so far.
    public var draft: String = ""
    /// Where the source editor should put its caret, once per generation.
    public private(set) var caretRequest: BlockCaretRequest?
    /// Which block the host should scroll into view, once per generation.
    public private(set) var revealRequest: BlockRevealRequest?
    /// The last edit that could not be applied, with its draft.
    public private(set) var lastError: MarkdownBlockEditorError?
    /// Drafts that are being applied, by block.
    public private(set) var pendingSources: [MarkdownBlockID: String] = [:]

    @ObservationIgnored private var model: MarkdownDocumentModel
    @ObservationIgnored private var original = ""
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var epoch = 0
    @ObservationIgnored private var pendingTokens: [MarkdownBlockID: Int] = [:]
    @ObservationIgnored private var chain: Task<Void, Never>?
    @ObservationIgnored private let preparer = MarkdownPreparer()

    public init(document: PreparedMarkdownDocument, policy: BlockNavigationPolicy = .semantic) {
        let model = MarkdownDocumentModel(document)
        self.model = model
        self.document = document
        self.rows = model.rows
        self.navigator = BlockNavigator(blocks: model.rows.map(\.id), policy: policy)
    }

    // MARK: State

    public var mode: BlockEditorMode { navigator.mode }
    public var focus: MarkdownBlockID? { navigator.focus }
    public var anchor: MarkdownBlockID? { navigator.anchor }
    /// The block whose source is bound to the editor, if any.
    public var activeBlock: MarkdownBlockID? { navigator.editing }

    /// How the caret leaves a block across its first or last line.
    public var policy: BlockNavigationPolicy {
        get { navigator.policy }
        set { navigator.policy = newValue }
    }

    /// Whether the active block's draft differs from its source.
    public var hasChanges: Bool { activeBlock != nil && draft != original }

    /// Whether edits are still being applied.
    public var isApplying: Bool { !pendingSources.isEmpty }

    /// Whether a block is the focus or part of the selected range.
    public func isSelected(_ id: MarkdownBlockID) -> Bool { navigator.isSelected(id) }

    /// The current source of a block: its draft while it is edited or being
    /// applied, otherwise its source in ``document``.
    public func source(of id: MarkdownBlockID) -> String {
        if id == activeBlock { return draft }
        return storedSource(of: id)
    }

    /// The source of a block apart from the active draft.
    private func storedSource(of id: MarkdownBlockID) -> String {
        if let pending = pendingSources[id] { return pending }
        guard let row = model.row(id) else { return "" }
        return document.source(of: row.block).map(String.init) ?? ""
    }

    // MARK: Commands

    /// Performs a structural command. Returns false when it does nothing
    /// (for example, moving past the last block).
    @discardableResult
    public func perform(_ command: BlockEditorCommand) -> Bool {
        guard let step = navigator.step(for: command) else { return false }
        if step.commitsDraft, let id = activeBlock { finishEditing(id) }
        navigator.apply(step)
        if step.mode == .content, let focus = step.focus { bind(focus, caret: step.caret ?? .start) }
        if step.reveal, let focus = step.focus {
            generation += 1
            revealRequest = BlockRevealRequest(block: focus, generation: generation)
        }
        return true
    }

    /// Handles a key press of the structural responder. Returns false when
    /// the key is not bound in the current mode, so the host can let it
    /// through.
    @discardableResult
    public func handle(_ key: BlockEditorKey, modifiers: BlockEditorModifiers = []) -> Bool {
        guard let command = keymap.command(for: key, modifiers: modifiers, in: mode) else { return false }
        perform(command)
        return true
    }

    /// Starts editing `id` with the caret at its start, and waits until
    /// earlier edits are applied.
    public func activate(_ id: MarkdownBlockID) async {
        perform(.activate(id, .start))
        await settle()
    }

    /// Leaves the active block, focusing it, and waits until its edit is
    /// applied.
    public func commit() async {
        perform(.leaveContent)
        await settle()
    }

    /// Waits until every edit is applied.
    public func settle() async {
        while let chain {
            await chain.value
            if self.chain == chain { self.chain = nil }
        }
    }

    /// Leaves the active block and drops its draft.
    public func cancel() {
        guard activeBlock != nil else { return }
        navigator.apply(BlockEditorStep(mode: .block, focus: focus, anchor: nil,
                                        commitsDraft: false, caret: nil, reveal: false))
        draft = ""
        original = ""
    }

    /// Forgets ``lastError``.
    public func dismissError() { lastError = nil }

    /// Replaces the document (for example, after the file changed on disk).
    /// The active block is left without applying its draft, edits being
    /// applied are dropped; rows whose content is unchanged keep their
    /// identity.
    public func replace(with document: PreparedMarkdownDocument) {
        cancel()
        epoch += 1
        chain = nil
        pendingSources = [:]
        pendingTokens = [:]
        model.update(to: document)
        adopt()
    }

    // MARK: Editing

    private func bind(_ id: MarkdownBlockID, caret: BlockCaretPlacement) {
        let source = storedSource(of: id)
        original = source
        draft = source
        generation += 1
        caretRequest = BlockCaretRequest(block: id, placement: caret, generation: generation)
    }

    private func finishEditing(_ id: MarkdownBlockID) {
        let edited = draft
        let changed = edited != original
        draft = ""
        original = ""
        guard changed else { return }
        generation += 1
        let token = generation
        pendingSources[id] = edited
        pendingTokens[id] = token
        let previous = chain
        let epoch = self.epoch
        chain = Task { @MainActor [weak self] in
            await previous?.value
            await self?.apply(edited, to: id, token: token, epoch: epoch)
        }
    }

    private func apply(_ edited: String, to id: MarkdownBlockID, token: Int, epoch: Int) async {
        guard epoch == self.epoch else { return }
        // A later draft of the same block replaces this one.
        guard pendingTokens[id] == token else { return }
        guard let row = model.row(id), let range = row.block.utf8Range else {
            settle(id, token: token)
            return
        }
        let edit = MarkdownSourceEdit(utf8Range: range.lowerBound..<range.upperBound, replacement: edited)
        let base = model.document
        let preparer = self.preparer
        let result: Result<PreparedMarkdownDocument, any Error> = await Task.detached(priority: .userInitiated) {
            Result { try preparer.prepare(edit, applyingTo: base) }
        }.value
        guard epoch == self.epoch else { return }
        guard model.document.revision == base.revision else {
            settle(id, token: token)
            return
        }
        switch result {
        case .success(let next):
            model.update(to: next)
            settle(id, token: token)
            let wasEditing = activeBlock != nil
            adopt()
            if wasEditing, activeBlock == nil {
                // An earlier edit absorbed the block being edited.
                lastError = .editedBlockReplaced(draft: draft)
                draft = ""
                original = ""
            }
        case .failure(let error):
            settle(id, token: token)
            if activeBlock == nil, model.row(id) != nil {
                // D01: a failed commit keeps its draft in the editor.
                let source = storedSource(of: id)
                navigator.apply(BlockEditorStep(mode: .content, focus: id, anchor: nil,
                                                commitsDraft: false, caret: nil, reveal: true))
                original = source
                draft = edited
                generation += 1
                caretRequest = BlockCaretRequest(block: id, placement: .end, generation: generation)
                revealRequest = BlockRevealRequest(block: id, generation: generation)
            }
            lastError = .commitFailed(block: id, draft: edited, reason: String(describing: error))
        }
    }

    private func settle(_ id: MarkdownBlockID, token: Int) {
        guard pendingTokens[id] == token else { return }
        pendingTokens[id] = nil
        pendingSources[id] = nil
    }

    private func adopt() {
        document = model.document
        rows = model.rows
        navigator.setBlocks(rows.map(\.id))
    }
}
