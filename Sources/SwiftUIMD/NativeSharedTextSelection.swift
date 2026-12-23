// SPDX-License-Identifier: Apache-2.0
import Foundation
import Observation
import SwiftUI
import SwiftUIMDCore
#if os(macOS)
import AppKit
#endif

// One selection for all document texts below a host view (macOS). SwiftUI
// ends its own selection at every Text, so the texts tag their layout, one
// overlay view above them takes the mouse and the keyboard, and each text
// draws its part of the highlight behind its glyphs. Everything comes from
// the public `Text.Layout`; the portable `TextSelectionModel` decides.

/// What a selection needs to know about one shown text. It travels with the
/// native layout as a text attribute.
struct SelectableTextAttribute: TextAttribute {
    let id: PreparedNodeID
    let text: String
    let flow: TextSelectionFlow
    let links: [SelectableText.Link]
    let map: TextSelectionLayoutMap
    /// Inside a horizontal scroll view, which keeps its own events.
    let scrolls: Bool
}

/// Shared by the overlay and the texts below it.
@MainActor @Observable
final class NativeTextSelectionState {
    /// The selected part of each text, read only by the highlights.
    fileprivate(set) var ranges: [PreparedNodeID: Range<Int>] = [:]
    /// Each presentation routes its own links; an action cannot travel in a
    /// text attribute. Never read while a view is made.
    @ObservationIgnored fileprivate var linkActions: [PreparedNodeID: OpenURLAction] = [:]

    fileprivate func setLinkAction(_ action: OpenURLAction, for id: PreparedNodeID) { linkActions[id] = action }
}

private struct NativeSharedSelectionKey: EnvironmentKey {
    static let defaultValue: NativeTextSelectionState? = nil
}

private struct NativeSelectionFlowKey: EnvironmentKey {
    static let defaultValue = TextSelectionFlow()
}

private struct NativeSelectionScrollsKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Set by `markdownSharedTextSelection()`; nil leaves the system's own
    /// selection in charge.
    var nativeSharedSelection: NativeTextSelectionState? {
        get { self[NativeSharedSelectionKey.self] }
        set { self[NativeSharedSelectionKey.self] = newValue }
    }

    var nativeSelectionFlow: TextSelectionFlow {
        get { self[NativeSelectionFlowKey.self] }
        set { self[NativeSelectionFlowKey.self] = newValue }
    }

    var nativeSelectionScrolls: Bool {
        get { self[NativeSelectionScrollsKey.self] }
        set { self[NativeSelectionScrollsKey.self] = newValue }
    }
}

extension TextSelectionFlow {
    /// The place of an item's content.
    @MainActor func entering(_ item: NativeSemanticListItemPlacement, of list: PreparedNodeID) -> Self {
        var flow = self
        flow.list = self.list ?? list
        flow.item = .init(id: item.id, marker: item.marker.plainText, depth: self.item.map { $0.depth + 1 } ?? 0)
        return flow
    }

    func entering(row: PreparedNodeID, of table: PreparedNodeID) -> Self {
        var flow = self
        flow.table = table
        flow.row = row
        return flow
    }
}

extension NativeSemanticMarkerPreparation {
    /// The marker as it is copied.
    var plainText: String {
        var parts: [String] = []
        switch ordinaryLabel {
        case .counter(let text, _)?: parts.append(text)
        case .bullet?: parts.append("•")
        case nil: break
        }
        switch taskMarker {
        case .styled(let checked, _, _, _)?, .legacy(let checked)?: parts.append(checked ? "[x]" : "[ ]")
        case nil: break
        }
        return parts.joined(separator: " ")
    }
}

/// One document text: a single native `Text` that can take part in the
/// system's selection or in a shared one. Without either it is only the text.
struct NativeDocumentText: View {
    let text: Text
    /// Nil while a text is only measured.
    let containerID: PreparedNodeID?
    /// The shown characters, artwork as its text.
    let shown: AttributedString
    /// Nil for a text without artwork.
    var map: TextSelectionLayoutMap? = nil
    @Environment(\.nativeSharedSelection) private var shared
    @Environment(\.nativeSelectionFlow) private var flow
    @Environment(\.nativeSelectionScrolls) private var scrolls
    @Environment(\.openURL) private var openURL

