// SPDX-License-Identifier: Apache-2.0
import Testing
@testable import SwiftUIMDCore
import SwiftUIMDEditorCore

// ADR ED-02 D04: modes, focus, range and keys of the structural responder.

private func ids(_ count: Int) -> [MarkdownBlockID] {
    (0..<count).map { MarkdownBlockID(value: UInt64($0)) }
}

@Test func startsInBlockModeOnTheFirstBlock() {
    let blocks = ids(3)
    let navigator = BlockNavigator(blocks: blocks)
    #expect(navigator.mode == .block)
    #expect(navigator.focus == blocks[0])
    #expect(navigator.editing == nil)
}

@Test func upAndDownMoveTheFocusWithoutASyntheticNeighbour() {
    let blocks = ids(3)
    var navigator = BlockNavigator(blocks: blocks)
    #expect(navigator.perform(.focusPrevious) == nil)
    navigator.perform(.focusNext)
    navigator.perform(.focusNext)
    #expect(navigator.focus == blocks[2])
    #expect(navigator.perform(.focusNext) == nil)
    navigator.perform(.focusFirst)
    #expect(navigator.focus == blocks[0])
    navigator.perform(.focusBy(10))
    #expect(navigator.focus == blocks[2])
}

@Test func returnEditsAtTheStartAndEscapeCommitsBackToBlock() throws {
    let blocks = ids(2)
    var navigator = BlockNavigator(blocks: blocks)
    let editStep = navigator.perform(.edit(.start))
    let edit = try #require(editStep)
    #expect(edit.caret == .start)
    #expect(!edit.commitsDraft)
    #expect(navigator.mode == .content)
    #expect(navigator.editing == blocks[0])
    // Structural keys do nothing while the source editor owns input.
    #expect(navigator.step(for: .focusNext) == nil)
    let leaveStep = navigator.perform(.leaveContent)
    let leave = try #require(leaveStep)
    #expect(leave.commitsDraft)
    #expect(navigator.mode == .block)
    #expect(navigator.focus == blocks[0])
}

@Test func semanticPolicyFocusesTheNeighbourWithoutBindingIt() throws {
    let blocks = ids(3)
    var navigator = BlockNavigator(blocks: blocks)
    navigator.perform(.activate(blocks[1], .start))
    let downStep = navigator.perform(.crossEdge(.bottom, column: 4))
    let down = try #require(downStep)
    #expect(down.commitsDraft)
    #expect(down.caret == nil)
    #expect(navigator.mode == .block)
    #expect(navigator.focus == blocks[2])
}

@Test func continuousCaretBindsTheNeighbourOnItsNearestLine() throws {
    let blocks = ids(3)
    var navigator = BlockNavigator(blocks: blocks, policy: .continuousCaret)
    navigator.perform(.activate(blocks[1], .start))
    let upStep = navigator.perform(.crossEdge(.top, column: 7))
    let up = try #require(upStep)
    #expect(up.commitsDraft)
    #expect(up.caret == .lastLine(column: 7))
    #expect(navigator.editing == blocks[0])
    let downStep = navigator.perform(.crossEdge(.bottom, column: 2))
    let down = try #require(downStep)
    #expect(down.caret == .firstLine(column: 2))
    #expect(navigator.editing == blocks[1])
}

@Test func noEdgeCrossingAtTheDocumentBoundary() {
    let blocks = ids(2)
    var navigator = BlockNavigator(blocks: blocks)
    navigator.perform(.activate(blocks[0], .start))
    #expect(navigator.perform(.crossEdge(.top, column: 0)) == nil)
    #expect(navigator.mode == .content)
}

@Test func shiftExtendsAroundAFixedAnchor() {
    let blocks = ids(5)
    var navigator = BlockNavigator(blocks: blocks)
    navigator.perform(.focus(blocks[2]))
    navigator.perform(.extendNext)
    navigator.perform(.extendNext)
    #expect(navigator.mode == .select)
    #expect(navigator.anchor == blocks[2])
    #expect(navigator.selectedPositions == 2...4)
    // Either direction contracts or extends about the anchor.
    navigator.perform(.focusPrevious)
    navigator.perform(.focusPrevious)
    navigator.perform(.focusPrevious)
    #expect(navigator.selectedPositions == 1...2)
    #expect(navigator.isSelected(blocks[1]))
    #expect(!navigator.isSelected(blocks[3]))
    // Return does not edit while a range is selected.
    #expect(navigator.step(for: .edit(.start)) == nil)
    navigator.perform(.collapse)
    #expect(navigator.mode == .block)
    #expect(navigator.focus == blocks[1])
    #expect(navigator.anchor == nil)
}

