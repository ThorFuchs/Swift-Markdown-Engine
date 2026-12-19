// SPDX-License-Identifier: Apache-2.0
import SwiftUIMDCore

/// The interaction mode of a block editor (ADR ED-02).
///
/// There are two editing domains and three modes, not three editors: at most
/// one block is bound to the source editor, and only in ``content``.
public enum BlockEditorMode: Sendable, Hashable {
    /// One focused block; arrows move between blocks. No source is bound.
    case block
    /// The focused block's Markdown source is edited in the source editor.
    case content
    /// A contiguous range of blocks from an anchor to the focus.
    case select
}

/// How the caret leaves a block in ``BlockEditorMode/content`` across its
/// first or last line.
public enum BlockNavigationPolicy: Sendable, Hashable {
    /// The default: crossing the edge commits and focuses the neighbour in
    /// ``BlockEditorMode/block``; the neighbour's source is not bound.
    case semantic
    /// Crossing the edge commits and edits the neighbour's source directly,
    /// with the caret on its nearest line.
    case continuousCaret
}

/// Where the caret goes when a block's source is bound to the editor.
public enum BlockCaretPlacement: Sendable, Hashable {
    /// Before the first character.
    case start
    /// After the last character.
    case end
    /// On the first line, at a UTF-16 column (clamped to the line).
    case firstLine(column: Int)
    /// On the last line, at a UTF-16 column (clamped to the line).
    case lastLine(column: Int)
    /// At a UTF-16 offset into the block's source (clamped to the source).
    case offset(Int)
}

/// The first or last line of the block being edited.
public enum BlockEdge: Sendable, Hashable {
    case top
    case bottom
}

/// One structural intention of the user. Commands never edit source; they
/// move focus and selection and enter or leave the source editor.
public enum BlockEditorCommand: Sendable, Hashable {
    /// Focus the previous / next block (Up/Down, k/j). In
    /// ``BlockEditorMode/select`` the range follows the focus.
    case focusPrevious
    case focusNext
    /// Focus the first / last block of the scope.
    case focusFirst
    case focusLast
    /// Move the focus by a number of blocks (Page Up/Down), clamped.
    case focusBy(Int)
    /// Start or extend a range upwards / downwards (Shift+Up/Down).
    case extendPrevious
    case extendNext
    /// Extend the range to the first / last block (Shift+Home/End).
    case extendToFirst
    case extendToLast
    /// Start a range at the focus, or end it (v).
    case toggleRange
    /// Select every block of the scope.
    case selectAll
    /// Edit the focused block's source (Return, i).
    case edit(BlockCaretPlacement)
    /// Focus a block without editing it.
    case focus(MarkdownBlockID)
    /// Edit a block's source (a click in its row).
    case activate(MarkdownBlockID, BlockCaretPlacement)
    /// Extend the range from the anchor to a block (Shift+click).
    case extend(to: MarkdownBlockID)
    /// Leave the source editor and focus its block (Escape, Command+Return).
    case leaveContent
    /// The caret crossed the first or last line of the edited block.
    case crossEdge(BlockEdge, column: Int)
    /// Collapse a range to its focus (Escape in a range).
    case collapse

    // Structural commands (D03): explicit intentions on whole blocks,
    // performed by ``MarkdownBlockEditorModel``.

    /// Open an empty insertion slot after (or before) the focus or range and
    /// edit it, with the block launcher open.
    case insert(before: Bool)
    /// Delete the focused block or the range.
    case deleteBlocks
    /// Move the focused block or the range past its neighbour.
    case moveBlocks(up: Bool)
    /// Insert a copy of the focused block or the range after it.
    case duplicateBlocks

    // Semantic zoom, performed by ``MarkdownBlockEditorModel``.

    /// Show the focused heading's section alone (from the outline: open the
    /// focused section).
    case zoomIn
    /// Show the outline of the current section, or the parent section.
    case zoomOut
}

/// The outcome of a command, computed without changing anything. The model
/// commits the draft first when ``commitsDraft`` is set and applies the
/// step only if that succeeds.
public struct BlockEditorStep: Sendable, Hashable {
    public var mode: BlockEditorMode
    public var focus: MarkdownBlockID?
    public var anchor: MarkdownBlockID?
    /// Leave the source editor, applying the draft.
    public var commitsDraft: Bool
    /// Bind the focus's source with the caret here (only in content).
    public var caret: BlockCaretPlacement?
    /// Scroll the focus into view.
    public var reveal: Bool
}

