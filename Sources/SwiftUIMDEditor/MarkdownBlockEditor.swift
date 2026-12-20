// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftUI
import UniformTypeIdentifiers
@_exported import SwiftUIMDEditorCore
import SwiftUIMD
import SwiftUIMDCore

/// What the host's source editor gets for the block being edited.
///
/// Bind ``text`` to the editor, put the caret where ``caret`` says (once
/// per generation) and give the editor keyboard focus. Report the editor's
/// edges so the user can leave the block with the arrow keys:
///
/// ```swift
/// MarkdownBlockEditor(model) { input in
///     CodeEditor(text: input.text, language: "markdown")
///         .codeEditorBoundary { boundary in
///             switch boundary {
///             case .top(let column): input.crossEdge(.top, column)
///             case .bottom(let column): input.crossEdge(.bottom, column)
///             case .escape, .commandReturn: input.leave()
///             }
///         }
/// }
/// ```
public struct MarkdownBlockEditorInput {
    /// The block being edited.
    public let block: MarkdownBlockID
    /// The block's source as edited so far.
    public let text: Binding<String>
    /// Where to put the caret; a new generation is a new request.
    public let caret: BlockCaretRequest?
    private let model: MarkdownBlockEditorModel

    @MainActor init(model: MarkdownBlockEditorModel, block: MarkdownBlockID) {
        self.model = model
        self.block = block
        self.text = Binding(get: { model.draft }, set: { model.draft = $0 })
        self.caret = model.caretRequest?.block == block ? model.caretRequest : nil
    }

    /// The caret is on the first (top) or last (bottom) line and the user
    /// pressed Up or Down. Returns true when the editor left the block, so
    /// the source editor must not move its caret; false at the first or last
    /// block of the document.
    @MainActor @discardableResult
    public func crossEdge(_ edge: BlockEdge, _ column: Int) -> Bool {
        model.perform(.crossEdge(edge, column: column))
    }

    /// Leaves the block and focuses it (Escape, Command+Return). Returns true.
    @MainActor @discardableResult
    public func leave() -> Bool {
        model.perform(.leaveContent)
    }

    /// The number of lines of the draft, for a host that reserves the
    /// editor's height itself.
    @MainActor public var lineCount: Int {
        model.draft.utf8.reduce(1) { $1 == UInt8(ascii: "\n") ? $0 + 1 : $0 }
    }
}

/// How one inactive block is shown, with its current source (its draft
/// while that is being applied).
public struct MarkdownBlockPlaceholderInput {
    public let row: MarkdownBlockRow
    public let source: String
    /// True while the block's draft is being applied; ``row`` still holds
    /// the previous content then.
    public let isApplying: Bool
}

/// The default inactive block: its Markdown source as plain, quiet text.
/// Nothing is rendered; the block has the height of its source lines.
public struct MarkdownSourcePlaceholder: View {
    private let source: String

    public init(_ input: MarkdownBlockPlaceholderInput) {
        source = input.source
    }

