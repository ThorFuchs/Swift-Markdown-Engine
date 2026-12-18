// SPDX-License-Identifier: Apache-2.0

/// A key the structural responder of a block editor sees (in
/// ``BlockEditorMode/block`` and ``BlockEditorMode/select``). In
/// ``BlockEditorMode/content`` the source editor owns every key; it reports
/// only its edges (``BlockEditorCommand/crossEdge(_:column:)``), Escape and
/// Command+Return.
public enum BlockEditorKey: Sendable, Hashable {
    case up, down, home, end, pageUp, pageDown
    case `return`, escape
    case character(Character)
}

/// Modifier keys of a key press.
public struct BlockEditorModifiers: OptionSet, Sendable, Hashable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let shift = BlockEditorModifiers(rawValue: 1 << 0)
    public static let command = BlockEditorModifiers(rawValue: 1 << 1)
    public static let option = BlockEditorModifiers(rawValue: 1 << 2)
    public static let control = BlockEditorModifiers(rawValue: 1 << 3)
}

/// The key bindings of the structural responder (ADR ED-02, D04).
///
/// | Key | Block | Select |
/// | --- | --- | --- |
/// | Up / Down | previous / next block | move the focus, the anchor stays |
/// | Shift+Up / Shift+Down | start a range | extend or shrink it |
/// | Command+Up / Command+Down, Home / End | first / last block | same, range follows |
/// | Shift+Home / Shift+End | range to first / last | same |
/// | Page Up / Page Down | ten blocks up / down | same, range follows |
/// | Return | edit the source, caret at its start | — |
/// | Escape | — | collapse to the focus |
/// | Command+A | select every block | same |
/// | Expert Keys: k / j, i, v | previous / next, edit, range on/off | |
///
/// Letters are bound only with Expert Keys on, and only here: in the source
/// editor they are ordinary input. One key press is at most one command.
public struct BlockKeymap: Sendable, Hashable {
    /// The optional single-letter aliases j, k, i and v.
    public var expertKeys: Bool
    /// The number of blocks Page Up and Page Down move.
    public var pageLength: Int

    public init(expertKeys: Bool = false, pageLength: Int = 10) {
        self.expertKeys = expertKeys
        self.pageLength = pageLength
    }

    /// The command for a key press in `mode`, or nil when the key is not
    /// bound (the host lets it through).
    public func command(for key: BlockEditorKey, modifiers: BlockEditorModifiers = [],
                        in mode: BlockEditorMode) -> BlockEditorCommand? {
        guard mode != .content else { return nil }
        let shift = modifiers.contains(.shift)
        let command = modifiers.contains(.command)
        let plain = modifiers.subtracting(.shift).isEmpty
        switch key {
        case .up where command:
            return shift ? .extendToFirst : (mode == .select ? .extendToFirst : .focusFirst)
        case .down where command:
            return shift ? .extendToLast : (mode == .select ? .extendToLast : .focusLast)
        case .up where plain:
            return shift ? .extendPrevious : .focusPrevious
        case .down where plain:
            return shift ? .extendNext : .focusNext
        case .home where plain:
            return shift || mode == .select ? .extendToFirst : .focusFirst
        case .end where plain:
            return shift || mode == .select ? .extendToLast : .focusLast
        case .pageUp where plain:
            return .focusBy(-pageLength)
        case .pageDown where plain:
            return .focusBy(pageLength)
        case .return where modifiers.isEmpty:
            return mode == .block ? .edit(.start) : nil
        case .escape where modifiers.isEmpty:
            return mode == .select ? .collapse : nil
        case .character(let c) where command && !shift && (c == "a" || c == "A"):
            return .selectAll
        case .character(let c) where expertKeys && modifiers.isEmpty:
            switch c {
            case "k": return .focusPrevious
            case "j": return .focusNext
            case "i": return mode == .block ? .edit(.start) : nil
            case "v": return .toggleRange
            default: return nil
            }
        default:
            return nil
        }
    }
}
