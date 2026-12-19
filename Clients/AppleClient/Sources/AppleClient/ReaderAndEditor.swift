// SPDX-License-Identifier: Apache-2.0
import MarkdownSemantics
import MarkdownSession
import SwiftUI
import SwiftUIMD
import SwiftUIMDCore
import SwiftUIMDEditor

/// A reader and a block editor over the same source. Preparation happens in
/// `load`, never in a view body; the engine session owns revisions.
@MainActor
public struct ReaderAndEditor: View {
    let document: PreparedMarkdownDocument
    @State private var editor: MarkdownBlockEditorModel

    public init(document: PreparedMarkdownDocument) {
        self.document = document
        _editor = State(initialValue: MarkdownBlockEditorModel(document: document))
    }

    public var body: some View {
        HStack {
            ScrollView { MarkdownView(document: document) }
            MarkdownBlockEditor(editor) { text in TextEditor(text: text) }
        }
    }

    /// Opens a source in a session and prepares the native document from
    /// the session's own parse: one parse for both.
    public static func load(_ source: String) async throws -> (MarkdownSession, PreparedMarkdownDocument) {
        let session = MarkdownSession()
        try await session.open(SourceText(source))
        guard let snapshot = await session.snapshot else { throw CancellationError() }
        return (session, try MarkdownPreparer().prepare(parsed: snapshot.parse))
    }
}