    public var body: some View {
        Text(verbatim: source.isEmpty ? " " : source)
            .font(.system(.body, design: .monospaced))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A block editor (ADR ED-02): one row per top-level block, three modes.
///
/// - **Block** (teal): one focused block. Up/Down move, Shift+Up/Down start
///   a range, Return edits the source.
/// - **Content** (accent color): the focused block's source in the host's
///   editor; nothing is rendered while it is edited. Escape, Command+Return
///   or Up/Down across the first or last line leave it, and its edit is
///   applied in the background.
/// - **Select** (purple): a range of blocks from an anchor; Escape collapses
///   it.
///
/// Inactive blocks are drawn by `placeholder`; the default shows their
/// source. The editor owns its scroll view and scrolls the focus into view
/// by the smallest distance.
public struct MarkdownBlockEditor<Editor: View, Placeholder: View>: View {
    private let model: MarkdownBlockEditorModel
    private let editor: (MarkdownBlockEditorInput) -> Editor
    private let placeholder: (MarkdownBlockPlaceholderInput) -> Placeholder
    @FocusState private var structuralFocus: Bool
    @Environment(\.markdownBlockEditorContentWidth) private var contentWidth

    public init(_ model: MarkdownBlockEditorModel,
                @ViewBuilder editor: @escaping (MarkdownBlockEditorInput) -> Editor,
                @ViewBuilder placeholder: @escaping (MarkdownBlockPlaceholderInput) -> Placeholder) {
        self.model = model
        self.editor = editor
        self.placeholder = placeholder
    }

    public var body: some View {
        VStack(spacing: 0) {
            if model.zoom != BlockZoom() {
                MarkdownBlockZoomBar(model: model)
                Divider()
            }
            scroll
        }
    }

    private var scroll: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(model.slots(after: nil)) { slot in
                        MarkdownBlockEditorSlot(model: model, slot: slot, editor: editor)
                            .id(slot.id)
                    }
                    ForEach(model.visibleRows) { row in
                        MarkdownBlockEditorRow(model: model, row: row, editor: editor, placeholder: placeholder)
                            .id(row.id)
                        ForEach(model.slots(after: row.id)) { slot in
                            MarkdownBlockEditorSlot(model: model, slot: slot, editor: editor)
                                .id(slot.id)
                        }
                    }
                }
                .padding(.vertical, 12)
                .padding(.horizontal, 16)
                .frame(maxWidth: contentWidth ?? .infinity)
                .frame(maxWidth: .infinity)
            }
            .focusable(model.mode != .content)
            .focused($structuralFocus)
            .focusEffectDisabled()
            .onKeyPress(phases: [.down, .repeat]) { press in
                guard model.mode != .content, let key = BlockEditorKey(press.key, characters: press.characters)
                else { return .ignored }
                return model.handle(key, modifiers: BlockEditorModifiers(press.modifiers)) ? .handled : .ignored
            }
            #if os(macOS)
            .onCopyCommand { Self.items(model.selectedSource()) }
            .onCutCommand {
                let items = Self.items(model.selectedSource())
                model.perform(.deleteBlocks)
                return items
            }
            .onPasteCommand(of: [.plainText, .utf8PlainText]) { providers in
                guard let provider = providers.first else { return }
                _ = provider.loadObject(ofClass: NSString.self) { object, _ in
                    guard let text = object as? NSString else { return }
                    let string = String(text)
                    Task { @MainActor in model.insert(string) }
                }
            }
            #endif
            .onChange(of: model.revealRequest) { _, request in
                guard let request else { return }
                proxy.scrollTo(request.block)
            }
            .onChange(of: model.mode, initial: true) { _, mode in
                structuralFocus = mode != .content
            }
        }
    }

    private static func items(_ text: String?) -> [NSItemProvider] {
        text.map { [NSItemProvider(object: $0 as NSString)] } ?? []
    }
}

extension MarkdownBlockEditor where Placeholder == MarkdownSourcePlaceholder {
    /// A block editor whose inactive blocks show their source.
    public init(_ model: MarkdownBlockEditorModel,
                @ViewBuilder editor: @escaping (MarkdownBlockEditorInput) -> Editor) {
        self.init(model, editor: editor, placeholder: { MarkdownSourcePlaceholder($0) })
    }
}

extension MarkdownBlockEditor where Placeholder == MarkdownRenderedBlock {
    /// 0.2.0: a block editor whose inactive blocks are rendered with
    /// `MarkdownView(block:in:)`. A block whose edit is being applied shows
    /// its source until it is rendered.
    public init(_ model: MarkdownBlockEditorModel, style: SemanticStyleSnapshot? = nil,
                @ViewBuilder editor: @escaping (Binding<String>) -> Editor) {
        self.init(model, editor: { editor($0.text) },
                  placeholder: { MarkdownRenderedBlock($0, document: model.document, style: style) })
    }
}

/// An inactive block rendered with `MarkdownView(block:in:)`; its source
/// while its edit is being applied.
public struct MarkdownRenderedBlock: View {
    private let input: MarkdownBlockPlaceholderInput
    private let document: PreparedMarkdownDocument
    private let style: SemanticStyleSnapshot?

    public init(_ input: MarkdownBlockPlaceholderInput, document: PreparedMarkdownDocument,
                style: SemanticStyleSnapshot? = nil) {
        self.input = input
        self.document = document
        self.style = style
    }

    public var body: some View {
        if input.isApplying {
            MarkdownSourcePlaceholder(input)
        } else {
            MarkdownView(block: input.row.block, in: document, style: style, edges: .documentFlow)
        }
    }
}

