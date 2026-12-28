// SPDX-License-Identifier: Apache-2.0
import SwiftHighlight
import SwiftHighlightEditor
import SwiftHighlightSwiftUI
import SwiftUI

/// Markdown source to change, with colours for its marks.
struct SourceEditor: View {
    @Binding var text: String

    var body: some View {
        CodeEditor(text: $text, language: "markdown")
            .codeTheme(.xcode)
            .codeLineWrapping(true)
            .accessibilityLabel("Markdown source")
    }
}

#if os(macOS)
import AppKit

@MainActor func copyToPasteboard(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
}
#else
import UIKit

@MainActor func copyToPasteboard(_ text: String) { UIPasteboard.general.string = text }
#endif

/// Copies a source and says so for a moment.
struct CopyButton: View {
    let text: String
    @State private var copies = 0
    @State private var isConfirming = false

    var body: some View {
        Button(isConfirming ? "Copied" : "Copy", systemImage: isConfirming ? "checkmark" : "doc.on.doc") {
            copyToPasteboard(text)
            copies += 1
        }
        .help("Copy the Markdown source")
        .contentTransition(.symbolEffect(.replace))
        .sensoryFeedback(.success, trigger: copies)
        .task(id: copies) {
            guard copies > 0 else { return }
            isConfirming = true
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { isConfirming = false }
        }
    }
}
