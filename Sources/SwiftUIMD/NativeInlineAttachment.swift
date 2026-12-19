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
    let text: Text
    let attachments: [PreparedNodeID: NativeInlineAttachment]
    let accessibleText: String
}

/// One Text layout, one draw pass. Normal glyph runs stay in SwiftUI's
/// drawing pipeline; the marked reservation runs receive prepared artwork.
/// Line baseline is the authority for vertical placement. There is no
/// geometry preference, overlay view lifecycle or layout feedback loop.
struct InlineAttachmentTextRenderer: TextRenderer {
    let attachments: [PreparedNodeID: NativeInlineAttachment]

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout {
            let baseline = line.typographicBounds.origin.y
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