/// Focus, anchor and mode of a block editor over an ordered list of blocks:
/// the structural responder of ADR ED-02. A value type, independent of
/// rendering and of the size of the document; every command is O(1)
/// except where it names a block, which is one dictionary lookup.
public struct BlockNavigator: Sendable, Hashable {
    public private(set) var mode: BlockEditorMode = .block
    public private(set) var focus: MarkdownBlockID?
    public private(set) var anchor: MarkdownBlockID?
    public var policy: BlockNavigationPolicy = .semantic

    private(set) var order: [MarkdownBlockID] = []
    private var index: [MarkdownBlockID: Int] = [:]

    public init(blocks: [MarkdownBlockID] = [], policy: BlockNavigationPolicy = .semantic) {
        self.policy = policy
        setBlocks(blocks)
        focus = blocks.first
    }

    /// The blocks in document order.
    public var blocks: [MarkdownBlockID] { order }

    /// The position of a block, if it is part of the document.
    public func position(of id: MarkdownBlockID) -> Int? { index[id] }

    /// The selected range of positions: the focus alone outside
    /// ``BlockEditorMode/select``, nil without a focus.
    public var selectedPositions: ClosedRange<Int>? {
        guard let focus, let f = index[focus] else { return nil }
        guard mode == .select, let anchor, let a = index[anchor] else { return f...f }
        return min(a, f)...max(a, f)
    }

    /// Whether a block is part of the selected range (or is the focus).
    public func isSelected(_ id: MarkdownBlockID) -> Bool {
        guard let range = selectedPositions, let position = index[id] else { return false }
        return range.contains(position)
    }

    /// The block bound to the source editor, if any.
    public var editing: MarkdownBlockID? { mode == .content ? focus : nil }

    /// Adopts a new order of blocks (after a commit or a new document). The
    /// focus and anchor keep their identity when it survives; otherwise the
    /// focus moves to the block now at its old position.
    public mutating func setBlocks(_ blocks: [MarkdownBlockID]) {
        let oldFocusPosition = focus.flatMap { index[$0] }
        order = blocks
        index = Dictionary(uniqueKeysWithValues: blocks.enumerated().map { ($1, $0) })
        if let anchor, index[anchor] == nil { self.anchor = nil }
        if let focus, index[focus] != nil { return }
        if blocks.isEmpty {
            focus = nil
            mode = .block
        } else {
            focus = blocks[min(oldFocusPosition ?? 0, blocks.count - 1)]
            if mode == .content { mode = .block }
        }
        if mode == .select, anchor == nil { mode = .block }
    }

