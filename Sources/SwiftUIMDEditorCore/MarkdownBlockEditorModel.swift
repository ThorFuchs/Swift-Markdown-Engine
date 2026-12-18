// SPDX-License-Identifier: Apache-2.0
import Foundation
import Observation
import SwiftUIMDCore

/// Why a block editor could not apply an edit. A draft is never lost: it
/// is carried here and, where possible, bound to the editor again.
public enum MarkdownBlockEditorError: Error, Sendable, Equatable {
    /// Preparing the edited document failed (for example, it grew past
    /// ``MarkdownPreparer/maximumInputBytes``). `draft` is the unapplied
    /// source of `block`.
    case commitFailed(block: MarkdownBlockID, draft: String, reason: String)
    /// The block being edited was merged into another block by an earlier
    /// edit that finished while it was edited. `draft` is its unapplied
    /// source.
    case editedBlockReplaced(draft: String)
    /// A structural command (insert, delete, move, duplicate) could not be
    /// applied; the document is unchanged.
    case structureFailed(reason: String)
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

/// A provisional row for a new block, not part of the document until its
/// text is applied (D01: a slot writes nothing and makes no history; an
/// empty slot disappears when it is left).
public struct BlockInsertionSlot: Sendable, Hashable, Identifiable {
    public let id: MarkdownBlockID
    /// The block it follows, or nil at the start of the document.
    public let after: MarkdownBlockID?
}

/// The state of a block editor: the document, one row per top-level block
/// with a stable identity, the structural responder (mode, focus, range;
/// ADR ED-02), the draft of the block whose source is being edited,
/// insertion slots and the block launcher.
///
/// Portable and independent of rendering. Every command is decided and
/// applied synchronously on the main actor; leaving a block never waits for
/// its edit. Edits and structural commands are applied in the background,
/// in order, with the windowed re-preparation of the document
/// (`MarkdownPreparer.prepare(_:applyingTo:)`); until then a block shows its
/// draft (``source(of:)``). Nothing is parsed while typing, and nothing is
/// parsed when a block is left unchanged.
@MainActor
@Observable
public final class MarkdownBlockEditorModel {
    /// The current document; changes only when an edit is applied or the
    /// host replaces it.
    public private(set) var document: PreparedMarkdownDocument
    /// One row per top-level block, with identities stable across edits.
    public private(set) var rows: [MarkdownBlockRow]
    /// Rows for new blocks that are not part of the document yet.
    public private(set) var slots: [BlockInsertionSlot] = []
    /// Mode, focus and range over rows and slots.
    public private(set) var navigator: BlockNavigator
    /// The key bindings of the structural responder.
    public var keymap = BlockKeymap()
    /// The source of the block being edited, as edited so far.
    public var draft: String = "" {
        didSet { if draft != oldValue { draftDidChange() } }
    }
    /// The block launcher or slash palette of the slot being edited.
    public private(set) var palette: BlockPalette?
    /// Where the source editor should put its caret, once per generation.
    public private(set) var caretRequest: BlockCaretRequest?
    /// Which block the host should scroll into view, once per generation.
    public private(set) var revealRequest: BlockRevealRequest?
    /// The last edit that could not be applied, with its draft.
    public private(set) var lastError: MarkdownBlockEditorError?
    /// Drafts that are being applied, by block or slot.
    public private(set) var pendingSources: [MarkdownBlockID: String] = [:]
    /// The number of structural commands being applied.
    public private(set) var pendingStructure = 0

    @ObservationIgnored private var model: MarkdownDocumentModel
    @ObservationIgnored private var original = ""
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var nextSlot: UInt64 = 0
    @ObservationIgnored private var epoch = 0
    @ObservationIgnored private var pendingTokens: [MarkdownBlockID: Int] = [:]
    @ObservationIgnored private var chain: Task<Void, Never>?
    @ObservationIgnored private var choosing = false
    @ObservationIgnored private let preparer = MarkdownPreparer()
    @ObservationIgnored private let templates: [BlockTemplate]