    var body: some View {
        if let shared, let containerID {
            let attribute = attribute(containerID)
            let _ = attribute.links.isEmpty ? () : shared.setLinkAction(openURL, for: containerID)
            text.customAttribute(attribute)
                .backgroundPreferenceValue(Text.LayoutKey.self) { layouts in
                    NativeTextSelectionHighlight(layouts: layouts, attribute: attribute, state: shared)
                }
                .modifier(NativeScrolledTextSelection(enabled: scrolls))
        } else {
            text.modifier(NativeTextSelection())
        }
    }

    private func attribute(_ id: PreparedNodeID) -> SelectableTextAttribute {
        let string = String(shown.characters)
        var links: [SelectableText.Link] = []
        var offset = 0
        for run in shown.runs {
            let end = offset + String(shown[run.range].characters).utf16.count
            if let token = run.link { links.append(.init(range: offset..<end, token: token)) }
            offset = end
        }
        return .init(id: id, text: string, flow: flow, links: links, map: map ?? .init(text: string),
                     scrolls: scrolls)
    }
}

/// Lazy rows come and go, so a shared selection could not hold them; their
/// texts keep the system's own selection.
struct NativeLazyTextSelection: ViewModifier {
    let lazy: Bool
    @Environment(\.nativeSharedSelection) private var shared

    func body(content: Content) -> some View {
        content.environment(\.nativeSharedSelection, lazy ? nil : shared)
    }
}

/// A text in a scroll view keeps the system's selection for itself.
private struct NativeScrolledTextSelection: ViewModifier {
    let enabled: Bool

    func body(content: Content) -> some View {
        if enabled {
            content.textSelection(.enabled)
        } else {
            content.textSelection(.disabled)
        }
    }
}

/// The selected glyphs of one text, drawn behind them and above every
/// surface of the document.
private struct NativeTextSelectionHighlight: View {
    let layouts: [Text.LayoutKey.AnchoredLayout]
    let attribute: SelectableTextAttribute
    let state: NativeTextSelectionState
    @Environment(\.appearsActive) private var appearsActive

