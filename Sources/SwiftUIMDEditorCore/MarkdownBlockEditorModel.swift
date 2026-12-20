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
    /// The section and granularity shown (semantic zoom).
    public private(set) var zoom = BlockZoom()
    /// The rows shown at the current zoom: every row, a section's rows, or
    /// the headings of the subsections in the outline.
    public private(set) var visibleRows: [MarkdownBlockRow]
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
    /// A source range to follow while reading aloud: UTF-8 byte offsets into
    /// ``document``'s source. The editor marks the first block that overlaps
    /// it (``highlightedBlock``) and scrolls there when the block changes.
    /// It never touches focus, selection, the draft or the source, and the
    /// block being edited is never marked. Set `nil` to clear.
    public var highlightedSourceRange: Range<Int>? {
        didSet {
            guard highlightedSourceRange != oldValue else { return }
            refreshHighlight()
        }
    }
    /// The block that ``highlightedSourceRange`` marks, if it is shown and
    /// not being edited.
    public private(set) var highlightedBlock: MarkdownBlockID?

    @ObservationIgnored private var model: MarkdownDocumentModel
    @ObservationIgnored private var original = ""
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var nextSlot: UInt64 = 0
    @ObservationIgnored private var epoch = 0
    @ObservationIgnored private var pendingTokens: [MarkdownBlockID: Int] = [:]
    @ObservationIgnored private var chain: Task<Void, Never>?
    @ObservationIgnored private var choosing = false
    @ObservationIgnored private let backend: any MarkdownBlockEditorBackend
    @ObservationIgnored private let templates: [BlockTemplate]
    @ObservationIgnored private var sections: SectionOutline

    public convenience init(document: PreparedMarkdownDocument, policy: BlockNavigationPolicy = .semantic,
                templates: [BlockTemplate] = BlockTemplate.standard) {
        self.init(model: MarkdownDocumentModel(document), backend: MarkdownPreparerBackend(),
                  policy: policy, templates: templates)
    }

    /// An editor over a backend that applies edits and may reconcile block
    /// identities itself, such as an engine editing session. `revision` is
    /// the backend's current revision.
    public convenience init(revision: MarkdownBlockEditorRevision, backend: any MarkdownBlockEditorBackend,
                            policy: BlockNavigationPolicy = .semantic,
                            templates: [BlockTemplate] = BlockTemplate.standard) {
        let model = revision.identities.map { MarkdownDocumentModel(revision.document, identities: $0) }
            ?? MarkdownDocumentModel(revision.document)
        self.init(model: model, backend: backend, policy: policy, templates: templates)
    }

    private init(model: MarkdownDocumentModel, backend: any MarkdownBlockEditorBackend,
                 policy: BlockNavigationPolicy, templates: [BlockTemplate]) {
        self.model = model
        self.backend = backend
        self.document = model.document
        self.rows = model.rows
        self.visibleRows = model.rows
        self.sections = SectionOutline(model.document.blocks)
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
        slots.isEmpty || zoom.outline ? [] : slots.filter { $0.after == id && (id != nil || zoom.scope == nil) }
    }

    /// The headings from the outermost section down to the zoomed one.
    public var breadcrumb: [MarkdownBlockRow] {
        guard let scope = zoom.scope, var index = model.index(of: scope) else { return [] }
        var result = [rows[index]]
        while let parent = sections.parents[index] {
            result.insert(rows[parent], at: 0)
            index = parent
        }
        return result
    }

    /// The number of blocks a heading's section holds besides the heading
    /// (shown folded in the outline).
    public func sectionSize(of id: MarkdownBlockID) -> Int {
        guard let index = model.index(of: id), sections.isHeading(index) else { return 0 }
        return sections.ends[index] - index - 1
    }

    /// Whether a block is a heading (it has a section to zoom into).
    public func isHeading(_ id: MarkdownBlockID) -> Bool {
        model.index(of: id).map(sections.isHeading) ?? false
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
        let outline = zoom.outline
        switch command {
        case .insert(let before): return !outline && openSlot(before: before)
        case .deleteBlocks: return structure(.delete(selectedIDs(), sections: outline))
        case .moveBlocks(let up): return structure(.move(selectedIDs(), up: up, sections: outline))
        case .duplicateBlocks: return structure(.duplicate(selectedIDs(), sections: outline))
        case .zoomIn: return zoomIn(focus)
        case .zoomOut: return zoomOut()
        case .edit where outline: return zoomIn(focus)
        case .activate(let id, _) where outline: return zoomIn(id)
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
        if key == .escape, command == .zoomOut, zoom.scope == nil {
            // Escape leaves the document outline; at the top level it is
            // not the editor's.
            guard zoom.outline, let focus else { return false }
            setZoom(BlockZoom(), focus: focus)
            return true
        }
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

    /// Replaces the document with a backend revision (for example, after an
    /// undo the host applied to the backend). Like ``replace(with:)``, with
    /// the backend's identities when it provides them.
    public func replace(with revision: MarkdownBlockEditorRevision) {
        guard let identities = revision.identities else {
            replace(with: revision.document)
            return
        }
        cancel()
        epoch += 1
        chain = nil
        pendingSources = [:]
        pendingTokens = [:]
        pendingStructure = 0
        slots = []
        model.update(to: revision.document, identities: identities)
        adopt()
    }

    // MARK: Semantic zoom

    /// Shows the section of a heading alone; from the outline, opens the
    /// section.
    private func zoomIn(_ id: MarkdownBlockID?) -> Bool {
        guard mode != .content, let id, let index = model.index(of: id), sections.isHeading(index) else {
            return false
        }
        if !zoom.outline, zoom.scope == id || sections.ends[index] - index <= 1 { return false }
        setZoom(BlockZoom(scope: id, outline: false), focus: id)
        return true
    }

    /// Shows the outline of the current section, or the outline of the
    /// parent section with the current one focused.
    private func zoomOut() -> Bool {
        guard mode != .content else { return false }
        let scopeIndex = zoom.scope.flatMap { model.index(of: $0) }
        if !zoom.outline {
            let children = sections.children(of: scopeIndex)
            if !children.isEmpty {
                let position = focus.flatMap { model.index(of: $0) } ?? children[0]
                let child = children.last { $0 <= position } ?? children[0]
                setZoom(BlockZoom(scope: zoom.scope, outline: true), focus: rows[child].id)
                return true
            }
        }
        guard let scope = zoom.scope, let scopeIndex else { return false }
        let parent = sections.parents[scopeIndex].map { rows[$0].id }
        setZoom(BlockZoom(scope: parent, outline: true), focus: scope)
        return true
    }

    /// Shows a section (a heading's identity) or, for nil, the whole
    /// document, as blocks (for a breadcrumb).
    public func zoom(to scope: MarkdownBlockID?) {
        guard mode != .content else { return }
        if let scope, !isHeading(scope) { return }
        setZoom(BlockZoom(scope: scope, outline: false), focus: scope ?? focus ?? rows.first?.id ?? scope!)
    }

    private func setZoom(_ zoom: BlockZoom, focus: MarkdownBlockID) {
        self.zoom = zoom
        refreshVisible()
        let target = navigator.position(of: focus) != nil ? focus : (visibleRows.first?.id ?? focus)
        navigator.apply(BlockEditorStep(mode: .block, focus: target, anchor: nil,
                                        commitsDraft: false, caret: nil, reveal: true))
        reveal(target)
    }

    /// Recomputes the visible rows and the navigation order for the zoom.
    private func refreshVisible() {
        var zoom = self.zoom
        var scopeIndex: Int?
        if let scope = zoom.scope {
            scopeIndex = model.index(of: scope)
            if scopeIndex.map(sections.isHeading) != true {
                zoom.scope = nil
                scopeIndex = nil
            }
        }
        if zoom.outline {
            let children = sections.children(of: scopeIndex)
            if children.isEmpty {
                zoom.outline = false
            } else {
                visibleRows = children.map { rows[$0] }
            }
        }
        if !zoom.outline {
            visibleRows = scopeIndex == nil ? rows : Array(rows[sections.range(of: scopeIndex)])
        }
        if zoom != self.zoom { self.zoom = zoom }
        navigator.setBlocks(order())
        refreshHighlight()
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
    /// range; with `sections`, each heading stands for its whole section.
    private func documentPositions(of ids: [MarkdownBlockID], sections whole: Bool = false) -> ClosedRange<Int>? {
        let indices = ids.compactMap { model.index(of: $0) }
        guard let low = indices.min(), let high = indices.max() else { return nil }
        guard whole else { return low...high }
        return low...indices.map { sections.section($0).upperBound }.max()!
    }

    /// The source edit of a move: past the neighbouring block, or past the
    /// neighbouring sibling section.
    private func moveEdit(_ ids: [MarkdownBlockID], up: Bool, sections whole: Bool,
                          in base: PreparedMarkdownDocument) -> MarkdownSourceEdit? {
        guard let moved = documentPositions(of: ids, sections: whole) else { return nil }
        guard whole else { return BlockSourceEdits.move(moved, up: up, in: base) }
        guard let other = sibling(of: moved, up: up) else { return nil }
        return up ? BlockSourceEdits.swap(other, moved, in: base) : BlockSourceEdits.swap(moved, other, in: base)
    }

    /// A move, duplicate or delete by intent over the backend's identities;
    /// nil when a block involved has none (the byte edit is used then).
    private func structuralEdit(_ operation: Operation) -> MarkdownBlockStructuralEdit? {
        func identities(_ positions: ClosedRange<Int>) -> [UInt64]? {
            var result: [UInt64] = []
            for position in positions {
                guard let identity = model.hostIdentity(of: model.rows[position].id) else { return nil }
                result.append(identity)
            }
            return result
        }
        switch operation {
        case .delete(let ids, let whole):
            return documentPositions(of: ids, sections: whole).flatMap(identities).map { .delete($0) }
        case .duplicate(let ids, let whole):
            return documentPositions(of: ids, sections: whole).flatMap(identities).map { .duplicate($0) }
        case .move(let ids, let up, let whole):
            guard let moved = documentPositions(of: ids, sections: whole), let run = identities(moved) else {
                return nil
            }
            let other: ClosedRange<Int>? = whole ? sibling(of: moved, up: up)
                : (up ? (moved.lowerBound > 0 ? moved.lowerBound - 1...moved.lowerBound - 1 : nil)
                      : (moved.upperBound + 1 < model.rows.count ? moved.upperBound + 1...moved.upperBound + 1 : nil))
            guard let other else { return nil }
            let target = up ? other.lowerBound : other.upperBound + 1
            if target == model.rows.count { return .move(run, before: nil) }
            guard let before = model.hostIdentity(of: model.rows[target].id) else { return nil }
            return .move(run, before: before)
        case .replace, .insert:
            return nil
        }
    }

    private func sibling(of moved: ClosedRange<Int>, up: Bool) -> ClosedRange<Int>? {
        up ? sections.sibling(of: moved.lowerBound, before: true) : nextSection(after: moved)
    }

    private func nextSection(after moved: ClosedRange<Int>) -> ClosedRange<Int>? {
        let next = moved.upperBound + 1
        guard sections.isHeading(next), sections.levels[next] == sections.levels[moved.lowerBound] else { return nil }
        return sections.section(next)
    }

    /// Where moved blocks end up.
    private func movedPositions(_ ids: [MarkdownBlockID], up: Bool, sections whole: Bool) -> ClosedRange<Int>? {
        guard let moved = documentPositions(of: ids, sections: whole) else { return nil }
        let other: ClosedRange<Int>? = whole ? sibling(of: moved, up: up)
            : (up ? (moved.lowerBound > 0 ? moved.lowerBound - 1...moved.lowerBound - 1 : nil)
                  : (moved.upperBound + 1 < rows.count ? moved.upperBound + 1...moved.upperBound + 1 : nil))
        guard let other else { return nil }
        return up ? other.lowerBound...other.lowerBound + moved.count - 1
                  : moved.lowerBound + other.count...moved.upperBound + other.count
    }

    // MARK: Applying edits

    private enum Operation {
        case replace(MarkdownBlockID, String, token: Int)
        case insert(slot: MarkdownBlockID, text: String)
        case delete([MarkdownBlockID], sections: Bool)
        case move([MarkdownBlockID], up: Bool, sections: Bool)
        case duplicate([MarkdownBlockID], sections: Bool)
    }

    private func structure(_ operation: Operation) -> Bool {
        guard mode != .content else { return false }
        switch operation {
        case .delete(let ids, _), .move(let ids, _, _), .duplicate(let ids, _):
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
        let structural = (backend as? any MarkdownStructuralEditorBackend).flatMap { backend in
            structuralEdit(operation).map { (backend, $0) }
        }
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
        case .delete(let ids, let whole):
            edit = documentPositions(of: ids, sections: whole).flatMap { BlockSourceEdits.delete($0, in: base) }
        case .move(let ids, let up, let whole):
            edit = moveEdit(ids, up: up, sections: whole, in: base)
        case .duplicate(let ids, let whole):
            edit = documentPositions(of: ids, sections: whole).flatMap { BlockSourceEdits.duplicate($0, in: base) }
        }
        guard edit != nil || structural != nil else {
            finish(operation, failure: "The blocks are no longer part of the document.")
            return
        }
        let positions: ClosedRange<Int>? = switch operation {
        case .move(let ids, let up, let whole): movedPositions(ids, up: up, sections: whole)
        case .duplicate(let ids, let whole): documentPositions(of: ids, sections: whole)
                .map { $0.upperBound + 1...$0.upperBound + $0.count }
        default: nil
        }
        let backend = self.backend
        let result: Result<MarkdownBlockEditorRevision, any Error>
        do {
            if let (structuralBackend, structuralEdit) = structural {
                result = .success(try await structuralBackend.apply(structuralEdit, to: base))
            } else if let edit {
                result = .success(try await backend.apply(edit, to: base))
            } else {
                throw MarkdownBlockEditorError.structureFailed(reason: "No edit")
            }
        } catch {
            result = .failure(error)
        }
        guard epoch == self.epoch else { return }
        guard model.document.revision == base.revision else {
            finish(operation, failure: "The document changed while the edit was applied.")
            return
        }
        switch result {
        case .success(let next):
            let change = next.identities.map { model.update(to: next.document, identities: $0) }
                ?? model.update(to: next.document)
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
        case .move(_, _, let whole), .duplicate(_, let whole):
            pendingStructure -= 1
            adopt()
            if let positions {
                // Sections: focus the first moved or copied heading.
                selectRows(whole ? positions.lowerBound...positions.lowerBound : positions)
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
        let rows = visibleRows
        guard !slots.isEmpty, !zoom.outline else { return rows.map(\.id) }
        let existing = Set(rows.map(\.id))
        var result: [MarkdownBlockID] = []
        result.reserveCapacity(rows.count + slots.count)
        if zoom.scope == nil {
            result += slots.filter { slot in slot.after.map { !existing.contains($0) } ?? true }.map(\.id)
        }
        for row in rows {
            result.append(row.id)
            for slot in slots where slot.after == row.id { result.append(slot.id) }
        }
        return result
    }

    private func adopt() {
        document = model.document
        rows = model.rows
        sections = SectionOutline(document.blocks)
        refreshVisible()
    }

    // MARK: Read-along

    /// Finds the first row overlapping the highlighted range by binary
    /// search over the rows' byte ranges, which ascend in document order.
    private func refreshHighlight() {
        var found: MarkdownBlockID?
        if let range = highlightedSourceRange {
            var low = 0, high = rows.count
            // First row whose end lies after the range's start.
            while low < high {
                let mid = (low + high) / 2
                if let bytes = rows[mid].block.utf8Range, bytes.upperBound <= range.lowerBound {
                    low = mid + 1
                } else if rows[mid].block.utf8Range == nil, mid + 1 < high {
                    low = mid + 1
                } else {
                    high = mid
                }
            }
            if low < rows.count, let bytes = rows[low].block.utf8Range {
                let overlaps = range.isEmpty
                    ? bytes.lowerBound <= range.lowerBound && range.lowerBound < bytes.upperBound
                    : bytes.lowerBound < range.upperBound && range.lowerBound < bytes.upperBound
                if overlaps { found = rows[low].id }
            }
        }
        if let id = found, id == activeBlock || !visibleRows.contains(where: { $0.id == id }) {
            found = nil
        }
        guard found != highlightedBlock else { return }
        highlightedBlock = found
        if let found { reveal(found) }
    }
}