    public init(document: PreparedMarkdownDocument, policy: BlockNavigationPolicy = .semantic,
                templates: [BlockTemplate] = BlockTemplate.standard) {
        let model = MarkdownDocumentModel(document)
        self.model = model
        self.document = document
        self.rows = model.rows
        self.templates = templates
        self.navigator = BlockNavigator(blocks: model.rows.map(\.id), policy: policy)
    }

    // MARK: State

    public var mode: BlockEditorMode { navigator.mode }
    public var focus: MarkdownBlockID? { navigator.focus }
    public var anchor: MarkdownBlockID? { navigator.anchor }
    /// The block or slot whose source is bound to the editor, if any.
    public var activeBlock: MarkdownBlockID? { navigator.editing }

    /// How the caret leaves a block across its first or last line.
    public var policy: BlockNavigationPolicy {
        get { navigator.policy }
        set { navigator.policy = newValue }
    }

    /// Whether the active block's draft differs from its source.
    public var hasChanges: Bool { activeBlock != nil && draft != original }

    /// Whether edits or structural commands are still being applied.
    public var isApplying: Bool { !pendingSources.isEmpty || pendingStructure > 0 }

    /// Whether a block is the focus or part of the selected range.
    public func isSelected(_ id: MarkdownBlockID) -> Bool { navigator.isSelected(id) }

    /// The slots that follow a block (nil: those at the start).
    public func slots(after id: MarkdownBlockID?) -> [BlockInsertionSlot] {
        slots.isEmpty ? [] : slots.filter { $0.after == id }
    }

    /// The current source of a block or slot: its draft while it is edited
    /// or being applied, otherwise its source in ``document``.
    public func source(of id: MarkdownBlockID) -> String {
        if id == activeBlock { return draft }
        return storedSource(of: id)
    }

    /// The source of the focused block or the range, for copying; blocks
    /// keep the blank lines between them.
    public func selectedSource() -> String? {
        guard let positions = documentPositions(of: selectedIDs()) else { return nil }
        return BlockSourceEdits.source(of: positions, in: document)
    }

    // MARK: Commands

