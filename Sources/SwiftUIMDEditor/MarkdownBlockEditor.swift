// SPDX-License-Identifier: Apache-2.0
import Foundation
import Observation
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif
import SwiftUIMD
import SwiftUIMDCore

/// 0.2.0 (editor): the state of a block editor. One top-level block at a
/// time is active; it is edited as plain Markdown source and never rendered
/// while active. Leaving it (activating another block, `commit()`) applies
/// the edit: the document is re-prepared off the main actor, only around the
/// edited block where possible (`MarkdownPreparer.prepare(_:applyingTo:)`),
/// and every unchanged row keeps its identity and presentation.
@MainActor
@Observable
public final class MarkdownBlockEditorModel {
    /// The current document; changes only when an edit is committed or the
    /// host replaces it.
    public private(set) var document: PreparedMarkdownDocument
    /// One row per top-level block, with identities stable across edits.
    public private(set) var rows: [MarkdownBlockRow]
    /// The block being edited as source, if any.
    public private(set) var activeBlock: MarkdownBlockID?
    /// The active block's source as edited so far.
    public var draft: String = ""
    /// The last failed commit; the block stays active with its draft.
    public private(set) var lastError: (any Error)?

    @ObservationIgnored private var model: MarkdownDocumentModel
    @ObservationIgnored private var original = ""
    @ObservationIgnored private var commitTask: Task<Void, Never>?

    public init(document: PreparedMarkdownDocument) {
        let model = MarkdownDocumentModel(document)
        self.model = model
        self.document = document
        self.rows = model.rows
    }

    /// Whether the active block's draft differs from its source.
    public var hasChanges: Bool { activeBlock != nil && draft != original }

    /// Starts editing `id`; an active block is committed first.
    public func activate(_ id: MarkdownBlockID) async {
        guard id != activeBlock else { return }
        await commit()
        guard activeBlock == nil, let row = model.row(id) else { return }
        let source = document.source(of: row.block).map(String.init) ?? ""
        original = source
        draft = source
        lastError = nil
        activeBlock = id
    }

    /// Leaves the active block and applies its draft. Without changes this
    /// only leaves the block; nothing is parsed.
    public func commit() async {
        if let commitTask { await commitTask.value }
        guard let id = activeBlock else { return }
        guard draft != original else {
            activeBlock = nil
            return
        }
        guard let row = model.row(id), let range = row.block.utf8Range else {
            activeBlock = nil
            return
        }
        let edit = MarkdownSourceEdit(utf8Range: range.lowerBound..<range.upperBound, replacement: draft)
        let base = model.document
        let task = Task { @MainActor in
            do {
                let next = try await Task.detached(priority: .userInitiated) {
                    try MarkdownPreparer().prepare(edit, applyingTo: base)
                }.value
                guard self.model.document.revision == base.revision else { return }
                self.model.update(to: next)
                self.document = next
                self.rows = self.model.rows
                self.activeBlock = nil
                self.lastError = nil
            } catch {
                self.lastError = error
            }
        }
        commitTask = task
        await task.value
        commitTask = nil
    }

    /// Leaves the active block and drops its draft.
    public func cancel() {
        activeBlock = nil
        draft = ""
        original = ""
    }

    /// Replaces the document (for example after the file changed on disk).
    /// An active block is left without applying its draft; rows whose
    /// content is unchanged keep their identity.
    public func replace(with document: PreparedMarkdownDocument) {
        cancel()
        model.update(to: document)
        self.document = document
        rows = model.rows
    }
}

/// 0.2.0 (editor): a block editor. Every inactive block is a rendered
/// `MarkdownView(block:in:)` row; clicking one makes it active. The active
/// block shows the host's source editor (for example Swift-Highlight's
/// `CodeEditor` with the `markdown` language) and no preview: formulas,
/// diagrams and everything else render when the block is left. Escape or
/// clicking another block leaves it.
///
/// The host owns the scroll container:
///
/// ```swift
/// ScrollView {
///     MarkdownBlockEditor(model) { source in
///         CodeEditor(text: source, language: "markdown")
///     }
/// }
/// ```
public struct MarkdownBlockEditor<Editor: View>: View {
    @Bindable private var model: MarkdownBlockEditorModel
    private let style: SemanticStyleSnapshot?
    private let editor: (Binding<String>) -> Editor

    public init(_ model: MarkdownBlockEditorModel, style: SemanticStyleSnapshot? = nil,
                @ViewBuilder editor: @escaping (Binding<String>) -> Editor) {
        self._model = Bindable(model)
        self.style = style
        self.editor = editor
    }

    public var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(model.rows) { row in
                if row.id == model.activeBlock {
                    editor($model.draft)
                        // Until the source editor can size itself to its text
                        // (Swift-Highlight issue draft), reserve its lines.
                        .frame(height: Self.height(of: model.draft))
                        .onKeyPress(.escape) {
                            Task { await model.commit() }
                            return .handled
                        }
                } else {
                    MarkdownView(block: row.block, in: model.document, style: style, edges: .documentFlow)
                        .contentShape(Rectangle())
                        .onTapGesture { Task { await model.activate(row.id) } }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The draft's lines in the system monospaced font, plus editor insets.
    static func height(of draft: String) -> CGFloat {
        let lines = draft.reduce(1) { $1 == "\n" ? $0 + 1 : $0 }
        #if os(macOS)
        let font = NSFont.monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        let line = NSLayoutManager().defaultLineHeight(for: font)
        #else
        let line = UIFont.monospacedSystemFont(ofSize: UIFont.systemFontSize, weight: .regular).lineHeight
        #endif
        return ceil(CGFloat(min(lines, 400)) * line) + 16
    }
}