    var body: some View {
        if let range = state.ranges[attribute.id], let anchored = layouts.first {
            GeometryReader { proxy in
                Path { path in
                    let lines = anchored.layout.selectionLines(attribute, origin: proxy[anchored.origin])
                    for rect in TextSelectionModel.rects(range, lines: lines) { path.addRect(rect.cgRect) }
                }
                .fill(color)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private var color: Color {
        #if os(macOS)
        Color(nsColor: appearsActive ? .selectedTextBackgroundColor : .unemphasizedSelectedTextBackgroundColor)
        #else
        Color.accentColor.opacity(0.3)
        #endif
    }
}

extension TextSelectionRect {
    var cgRect: CGRect { CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY) }
}

extension Text.Layout {
    var selectable: SelectableTextAttribute? {
        for line in self {
            for run in line {
                if let attribute = run[SelectableTextAttribute.self] { return attribute }
            }
        }
        return nil
    }

    /// The glyphs of a tagged text by the characters they stand for. SwiftUI
    /// only promises the distance between two character indices, so they
    /// count from the layout's first character.
    func selectionLines(_ attribute: SelectableTextAttribute, origin: CGPoint) -> [TextSelectionLine] {
        struct Glyph { let start: CharacterIndex, rect: CGRect, isRightToLeft: Bool }
        var lines: [(rect: CGRect, glyphs: [Glyph])] = []
        for line in self {
            var glyphs: [Glyph] = []
            for run in line {
                for slice in run {
                    guard let start = slice.characterIndices.min() else { continue }
                    glyphs.append(.init(start: start, rect: slice.typographicBounds.rect,
                                        isRightToLeft: run.layoutDirection == .rightToLeft))
                }
            }
            lines.append((line.typographicBounds.rect, glyphs))
        }
        let starts = Set(lines.flatMap { $0.glyphs.map(\.start) }).sorted()
        guard let first = starts.first else { return [] }
        let length = attribute.map.layoutLength
        let units = Array(attribute.text.utf16)
        var ranges: [CharacterIndex: Range<Int>] = [:]
        for (index, start) in starts.enumerated() {
            let lower = first.distance(to: start)
            let upper = index + 1 < starts.count ? first.distance(to: starts[index + 1]) : length
            guard lower < upper, let mapped = attribute.map.range(lower..<upper) else { continue }
            // A line break has no glyph of its own.
            var end = Swift.min(mapped.upperBound, units.count)
            while end > mapped.lowerBound, [0x0A, 0x0D, 0x2028, 0x2029].contains(units[end - 1]) { end -= 1 }
            if mapped.lowerBound < end { ranges[start] = mapped.lowerBound..<end }
        }
        return lines.map { line in
            var clusters: [Range<Int>: TextSelectionCluster] = [:]
            for glyph in line.glyphs {
                guard let range = ranges[glyph.start] else { continue }
                let minX = Double(origin.x + glyph.rect.minX), maxX = Double(origin.x + glyph.rect.maxX)
                let known = clusters[range]
                clusters[range] = .init(range: range, minX: Swift.min(minX, known?.minX ?? minX),
                    maxX: Swift.max(maxX, known?.maxX ?? maxX), isRightToLeft: glyph.isRightToLeft)
            }
            return TextSelectionLine(minY: Double(origin.y + line.rect.minY), maxY: Double(origin.y + line.rect.maxY),
                                     clusters: Array(clusters.values))
        }
    }
}

/// The host side of `markdownSharedTextSelection()`.
struct NativeSharedTextSelection: ViewModifier {
    let enabled: Bool
    #if os(macOS)
    @State private var state = NativeTextSelectionState()

    func body(content: Content) -> some View {
        content
            .environment(\.nativeSharedSelection, enabled ? state : nil)
            .environment(\.markdownTextSelection, enabled)
            .overlayPreferenceValue(Text.LayoutKey.self) { layouts in
                if enabled {
                    GeometryReader { proxy in
                        NativeTextSelectionOverlay(texts: layouts.compactMap { anchored in
                            anchored.layout.selectable.map {
                                .init(attribute: $0, layout: anchored.layout, origin: proxy[anchored.origin])
                            }
                        }, state: state)
                    }
                    .accessibilityHidden(true)
                }
            }
    }
    #else
    func body(content: Content) -> some View {
        content.environment(\.markdownTextSelection, enabled)
    }
    #endif
}

#if os(macOS)
/// One tagged layout at its place in the overlay.
struct NativePlacedText {
    let attribute: SelectableTextAttribute
    let layout: Text.Layout
    let origin: CGPoint
}

private struct NativeTextSelectionOverlay: NSViewRepresentable {
    let texts: [NativePlacedText]
    let state: NativeTextSelectionState

    func makeNSView(context: Context) -> NativeTextSelectionView { NativeTextSelectionView(state: state) }

    func updateNSView(_ view: NativeTextSelectionView, context: Context) { view.texts = texts }
}

/// Takes the events of the shared selection. It draws nothing, and it leaves
/// every point beside the texts to the views below.
final class NativeTextSelectionView: NSView, NSUserInterfaceValidations, @MainActor NSServicesMenuRequestor {
    private enum Unit { case character, word, container }

    private let state: NativeTextSelectionState
    private var cachedModel: TextSelectionModel?
    private var drag: (unit: Unit, origin: TextSelectionRange, start: CGPoint, moved: Bool, link: URL?)?

    var texts: [NativePlacedText] = [] {
        didSet {
            cachedModel = nil
            guard selection != nil else { return }
            // Not during SwiftUI's update: a new layout keeps the selection
            // while its texts are still shown.
            Task { @MainActor [weak self] in
                guard let self, let range = self.selection else { return }
                self.select(self.model.contains(range) ? range : nil)
            }
        }
    }

    private(set) var selection: TextSelectionRange?

    init(state: NativeTextSelectionState) {
        self.state = state
        super.init(frame: .zero)
        focusRingType = .none
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The glyph geometry, made when an event first needs it.
    var model: TextSelectionModel {
        if let cachedModel { return cachedModel }
        let made = TextSelectionModel(texts: texts.map { text in
            SelectableText(id: text.attribute.id, text: text.attribute.text, flow: text.attribute.flow,
                links: text.attribute.links, lines: text.layout.selectionLines(text.attribute, origin: text.origin))
        })
        cachedModel = made
        return made
    }

    var selectedString: String? {
        guard let selection else { return nil }
        let string = model.string(selection)
        return string.isEmpty ? nil : string
    }

    func select(_ range: TextSelectionRange?) {
        selection = range
        let ranges = range.map(model.selectedRanges) ?? [:]
        if state.ranges != ranges { state.ranges = ranges }
    }

    // MARK: View

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func isAccessibilityElement() -> Bool { false }

    override func resignFirstResponder() -> Bool {
        select(nil)
        return super.resignFirstResponder()
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        guard bounds.contains(local) else { return nil }
        if let event = NSApp.currentEvent, Self.opensMenu(event) {
            // The host's own menu, except on selected text.
            return isSelected(local) ? self : nil
        }
        return takes(local) ? self : nil
    }

    private static func opensMenu(_ event: NSEvent) -> Bool {
        event.type == .rightMouseDown || (event.type == .leftMouseDown && event.modifierFlags.contains(.control))
    }

    private func isSelected(_ point: CGPoint) -> Bool {
        guard let selection, let hit = model.cluster(x: point.x, y: point.y) else { return false }
        return model.contains(hit.id, hit.range, in: selection)
    }

    /// Texts with some room beside them, where a drag often starts. A scroll
    /// view keeps its own events.
    func takes(_ point: CGPoint) -> Bool {
        let scrolled = Set(texts.lazy.filter(\.attribute.scrolls).map(\.attribute.id))
        return model.texts.contains { text in
            guard !scrolled.contains(text.id), let first = text.lines.first else { return false }
            var frame = CGRect(x: first.minX, y: first.minY, width: 0, height: 0)
            for line in text.lines {
                frame = frame.union(CGRect(x: line.minX, y: line.minY, width: line.maxX - line.minX, height: line.maxY - line.minY))
            }
            return frame.insetBy(dx: -24, dy: -2).contains(point)
        }
    }

    // MARK: Pointer

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .cursorUpdate,
            .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    override func mouseMoved(with event: NSEvent) { updateCursor(event) }
    override func cursorUpdate(with event: NSEvent) { updateCursor(event) }
    override func mouseExited(with event: NSEvent) { NSCursor.arrow.set() }

    private func updateCursor(_ event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if !takes(point) {
            NSCursor.arrow.set()
        } else if model.link(x: point.x, y: point.y) != nil {
            NSCursor.pointingHand.set()
        } else {
            NSCursor.iBeam.set()
        }
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let point = convert(event.locationInWindow, from: nil)
        guard let position = model.position(x: point.x, y: point.y) else { return }
        let caret = TextSelectionRange(anchor: position, head: position)
        switch event.clickCount {
        case ...1:
            if event.modifierFlags.contains(.shift), let selection {
                let extended = TextSelectionRange(anchor: selection.anchor, head: position)
                drag = (.character, .init(anchor: selection.anchor, head: selection.anchor), point, true, nil)
                select(extended)
            } else {
                drag = (.character, caret, point, false, model.link(x: point.x, y: point.y))
                select(caret)
            }
        case 2:
            let word = model.word(x: point.x, y: point.y) ?? caret
            drag = (.word, word, point, true, nil)
            select(word)
        default:
            let container = model.container(x: point.x, y: point.y) ?? caret
            drag = (.container, container, point, true, nil)
            select(container)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard var drag else { return }
        let point = convert(event.locationInWindow, from: nil)
        if !drag.moved {
            // A click with an unsteady hand still opens a link.
            guard hypot(point.x - drag.start.x, point.y - drag.start.y) > 3 else { return }
            drag.moved = true
            self.drag = drag
        }
        switch drag.unit {
        case .character:
            guard let head = model.position(x: point.x, y: point.y) else { return }
            select(.init(anchor: drag.origin.anchor, head: head))
        case .word:
            guard let word = model.word(x: point.x, y: point.y) else { return }
            select(model.union(drag.origin, word))
        case .container:
            guard let container = model.container(x: point.x, y: point.y) else { return }
            select(model.union(drag.origin, container))
        }
        autoscroll(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        defer { drag = nil }
        guard let drag, !drag.moved, let link = drag.link else { return }
        let point = convert(event.locationInWindow, from: nil)
        guard model.link(x: point.x, y: point.y) == link, let hit = model.cluster(x: point.x, y: point.y) else { return }
        state.linkActions[hit.id]?(link)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard selectedString != nil else { return nil }
        let menu = NSMenu()
        let copy = #selector(copy(_:))
        let title = NSTextView.defaultMenu?.items.first { $0.action == copy }?.title ?? "Copy"
        menu.addItem(withTitle: title, action: copy, keyEquivalent: "").target = self
        return menu
    }

    // MARK: Keyboard and menus

    override func keyDown(with event: NSEvent) {
        guard let selection else { return super.keyDown(with: event) }
        if event.modifierFlags.contains(.shift), event.modifierFlags.contains(.numericPad) || event.modifierFlags.contains(.function) {
            interpretKeyEvents([event])
        } else if event.keyCode == 53, !selection.isEmpty {
            select(nil)
        } else {
            super.keyDown(with: event)
        }
    }

    override func doCommand(by selector: Selector) {
        if responds(to: selector) { super.doCommand(by: selector) }
    }

    private func extend(_ step: TextSelectionModel.Step, forward: Bool) {
        guard let selection, let head = model.moved(selection.head, by: step, forward: forward) else { return }
        select(.init(anchor: selection.anchor, head: head))
        if let caret = model.caret(head) { scrollToVisible(caret.cgRect.insetBy(dx: 0, dy: -8)) }
    }

    override func moveRightAndModifySelection(_ sender: Any?) { extend(.character, forward: true) }
    override func moveLeftAndModifySelection(_ sender: Any?) { extend(.character, forward: false) }
    override func moveWordRightAndModifySelection(_ sender: Any?) { extend(.word, forward: true) }
    override func moveWordLeftAndModifySelection(_ sender: Any?) { extend(.word, forward: false) }
    override func moveDownAndModifySelection(_ sender: Any?) { extend(.line, forward: true) }
    override func moveUpAndModifySelection(_ sender: Any?) { extend(.line, forward: false) }
    override func moveParagraphForwardAndModifySelection(_ sender: Any?) { extend(.container, forward: true) }
    override func moveParagraphBackwardAndModifySelection(_ sender: Any?) { extend(.container, forward: false) }
    override func moveToEndOfDocumentAndModifySelection(_ sender: Any?) { extend(.document, forward: true) }
    override func moveToBeginningOfDocumentAndModifySelection(_ sender: Any?) { extend(.document, forward: false) }

    override func selectAll(_ sender: Any?) { select(model.all) }

    @objc func copy(_ sender: Any?) {
        guard let string = selectedString else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
    }

    func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        switch item.action {
        case #selector(copy(_:)): selectedString != nil
        case #selector(selectAll(_:)): !model.texts.isEmpty
        default: true
        }
    }

    override func validRequestor(forSendType sendType: NSPasteboard.PasteboardType?,
                                 returnType: NSPasteboard.PasteboardType?) -> Any? {
        if returnType == nil, sendType == .string, selectedString != nil { return self }
        return super.validRequestor(forSendType: sendType, returnType: returnType)
    }

    func writeSelection(to pasteboard: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Bool {
        guard types.contains(.string), let string = selectedString else { return false }
        pasteboard.clearContents()
        return pasteboard.setString(string, forType: .string)
    }

    func readSelection(from pasteboard: NSPasteboard) -> Bool { false }
}
#endif
