// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftUI
import SwiftUIMDCore

// Two host options for the shown text: system text selection and marked
// ranges. Both are off by default and neither takes part in preparation,
// measurement or any cache key.

/// The backgrounds of marked text. Pick colours that keep the style's text
/// readable in the current appearance.
public struct MarkdownTextMarkColors: Sendable, Equatable {
    public var match: Color
    public var current: Color

    public init(match: Color = .yellow.opacity(0.5), current: Color = .orange.opacity(0.8)) {
        self.match = match
        self.current = current
    }

    subscript(role: MarkdownTextMark.Role) -> Color {
        switch role {
        case .match: match
        case .current: current
        }
    }
}

/// The host's marks as passed to `markdownTextMarks(_:colors:)`.
struct MarkdownTextMarksRequest: Equatable {
    let marks: MarkdownTextMarks
    let colors: MarkdownTextMarkColors
}

/// Marks addressed by the node identities of one presentation.
struct NativeTextMarks: Equatable {
    let segments: [PreparedNodeID: [MarkdownTextMarkSegment]]
    let colors: MarkdownTextMarkColors

    /// Nil without marks for this container; the text is then unchanged.
    func paint(_ text: AttributedString, containerID: PreparedNodeID) -> AttributedString? {
        guard let segments = segments[containerID] else { return nil }
        var result = AttributedString()
        for part in text.parts(at: segments) {
            var piece = AttributedString(text[part.range])
            if let role = part.role { piece.swiftUI.backgroundColor = colors[role] }
            result.append(piece)
        }
        return result
    }

    /// A block drawn as artwork has no text to mark, so the whole block is.
    func artworkColor(for containerID: PreparedNodeID) -> Color? {
        segments[containerID]?.strongestRole.map { colors[$0] }
    }
}

private struct MarkdownTextSelectionKey: EnvironmentKey {
    static let defaultValue = false
}

private struct MarkdownTextMarksKey: EnvironmentKey {
    static let defaultValue: MarkdownTextMarksRequest? = nil
}

private struct NativeTextMarksKey: EnvironmentKey {
    static let defaultValue: NativeTextMarks? = nil
}

extension EnvironmentValues {
    var markdownTextSelection: Bool {
        get { self[MarkdownTextSelectionKey.self] }
        set { self[MarkdownTextSelectionKey.self] = newValue }
    }

    var markdownTextMarks: MarkdownTextMarksRequest? {
        get { self[MarkdownTextMarksKey.self] }
        set { self[MarkdownTextMarksKey.self] = newValue }
    }

    var nativeTextMarks: NativeTextMarks? {
        get { self[NativeTextMarksKey.self] }
        set { self[NativeTextMarksKey.self] = newValue }
    }
}

/// Applied to each document text; the presentation root stays disabled, so
/// markers and labels are never selectable.
struct NativeTextSelection: ViewModifier {
    @Environment(\.markdownTextSelection) private var enabled

    func body(content: Content) -> some View {
        if enabled {
            content.textSelection(.enabled)
        } else {
            content.textSelection(.disabled)
        }
    }
}

/// Addresses the host's marks for one presentation. Only this modifier reads
/// the host value, so new marks never re-evaluate a preparation.
struct NativeTextMarksBinding: ViewModifier {
    /// The block the host asked for; nil for a whole document.
    let block: PreparedNodeID?
    let preparation: NativeSemanticDocumentPreparation
    @Environment(\.markdownTextMarks) private var request

    func body(content: Content) -> some View {
        content.environment(\.nativeTextMarks, request.flatMap(bind))
    }

    func bind(_ request: MarkdownTextMarksRequest) -> NativeTextMarks? {
        let segments: [PreparedNodeID: [MarkdownTextMarkSegment]]
        if let block {
            // A kept presentation carries the identities of an earlier
            // revision with the same block content.
            guard let presented = preparation.sequence(preparation.root)?.blocks.first?.id else { return nil }
            segments = request.marks.segments(in: block, presentedAs: presented)
        } else {
            guard request.marks.revision == preparation.revision else { return nil }
            segments = request.marks.segments(in: nil, presentedAs: nil)
        }
        return segments.isEmpty ? nil : .init(segments: segments, colors: request.colors)
    }
}

/// Tags marked runs for `InlineAttachmentTextRenderer`, which draws the
/// glyphs itself.
struct TextMarkAttribute: TextAttribute {
    let role: MarkdownTextMark.Role
}