private struct MarkdownBlockEditorRow<Editor: View, Placeholder: View>: View {
    let model: MarkdownBlockEditorModel
    let row: MarkdownBlockRow
    let editor: (MarkdownBlockEditorInput) -> Editor
    let placeholder: (MarkdownBlockPlaceholderInput) -> Placeholder

    var body: some View {
        let id = row.id
        Group {
            if model.activeBlock == id {
                editor(MarkdownBlockEditorInput(model: model, block: id))
                    .onKeyPress(.escape) { model.perform(.leaveContent) ? .handled : .ignored }
            } else {
                placeholder(MarkdownBlockPlaceholderInput(row: row, source: model.source(of: id),
                                                          isApplying: model.pendingSources[id] != nil))
                    .blockClicks(model, id)
                    .overlay(alignment: .trailing) {
                        if model.zoom.outline {
                            Text("\(model.sectionSize(of: id)) blocks")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .padding(.trailing, 48)
                        }
                    }
            }
        }
        .blockChrome(model, id)
    }
}

/// Where the editor is zoomed: the document and the sections down to the
/// zoomed one, each a button that zooms there, and the outline state.
private struct MarkdownBlockZoomBar: View {
    let model: MarkdownBlockEditorModel

    var body: some View {
        HStack(spacing: 4) {
            Button("Document") { model.zoom(to: nil) }
            ForEach(model.breadcrumb) { row in
                Image(systemName: "chevron.right")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
                Button(Self.title(model.source(of: row.id))) { model.zoom(to: row.id) }
            }
            Spacer(minLength: 8)
            if model.zoom.outline {
                Text("Outline")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.borderless)
        .lineLimit(1)
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Zoom")
    }

    /// A heading's text without its `#` marks.
    static func title(_ source: String) -> String {
        let line = source.split(separator: "\n", maxSplits: 1).first.map(String.init) ?? source
        let trimmed = line.drop { $0 == "#" || $0 == " " }
        return trimmed.isEmpty ? line : String(trimmed)
    }
}

/// A new block that is not part of the document yet: the source editor
/// with the launcher while it is edited, its text while it is applied.
private struct MarkdownBlockEditorSlot<Editor: View>: View {
    let model: MarkdownBlockEditorModel
    let slot: BlockInsertionSlot
    let editor: (MarkdownBlockEditorInput) -> Editor

    var body: some View {
        let id = slot.id
        Group {
            if model.activeBlock == id {
                VStack(alignment: .leading, spacing: 6) {
                    editor(MarkdownBlockEditorInput(model: model, block: id))
                        .onKeyPress(.escape) { model.perform(.leaveContent) ? .handled : .ignored }
                    if let palette = model.palette {
                        MarkdownBlockPaletteView(palette: palette) { model.choose($0) }
                    }
                }
            } else {
                let source = model.source(of: id)
                Text(verbatim: source.isEmpty ? "New block" : source)
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .blockClicks(model, id)
            }
        }
        .blockChrome(model, id)
    }
}

/// The templates that match what was typed into a new block; the selected
/// one is chosen with Return, any one with a click.
struct MarkdownBlockPaletteView: View {
    let palette: BlockPalette
    let choose: (BlockTemplate) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(palette.matches.enumerated()), id: \.element.id) { index, template in
                HStack(spacing: 8) {
                    Text(verbatim: template.mnemonic.map(String.init) ?? "")
                        .font(.caption.monospaced().weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 14)
                    Text(template.title)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(index == palette.selection ? Color.accentColor.opacity(0.22) : .clear,
                            in: .rect(cornerRadius: 4))
                .contentShape(Rectangle())
                .onTapGesture { choose(template) }
                .accessibilityAddTraits(index == palette.selection ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(4)
        .frame(maxWidth: 260, alignment: .leading)
        .background(.regularMaterial, in: .rect(cornerRadius: 8))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(palette.isSlash ? "Slash commands" : "New block")
    }
}

extension View {
    /// Click: edit the block's source. Shift-click: extend the range to it.
    /// On iOS, a tap edits; ranges come from the keyboard.
    func blockClicks(_ model: MarkdownBlockEditorModel, _ id: MarkdownBlockID) -> some View {
        #if os(macOS)
        contentShape(Rectangle())
            .gesture(ExclusiveGesture(TapGesture().modifiers(.shift), TapGesture()).onEnded { value in
                switch value {
                case .first: model.perform(.extend(to: id))
                case .second: model.perform(.activate(id, .start))
                }
            })
        #else
        contentShape(Rectangle())
            .onTapGesture { model.perform(.activate(id, .start)) }
        #endif
    }

    /// Focus and range in the mode colours, with the mode's name on the
    /// focus.
    func blockChrome(_ model: MarkdownBlockEditorModel, _ id: MarkdownBlockID) -> some View {
        let focused = model.focus == id
        let selected = model.isSelected(id)
        let mode = model.mode
        let tint = BlockChrome.tint(for: mode)
        let reading = model.highlightedBlock == id && model.activeBlock != id
        return padding(.horizontal, 8)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(BlockReadAlongBackground(active: reading))
            .background(RoundedRectangle(cornerRadius: 6)
                .fill(selected && mode == .select ? tint.opacity(0.12) : .clear))
            .overlay(RoundedRectangle(cornerRadius: 6)
                .strokeBorder(focused ? tint : (selected ? tint.opacity(0.45) : .clear),
                              lineWidth: focused ? 2 : 1))
            .overlay(alignment: .topTrailing) {
                if focused {
                    Text(BlockChrome.label(for: mode))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(tint)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(.background))
                        .offset(x: -6, y: -8)
                        .accessibilityHidden(true)
                }
            }
            .accessibilityElement(children: model.activeBlock == id ? .contain : .combine)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityValue(focused ? Text(BlockChrome.label(for: mode)) : Text(verbatim: ""))
    }
}

/// The read-along mark behind a block, in the host's tint.
private struct BlockReadAlongBackground: View {
    let active: Bool
    @Environment(\.markdownBlockReadAlongTint) private var tint

