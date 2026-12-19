// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftUI
import SwiftUIMDCore

/// Explicit Apple-native style inputs. This is not yet the complete semantic
/// Document Style projection. Fonts are SwiftUI values, resolved by the system.
package struct NativeInlineStyle: Equatable {
    package let font: Font
    package let codeFont: Font
    package let foreground: Color
    package let codeForeground: Color
    package let fallbackForeground: Color
    package let referenceForeground: Color
    /// NR09C.1: opaque tokens of host-admitted link runs of one revision.
    /// Set only by the semantic sequence renderer; empty means inert links.
    var linkTokens: [PreparedNodeID: URL] = [:]
    /// NR09C.3: in-document endnote reference tokens; never external.
    var noteTokens: [PreparedNodeID: URL] = [:]

    package init(
        font: Font = .body,
        codeFont: Font = .system(.body, design: .monospaced),
        foreground: Color = .primary,
        codeForeground: Color = .primary,
        fallbackForeground: Color = .secondary,
        referenceForeground: Color = .secondary
    ) {
        self.font = font
        self.codeFont = codeFont
        self.foreground = foreground
        self.codeForeground = codeForeground
        self.fallbackForeground = fallbackForeground
        self.referenceForeground = referenceForeground
    }
}

/// Prepared native text. attributedString is the inert textual fallback,
/// including original image labels; the optional presentation owns the
/// measured attachment runs. Never use it as editable Markdown.
package struct NativeInlineText {
    package let attributedString: AttributedString
    let attachmentPresentation: PreparedAttachmentPresentation?
    /// NR09C.2: admitted link targets in order, computed once at
    /// preparation. Where a plain accessibility label replaces the text
    /// (attachments, indent reservation) they stay reachable as actions.
    package let linkTargets: [NativeInlineLinkTarget]

    init(attributedString: AttributedString, attachmentPresentation: PreparedAttachmentPresentation? = nil) {
        self.attributedString = attributedString
        self.attachmentPresentation = attachmentPresentation
        self.linkTargets = NativeInlineLinkTarget.collect(attributedString)
    }

    package var attachmentCount: Int { attachmentPresentation?.attachments.count ?? 0 }
    package var accessibleText: String {
        attachmentPresentation?.accessibleText ?? String(attributedString.characters)
    }
}

/// One admitted link of prepared text: its visible text and opaque token.
package struct NativeInlineLinkTarget: Hashable, Sendable {
    package let text: String
    package let token: URL

    static func collect(_ text: AttributedString) -> [NativeInlineLinkTarget] {
        var result: [NativeInlineLinkTarget] = []
        var current: (text: String, token: URL)?
        for run in text.runs {
            let piece = String(text[run.range].characters)
            if let token = run.link, current?.token == token {
                current?.text += piece
                continue
            }
            if let done = current { result.append(.init(text: done.text, token: done.token)) }
            current = run.link.map { (piece, $0) }
        }
        if let done = current { result.append(.init(text: done.text, token: done.token)) }
        return result
    }
}

extension View {
    /// NR09C.2: one named action per admitted link, routed through the
    /// presentation's openURL action (host authority only).
    func nativeInlineLinkActions(_ targets: [NativeInlineLinkTarget]) -> some View {
        modifier(NativeInlineLinkActions(targets: targets))
    }
}

private struct NativeInlineLinkActions: ViewModifier {
    let targets: [NativeInlineLinkTarget]
    @Environment(\.openURL) private var openURL
    @Environment(\.nativeSemanticStrings) private var strings

    func body(content: Content) -> some View {
        if targets.isEmpty {
            content
        } else {
            content.accessibilityActions {
                ForEach(Array(targets.enumerated()), id: \.offset) { _, target in
                    Button(strings.linkAction(target.text)) { openURL(target.token) }
                }
            }
        }
    }
}

