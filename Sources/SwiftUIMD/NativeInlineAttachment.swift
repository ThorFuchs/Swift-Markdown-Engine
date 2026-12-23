// SPDX-License-Identifier: Apache-2.0
import SwiftUI
import SwiftUIMDCore

/// An already admitted, prepared native drawing. No resource lookup,
/// Markdown parsing, external fetch or arbitrary view lifecycle occurs here.
package struct NativeInlineAttachment {
    package let metrics: InlineAttachmentMetrics
    package let artwork: Image
    package let accessibilityLabel: String

    package init?(metrics: InlineAttachmentMetrics, artwork: Image, accessibilityLabel: String) {
        guard !accessibilityLabel.isEmpty, accessibilityLabel.utf8.count <= 4096 else { return nil }
        self.metrics = metrics
        self.artwork = artwork
        self.accessibilityLabel = accessibilityLabel
    }
}

package enum InlineAttachmentBindingError: Error, Equatable {
    case tooManyOccurrences
    case unknownOccurrence(PreparedNodeID)
    case duplicateOccurrence(PreparedNodeID)
    case unsupportedRole(PreparedNodeID)
}

/// Identity is an occurrence, NOT an artwork fingerprint. Repeated art
/// therefore occupies a separate measured run every time.
struct AttachmentOccurrenceAttribute: TextAttribute {
    let id: PreparedNodeID
}

struct PreparedAttachmentPresentation {
    /// In text order. The UTF-8 lengths add up to the textual fallback, so
    /// offsets into a text container address the pieces too.
    enum Piece {
        case text(AttributedString)
        case attachment(id: PreparedNodeID, metrics: InlineAttachmentMetrics, utf8Count: Int, utf16Count: Int)
    }

    let text: Text
    let pieces: [Piece]
    let attachments: [PreparedNodeID: NativeInlineAttachment]
    let accessibleText: String

    @MainActor init(pieces: [Piece], attachments: [PreparedNodeID: NativeInlineAttachment], accessibleText: String) {
        self.pieces = pieces
        self.attachments = attachments
        self.accessibleText = accessibleText
        self.text = Self.compose(pieces, marking: [])
    }

    /// Where the layout's characters are in the textual fallback.
    var selectionMap: TextSelectionLayoutMap {
        .init(pieces.map { piece in
            switch piece {
            case .text(let value): .text(String(value.characters).utf16.count)
            case .attachment(_, _, _, let utf16Count): .artwork(utf16Count)
            }
        })
    }

    /// The same layout with marked runs tagged for the text renderer.
    @MainActor func text(marking segments: [MarkdownTextMarkSegment]) -> Text {
        Self.compose(pieces, marking: segments)
    }

    @MainActor private static func compose(_ pieces: [Piece], marking segments: [MarkdownTextMarkSegment]) -> Text {
        var text = Text(verbatim: "")
        var offset = 0
        for piece in pieces {
            switch piece {
            case .text(let value):
                guard !segments.isEmpty else {
                    text = text + Text(value)
                    continue
                }
                let count = String(value.characters).utf8.count
                for part in value.parts(at: segments.clipped(to: offset..<(offset + count))) {
                    let styled = Text(AttributedString(value[part.range]))
                    text = text + (part.role.map { styled.customAttribute(TextMarkAttribute(role: $0)) } ?? styled)
                }
                offset += count
            case .attachment(let id, let metrics, let utf8Count, _):
                let reservation = Image(size: CGSize(width: metrics.width, height: metrics.height)) { _ in }
                let placeholder = Text(reservation)
                    .baselineOffset(CGFloat(metrics.baselineOffset))
                    .customAttribute(AttachmentOccurrenceAttribute(id: id))
                // Any marked byte of a formula's or image's text marks all of it.
                let role = segments.clipped(to: offset..<(offset + utf8Count)).strongestRole
                text = text + (role.map { placeholder.customAttribute(TextMarkAttribute(role: $0)) } ?? placeholder)
                offset += utf8Count
            }
        }
        return text
    }
}

/// One Text layout, one draw pass. Normal glyph runs stay in SwiftUI's
/// drawing pipeline; the marked reservation runs receive prepared artwork.
/// Line baseline is the authority for vertical placement. There is no
/// geometry preference, overlay view lifecycle or layout feedback loop.
struct InlineAttachmentTextRenderer: TextRenderer {
    let attachments: [PreparedNodeID: NativeInlineAttachment]
    var markColors: MarkdownTextMarkColors? = nil

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout {
            let baseline = line.typographicBounds.origin.y
            // Mark backgrounds first, so no glyph of a neighbour is covered.
            if let markColors {
                for run in line {
                    guard let mark = run[TextMarkAttribute.self] else { continue }
                    context.fill(Path(run.typographicBounds.rect), with: .color(markColors[mark.role]))
                }
            }
            for run in line {
                guard let tag = run[AttachmentOccurrenceAttribute.self],
                      let attachment = attachments[tag.id] else {
                    context.draw(run)
                    continue
                }
                let m = attachment.metrics
                let frame = CGRect(x: run.typographicBounds.rect.minX,
                                   y: baseline - CGFloat(m.ascent),
                                   width: CGFloat(m.width), height: CGFloat(m.height))
                // Paint only within the reserved geometry. The artwork is
                // resolved in the current native graphics environment.
                var ink = context
                ink.clip(to: Path(frame))
                ink.draw(attachment.artwork, in: frame)
            }
        }
    }
}