    var body: some View {
        RoundedRectangle(cornerRadius: 6).fill(active ? tint : .clear)
    }
}

extension EnvironmentValues {
    /// The fill behind the block that read-along marks. Defaults to the
    /// accent colour at low opacity.
    @Entry public var markdownBlockReadAlongTint: Color = .accentColor.opacity(0.14)
}

extension EnvironmentValues {
    /// The widest the blocks of a block editor get, centred in its scroll
    /// view; nil (the default) uses the whole width.
    @Entry public var markdownBlockEditorContentWidth: CGFloat? = nil
}

extension View {
    /// Limits the blocks of a block editor to a readable width, centred in
    /// the editor's own scroll view, so the host doesn't need a second
    /// scroll view around the editor for that. The scroll view still spans
    /// the editor, so scrolling works over the margins too.
    public func markdownBlockEditorContentWidth(_ width: CGFloat?) -> some View {
        environment(\.markdownBlockEditorContentWidth, width)
    }

    /// Sets the fill behind the block that
    /// ``MarkdownBlockEditorModel/highlightedSourceRange`` marks.
    public func markdownBlockReadAlongTint(_ tint: Color) -> some View {
        environment(\.markdownBlockReadAlongTint, tint)
    }
}

enum BlockChrome {
    static func tint(for mode: BlockEditorMode) -> Color {
        switch mode {
        case .content: .accentColor
        case .block: .teal
        case .select: .purple
        }
    }

    static func label(for mode: BlockEditorMode) -> String {
        switch mode {
        case .content: "Edit"
        case .block: "Block"
        case .select: "Select"
        }
    }
}

extension BlockEditorKey {
    init?(_ key: KeyEquivalent, characters: String) {
        switch key {
        case .upArrow: self = .up
        case .downArrow: self = .down
        case .home: self = .home
        case .end: self = .end
        case .pageUp: self = .pageUp
        case .pageDown: self = .pageDown
        case .return: self = .return
        case .escape: self = .escape
        case .delete, .deleteForward: self = .delete
        default:
            self = .character(characters.first ?? key.character)
        }
    }
}

extension BlockEditorModifiers {
    init(_ modifiers: EventModifiers) {
        var result: BlockEditorModifiers = []
        if modifiers.contains(.shift) { result.insert(.shift) }
        if modifiers.contains(.command) { result.insert(.command) }
        if modifiers.contains(.option) { result.insert(.option) }
        if modifiers.contains(.control) { result.insert(.control) }
        self = result
    }
}
