// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftUI
import SwiftUIMDCore

package enum NativeSemanticParagraphIssue: Equatable, Sendable {
    case justificationDeferred
    case firstLineIndentDeferred
}

package struct NativeSemanticParagraphPreparation {
    package let vertical: NativeSemanticVerticalPreparation
    package let horizontal: SemanticParagraphHorizontalGeometry
    package let appliedAlignment: SemanticStyleContract.StyleAlignment
    package let appliedFirstLineIndentPoints: Double
    package let diagnostics: [NativeSemanticParagraphIssue]
    /// Host-supplied direction for this prepared paragraph.
    package let layoutDirection: LayoutDirection
}

/// Horizontal requests compose with the qualified vertical preparation.
/// The first-line reservation is a view-only inline image, never a
/// change to the prepared text or source. Initial scope is deliberately
/// LTR start-aligned homogeneous ASCII ordinary text.
@MainActor
package enum NativeSemanticParagraphRenderer {
    package static func prepare(_ block: BlockDisplayProjection,
        context: SemanticRoleContextIndex, selection: SemanticStyleSelection,
        style: NativeInlineStyle = .init(),
        attachments: [PreparedNodeID: NativeInlineAttachment] = [:],
        layoutDirection: LayoutDirection = .leftToRight) throws -> NativeSemanticParagraphPreparation? {
        guard case .paragraph(let text) = block.content,
              let horizontal = SemanticParagraphHorizontalProjection.prepare(block,
                context: context, selection: selection),
              let vertical = try NativeSemanticVerticalRenderer.prepare(block,
                context: context, selection: selection, style: style, attachments: attachments) else { return nil }

        var issues: [NativeSemanticParagraphIssue] = []
        let applied: SemanticStyleContract.StyleAlignment
        if horizontal.alignment == .justify {
            applied = .start
            issues.append(.justificationDeferred)
        } else {
            applied = horizontal.alignment
        }

        let indent = horizontal.firstLineIndent
        var appliedIndent = 0.0
        if indent != 0 {
            // Do not promise arbitrary shaping/bidi, mixed metrics or
            // an indent for rich/legacy content. Never silently pad the
            // entire block. The fixed inline reservation is independent
            // of source bytes and does not carry a source occurrence ID.
            let ordinary = text.runs.allSatisfy { run in
                switch run.role {
                case .text, .hardBreak, .softBreak: true
                default: false
                }
            }
            let ascii = text.plainText.unicodeScalars.allSatisfy {
                $0.value == 10 || (32...126).contains($0.value)
            }
            if indent.isFinite, indent > 0, horizontal.alignment == .start,
               layoutDirection == .leftToRight, ordinary, ascii,
               !text.plainText.isEmpty, vertical.paint.text.attachmentCount == 0,
               vertical.geometry.additionalLineSpacingPoints != nil {
                appliedIndent = indent
            } else {
                issues.append(.firstLineIndentDeferred)
            }
        }
        return .init(vertical: vertical, horizontal: horizontal, appliedAlignment: applied,
            appliedFirstLineIndentPoints: appliedIndent, diagnostics: issues,
            layoutDirection: layoutDirection)
    }
}

@MainActor
package struct NativeSemanticParagraphView: View {
    package let preparation: NativeSemanticParagraphPreparation
    @Environment(\.nativeTextMarks) private var marks

    package init(preparation: NativeSemanticParagraphPreparation) {
        self.preparation = preparation
    }

    private var textAlignment: TextAlignment {
        switch preparation.appliedAlignment {
        case .start, .justify: .leading
        case .center: .center
        case .end: .trailing
        }
    }

    private var frameAlignment: Alignment {
        switch preparation.appliedAlignment {
        case .start, .justify: .leading
        case .center: .center
        case .end: .trailing
        }
    }

    package var body: some View {
        content
            .multilineTextAlignment(textAlignment)
            .frame(maxWidth: .infinity, alignment: frameAlignment)
            .environment(\.layoutDirection, preparation.layoutDirection)
    }

    @ViewBuilder private var content: some View {
        if preparation.appliedFirstLineIndentPoints > 0 {
            // Exactly one invisible reservation in the same Text layout.
            // One-point height stays below the homogeneous natural line
            // metrics; the controlled native witness checks this.
            let width = CGFloat(preparation.appliedFirstLineIndentPoints)
            let reservation = Image(size: CGSize(width: width, height: 1)) { _ in }
            let value = preparation.vertical.paint.text.attributedString
            let text = Text(reservation)
                + Text(marks?.paint(value, containerID: preparation.vertical.blockID) ?? value)
            indented(NativeDocumentText(text: text, containerID: preparation.vertical.blockID, shown: value,
                map: .init([.artwork(0), .text(String(value.characters).utf16.count)])))
                .accessibilityLabel(Text(verbatim: preparation.vertical.paint.text.accessibleText))
                .nativeInlineLinkActions(preparation.vertical.paint.text.linkTargets)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, CGFloat(preparation.vertical.geometry.halfLeadingPoints))
                .padding(.top, CGFloat(preparation.vertical.geometry.spacing.before))
                .padding(.bottom, CGFloat(preparation.vertical.geometry.spacing.after))
        } else {
            NativeSemanticVerticalBlockView(preparation: preparation.vertical)
        }
    }

    @ViewBuilder private func indented(_ text: NativeDocumentText) -> some View {
        if let extra = preparation.vertical.geometry.additionalLineSpacingPoints {
            text.lineSpacing(CGFloat(extra))
        } else {
            text
        }
    }
}
