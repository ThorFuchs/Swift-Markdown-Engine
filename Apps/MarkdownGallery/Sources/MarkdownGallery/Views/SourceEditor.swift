// SPDX-License-Identifier: Apache-2.0
import SwiftHighlight
import SwiftHighlightApple
import SwiftHighlightEditor
import SwiftHighlightSwiftUI
import SwiftUI

/// Markdown source to change, with colours for its marks.
struct SourceEditor: View {
    @Binding var text: String
    /// Whether the editor is as tall as its text, for a page that scrolls as a whole.
    var fitsContent = false

    /// The colour behind the text, for the room around an editor that is smaller than its place.
    static var background: Color {
        #if os(macOS)
        Color(nsColor: HighlightTheme.xcode.backgroundColor)
        #else
        Color(uiColor: HighlightTheme.xcode.backgroundColor)
        #endif
    }

    var body: some View {
        CodeEditor(text: $text, language: "markdown")
            .codeTheme(.xcode)
            .codeEditorSizing(fitsContent ? .fitsContent : .scrolls)
            .codeLineWrapping(wrapsLines)
            .accessibilityLabel("Markdown source")
    }

    /// On the Mac, an editor that fits its content and wraps its lines never settles on a height inside a split view.
    /// AppKit then ends the app (Swift-Highlight 1.17). Long lines scroll sideways there instead.
    private var wrapsLines: Bool {
        #if os(macOS)
        !fitsContent
        #else
        true
        #endif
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