@Test func toggleRangeAndSelectAll() {
    let blocks = ids(4)
    var navigator = BlockNavigator(blocks: blocks)
    navigator.perform(.toggleRange)
    #expect(navigator.mode == .select)
    #expect(navigator.selectedPositions == 0...0)
    navigator.perform(.focusNext)
    #expect(navigator.selectedPositions == 0...1)
    navigator.perform(.toggleRange)
    #expect(navigator.mode == .block)
    navigator.perform(.selectAll)
    #expect(navigator.selectedPositions == 0...3)
}

@Test func clicksActivateFocusAndExtend() {
    let blocks = ids(4)
    var navigator = BlockNavigator(blocks: blocks)
    navigator.perform(.activate(blocks[2], .offset(3)))
    #expect(navigator.editing == blocks[2])
    // Clicking the edited block again changes nothing.
    #expect(navigator.step(for: .activate(blocks[2], .start)) == nil)
    let extend = navigator.perform(.extend(to: blocks[0]))
    #expect(extend?.commitsDraft == true)
    #expect(navigator.mode == .select)
    #expect(navigator.selectedPositions == 0...2)
}

@Test func newBlockOrderKeepsSurvivingIdentities() {
    let blocks = ids(4)
    var navigator = BlockNavigator(blocks: blocks)
    navigator.perform(.focus(blocks[2]))
    navigator.setBlocks([blocks[0], blocks[2], blocks[3]])
    #expect(navigator.focus == blocks[2])
    // A vanished focus falls back to the block at its position.
    navigator.setBlocks([blocks[0], blocks[3]])
    #expect(navigator.focus == blocks[3])
    navigator.setBlocks([])
    #expect(navigator.focus == nil)
}

@Test func keymapFollowsTheModes() {
    var keymap = BlockKeymap()
    #expect(keymap.command(for: .down, in: .block) == .focusNext)
    #expect(keymap.command(for: .down, modifiers: .shift, in: .block) == .extendNext)
    #expect(keymap.command(for: .up, modifiers: .command, in: .block) == .focusFirst)
    #expect(keymap.command(for: .up, modifiers: .command, in: .select) == .extendToFirst)
    #expect(keymap.command(for: .return, in: .block) == .edit(.start))
    #expect(keymap.command(for: .return, in: .select) == nil)
    #expect(keymap.command(for: .escape, in: .select) == .collapse)
    #expect(keymap.command(for: .character("a"), modifiers: .command, in: .block) == .selectAll)
    // The source editor owns every key in content.
    #expect(keymap.command(for: .down, in: .content) == nil)
    // Letters are bound only with Expert Keys.
    #expect(keymap.command(for: .character("j"), in: .block) == nil)
    keymap.expertKeys = true
    #expect(keymap.command(for: .character("j"), in: .block) == .focusNext)
    #expect(keymap.command(for: .character("k"), in: .select) == .focusPrevious)
    #expect(keymap.command(for: .character("i"), in: .block) == .edit(.start))
    #expect(keymap.command(for: .character("i"), in: .select) == nil)
    #expect(keymap.command(for: .character("v"), in: .block) == .toggleRange)
    #expect(keymap.command(for: .character("j"), in: .content) == nil)
}

@Test func caretPlacementsMapToUTF16Offsets() {
    let text = "ab\ncdé\n🙂xyz"
    #expect(BlockCaretPlacement.start.utf16Offset(in: text) == 0)
    #expect(BlockCaretPlacement.end.utf16Offset(in: text) == 12)
    #expect(BlockCaretPlacement.firstLine(column: 9).utf16Offset(in: text) == 2)
    #expect(BlockCaretPlacement.firstLine(column: 1).utf16Offset(in: text) == 1)
    #expect(BlockCaretPlacement.lastLine(column: 2).utf16Offset(in: text) == 9)
    #expect(BlockCaretPlacement.lastLine(column: 99).utf16Offset(in: text) == 12)
    #expect(BlockCaretPlacement.offset(-4).utf16Offset(in: text) == 0)
    #expect(BlockCaretPlacement.firstLine(column: 3).utf16Offset(in: "") == 0)
}

@Test func structuralKeys() {
    var keymap = BlockKeymap()
    #expect(keymap.command(for: .return, modifiers: .command, in: .block) == .insert(before: false))
    #expect(keymap.command(for: .return, modifiers: [.command, .shift], in: .select) == .insert(before: true))
    #expect(keymap.command(for: .delete, in: .select) == .deleteBlocks)
    #expect(keymap.command(for: .up, modifiers: .option, in: .block) == .moveBlocks(up: true))
    #expect(keymap.command(for: .down, modifiers: .option, in: .select) == .moveBlocks(up: false))
    #expect(keymap.command(for: .character("d"), modifiers: .command, in: .block) == .duplicateBlocks)
    #expect(keymap.command(for: .delete, in: .content) == nil)
    keymap.expertKeys = true
    #expect(keymap.command(for: .character("o"), in: .block) == .insert(before: false))
    #expect(keymap.command(for: .character("O"), modifiers: .shift, in: .block) == .insert(before: true))
}