    /// What `command` would do, or nil when it does nothing (for example
    /// moving past the last block). Pure: nothing changes until ``apply(_:)``.
    public func step(for command: BlockEditorCommand) -> BlockEditorStep? {
        let leaving = mode == .content
        switch command {
        case .focusPrevious, .focusNext, .focusFirst, .focusLast, .focusBy:
            guard mode != .content, let target = target(of: command) else { return nil }
            return BlockEditorStep(mode: mode, focus: target, anchor: mode == .select ? anchor : nil,
                                   commitsDraft: false, caret: nil, reveal: true)
        case .extendPrevious, .extendNext, .extendToFirst, .extendToLast:
            guard mode != .content, let focus else { return nil }
            let move: BlockEditorCommand = switch command {
            case .extendPrevious: .focusPrevious
            case .extendNext: .focusNext
            case .extendToFirst: .focusFirst
            default: .focusLast
            }
            guard let target = target(of: move) else { return nil }
            return BlockEditorStep(mode: .select, focus: target, anchor: mode == .select ? anchor : focus,
                                   commitsDraft: false, caret: nil, reveal: true)
        case .toggleRange:
            switch mode {
            case .content: return nil
            case .block:
                guard let focus else { return nil }
                return BlockEditorStep(mode: .select, focus: focus, anchor: focus,
                                       commitsDraft: false, caret: nil, reveal: false)
            case .select:
                return BlockEditorStep(mode: .block, focus: focus, anchor: nil,
                                       commitsDraft: false, caret: nil, reveal: false)
            }
        case .selectAll:
            guard mode != .content, let first = order.first, let last = order.last else { return nil }
            return BlockEditorStep(mode: .select, focus: last, anchor: first,
                                   commitsDraft: false, caret: nil, reveal: true)
        case .edit(let caret):
            // Return does not edit while a range is selected (ADR ED-02).
            guard mode == .block, let focus else { return nil }
            return BlockEditorStep(mode: .content, focus: focus, anchor: nil,
                                   commitsDraft: false, caret: caret, reveal: true)
        case .focus(let id):
            guard index[id] != nil, id != focus || mode != .block else { return nil }
            return BlockEditorStep(mode: .block, focus: id, anchor: nil,
                                   commitsDraft: leaving, caret: nil, reveal: true)
        case .activate(let id, let caret):
            guard index[id] != nil else { return nil }
            if leaving, id == focus { return nil }
            return BlockEditorStep(mode: .content, focus: id, anchor: nil,
                                   commitsDraft: leaving, caret: caret, reveal: true)
        case .extend(let id):
            guard index[id] != nil, let focus else { return nil }
            let anchor = mode == .select ? (self.anchor ?? focus) : focus
            return BlockEditorStep(mode: .select, focus: id, anchor: anchor,
                                   commitsDraft: leaving, caret: nil, reveal: true)
        case .leaveContent:
            guard leaving else { return nil }
            return BlockEditorStep(mode: .block, focus: focus, anchor: nil,
                                   commitsDraft: true, caret: nil, reveal: true)
        case .crossEdge(let edge, let column):
            // No synthetic neighbour at a document boundary.
            guard leaving, let target = target(of: edge == .top ? .focusPrevious : .focusNext) else { return nil }
            switch policy {
            case .semantic:
                return BlockEditorStep(mode: .block, focus: target, anchor: nil,
                                       commitsDraft: true, caret: nil, reveal: true)
            case .continuousCaret:
                return BlockEditorStep(mode: .content, focus: target, anchor: nil, commitsDraft: true,
                                       caret: edge == .top ? .lastLine(column: column) : .firstLine(column: column),
                                       reveal: true)
            }
        case .collapse:
            guard mode == .select else { return nil }
            return BlockEditorStep(mode: .block, focus: focus, anchor: nil,
                                   commitsDraft: false, caret: nil, reveal: true)
        case .insert, .deleteBlocks, .moveBlocks, .duplicateBlocks, .zoomIn, .zoomOut:
            return nil
        }
    }

    /// Applies a step computed by ``step(for:)``.
    public mutating func apply(_ step: BlockEditorStep) {
        mode = step.mode
        focus = step.focus
        anchor = step.mode == .select ? step.anchor : nil
    }

    /// Computes and applies `command`; returns the step, or nil when nothing
    /// happened. Use ``step(for:)`` and ``apply(_:)`` when a commit has to
    /// succeed in between.
    @discardableResult
    public mutating func perform(_ command: BlockEditorCommand) -> BlockEditorStep? {
        guard let step = step(for: command) else { return nil }
        apply(step)
        return step
    }

    private func target(of command: BlockEditorCommand) -> MarkdownBlockID? {
        guard !order.isEmpty else { return nil }
        let current = focus.flatMap { index[$0] }
        let position: Int
        switch command {
        case .focusPrevious: position = (current ?? order.count) - 1
        case .focusNext: position = (current ?? -1) + 1
        case .focusFirst: position = 0
        case .focusLast: position = order.count - 1
        case .focusBy(let delta):
            position = min(max((current ?? 0) + delta, 0), order.count - 1)
        default: return nil
        }
        guard order.indices.contains(position), order[position] != focus else { return nil }
        return order[position]
    }
}

extension BlockCaretPlacement {
    /// The caret's UTF-16 offset in `text`, for source editors that work in
    /// UTF-16 (AppKit and UIKit text views). Columns are clamped to their
    /// line and never split a line break.
    public func utf16Offset(in text: String) -> Int {
        let units = Array(text.utf16)
        let newline: UInt16 = 0x0A
        switch self {
        case .start:
            return 0
        case .end:
            return units.count
        case .offset(let offset):
            return min(max(offset, 0), units.count)
        case .firstLine(let column):
            let end = units.firstIndex(of: newline) ?? units.count
            return min(max(column, 0), end)
        case .lastLine(let column):
            let start = (units.lastIndex(of: newline)).map { $0 + 1 } ?? 0
            return start + min(max(column, 0), units.count - start)
        }
    }
}