    /// Performs a command. Returns false when it does nothing (for example,
    /// moving past the last block).
    @discardableResult
    public func perform(_ command: BlockEditorCommand) -> Bool {
        if palette != nil, let handled = performInPalette(command) { return handled }
        switch command {
        case .insert(let before): return openSlot(before: before)
        case .deleteBlocks: return structure(.delete(selectedIDs()))
        case .moveBlocks(let up): return structure(.move(selectedIDs(), up: up))
        case .duplicateBlocks: return structure(.duplicate(selectedIDs()))
        default: break
        }
        guard let step = navigator.step(for: command) else { return false }
        if step.commitsDraft, let id = activeBlock { finishEditing(id) }
        navigator.apply(step)
        if step.mode == .content, let focus = step.focus { bind(focus, caret: step.caret ?? .start) }
        if step.reveal, let focus = step.focus { reveal(focus) }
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

    /// Inserts `text` (one or more blocks of Markdown) after the focus or
    /// range, for pasting.
    @discardableResult
    public func insert(_ text: String) -> Bool {
        guard mode != .content, !text.isEmpty else { return false }
        let slot = makeSlot(after: insertionPoint(before: false))
        navigator.apply(BlockEditorStep(mode: .block, focus: slot.id, anchor: nil,
                                        commitsDraft: false, caret: nil, reveal: true))
        reveal(slot.id)
        pendingSources[slot.id] = text
        enqueue(.insert(slot: slot.id, text: text))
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
        palette = nil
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
        guard let id = activeBlock else { return }
        palette = nil
        navigator.apply(BlockEditorStep(mode: .block, focus: focus, anchor: nil,
                                        commitsDraft: false, caret: nil, reveal: false))
        choosing = true
        draft = ""
        choosing = false
        original = ""
        if id.isProvisional, pendingSources[id] == nil { removeSlot(id) }
    }

    /// Forgets ``lastError``.
    public func dismissError() { lastError = nil }

    /// Replaces the document (for example, after the file changed on disk
    /// or an undo). The active block is left without applying its draft;
    /// edits being applied and slots are dropped. Rows whose content is
    /// unchanged keep their identity.
    public func replace(with document: PreparedMarkdownDocument) {
        cancel()
        epoch += 1
        chain = nil
        pendingSources = [:]
        pendingTokens = [:]
        pendingStructure = 0
        slots = []
        model.update(to: document)
        adopt()
    }

    // MARK: Launcher and slash palette

    /// Opens an empty slot after (or before) the focus or range and edits
    /// it with the launcher open.
    private func openSlot(before: Bool) -> Bool {
        guard mode != .content else { return false }
        let slot = makeSlot(after: insertionPoint(before: before))
        perform(.activate(slot.id, .start))
        palette = BlockPalette(isSlash: false, templates: templates)
        return true
    }

    /// Chooses a template for the slot being edited (Return in the palette,
    /// or a click).
    public func choose(_ template: BlockTemplate) {
        guard let id = activeBlock, id.isProvisional else { return }
        palette = nil
        choosing = true
        draft = template.source
        choosing = false
        generation += 1
        caretRequest = BlockCaretRequest(block: id, placement: .offset(template.caret), generation: generation)
    }

    /// Closes the palette and keeps what was typed as source.
    public func dismissPalette() { palette = nil }

    private func performInPalette(_ command: BlockEditorCommand) -> Bool? {
        switch command {
        case .crossEdge(.top, _):
            palette?.move(by: -1)
            return true
        case .crossEdge(.bottom, _):
            palette?.move(by: 1)
            return true
        case .leaveContent:
            // Escape writes the typed text as literal source.
            palette = nil
            return true
        default:
            palette = nil
            return nil
        }
    }

    private func draftDidChange() {
        guard !choosing, let id = activeBlock, id.isProvisional else {
            if palette != nil { palette = nil }
            return
        }
        if var palette {
            if draft.contains("\n") {
                // Return chooses the selected template.
                let typed = draft.replacingOccurrences(of: "\n", with: "")
                if let template = palette.selected {
                    choose(template)
                } else {
                    self.palette = nil
                    draft = typed
                }
                return
            }
            let query: String? = palette.isSlash
                ? (draft.hasPrefix("/") ? String(draft.dropFirst()) : nil)
                : (draft.contains(" ") ? nil : draft)
            guard let query else {
                self.palette = nil
                return
            }
            palette.update(query: query)
            self.palette = palette.matches.isEmpty ? nil : palette
        } else if draft == "/" {
            palette = BlockPalette(isSlash: true, templates: templates)
        }
    }

    // MARK: Slots

    private func makeSlot(after: MarkdownBlockID?) -> BlockInsertionSlot {
        nextSlot += 1
        let slot = BlockInsertionSlot(id: .provisional(nextSlot), after: after)
        slots.append(slot)
        navigator.setBlocks(order())
        return slot
    }

    private func removeSlot(_ id: MarkdownBlockID) {
        slots.removeAll { $0.id == id }
        navigator.setBlocks(order())
    }

    /// The real block a new slot follows: the block before the range, or
    /// its last block.
    private func insertionPoint(before: Bool) -> MarkdownBlockID? {
        let ids = selectedIDs()
        guard let first = ids.first, let last = ids.last else { return rows.last?.id }
        let reference = before ? first : last
        if reference.isProvisional {
            return slots.first { $0.id == reference }?.after
        }
        if before {
            guard let index = model.index(of: reference), index > 0 else { return nil }
            return rows[index - 1].id
        }
        return reference
    }

    // MARK: Editing

    private func reveal(_ id: MarkdownBlockID) {
        generation += 1
        revealRequest = BlockRevealRequest(block: id, generation: generation)
    }

    private func storedSource(of id: MarkdownBlockID) -> String {
        if let pending = pendingSources[id] { return pending }
        guard let row = model.row(id) else { return "" }
        return document.source(of: row.block).map(String.init) ?? ""
    }

    private func bind(_ id: MarkdownBlockID, caret: BlockCaretPlacement) {
        let source = storedSource(of: id)
        original = source
        choosing = true
        draft = source
        choosing = false
        palette = nil
        generation += 1
        caretRequest = BlockCaretRequest(block: id, placement: caret, generation: generation)
    }

    private func finishEditing(_ id: MarkdownBlockID) {
        let edited = draft
        let changed = edited != original
        palette = nil
        choosing = true
        draft = ""
        choosing = false
        original = ""
        if id.isProvisional {
            // An empty slot disappears without touching the source.
            guard !edited.allSatisfy(\.isWhitespace) else {
                if pendingSources[id] == nil { removeSlot(id) }
                return
            }
        }
        guard changed else { return }
        generation += 1
        pendingSources[id] = edited
        pendingTokens[id] = generation
        enqueue(id.isProvisional ? .insert(slot: id, text: edited) : .replace(id, edited, token: generation))
    }

    /// The selected rows and slots in order: the range, or the focus.
    private func selectedIDs() -> [MarkdownBlockID] {
        guard let positions = navigator.selectedPositions else { return [] }
        return Array(navigator.blocks[positions])
    }

    /// The positions in ``document`` of the real blocks among `ids`, as one
    /// range.
    private func documentPositions(of ids: [MarkdownBlockID]) -> ClosedRange<Int>? {
        let indices = ids.compactMap { model.index(of: $0) }
        guard let low = indices.min(), let high = indices.max() else { return nil }
        return low...high
    }

    // MARK: Applying edits

    private enum Operation {
        case replace(MarkdownBlockID, String, token: Int)
        case insert(slot: MarkdownBlockID, text: String)
        case delete([MarkdownBlockID])
        case move([MarkdownBlockID], up: Bool)
        case duplicate([MarkdownBlockID])
    }

    private func structure(_ operation: Operation) -> Bool {
        guard mode != .content else { return false }
        switch operation {
        case .delete(let ids), .move(let ids, _), .duplicate(let ids):
            // Slots in the range are UI only: deleting drops them.
            if case .delete = operation {
                for id in ids where id.isProvisional && pendingSources[id] == nil { removeSlot(id) }
            }
            guard documentPositions(of: ids) != nil else { return false }
        default:
            break
        }
        pendingStructure += 1
        enqueue(operation)
        return true
    }

    private func enqueue(_ operation: Operation) {
        let previous = chain
        let epoch = self.epoch
        chain = Task { @MainActor [weak self] in
            await previous?.value
            await self?.run(operation, epoch: epoch)
        }
    }

    private func run(_ operation: Operation, epoch: Int) async {
        guard epoch == self.epoch else { return }
        let base = model.document
        let edit: MarkdownSourceEdit?
        switch operation {
        case .replace(let id, let text, let token):
            // A later draft of the same block replaces this one.
            guard pendingTokens[id] == token else { return }
            edit = model.row(id).flatMap { BlockSourceEdits.range($0.block) }
                .map { MarkdownSourceEdit(utf8Range: $0, replacement: text) }
        case .insert(let slot, let text):
            let after = slots.first { $0.id == slot }?.after
            edit = BlockSourceEdits.insert(text, after: after.flatMap { model.index(of: $0) }, in: base)
        case .delete(let ids):
            edit = documentPositions(of: ids).flatMap { BlockSourceEdits.delete($0, in: base) }
        case .move(let ids, let up):
            edit = documentPositions(of: ids).flatMap { BlockSourceEdits.move($0, up: up, in: base) }
        case .duplicate(let ids):
            edit = documentPositions(of: ids).flatMap { BlockSourceEdits.duplicate($0, in: base) }
        }
        guard let edit else {
            finish(operation, failure: "The blocks are no longer part of the document.")
            return
        }
        let positions: ClosedRange<Int>? = switch operation {
        case .move(let ids, _), .duplicate(let ids): documentPositions(of: ids)
        default: nil
        }
        let preparer = self.preparer
        let result: Result<PreparedMarkdownDocument, any Error> = await Task.detached(priority: .userInitiated) {
            Result { try preparer.prepare(edit, applyingTo: base) }
        }.value
        guard epoch == self.epoch else { return }
        guard model.document.revision == base.revision else {
            finish(operation, failure: "The document changed while the edit was applied.")
            return
        }
        switch result {
        case .success(let next):
            let change = model.update(to: next)
            apply(operation, change: change, positions: positions)
        case .failure(let error):
            finish(operation, failure: String(describing: error))
        }
    }

    /// Adopts an applied operation and moves the focus where it belongs.
    private func apply(_ operation: Operation, change: MarkdownDocumentChange, positions: ClosedRange<Int>?) {
        let wasEditing = activeBlock != nil
        switch operation {
        case .replace(let id, _, let token):
            settle(id, token: token)
            adopt()
        case .insert(let slot, _):
            pendingSources[slot] = nil
            let focused = navigator.focus == slot
            slots.removeAll { $0.id == slot }
            adopt()
            if focused, !change.inserted.isEmpty {
                select(0...change.inserted.count - 1, in: change.inserted)
            }
        case .delete:
            pendingStructure -= 1
            adopt()
        case .move(_, let up):
            pendingStructure -= 1
            adopt()
            if let positions {
                let shifted = up ? positions.lowerBound - 1...positions.upperBound - 1
                                 : positions.lowerBound + 1...positions.upperBound + 1
                selectRows(shifted)
            }
        case .duplicate:
            pendingStructure -= 1
            adopt()
            if let positions {
                selectRows(positions.upperBound + 1...positions.upperBound + positions.count)
            }
        }
        if wasEditing, activeBlock == nil {
            // An earlier edit absorbed the block being edited.
            lastError = .editedBlockReplaced(draft: draft)
            choosing = true
            draft = ""
            choosing = false
            original = ""
        }
    }

    private func finish(_ operation: Operation, failure: String) {
        switch operation {
        case .replace(let id, let text, let token):
            settle(id, token: token)
            if activeBlock == nil, model.row(id) != nil {
                // D01: a failed commit keeps its draft in the editor.
                rebind(id, original: storedSource(of: id), draft: text)
            }
            lastError = .commitFailed(block: id, draft: text, reason: failure)
        case .insert(let slot, let text):
            pendingSources[slot] = nil
            if activeBlock == nil, slots.contains(where: { $0.id == slot }) {
                rebind(slot, original: "", draft: text)
            }
            lastError = .commitFailed(block: slot, draft: text, reason: failure)
        case .delete, .move, .duplicate:
            pendingStructure -= 1
            lastError = .structureFailed(reason: failure)
        }
    }

    private func rebind(_ id: MarkdownBlockID, original: String, draft text: String) {
        navigator.apply(BlockEditorStep(mode: .content, focus: id, anchor: nil,
                                        commitsDraft: false, caret: nil, reveal: true))
        self.original = original
        choosing = true
        draft = text
        choosing = false
        generation += 1
        caretRequest = BlockCaretRequest(block: id, placement: .end, generation: generation)
        reveal(id)
    }

    private func settle(_ id: MarkdownBlockID, token: Int) {
        guard pendingTokens[id] == token else { return }
        pendingTokens[id] = nil
        pendingSources[id] = nil
    }

    /// Focuses rows at document positions: a range in select mode, or one
    /// block. Does nothing while a block is edited.
    private func selectRows(_ positions: ClosedRange<Int>) {
        guard positions.lowerBound >= 0, positions.upperBound < rows.count else { return }
        select(positions, in: rows.map(\.id))
    }

    private func select(_ positions: ClosedRange<Int>, in ids: [MarkdownBlockID]) {
        guard mode != .content, positions.upperBound < ids.count else { return }
        let first = ids[positions.lowerBound], last = ids[positions.upperBound]
        navigator.apply(BlockEditorStep(mode: first == last ? .block : .select, focus: last, anchor: first,
                                        commitsDraft: false, caret: nil, reveal: true))
        reveal(last)
    }

    /// The navigation order: rows with their slots.
    private func order() -> [MarkdownBlockID] {
        guard !slots.isEmpty else { return rows.map(\.id) }
        let existing = Set(rows.map(\.id))
        var result: [MarkdownBlockID] = []
        result.reserveCapacity(rows.count + slots.count)
        result += slots.filter { slot in slot.after.map { !existing.contains($0) } ?? true }.map(\.id)
        for row in rows {
            result.append(row.id)
            for slot in slots where slot.after == row.id { result.append(slot.id) }
        }
        return result
    }

    private func adopt() {
        document = model.document
        rows = model.rows
        navigator.setBlocks(order())
    }
}