@MainActor
package enum NativeInlineTextRenderer {
    package static func prepare(
        _ projection: InlineTextProjection,
        style: NativeInlineStyle = .init()
    ) -> NativeInlineText {
        var result = AttributedString()
        for run in projection.runs {
            result.append(styled(run, style: style))
        }
        return NativeInlineText(attributedString: result)
    }

    /// Bind explicitly prepared art to occurrences in this exact projection.
    /// Only NR06 image slots and actual typed NR07B inline math are admitted.
    /// Missing bindings stay text; unknown or invalid bindings are rejected.
    package static func prepare(
        _ projection: InlineTextProjection,
        style: NativeInlineStyle = .init(),
        attachments: [PreparedNodeID: NativeInlineAttachment]
    ) throws -> NativeInlineText {
        guard !attachments.isEmpty else { return prepare(projection, style: style) }
        return try assemble(projection, attachments: attachments) { styled($0, style: style) }
    }

    /// Shared contiguous-text/attachment assembly; no implicit rebind plan.
    static func assemble(_ projection: InlineTextProjection,
        attachments: [PreparedNodeID: NativeInlineAttachment],
        segment: (InlineDisplayRun) -> AttributedString
    ) throws -> NativeInlineText {
        guard attachments.count <= 128 else { throw InlineAttachmentBindingError.tooManyOccurrences }
        if attachments.isEmpty {
            var text = AttributedString()
            for run in projection.runs { text.append(segment(run)) }
            return .init(attributedString: text)
        }

        var fallback = AttributedString()
        var ordinary = AttributedString()
        var text = Text(verbatim: "")
        var accessibility = ""
        var matched = Set<PreparedNodeID>()

        for run in projection.runs {
            let value = segment(run)
            fallback.append(value)
            guard let artifact = attachments[run.id] else {
                ordinary.append(value)
                accessibility += run.text
                continue
            }
            guard run.role == .imageFallback || (run.role == .mathInline && run.formula != nil) else {
                throw InlineAttachmentBindingError.unsupportedRole(run.id)
            }
            guard matched.insert(run.id).inserted else {
                throw InlineAttachmentBindingError.duplicateOccurrence(run.id)
            }

            // Flush contiguous styled text in one piece, not per glyph.
            if !ordinary.characters.isEmpty {
                text = text + Text(ordinary)
                ordinary = AttributedString()
            }
            let metrics = artifact.metrics
            let reservation = Image(size: CGSize(width: metrics.width, height: metrics.height)) { _ in }
            let placeholder = Text(reservation)
                .baselineOffset(CGFloat(metrics.baselineOffset))
                .customAttribute(AttachmentOccurrenceAttribute(id: run.id))
            text = text + placeholder
            accessibility += artifact.accessibilityLabel
        }

        if !ordinary.characters.isEmpty { text = text + Text(ordinary) }
        for id in attachments.keys where !matched.contains(id) {
            throw InlineAttachmentBindingError.unknownOccurrence(id)
        }
        return NativeInlineText(
            attributedString: fallback,
            attachmentPresentation: .init(text: text, attachments: attachments,
                                          accessibleText: accessibility)
        )
    }

    static func legacyFont(_ run: InlineDisplayRun, style: NativeInlineStyle) -> Font {
        var font = run.role == .code || run.role == .rawHTML ? style.codeFont : style.font
        if run.traits.contains(.strong) { font = font.weight(.bold) }
        if run.traits.contains(.emphasis) { font = font.italic() }
        return font
    }

    static func styled(_ run: InlineDisplayRun, style: NativeInlineStyle,
                       fontOverride: Font? = nil) -> AttributedString {
        var segment = AttributedString(run.text)
        // The semantic font already incorporates ordered weight/slant.
        let font = fontOverride ?? legacyFont(run, style: style)

        let color: Color
        if run.isFallback {
            color = style.fallbackForeground
        } else if run.link != nil {
            // Metadata is not a link-activation grant.
            color = style.referenceForeground
        } else if run.role == .code {
            color = style.codeForeground
        } else {
            color = style.foreground
        }
        segment.swiftUI.font = font
        segment.swiftUI.foregroundColor = color
        if run.traits.contains(.strikethrough) {
            segment.swiftUI.strikethroughStyle = .single
        }
        // NR09C.1: only a host-admitted run carries an activation token.
        if run.link != nil, let token = style.linkTokens[run.id] {
            segment.link = token
        }
        return segment
    }
}

/// One native Text layout per inline sequence. No extra layout container,
/// selection, resource loading or parsing in body.
package struct MarkdownInlineView: View {
    package let content: NativeInlineText

    package init(content: NativeInlineText) {
        self.content = content
    }

    package var body: some View {
        // Attachments are bound at preparation; no environment rebinding.
        let resolved = content
        if let prepared = resolved.attachmentPresentation {
            prepared.text
                .textRenderer(InlineAttachmentTextRenderer(attachments: prepared.attachments))
                .accessibilityLabel(Text(verbatim: prepared.accessibleText))
                .nativeInlineLinkActions(resolved.linkTargets)
                .textSelection(.disabled)
        } else {
            Text(resolved.attributedString)
                .textSelection(.disabled)
        }
    }
}
